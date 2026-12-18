package com.mtirao.personalfinancial.ui.expenses

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CloudUpload
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.FxRates
import com.mtirao.personalfinancial.core.model.Month
import com.mtirao.personalfinancial.core.model.MonthStats
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.outbox.PendingExpense
import com.mtirao.personalfinancial.data.QuickAction
import com.mtirao.personalfinancial.data.QuickActionCenter
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import com.mtirao.personalfinancial.ui.components.AccountMenuButton
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CategoryIcon
import com.mtirao.personalfinancial.ui.components.ChangeBadge
import com.mtirao.personalfinancial.ui.components.DailySpendBarChart
import com.mtirao.personalfinancial.ui.components.EmptyStateView
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.InvestorProfileBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.navigation.AppSection
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandSky
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.StatusRed
import com.mtirao.personalfinancial.ui.theme.dayHeading
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import com.mtirao.personalfinancial.ui.theme.title
import kotlinx.coroutines.launch
import java.math.BigDecimal

sealed interface ExpenseEditorTarget {
    data object Add : ExpenseEditorTarget
    data class Edit(val expense: Expense) : ExpenseEditorTarget
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExpensesScreen(
    controller: ExpensesController,
    sessionStore: SessionStore,
    syncService: SyncService,
    quickActionCenter: QuickActionCenter,
    coordinator: NavigationCoordinator,
    showCompactQuickLinks: Boolean,
    rescuedCashSubtitle: String?,
    onOpenShopping: () -> Unit,
    onOpenNudges: () -> Unit,
    onOpenShoppingList: (String) -> Unit,
    onOpenProfile: () -> Unit,
) {
    val uiState by controller.state.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val pending by syncService.pending.collectAsState()
    val isOnline by syncService.isOnline.collectAsState()
    val isSyncing by syncService.isSyncing.collectAsState()
    val pendingQuickAction by quickActionCenter.pending.collectAsState()
    val scope = rememberCoroutineScope()

    var editorTarget by remember { mutableStateOf<ExpenseEditorTarget?>(null) }
    var pendingDelete by remember { mutableStateOf<Expense?>(null) }
    var actionError by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(uiState.month, sessionState.preferences.baseCurrency) {
        controller.load()
    }

    LaunchedEffect(Unit) {
        syncService.expensesDidChange.collect { controller.load() }
    }

    LaunchedEffect(pendingQuickAction) {
        if (pendingQuickAction == QuickAction.ADD_EXPENSE && quickActionCenter.consume(QuickAction.ADD_EXPENSE)) {
            coordinator.requireInvestorProfile(sessionState, allowOfflineBypass = true) {
                editorTarget = ExpenseEditorTarget.Add
            }
        }
    }

    val baseCurrency = sessionState.preferences.baseCurrency
    val stats = remember(uiState, pending, baseCurrency) {
        uiState.buildStats(pending, baseCurrency)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Expenses") },
                actions = {
                    AccountMenuButton(
                        displayName = sessionState.displayName,
                        baseCurrency = baseCurrency,
                        onOpenProfile = onOpenProfile,
                        onSelectBaseCurrency = { code -> scope.launch { runCatching { sessionStore.setBaseCurrency(code) } } },
                        onSignOut = { scope.launch { sessionStore.logout() } },
                    )
                },
            )
        },
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            PullToRefreshBox(
                isRefreshing = uiState.isLoading && uiState.hasLoaded,
                onRefresh = { scope.launch { controller.load(isRefresh = true) } },
                modifier = Modifier.fillMaxSize(),
            ) {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    item {
                        MonthSwitcher(
                            month = uiState.month,
                            onShift = { delta -> controller.shiftMonth(delta) },
                        )
                    }

                    if (showCompactQuickLinks) {
                        item {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                QuickLinkRow(
                                    title = "Shopping lists, stores & price compare",
                                    subtitle = null,
                                    icon = Icons.Rounded.ShoppingCart,
                                    accent = BrandEmerald,
                                    onClick = onOpenShopping,
                                )
                                QuickLinkRow(
                                    title = "Behavioral nudges & savings goal",
                                    subtitle = rescuedCashSubtitle,
                                    icon = Icons.Rounded.NotificationsActive,
                                    accent = BrandSky,
                                    onClick = onOpenNudges,
                                )
                            }
                        }
                    }

                    item {
                        InvestorProfileBanner(
                            standing = sessionState.investorProfileStanding,
                            profile = sessionState.investorProfile,
                            onOpenAssessment = { coordinator.navigate(AppSection.INVESTING, openAssessment = true) },
                        )
                    }

                    if (!isOnline || uiState.isOffline || sessionState.isOfflineSession) {
                        item {
                            Surface(
                                shape = RoundedCornerShape(12.dp),
                                color = StatusOrange.copy(alpha = 0.13f),
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Row(
                                    modifier = Modifier.padding(12.dp),
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(Icons.Rounded.WifiOff, contentDescription = null, tint = StatusOrange)
                                    Text(
                                        "You’re offline. New expenses are saved on this device and sync automatically.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = StatusOrange,
                                    )
                                }
                            }
                        }
                    }

                    val waitingCount = pending.count { !it.isRejected }
                    val rejectedCount = pending.count { it.isRejected }
                    if (waitingCount > 0 || rejectedCount > 0) {
                        item {
                            val summary = buildString {
                                if (waitingCount > 0) append("$waitingCount waiting to sync")
                                if (waitingCount > 0 && rejectedCount > 0) append(" · ")
                                if (rejectedCount > 0) append("$rejectedCount need attention")
                            }
                            SectionCard(contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        Icon(
                                            imageVector = if (isSyncing) Icons.Rounded.Sync else Icons.Rounded.CloudUpload,
                                            contentDescription = null,
                                            tint = StatusOrange,
                                            modifier = Modifier.size(20.dp),
                                        )
                                        Text(summary, style = MaterialTheme.typography.bodyMedium)
                                    }
                                    if (isSyncing) {
                                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                                    } else if (waitingCount > 0) {
                                        TextButton(
                                            onClick = { scope.launch { syncService.syncNow() } },
                                            enabled = isOnline,
                                        ) {
                                            Text("Sync now")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    actionError?.let { msg ->
                        item { ErrorBanner(message = msg) }
                    }

                    uiState.loadError?.let { msg ->
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    ErrorBanner(message = msg)
                                    TextButton(onClick = { scope.launch { controller.load() } }) {
                                        Text("Try again")
                                    }
                                }
                            }
                        }
                    }

                    if (uiState.isLoading && !uiState.hasLoaded && stats.expenses.isEmpty()) {
                        item {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(vertical = 48.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                CircularProgressIndicator()
                            }
                        }
                    } else if (stats.expenses.isEmpty() && uiState.isOffline && !uiState.hasLoaded) {
                        item {
                            EmptyStateView(
                                icon = Icons.Rounded.WifiOff,
                                title = "Can’t load this month",
                                description = "Your expenses will appear when you’re back online. You can still add new ones — they’re saved on this device.",
                            )
                        }
                    } else if (stats.expenses.isEmpty()) {
                        item {
                            EmptyStateView(
                                icon = Icons.AutoMirrored.Rounded.ReceiptLong,
                                title = "No expenses in ${stats.month.title()}",
                                description = "Log what you spend — supermarket, transport, going out, the gym — and see where your money goes each month.",
                            )
                        }
                    } else {
                        item { MonthSummaryCard(stats = stats, currency = baseCurrency) }
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Text("Spending per day", style = MaterialTheme.typography.titleMedium)
                                    DailySpendBarChart(stats = stats, currency = baseCurrency)
                                }
                            }
                        }
                        item {
                            CategoryBreakdownCard(stats = stats, currency = baseCurrency)
                        }

                        stats.days.forEach { dayGroup ->
                            item(key = "header_${dayGroup.day}") {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(top = 6.dp, start = 4.dp, end = 4.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Text(
                                        text = dayGroup.day.dayHeading(),
                                        style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    Text(
                                        text = dayGroup.total.money(baseCurrency),
                                        style = MaterialTheme.typography.labelMedium.tabular(),
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                            items(dayGroup.expenses, key = { it.id }) { expense ->
                                val pendingItem = syncService.pendingItem(expense.id)
                                val dismissState = rememberSwipeToDismissBoxState(
                                    confirmValueChange = { value ->
                                        if (value == SwipeToDismissBoxValue.EndToStart) {
                                            pendingDelete = expense
                                        }
                                        false
                                    },
                                )
                                SwipeToDismissBox(
                                    state = dismissState,
                                    enableDismissFromStartToEnd = false,
                                    backgroundContent = {
                                        Box(
                                            modifier = Modifier
                                                .fillMaxSize()
                                                .clip(RoundedCornerShape(14.dp))
                                                .background(StatusRed.copy(alpha = 0.16f))
                                                .padding(horizontal = 20.dp),
                                            contentAlignment = Alignment.CenterEnd,
                                        ) {
                                            Icon(Icons.Rounded.Delete, contentDescription = "Delete", tint = StatusRed)
                                        }
                                    },
                                ) {
                                    ExpenseRowCard(
                                        expense = expense,
                                        fx = uiState.fx,
                                        pending = pendingItem,
                                        onClick = {
                                            if (pendingItem != null) {
                                                editorTarget = ExpenseEditorTarget.Edit(expense)
                                            } else {
                                                coordinator.requireInvestorProfile(sessionState, allowOfflineBypass = true) {
                                                    editorTarget = ExpenseEditorTarget.Edit(expense)
                                                }
                                            }
                                        },
                                        onOpenShoppingList = expense.shoppingListId?.let { listId ->
                                            { onOpenShoppingList(listId) }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Floating thumb-reach primary CTA (matches iOS ExpensesView)
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 14.dp),
            ) {
                BrandButton(
                    text = "Add expense",
                    leadingIcon = Icons.Rounded.Add,
                    modifier = Modifier.shadow(10.dp, RoundedCornerShape(14.dp)),
                    onClick = {
                        coordinator.requireInvestorProfile(sessionState, allowOfflineBypass = true) {
                            editorTarget = ExpenseEditorTarget.Add
                        }
                    },
                )
            }
        }
    }

    editorTarget?.let { target ->
        ExpenseEditorSheet(
            editing = (target as? ExpenseEditorTarget.Edit)?.expense,
            pendingItem = (target as? ExpenseEditorTarget.Edit)?.let { syncService.pendingItem(it.expense.id) },
            month = uiState.month,
            baseCurrency = baseCurrency,
            preferences = sessionStore.preferencesStore,
            onSave = { input ->
                when (target) {
                    ExpenseEditorTarget.Add -> controller.addExpense(input)
                    is ExpenseEditorTarget.Edit -> controller.updateExpense(target.expense, input)
                }
            },
            onDelete = if (target is ExpenseEditorTarget.Edit) {
                { controller.deleteExpense(target.expense) }
            } else {
                null
            },
            onDismiss = { editorTarget = null },
        )
    }

    pendingDelete?.let { expense ->
        AlertDialog(
            onDismissRequest = { pendingDelete = null },
            title = { Text("Delete expense?") },
            text = { Text("Remove ${expense.amount.money(expense.currency)} (${expense.category.label})? This can’t be undone.") },
            dismissButton = {
                TextButton(onClick = { pendingDelete = null }) { Text("Cancel") }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val toDelete = expense
                        pendingDelete = null
                        actionError = null
                        scope.launch {
                            try {
                                controller.deleteExpense(toDelete)
                            } catch (e: ApiError) {
                                actionError = e.errorDescription
                            } catch (t: Throwable) {
                                actionError = t.localizedMessage ?: "Couldn’t delete expense."
                            }
                        }
                    },
                ) {
                    Text("Delete", color = MaterialTheme.colorScheme.error)
                }
            },
        )
    }
}

@Composable
private fun MonthSwitcher(
    month: Month,
    onShift: (Int) -> Unit,
) {
    val isCurrent = month >= Month.current()
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        IconButton(onClick = { onShift(-1) }) {
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowLeft, contentDescription = "Previous month")
        }
        Text(
            text = month.title(),
            style = MaterialTheme.typography.titleLarge,
        )
        IconButton(onClick = { onShift(1) }, enabled = !isCurrent) {
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = "Next month")
        }
    }
}

@Composable
private fun QuickLinkRow(
    title: String,
    subtitle: String?,
    icon: ImageVector,
    accent: Color,
    onClick: () -> Unit,
) {
    SectionCard(
        modifier = Modifier.clickable(onClick = onClick),
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(accent.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(18.dp))
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                if (subtitle != null) {
                    Text(subtitle, style = MaterialTheme.typography.bodySmall, color = BrandEmerald)
                }
            }
            Icon(
                Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun MonthSummaryCard(stats: MonthStats, currency: String) {
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                text = if (stats.isCurrentMonth) "Spent so far" else "Total spent",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(
                text = stats.total.money(currency),
                style = MaterialTheme.typography.displaySmall.tabular(),
            )
            if (stats.previousTotal != null) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    ChangeBadge(
                        current = stats.total,
                        previous = stats.previousTotal,
                        currency = currency,
                        positiveIsGood = false,
                    )
                    Text(
                        text = if (stats.isCurrentMonth) "vs same days last month" else "vs previous month",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            if (stats.missingCurrencies.isNotEmpty()) {
                Text(
                    text = "Excludes ${stats.missingCurrencies.joinToString(", ")} (no exchange rate)",
                    style = MaterialTheme.typography.bodySmall,
                    color = StatusOrange,
                )
            }
            HorizontalDivider()
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Column {
                    Text("Daily average", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(stats.dailyAverage.money(currency), style = MaterialTheme.typography.titleMedium.tabular())
                }
                stats.topCategory?.let { top ->
                    Column(horizontalAlignment = Alignment.End) {
                        Text("Top category", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("${top.category.label} · ${top.total.money(currency)}", style = MaterialTheme.typography.titleMedium.tabular())
                    }
                }
            }
        }
    }
}

@Composable
private fun CategoryBreakdownCard(stats: MonthStats, currency: String) {
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("By category", style = MaterialTheme.typography.titleMedium)
            val totalDouble = stats.total.toDouble().coerceAtLeast(0.01)
            stats.categories.forEach { row ->
                val share = (row.total.toDouble() / totalDouble).toFloat().coerceIn(0f, 1f)
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        CategoryIcon(category = row.category, size = 34.dp)
                        Column(modifier = Modifier.weight(1f)) {
                            Text(row.category.label, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                            Text(
                                "${row.count} ${if (row.count == 1) "item" else "items"}",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        Text(
                            row.total.money(currency),
                            style = MaterialTheme.typography.bodyMedium.tabular(),
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                    LinearProgressIndicator(
                        progress = { share },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp)
                            .clip(CircleShape),
                        color = BrandEmerald,
                        trackColor = MaterialTheme.colorScheme.surfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun ExpenseRowCard(
    expense: Expense,
    fx: FxRates?,
    pending: PendingExpense?,
    onClick: () -> Unit,
    onOpenShoppingList: (() -> Unit)?,
) {
    SectionCard(
        modifier = Modifier.clickable(onClick = onClick),
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            CategoryIcon(category = expense.category)
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = expense.description?.takeIf { it.isNotBlank() } ?: expense.category.label,
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = buildString {
                            append(expense.category.label)
                            if (!expense.spentTime.isNullOrBlank()) append(" · ${expense.spentTime}")
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    if (pending != null) {
                        Text(
                            text = if (pending.isRejected) "· Couldn’t sync" else "· Waiting to sync",
                            style = MaterialTheme.typography.labelSmall,
                            color = if (pending.isRejected) StatusRed else StatusOrange,
                        )
                    }
                    if (onOpenShoppingList != null) {
                        Text(
                            text = "· Shopping list",
                            style = MaterialTheme.typography.labelSmall,
                            color = BrandEmerald,
                            modifier = Modifier.clickable(onClick = onOpenShoppingList),
                        )
                    }
                }
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(
                    text = expense.amount.money(expense.currency),
                    style = MaterialTheme.typography.bodyLarge.tabular(),
                    fontWeight = FontWeight.SemiBold,
                )
                if (fx != null && expense.currency != fx.base) {
                    val converted = fx.convert(expense.amount, expense.currency)
                    if (converted != null) {
                        Text(
                            text = "≈ ${converted.money(fx.base)}",
                            style = MaterialTheme.typography.labelSmall.tabular(),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }
}
