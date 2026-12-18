package com.mtirao.personalfinancial.ui.expenses

import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.model.FxRates
import com.mtirao.personalfinancial.core.model.Month
import com.mtirao.personalfinancial.core.model.MonthStats
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.outbox.PendingExpense
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class ExpensesUiState(
    val month: Month = Month.current(),
    val serverExpenses: List<Expense> = emptyList(),
    val fx: FxRates? = null,
    val isLoading: Boolean = false,
    val hasLoaded: Boolean = false,
    val isOffline: Boolean = false,
    val loadError: String? = null,
) {
    fun buildStats(pending: List<PendingExpense>, baseCurrency: String): MonthStats {
        val effectiveFx = fx ?: FxRates(base = baseCurrency, asOf = "", source = "offline", rates = emptyMap())
        val combined = serverExpenses + pending.map { it.asExpense() }
        return MonthStats(month = month, allExpenses = combined, fx = effectiveFx)
    }
}

class ExpensesController(
    private val sessionStore: SessionStore,
    private val syncService: SyncService,
) {
    private val _state = MutableStateFlow(ExpensesUiState())
    val state: StateFlow<ExpensesUiState> = _state.asStateFlow()

    val baseCurrency: String
        get() = sessionStore.state.value.preferences.baseCurrency

    fun shiftMonth(delta: Int) {
        val next = _state.value.month.adding(delta)
        val current = Month.current()
        if (next > current) return
        _state.update { it.copy(month = next, hasLoaded = false, loadError = null) }
    }

    suspend fun load(isRefresh: Boolean = false) {
        if (isRefresh) {
            syncService.syncNow()
        }
        val month = _state.value.month
        val currency = baseCurrency
        _state.update { it.copy(isLoading = true, loadError = null) }
        try {
            val from = month.adding(-1).firstDay
            val to = month.lastDay
            val (loadedExpenses, loadedFx) = coroutineScope {
                val expDeferred = async { sessionStore.run { it.expenses(from = from, to = to) } }
                val fxDeferred = async { sessionStore.run { it.fxRates(base = currency) } }
                expDeferred.await() to fxDeferred.await()
            }
            _state.update {
                it.copy(
                    serverExpenses = loadedExpenses,
                    fx = loadedFx,
                    isLoading = false,
                    hasLoaded = true,
                    isOffline = false,
                    loadError = null,
                )
            }
        } catch (error: ApiError) {
            if (error.isNetworkFailure) {
                _state.update { it.copy(isLoading = false, isOffline = true, loadError = null) }
            } else if (!error.isUnauthorized) {
                _state.update { it.copy(isLoading = false, loadError = error.errorDescription) }
            } else {
                _state.update { it.copy(isLoading = false) }
            }
        } catch (t: Throwable) {
            _state.update { it.copy(isLoading = false, loadError = t.localizedMessage ?: "Failed to load expenses.") }
        }
    }

    /**
     * Creates an expense online, or enqueues it in [SyncService] if offline/unreachable.
     * Returns `true` if queued offline, `false` if saved directly on the backend.
     */
    suspend fun addExpense(input: ExpenseInput): Boolean {
        return try {
            val created = sessionStore.run { it.createExpense(input) }
            _state.update { it.copy(serverExpenses = listOf(created) + it.serverExpenses) }
            syncService.notifyExpensesChanged()
            false
        } catch (error: ApiError) {
            if (error.isNetworkFailure) {
                syncService.enqueue(input)
                true
            } else {
                throw error
            }
        }
    }

    suspend fun updateExpense(existing: Expense, input: ExpenseInput) {
        val pendingId = PendingExpense.idFromExpenseId(existing.id)
        if (pendingId != null) {
            syncService.update(pendingId, input)
            return
        }
        val updated = sessionStore.run { it.updateExpense(existing.id, input) }
        _state.update { state ->
            state.copy(serverExpenses = state.serverExpenses.map { if (it.id == updated.id) updated else it })
        }
        syncService.notifyExpensesChanged()
    }

    suspend fun deleteExpense(expense: Expense) {
        val pendingId = PendingExpense.idFromExpenseId(expense.id)
        if (pendingId != null) {
            syncService.remove(pendingId)
            return
        }
        sessionStore.run { it.deleteExpense(expense.id) }
        _state.update { state ->
            state.copy(serverExpenses = state.serverExpenses.filterNot { it.id == expense.id })
        }
        syncService.notifyExpensesChanged()
    }
}
