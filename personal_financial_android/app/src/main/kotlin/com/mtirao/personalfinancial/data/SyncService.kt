package com.mtirao.personalfinancial.data

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.outbox.ExpenseOutbox
import com.mtirao.personalfinancial.core.outbox.PendingExpense
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.io.File

/**
 * Offline outbox and connectivity monitor (mirrors iOS `SyncService.swift`).
 * Syncs when the network returns, app enters foreground, user signs in, or pulls to refresh.
 */
class SyncService(context: Context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    val outbox = ExpenseOutbox(File(context.filesDir, "outbox.json"))

    private val _pending = MutableStateFlow<List<PendingExpense>>(emptyList())
    val pending: StateFlow<List<PendingExpense>> = _pending.asStateFlow()

    private val _isOnline = MutableStateFlow(checkCurrentConnectivity(context))
    val isOnline: StateFlow<Boolean> = _isOnline.asStateFlow()

    private val _isSyncing = MutableStateFlow(false)
    val isSyncing: StateFlow<Boolean> = _isSyncing.asStateFlow()

    private val _expensesDidChange = MutableSharedFlow<Unit>(extraBufferCapacity = 16)
    val expensesDidChange: SharedFlow<Unit> = _expensesDidChange.asSharedFlow()

    private val _holdingsDidChange = MutableSharedFlow<Unit>(extraBufferCapacity = 16)
    val holdingsDidChange: SharedFlow<Unit> = _holdingsDidChange.asSharedFlow()

    @Volatile
    private var userId: String? = null

    @Volatile
    private var session: SessionStore? = null

    init {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm != null) {
            val request = NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            runCatching {
                cm.registerNetworkCallback(
                    request,
                    object : ConnectivityManager.NetworkCallback() {
                        override fun onAvailable(network: Network) = setOnline(true)
                        override fun onLost(network: Network) = setOnline(checkCurrentConnectivity(context))
                    },
                )
            }
        }
    }

    val waitingCount: Int
        get() = _pending.value.count { !it.isRejected }

    fun pendingItem(expenseId: String): PendingExpense? {
        val id = PendingExpense.idFromExpenseId(expenseId) ?: return null
        return _pending.value.firstOrNull { it.id == id }
    }

    fun notifyExpensesChanged() {
        _expensesDidChange.tryEmit(Unit)
    }

    fun notifyHoldingsChanged() {
        _holdingsDidChange.tryEmit(Unit)
    }

    suspend fun signedIn(userId: String, session: SessionStore) {
        this.userId = userId
        this.session = session
        refresh()
        syncNow()
    }

    fun signedOut() {
        userId = null
        _pending.value = emptyList() // Items stay on disk for when that user signs in again.
    }

    suspend fun refresh() {
        val uid = userId
        if (uid == null) {
            _pending.value = emptyList()
            return
        }
        _pending.value = outbox.items(uid)
    }

    suspend fun enqueue(input: ExpenseInput) {
        val uid = userId ?: return
        outbox.add(input, userId = uid)
        refresh()
    }

    suspend fun update(id: String, input: ExpenseInput) {
        outbox.update(id, input)
        refresh()
        syncNow()
    }

    suspend fun remove(id: String) {
        outbox.remove(id)
        refresh()
    }

    suspend fun syncNow() {
        refresh()
        val uid = userId ?: return
        val sess = session ?: return
        if (_isSyncing.value || waitingCount == 0) return
        _isSyncing.value = true
        try {
            val report = outbox.sync(userId = uid, api = sess.api)
            refresh()
            if (report.synced > 0) {
                notifyExpensesChanged()
            }
            if (report.sessionExpired) {
                sess.signOutLocally(
                    notice = "Your session has expired. Sign in to sync the expenses saved on this device.",
                )
            }
        } finally {
            _isSyncing.value = false
        }
    }

    private fun setOnline(online: Boolean) {
        val cameBack = online && !_isOnline.value
        _isOnline.value = online
        if (cameBack) {
            scope.launch { syncNow() }
        }
    }

    private fun checkCurrentConnectivity(context: Context): Boolean {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return true
        val active = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(active) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }
}
