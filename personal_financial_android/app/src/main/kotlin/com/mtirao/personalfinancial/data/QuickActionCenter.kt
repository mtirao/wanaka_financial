package com.mtirao.personalfinancial.data

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class QuickAction {
    ADD_EXPENSE,
    OPEN_NUDGES,
}

/**
 * Coordinates requests arriving from outside the active Compose screen
 * (Home Screen long-press shortcut "Add expense", or tapping a weekly nudge notification).
 */
class QuickActionCenter {
    private val _pending = MutableStateFlow<QuickAction?>(null)
    val pending: StateFlow<QuickAction?> = _pending.asStateFlow()

    private val _sharedShoppingToken = MutableStateFlow<String?>(null)
    val sharedShoppingToken: StateFlow<String?> = _sharedShoppingToken.asStateFlow()

    fun trigger(action: QuickAction) {
        _pending.value = action
    }

    fun consume(action: QuickAction): Boolean {
        if (_pending.value == action) {
            _pending.value = null
            return true
        }
        return false
    }

    fun openSharedShopping(token: String) {
        _sharedShoppingToken.value = token
    }

    fun clearSharedShopping() {
        _sharedShoppingToken.value = null
    }

    companion object {
        const val ACTION_ADD_EXPENSE = "com.mtirao.personalfinancial.ACTION_ADD_EXPENSE"
        const val ACTION_OPEN_NUDGES = "com.mtirao.personalfinancial.ACTION_OPEN_NUDGES"
    }
}
