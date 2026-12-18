package com.mtirao.personalfinancial.ui.holdings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.FxRates
import com.mtirao.personalfinancial.core.model.sharesLabel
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
import com.mtirao.personalfinancial.ui.navigation.AppSection
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.math.BigDecimal

data class HoldingsTotalSummary(
    val total: BigDecimal,
    val missing: List<String>,
)

data class HoldingsUiState(
    val kind: AssetKind,
    val items: List<Asset> = emptyList(),
    val fx: FxRates? = null,
    val isLoading: Boolean = false,
    val hasLoaded: Boolean = false,
    val loadError: String? = null,
) {
    val categoryCount: Int get() = items.map { it.category }.distinct().size
    val latestItem: Asset? get() = items.maxByOrNull { it.currentValueDate }

    fun mixedCurrencies(baseCurrency: String): Boolean =
        items.any { it.currency != baseCurrency }

    fun totalSummary(): HoldingsTotalSummary {
        val rates = fx ?: return HoldingsTotalSummary(BigDecimal.ZERO, emptyList())
        var sum = BigDecimal.ZERO
        val missing = mutableSetOf<String>()
        for (item in items) {
            val converted = rates.convert(item.totalCurrentValue, item.currency)
            if (converted != null) sum = sum.add(converted) else missing.add(item.currency)
        }
        return HoldingsTotalSummary(sum, missing.sorted())
    }
}

class HoldingsController(
    val kind: AssetKind,
    private val sessionStore: SessionStore,
) {
    private val _state = MutableStateFlow(HoldingsUiState(kind = kind))
    val state: StateFlow<HoldingsUiState> = _state.asStateFlow()

    suspend fun load() {
        val baseCurrency = sessionStore.state.value.preferences.baseCurrency
        _state.update { it.copy(isLoading = true, loadError = null) }
        try {
            val (loadedItems, loadedFx) = coroutineScope {
                val itemsDef = async { sessionStore.run { it.assets(kind = kind) } }
                val fxDef = async { sessionStore.run { it.fxRates(base = baseCurrency) } }
                itemsDef.await() to fxDef.await()
            }
            _state.update {
                it.copy(
                    items = loadedItems,
                    fx = loadedFx,
                    isLoading = false,
                    hasLoaded = true,
                    loadError = null,
                )
            }
        } catch (e: ApiError) {
            if (!e.isUnauthorized) {
                _state.update { it.copy(isLoading = false, loadError = e.errorDescription) }
            } else {
                _state.update { it.copy(isLoading = false) }
            }
        } catch (t: Throwable) {
            _state.update { it.copy(isLoading = false, loadError = t.localizedMessage ?: "Failed to load ${kind.plural}.") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HoldingsScreen(
    controller: HoldingsController,
    sessionStore: SessionStore,
    syncService: SyncService,
    coordinator: NavigationCoordinator,
    onSelectAsset: (Asset) -> Unit,
    onOpenProfile: () -> Unit,
) {
    val uiState by controller.state.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()
    var creating by remember { mutableStateOf(false) }

    val baseCurrency = sessionState.preferences.baseCurrency

    LaunchedEffect(controller.kind, baseCurrency) { controller.load() }
    LaunchedEffect(Unit) { syncService.holdingsDidChange.collect { controller.load() } }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Your ${controller.kind.plural}") },
                actions = {
                    IconButton(
                        onClick = {
                            coordinator.requireInvestorProfile(sessionState) { creating = true }
                        },
                    ) {
                        Icon(Icons.Rounded.Add, contentDescription = "Add ${controller.kind.singular}")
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
            isRefreshing = uiState.isLoading && uiState.hasLoaded,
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
                            text = if (controller.kind == AssetKind.ASSET) {
                                "Everything you own and what it’s worth."
                            } else {
                                "Everything you owe and how much is left."
                            },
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

                when {
                    uiState.loadError != null && !uiState.hasLoaded -> {
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    ErrorBanner(message = uiState.loadError!!)
                                    TextButton(onClick = { scope.launch { controller.load() } }) { Text("Try again") }
                                }
                            }
                        }
                    }
                    !uiState.hasLoaded -> {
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
                    uiState.items.isEmpty() -> {
                        item {
                            EmptyStateView(
                                icon = if (controller.kind == AssetKind.ASSET) Icons.Rounded.AccountBalance else Icons.Rounded.CreditCard,
                                title = "No ${controller.kind.plural} yet",
                                description = if (controller.kind == AssetKind.ASSET) {
                                    "Add what you own — cash, bank accounts, stocks, crypto, property, vehicles — and keep their value up to date over time."
                                } else {
                                    "Add what you owe — mortgage, loans, credit cards — and update the balance as you pay it down."
                                },
                                primaryActionLabel = "Add ${controller.kind.singular}",
                                onPrimaryAction = {
                                    coordinator.requireInvestorProfile(sessionState) { creating = true }
                                },
                            )
                        }
                    }
                    else -> {
                        uiState.loadError?.let { msg -> item { ErrorBanner(message = msg) } }

                        item {
                            val totalSummary = uiState.totalSummary()
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(
                                        text = if (controller.kind == AssetKind.ASSET) "Total value" else "Total owed",
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    Text(
                                        text = if (uiState.fx != null) totalSummary.total.money(baseCurrency) else "—",
                                        style = MaterialTheme.typography.displaySmall.tabular(),
                                    )
                                    when {
                                        totalSummary.missing.isNotEmpty() -> Text(
                                            text = "Excludes ${totalSummary.missing.joinToString(", ")} (no exchange rate)",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = StatusOrange,
                                        )
                                        uiState.mixedCurrencies(baseCurrency) && uiState.fx != null -> Text(
                                            text = "Converted to $baseCurrency · ${uiState.fx!!.source}",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        else -> Text(
                                            text = "In $baseCurrency",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                    HorizontalDivider()
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Column {
                                            Text(controller.kind.title, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            Text("${uiState.items.size}", style = MaterialTheme.typography.titleMedium.tabular())
                                            Text(
                                                "across ${uiState.categoryCount} ${if (uiState.categoryCount == 1) "category" else "categories"}",
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        uiState.latestItem?.let { latest ->
                                            Column(horizontalAlignment = Alignment.End) {
                                                Text("Last update", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                Text(latest.currentValueDate.mediumDate(), style = MaterialTheme.typography.titleMedium)
                                                Text(
                                                    latest.name,
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        items(uiState.items, key = { it.id }) { asset ->
                            HoldingRowCard(
                                asset = asset,
                                fx = uiState.fx,
                                onClick = { onSelectAsset(asset) },
                            )
                        }
                    }
                }
            }
        }
    }

    if (creating) {
        CreateAssetSheet(
            kind = controller.kind,
            defaultCurrency = baseCurrency,
            sessionStore = sessionStore,
            syncService = syncService,
            onDismiss = { creating = false },
        )
    }
}

@Composable
private fun HoldingRowCard(
    asset: Asset,
    fx: FxRates?,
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
            AssetCategoryIcon(category = asset.category)
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = asset.name,
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val subtitle = if (asset.category == AssetCategory.EQUITY && asset.quantity != null) {
                    "${asset.quantity!!.sharesLabel()} · ${asset.currentValue.money(asset.currency)}/sh"
                } else {
                    "${asset.category.label} · ${asset.currentValueDate.mediumDate()}"
                }
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.bodySmall.tabular(),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = asset.totalCurrentValue.money(asset.currency),
                    style = MaterialTheme.typography.bodyLarge.tabular(),
                    fontWeight = FontWeight.SemiBold,
                )
                if (fx != null && asset.currency != fx.base) {
                    fx.convert(asset.totalCurrentValue, asset.currency)?.let { converted ->
                        Text(
                            text = "≈ ${converted.money(fx.base)}",
                            style = MaterialTheme.typography.labelSmall.tabular(),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                ChangeBadge(
                    current = asset.totalCurrentValue,
                    previous = asset.totalPreviousValue,
                    currency = asset.currency,
                    positiveIsGood = asset.kind == AssetKind.ASSET,
                )
            }
        }
    }
}
