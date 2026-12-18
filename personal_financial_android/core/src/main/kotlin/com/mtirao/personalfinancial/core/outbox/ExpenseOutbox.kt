package com.mtirao.personalfinancial.core.outbox

import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.model.numericEquals
import com.mtirao.personalfinancial.core.network.ApiError
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.time.Instant
import java.util.UUID

/**
 * Minimal API surface required by [ExpenseOutbox] for syncing and retry deduplication.
 * Implemented by [com.mtirao.personalfinancial.core.network.BffApi] and easy to stub in tests.
 */
interface ExpenseSyncApi {
    suspend fun expenses(from: String, to: String): List<Expense>
    suspend fun createExpense(input: ExpenseInput): Expense
}

/** An expense recorded without a connection, waiting to be sent to the backend. */
@Serializable
data class PendingExpense(
    val id: String,
    /** Owner (the session user's id): items are only synced for that user. */
    val userId: String,
    val input: ExpenseInput,
    /** ISO-8601 UTC timestamp when queued. */
    val queuedAt: String,
    /** Send attempts that may have reached the server (used to avoid duplicates). */
    val attempts: Int = 0,
    /** The server refused it (e.g. 422 / 403); not retried until edited. */
    val rejection: String? = null,
) {
    val isRejected: Boolean get() = rejection != null

    /** Shown in lists and totals next to synced expenses. */
    fun asExpense(): Expense = Expense(
        id = ID_PREFIX + id,
        date = input.date,
        spentTime = input.spentTime,
        amount = input.amount,
        currency = input.currency,
        category = input.category,
        description = input.description,
        shoppingListId = null,
        createdAt = queuedAt,
        updatedAt = queuedAt,
    )

    companion object {
        const val ID_PREFIX = "pending:"

        /** The outbox id behind an [asExpense] id, if it is one. */
        fun idFromExpenseId(expenseId: String): String? {
            if (!expenseId.startsWith(ID_PREFIX)) return null
            val raw = expenseId.removePrefix(ID_PREFIX)
            return runCatching { UUID.fromString(raw).toString() }.getOrNull()
        }
    }
}

data class SyncReport(
    val synced: Int = 0,
    val rejected: Int = 0,
    val remaining: Int = 0,
    /** Stopped because the server couldn't be reached or returned 5xx. */
    val offline: Boolean = false,
    /** Stopped because the session is gone (401) — sign in again, items are kept. */
    val sessionExpired: Boolean = false,
)

/**
 * Expenses created offline, persisted atomically as JSON so they survive restarts, and sent
 * in order when [sync] runs. Guarded by a coroutine [Mutex] (actor equivalent).
 */
class ExpenseOutbox(private val file: File) {
    private val mutex = Mutex()
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = true
    }

    private val items: MutableList<PendingExpense> = loadFromDisk().toMutableList()

    suspend fun items(userId: String): List<PendingExpense> = mutex.withLock {
        items.filter { it.userId == userId }
    }

    suspend fun add(
        input: ExpenseInput,
        userId: String,
        now: Instant = Instant.now(),
    ): PendingExpense = mutex.withLock {
        val item = PendingExpense(
            id = UUID.randomUUID().toString(),
            userId = userId,
            input = input,
            queuedAt = now.toString(),
            attempts = 0,
            rejection = null,
        )
        items.add(item)
        persistLocked()
        item
    }

    /** Edit a waiting item (clears any rejection so it is retried). */
    suspend fun update(id: String, input: ExpenseInput) = mutex.withLock {
        val idx = items.indexOfFirst { it.id == id }
        if (idx >= 0) {
            items[idx] = items[idx].copy(input = input, rejection = null)
            persistLocked()
        }
    }

    suspend fun remove(id: String) = mutex.withLock {
        if (items.removeAll { it.id == id }) {
            persistLocked()
        }
    }

    /**
     * Sends the user's waiting items, oldest first. Stops at the first network failure, 5xx,
     * or 401 (keeping the rest); a refused item (4xx) is marked and skipped.
     */
    suspend fun sync(userId: String, api: ExpenseSyncApi): SyncReport = mutex.withLock {
        var synced = 0
        var rejected = 0
        var offline = false
        var sessionExpired = false

        val snapshot = items.filter { it.userId == userId && !it.isRejected }
        for (item in snapshot) {
            // A previous attempt may have reached the server with the response lost.
            if (item.attempts > 0) {
                try {
                    if (alreadyOnServer(item, api)) {
                        removeLocked(item.id)
                        synced += 1
                        continue
                    }
                } catch (error: ApiError) {
                    if (error.isNetworkFailure || (error.status ?: 0) >= 500) {
                        offline = true
                        break
                    }
                    if (error.isUnauthorized) {
                        sessionExpired = true
                        break
                    }
                } catch (_: Throwable) {
                    // Proceed to attempt create if dedupe probe threw an unexpected non-API error.
                }
            }

            try {
                api.createExpense(item.input)
                removeLocked(item.id)
                synced += 1
            } catch (error: ApiError) {
                if (error.isNetworkFailure || (error.status ?: 0) >= 500) {
                    mutateLocked(item.id) { it.copy(attempts = it.attempts + 1) }
                    offline = true
                    break
                }
                if (error.isUnauthorized) {
                    sessionExpired = true
                    break
                }
                val status = error.status
                if (status != null && status in 400..499) {
                    mutateLocked(item.id) { it.copy(rejection = error.errorDescription) }
                    rejected += 1
                }
            } catch (_: Throwable) {
                mutateLocked(item.id) { it.copy(attempts = it.attempts + 1) }
                offline = true
                break
            }
        }

        SyncReport(
            synced = synced,
            rejected = rejected,
            remaining = items.count { it.userId == userId },
            offline = offline,
            sessionExpired = sessionExpired,
        )
    }

    private suspend fun alreadyOnServer(item: PendingExpense, api: ExpenseSyncApi): Boolean {
        val sameDay = api.expenses(from = item.input.date, to = item.input.date)
        val queuedInstant = parseTimestamp(item.queuedAt) ?: return false
        val earliest = queuedInstant.minusSeconds(120)
        return sameDay.any { e ->
            e.amount.numericEquals(item.input.amount) &&
                e.currency == item.input.currency &&
                e.category == item.input.category &&
                (e.description ?: "") == (item.input.description ?: "") &&
                (parseTimestamp(e.createdAt)?.let { !it.isBefore(earliest) } ?: false)
        }
    }

    private fun removeLocked(id: String) {
        if (items.removeAll { it.id == id }) {
            persistLocked()
        }
    }

    private fun mutateLocked(id: String, transform: (PendingExpense) -> PendingExpense) {
        val idx = items.indexOfFirst { it.id == id }
        if (idx >= 0) {
            items[idx] = transform(items[idx])
            persistLocked()
        }
    }

    private fun loadFromDisk(): List<PendingExpense> = runCatching {
        if (!file.exists()) return emptyList()
        json.decodeFromString<List<PendingExpense>>(file.readText())
    }.getOrElse { emptyList() }

    private fun persistLocked() {
        runCatching {
            file.parentFile?.mkdirs()
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(json.encodeToString(items))
            if (!tmp.renameTo(file)) {
                file.writeText(tmp.readText())
                tmp.delete()
            }
        }
    }

    companion object {
        fun parseTimestamp(timestamp: String): Instant? =
            runCatching { Instant.parse(timestamp) }.getOrNull()
    }
}
