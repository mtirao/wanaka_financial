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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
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
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.Valuation
import com.mtirao.personalfinancial.core.model.sharesLabel
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import com.mtirao.personalfinancial.ui.components.AssetCategoryIcon
import com.mtirao.personalfinancial.ui.components.ChangeBadge
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.ValueChartPoint
import com.mtirao.personalfinancial.ui.components.ValueLineChart
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AssetDetailScreen(
    initialAsset: Asset,
    sessionStore: SessionStore,
    syncService: SyncService,
    coordinator: NavigationCoordinator,
    onBack: () -> Unit,
) {
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var asset by remember(initialAsset.id) { mutableStateOf(initialAsset) }
    var valuations by remember(initialAsset.id) { mutableStateOf<List<Valuation>>(emptyList()) }
    var isLoading by remember { mutableStateOf(true) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var actionError by remember { mutableStateOf<String?>(null) }

    var editingAsset by remember { mutableStateOf(false) }
    var addingValuation by remember { mutableStateOf(false) }
    var editingValuation by remember { mutableStateOf<Valuation?>(null) }
    var showingEquityInsights by remember { mutableStateOf(false) }
    var confirmingDeleteAsset by remember { mutableStateOf(false) }
    var deletingValuation by remember { mutableStateOf<Valuation?>(null) }

    suspend fun reload() {
        isLoading = true
        loadError = null
        try {
            val (freshAsset, freshVals) = coroutineScope {
                val aDef = async { sessionStore.run { it.asset(initialAsset.id) } }
                val vDef = async { sessionStore.run { it.valuations(initialAsset.id) } }
                aDef.await() to vDef.await()
            }
            asset = freshAsset
            valuations = freshVals
        } catch (e: ApiError) {
            if (!e.isUnauthorized) loadError = e.errorDescription
        } catch (t: Throwable) {
            loadError = t.localizedMessage ?: "Failed to load details."
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(initialAsset.id) { reload() }
    LaunchedEffect(Unit) { syncService.holdingsDidChange.collect { reload() } }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(asset.name) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
                actions = {
                    IconButton(
                        onClick = {
                            coordinator.requireInvestorProfile(sessionState) { editingAsset = true }
                        },
                    ) {
                        Icon(Icons.Rounded.Edit, contentDescription = "Edit ${asset.kind.singular}")
                    }
                    IconButton(onClick = { confirmingDeleteAsset = true }) {
                        Icon(Icons.Rounded.Delete, contentDescription = "Delete ${asset.kind.singular}", tint = MaterialTheme.colorScheme.error)
                    }
                },
            )
        },
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            actionError?.let { msg -> item { ErrorBanner(message = msg) } }
            loadError?.let { msg -> item { ErrorBanner(message = msg) } }

            // Hero summary
            item {
                SectionCard {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            AssetCategoryIcon(category = asset.category, large = true)
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(asset.category.label, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Text(
                                    text = asset.totalCurrentValue.money(asset.currency),
                                    style = MaterialTheme.typography.displaySmall.tabular(),
                                )
                                ChangeBadge(
                                    current = asset.totalCurrentValue,
                                    previous = asset.totalPreviousValue,
                                    currency = asset.currency,
                                    showAmount = true,
                                    positiveIsGood = asset.kind == AssetKind.ASSET,
                                )
                            }
                        }

                        if (asset.category == AssetCategory.EQUITY && asset.quantity != null) {
                            HorizontalDivider()
                            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                Text("Holdings", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Text(
                                    "${asset.quantity!!.sharesLabel()} × ${asset.currentValue.money(asset.currency)}/sh",
                                    style = MaterialTheme.typography.bodyMedium.tabular(),
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                            Text(
                                "Auto-synced daily at market close",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        } else if (asset.kind == AssetKind.ASSET && asset.category == AssetCategory.EQUITY) {
                            Text(
                                "Add shares in Edit to enable daily auto-sync",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }

                        if (!asset.notes.isNullOrBlank()) {
                            HorizontalDivider()
                            Text(asset.notes!!, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Button(
                                onClick = {
                                    coordinator.requireInvestorProfile(sessionState) { addingValuation = true }
                                },
                                modifier = Modifier.weight(1f),
                            ) {
                                Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                Text(" Update ${asset.kind.valueNoun}")
                            }
                            if (asset.category == AssetCategory.EQUITY) {
                                OutlinedButton(
                                    onClick = { showingEquityInsights = true },
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Text(" Market insights")
                                }
                            }
                        }
                    }
                }
            }

            // History chart
            item {
                val points = remember(valuations, asset) {
                    valuations
                        .sortedBy { it.valuedAt }
                        .map { ValueChartPoint(it.valuedAt, asset.totalValue(it.value)) }
                }
                SectionCard {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("${asset.kind.capitalizedValueNoun} history", style = MaterialTheme.typography.titleMedium)
                        ValueLineChart(points = points, currency = asset.currency)
                    }
                }
            }

            // Valuations list
            item {
                Text(
                    text = "Valuations (${valuations.size})",
                    style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }

            if (isLoading && valuations.isEmpty()) {
                item {
                    Box(modifier = Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator()
                    }
                }
            } else {
                items(valuations, key = { it.id }) { v ->
                    SectionCard(
                        modifier = Modifier.clickable {
                            coordinator.requireInvestorProfile(sessionState) { editingValuation = v }
                        },
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(v.valuedAt.mediumDate(), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                                if (!v.note.isNullOrBlank()) {
                                    Text(v.note!!, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Column(horizontalAlignment = Alignment.End) {
                                    Text(
                                        asset.totalValue(v.value).money(asset.currency),
                                        style = MaterialTheme.typography.bodyLarge.tabular(),
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                    if (asset.category == AssetCategory.EQUITY && asset.quantity != null) {
                                        Text(
                                            "${v.value.money(asset.currency)}/sh",
                                            style = MaterialTheme.typography.labelSmall.tabular(),
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                                if (valuations.size > 1) {
                                    IconButton(onClick = { deletingValuation = v }) {
                                        Icon(
                                            Icons.Rounded.Delete,
                                            contentDescription = "Delete valuation",
                                            tint = MaterialTheme.colorScheme.error,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (editingAsset) {
        EditAssetSheet(
            asset = asset,
            sessionStore = sessionStore,
            syncService = syncService,
            onDismiss = { editingAsset = false },
        )
    }

    if (addingValuation) {
        ValuationEditorSheet(
            asset = asset,
            editing = null,
            sessionStore = sessionStore,
            syncService = syncService,
            onDismiss = { addingValuation = false },
        )
    }

    editingValuation?.let { valItem ->
        ValuationEditorSheet(
            asset = asset,
            editing = valItem,
            sessionStore = sessionStore,
            syncService = syncService,
            onDismiss = { editingValuation = null },
        )
    }

    if (showingEquityInsights) {
        EquityInsightsSheet(
            asset = asset,
            sessionStore = sessionStore,
            syncService = syncService,
            coordinator = coordinator,
            onDismiss = { showingEquityInsights = false },
        )
    }

    if (confirmingDeleteAsset) {
        AlertDialog(
            onDismissRequest = { confirmingDeleteAsset = false },
            title = { Text("Delete ${asset.name}?") },
            text = { Text("This deletes the ${asset.kind.singular} and all of its valuation history.") },
            dismissButton = { TextButton(onClick = { confirmingDeleteAsset = false }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmingDeleteAsset = false
                        scope.launch {
                            try {
                                sessionStore.run { it.deleteAsset(asset.id) }
                                syncService.notifyHoldingsChanged()
                                onBack()
                            } catch (e: ApiError) {
                                actionError = e.errorDescription
                            } catch (t: Throwable) {
                                actionError = t.localizedMessage ?: "Couldn’t delete."
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }

    deletingValuation?.let { v ->
        AlertDialog(
            onDismissRequest = { deletingValuation = null },
            title = { Text("Delete valuation?") },
            text = { Text("Remove the ${v.valuedAt.mediumDate()} valuation of ${v.value.money(asset.currency)}?") },
            dismissButton = { TextButton(onClick = { deletingValuation = null }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        val target = v
                        deletingValuation = null
                        scope.launch {
                            try {
                                sessionStore.run { it.deleteValuation(asset.id, target.id) }
                                syncService.notifyHoldingsChanged()
                            } catch (e: ApiError) {
                                actionError = e.errorDescription
                            } catch (t: Throwable) {
                                actionError = t.localizedMessage ?: "Couldn’t delete valuation."
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }
}
