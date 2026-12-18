package com.mtirao.personalfinancial.ui.networth

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Scale
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.CategoryTotal
import com.mtirao.personalfinancial.core.model.NetWorthRange
import com.mtirao.personalfinancial.core.model.NetWorthSummary
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import com.mtirao.personalfinancial.ui.components.AccountMenuButton
import com.mtirao.personalfinancial.ui.components.AssetCategoryIcon
import com.mtirao.personalfinancial.ui.components.ChangeBadge
import com.mtirao.personalfinancial.ui.components.EmptyStateView
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.InvestorProfileBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.ValueChartPoint
import com.mtirao.personalfinancial.ui.components.ValueLineChart
import com.mtirao.personalfinancial.ui.holdings.CreateAssetSheet
import com.mtirao.personalfinancial.ui.navigation.AppSection
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.StatusRed
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.math.BigDecimal

data class OverviewUiState(
    val summary: NetWorthSummary? = null,
    val isLoading: Boolean = false,
    val loadError: String? = null,
)

class OverviewController(private val sessionStore: SessionStore) {
    private val _state = MutableStateFlow(OverviewUiState())
    val state: StateFlow<OverviewUiState> = _state.asStateFlow()

    suspend fun load() {
        val currency = sessionStore.state.value.preferences.baseCurrency
        _state.update { it.copy(isLoading = true, loadError = null) }
        try {
            val loaded = sessionStore.run { it.netWorth(currency = currency) }
            _state.update { it.copy(summary = loaded, isLoading = false, loadError = null) }
        } catch (e: ApiError) {
            if (!e.isUnauthorized) {
                _state.update { it.copy(isLoading = false, loadError = e.errorDescription) }
            } else {
                _state.update { it.copy(isLoading = false) }
            }
        } catch (t: Throwable) {
            _state.update { it.copy(isLoading = false, loadError = t.localizedMessage ?: "Failed to load net worth.") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OverviewScreen(
    controller: OverviewController,
    sessionStore: SessionStore,
    syncService: SyncService,
    coordinator: NavigationCoordinator,
    onOpenProfile: () -> Unit,
) {
    val uiState by controller.state.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var range by remember { mutableStateOf(NetWorthRange.ALL) }
    var creatingKind by remember { mutableStateOf<AssetKind?>(null) }
    var addMenuExpanded by remember { mutableStateOf(false) }

    val baseCurrency = sessionState.preferences.baseCurrency

    LaunchedEffect(baseCurrency) { controller.load() }
    LaunchedEffect(Unit) { syncService.holdingsDidChange.collect { controller.load() } }
    LaunchedEffect(Unit) { syncService.expensesDidChange.collect { controller.load() } }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Overview") },
                actions = {
                    Box {
                        IconButton(onClick = { addMenuExpanded = true }) {
                            Icon(Icons.Rounded.Add, contentDescription = "Add asset or debt")
                        }
                        DropdownMenu(expanded = addMenuExpanded, onDismissRequest = { addMenuExpanded = false }) {
                            DropdownMenuItem(
                                text = { Text("Add asset") },
                                leadingIcon = { Icon(Icons.Rounded.AccountBalance, contentDescription = null) },
                                onClick = {
                                    addMenuExpanded = false
                                    coordinator.requireInvestorProfile(sessionState) { creatingKind = AssetKind.ASSET }
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Add debt") },
                                leadingIcon = { Icon(Icons.Rounded.CreditCard, contentDescription = null) },
                                onClick = {
                                    addMenuExpanded = false
                                    coordinator.requireInvestorProfile(sessionState) { creatingKind = AssetKind.LIABILITY }
                                },
                            )
                        }
                    }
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
        PullToRefreshBox(
            isRefreshing = uiState.isLoading && uiState.summary != null,
            onRefresh = { scope.launch { controller.load() } },
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            text = "What you own minus debts and expenses.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        InvestorProfileBanner(
                            standing = sessionState.investorProfileStanding,
                            profile = sessionState.investorProfile,
                            onOpenAssessment = { coordinator.navigate(AppSection.INVESTING, openAssessment = true) },
                        )
                    }
                }

                val summary = uiState.summary
                when {
                    uiState.loadError != null && summary == null -> {
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    ErrorBanner(message = uiState.loadError!!)
                                    TextButton(onClick = { scope.launch { controller.load() } }) { Text("Try again") }
                                }
                            }
                        }
                    }
                    summary == null -> {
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
                    }
                    summary.assetCount + summary.liabilityCount + summary.expenseCount + summary.missingRates.size == 0 -> {
                        item {
                            EmptyStateView(
                                icon = Icons.Rounded.Scale,
                                title = "Let’s work out your net worth",
                                description = "Add what you own, what you owe, and your expenses. Your net worth is assets minus debts and expenses — and you’ll see it change over time.",
                                primaryActionLabel = "Add an asset",
                                onPrimaryAction = {
                                    coordinator.requireInvestorProfile(sessionState) { creatingKind = AssetKind.ASSET }
                                },
                                secondaryActionLabel = "Add a debt",
                                onSecondaryAction = {
                                    coordinator.requireInvestorProfile(sessionState) { creatingKind = AssetKind.LIABILITY }
                                },
                            )
                        }
                    }
                    else -> {
                        uiState.loadError?.let { msg ->
                            item { ErrorBanner(message = msg) }
                        }

                        if (summary.missingRates.isNotEmpty()) {
                            item {
                                Surface(
                                    shape = RoundedCornerShape(12.dp),
                                    color = StatusOrange.copy(alpha = 0.13f),
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Row(
                                        modifier = Modifier.padding(12.dp),
                                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                                        verticalAlignment = Alignment.Top,
                                    ) {
                                        Icon(Icons.Rounded.Warning, contentDescription = null, tint = StatusOrange)
                                        Text(
                                            text = "Some items aren’t counted. There’s no exchange rate from ${summary.missingRates.joinToString(", ")} to ${summary.currency}.",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = StatusOrange,
                                        )
                                    }
                                }
                            }
                        }

                        item {
                            val points = remember(summary, range) { summary.sliceHistory(range) }
                            val chartPoints = remember(points) { points.map { ValueChartPoint(it.date, it.netWorth) } }
                            val previous = points.firstOrNull()?.takeIf { points.size >= 2 }?.netWorth

                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            text = "Net worth",
                                            style = MaterialTheme.typography.bodyMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        SingleChoiceSegmentedButtonRow {
                                            NetWorthRange.entries.forEachIndexed { idx, item ->
                                                SegmentedButton(
                                                    selected = range == item,
                                                    onClick = { range = item },
                                                    shape = SegmentedButtonDefaults.itemShape(idx, NetWorthRange.entries.size),
                                                ) {
                                                    Text(item.label)
                                                }
                                            }
                                        }
                                    }
                                    Text(
                                        text = summary.netWorth.money(summary.currency),
                                        style = MaterialTheme.typography.displaySmall.tabular(),
                                    )
                                    if (previous != null) {
                                        ChangeBadge(
                                            current = summary.netWorth,
                                            previous = previous,
                                            currency = summary.currency,
                                            showAmount = true,
                                            positiveIsGood = true,
                                        )
                                    }
                                    ValueLineChart(points = chartPoints, currency = summary.currency)
                                }
                            }
                        }

                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    TotalsRow(
                                        label = "Assets",
                                        count = "${summary.assetCount} items",
                                        amount = summary.totalAssets.money(summary.currency),
                                        amountColor = BrandEmerald,
                                        onClick = { coordinator.navigate(AppSection.ASSETS) },
                                    )
                                    HorizontalDivider()
                                    TotalsRow(
                                        label = "Debts",
                                        count = "${summary.liabilityCount} items",
                                        amount = summary.totalLiabilities.money(summary.currency),
                                        amountColor = if (summary.totalLiabilities > BigDecimal.ZERO) StatusRed else MaterialTheme.colorScheme.onSurface,
                                        onClick = { coordinator.navigate(AppSection.DEBTS) },
                                    )
                                    HorizontalDivider()
                                    TotalsRow(
                                        label = "Expenses",
                                        count = "${summary.expenseCount} logged",
                                        amount = summary.totalExpenses.money(summary.currency),
                                        amountColor = MaterialTheme.colorScheme.onSurface,
                                        onClick = { coordinator.navigate(AppSection.EXPENSES) },
                                    )
                                }
                            }
                        }

                        item {
                            CategoryBreakdownSection(
                                title = "Assets by category",
                                rows = summary.byCategory.filter { it.kind == AssetKind.ASSET },
                                total = summary.totalAssets,
                                currency = summary.currency,
                                emptyText = "No assets yet.",
                                emptyAction = "Add assets",
                                onTargetClick = { coordinator.navigate(AppSection.ASSETS) },
                            )
                        }

                        item {
                            CategoryBreakdownSection(
                                title = "Debts by category",
                                rows = summary.byCategory.filter { it.kind == AssetKind.LIABILITY },
                                total = summary.totalLiabilities,
                                currency = summary.currency,
                                emptyText = "No debts recorded.",
                                emptyAction = "Add debts",
                                onTargetClick = { coordinator.navigate(AppSection.DEBTS) },
                            )
                        }

                        item {
                            Row(
                                modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top,
                            ) {
                                Icon(
                                    Icons.Rounded.Info,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(16.dp),
                                )
                                Text(
                                    text = "Totals in ${summary.currency}, converted with ${summary.fx.source} from ${summary.fx.asOf.mediumDate()}. Past values use the closest recorded rate on or before each date.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    creatingKind?.let { kind ->
        CreateAssetSheet(
            kind = kind,
            defaultCurrency = baseCurrency,
            sessionStore = sessionStore,
            syncService = syncService,
            onDismiss = { creatingKind = null },
        )
    }
}

@Composable
private fun TotalsRow(
    label: String,
    count: String,
    amount: String,
    amountColor: androidx.compose.ui.graphics.Color,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Column {
            Text(label, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
            Text(count, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(amount, style = MaterialTheme.typography.titleMedium.tabular(), color = amountColor)
            Icon(
                Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun CategoryBreakdownSection(
    title: String,
    rows: List<CategoryTotal>,
    total: BigDecimal,
    currency: String,
    emptyText: String,
    emptyAction: String,
    onTargetClick: () -> Unit,
) {
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            if (rows.isEmpty()) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(emptyText, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton(onClick = onTargetClick) { Text(emptyAction) }
                }
            } else {
                val totalVal = total.toDouble().coerceAtLeast(0.01)
                rows.sortedByDescending { it.value }.forEach { row ->
                    val pct = ((row.value.toDouble() / totalVal) * 100.0).toInt().coerceIn(0, 100)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClick = onTargetClick),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        AssetCategoryIcon(category = row.category)
                        Column(modifier = Modifier.weight(1f)) {
                            Text(row.category.label, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                            Text(
                                "${row.count} ${if (row.count == 1) "item" else "items"} · $pct%",
                                style = MaterialTheme.typography.bodySmall.tabular(),
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        Text(
                            row.value.money(currency),
                            style = MaterialTheme.typography.bodyMedium.tabular(),
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                }
            }
        }
    }
}
