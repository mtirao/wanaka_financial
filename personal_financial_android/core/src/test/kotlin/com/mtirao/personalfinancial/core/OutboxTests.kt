package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.outbox.ExpenseOutbox
import com.mtirao.personalfinancial.core.outbox.ExpenseSyncApi
import com.mtirao.personalfinancial.core.outbox.PendingExpense
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.math.BigDecimal
import java.time.Instant

class OutboxTests {
    @get:Rule
    val tempFolder = TemporaryFolder()

    private class FakeSyncApi(
        var onCreate: suspend (ExpenseInput) -> Expense = { input ->
            Expense(
                id = "srv-1",
                date = input.date,
                spentTime = input.spentTime,
                amount = input.amount,
                currency = input.currency,
                category = input.category,
                description = input.description,
                createdAt = Instant.now().toString(),
                updatedAt = Instant.now().toString(),
            )
        },
        var onList: suspend (String, String) -> List<Expense> = { _, _ -> emptyList() },
    ) : ExpenseSyncApi {
        var createCalls = 0
        override suspend fun expenses(from: String, to: String): List<Expense> = onList(from, to)
        override suspend fun createExpense(input: ExpenseInput): Expense {
            createCalls += 1
            return onCreate(input)
        }
    }

    private fun sampleInput(amount: String = "12.50", desc: String? = "Coffee") = ExpenseInput(
        date = "2026-12-15",
        amount = BigDecimal(amount),
        currency = "USD",
        category = ExpenseCategory.DINING,
        description = desc,
    )

    @Test
    fun persistsPerUserAndSyncsInOrder() = runTest {
        val file = File(tempFolder.root, "outbox.json")
        val outbox1 = ExpenseOutbox(file)
        val p1 = outbox1.add(sampleInput("10.00", "A"), userId = "u1")
        outbox1.add(sampleInput("20.00", "B"), userId = "u2")

        assertEquals(p1.id, PendingExpense.idFromExpenseId(p1.asExpense().id))

        // Reload from disk to verify persistence.
        val outbox2 = ExpenseOutbox(file)
        assertEquals(1, outbox2.items("u1").size)
        assertEquals(1, outbox2.items("u2").size)

        val api = FakeSyncApi()
        val report = outbox2.sync("u1", api)
        assertEquals(1, report.synced)
        assertEquals(0, report.remaining)
        assertFalse(report.offline)
        assertEquals(1, outbox2.items("u2").size)
    }

    @Test
    fun deduplicatesOnRetryAfterLostResponse() = runTest {
        val file = File(tempFolder.root, "outbox.json")
        val queuedAt = Instant.parse("2026-12-15T12:00:00Z")
        val outbox = ExpenseOutbox(file)
        val item = outbox.add(sampleInput("15.00", "Lunch"), userId = "u1", now = queuedAt)

        // First attempt: network drop after reaching server.
        val failingApi = FakeSyncApi(onCreate = { throw ApiError.NETWORK })
        val r1 = outbox.sync("u1", failingApi)
        assertTrue(r1.offline)
        assertEquals(1, outbox.items("u1").single().attempts)

        // Second attempt: server already has the expense created right after queuedAt.
        val dedupeApi = FakeSyncApi(
            onList = { _, _ ->
                listOf(
                    Expense(
                        id = "srv-dup",
                        date = item.input.date,
                        amount = BigDecimal("15.0"),
                        currency = "USD",
                        category = ExpenseCategory.DINING,
                        description = "Lunch",
                        createdAt = "2026-12-15T12:00:05Z",
                        updatedAt = "2026-12-15T12:00:05Z",
                    )
                )
            }
        )
        val r2 = outbox.sync("u1", dedupeApi)
        assertEquals(1, r2.synced)
        assertEquals(0, r2.remaining)
        assertEquals(0, dedupeApi.createCalls)
    }

    @Test
    fun marks4xxRejectedAndStopsOn401() = runTest {
        val file = File(tempFolder.root, "outbox.json")
        val outbox = ExpenseOutbox(file)
        val item = outbox.add(sampleInput("10.00", "Bad"), userId = "u1")

        val rejectApi = FakeSyncApi(
            onCreate = { throw ApiError(status = 422, code = "VALIDATION_FAILED", message = "Invalid") }
        )
        val r1 = outbox.sync("u1", rejectApi)
        assertEquals(1, r1.rejected)
        assertTrue(outbox.items("u1").single().isRejected)
        assertNotNull(outbox.items("u1").single().rejection)

        // Editing clears rejection so it can retry.
        outbox.update(item.id, sampleInput("11.00", "Fixed"))
        assertFalse(outbox.items("u1").single().isRejected)

        val unauthApi = FakeSyncApi(
            onCreate = { throw ApiError(status = 401, code = "UNAUTHORIZED", message = "Expired") }
        )
        val r2 = outbox.sync("u1", unauthApi)
        assertTrue(r2.sessionExpired)
        assertEquals(1, r2.remaining)
    }
}
