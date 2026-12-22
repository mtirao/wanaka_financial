package com.mtirao.personalfinancial.ui.holdings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.TrendingDown
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.CreateValuationInput
import com.mtirao.personalfinancial.core.model.EquityInsight
import com.mtirao.personalfinancial.core.model.EquitySignal
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.core.model.roundedToCurrency
import com.mtirao.personalfinancial.core.model.sharesLabel
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.ChangeBadge
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.StatusRed
import com.mtirao.personalfinancial.ui.theme.formatCompactNumber
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.launch
import java.util.Locale

private sealed interface InsightLoadState {
    data object Loading : InsightLoadState
    data class Loaded(val insight: EquityInsight) : InsightLoadState
    data class Failed(val message: String) : InsightLoadState
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EquityInsightsSheet(
    asset: Asset,
    sessionStore: SessionStore,
    syncService: SyncService,
    coordinator: NavigationCoordinator,
    onDismiss: () -> Unit,
) {
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()
    val ticker = remember(asset.name) { asset.name.trim().uppercase() }

    var loadState by remember { mutableStateOf<InsightLoadState>(InsightLoadState.Loading) }
    var isRefreshing by remember { mutableStateOf(false) }
    var isSaving by remember { mutableStateOf(false) }
    var actionError by remember { mutableStateOf<String?>(null) }
    var didUpdateValue by remember { mutableStateOf(false) }

    suspend fun fetch(fullLoading: Boolean) {
        if (fullLoading) loadState = InsightLoadState.Loading else isRefreshing = true
        actionError = null
        try {
            val fetched = sessionStore.run { it.analyzeEquity(ticker = ticker, ai = true) }
            loadState = InsightLoadState.Loaded(fetched)
        } catch (e: ApiError) {
            val msg = e.errorDescription
            if (loadState !is InsightLoadState.Loaded) loadState = InsightLoadState.Failed(msg) else actionError = msg
        } catch (t: Throwable) {
            val msg = t.localizedMessage ?: "Couldn’t fetch market insights."
            if (loadState !is InsightLoadState.Loaded) loadState = InsightLoadState.Failed(msg) else actionError = msg
        } finally {
            isRefreshing = false
        }
    }

    LaunchedEffect(ticker) { fetch(fullLoading = true) }

    ModalBottomSheet(
        onDismissRequest = { if (!isSaving) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("$ticker insights", style = MaterialTheme.typography.titleLarge)
                if (loadState is InsightLoadState.Loaded) {
                    IconButton(
                        onClick = { scope.launch { fetch(fullLoading = false) } },
                        enabled = !isRefreshing && !isSaving,
                    ) {
                        if (isRefreshing) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                        } else {
                            Icon(Icons.Rounded.Refresh, contentDescription = "Refresh insights")
                        }
                    }
                }
            }

            when (val state = loadState) {
                InsightLoadState.Loading -> {
                    val prefs = sessionState.preferences
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 40.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        CircularProgressIndicator()
                        Text(
                            "Fetching market data & generating narrative via ${prefs.equityAiProvider.shortLabel} (${prefs.effectiveAiModel})…",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            "Analyzing $ticker",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                is InsightLoadState.Failed -> {
                    ErrorBanner(message = state.message)
                    Button(onClick = { scope.launch { fetch(fullLoading = true) } }) {
                        Text("Try again")
                    }
                }
                is InsightLoadState.Loaded -> {
                    val insight = state.insight
                    val ind = insight.indicators
                    val roundedClose = insight.roundedClose
                    val positionTotal = asset.quantity?.let { roundedClose.multiply(it).roundedToCurrency() }

                    if (isRefreshing) {
                        val prefs = sessionState.preferences
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                            Text(
                                "Refreshing via ${prefs.equityAiProvider.shortLabel} (${prefs.effectiveAiModel})…",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }

                    // Hero card
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.Top,
                            ) {
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Text(
                                        "LATEST MARKET CLOSE (PER SHARE)",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    Text(
                                        roundedClose.money(asset.currency),
                                        style = MaterialTheme.typography.displaySmall.tabular(),
                                    )
                                }
                                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    SignalPill(signal = insight.signal, score = insight.score)
                                    Text("Composite score", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                ChangeBadge(
                                    current = roundedClose,
                                    previous = asset.currentValue,
                                    currency = asset.currency,
                                    showAmount = true,
                                    positiveIsGood = true,
                                )
                                Text(
                                    "vs stored ${asset.currentValue.money(asset.currency)}/sh",
                                    style = MaterialTheme.typography.labelSmall.tabular(),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            if (positionTotal != null && asset.quantity != null) {
                                HorizontalDivider()
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                    Text("Position total (${asset.quantity!!.sharesLabel()})", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    Text(positionTotal.money(asset.currency), style = MaterialTheme.typography.bodyMedium.tabular(), fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
                    }

                    // AI summary or note
                    if (!insight.aiSummary.isNullOrBlank()) {
                        Surface(
                            shape = RoundedCornerShape(14.dp),
                            color = BrandEmerald.copy(alpha = 0.09f),
                            border = BorderStroke(1.dp, BrandEmerald.copy(alpha = 0.25f)),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    val prefs = sessionState.preferences
                                    Icon(Icons.Rounded.AutoAwesome, contentDescription = null, tint = BrandEmerald, modifier = Modifier.size(16.dp))
                                    Text(
                                        "AI SUMMARY · ${prefs.equityAiProvider.shortLabel.uppercase()} (${prefs.effectiveAiModel})",
                                        style = MaterialTheme.typography.labelMedium,
                                        color = BrandEmerald,
                                    )
                                }
                                Text(insight.aiSummary!!, style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    } else if (!insight.aiNote.isNullOrBlank()) {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(modifier = Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Icon(Icons.Rounded.Info, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                Text(insight.aiNote!!, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                    }

                    // Technical indicators 2-col grid
                    Text("TECHNICAL INDICATORS", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    val tiles = listOf(
                        Triple("RSI (14)", ind.rsi?.let { String.format(Locale.US, "%.1f", it) } ?: "—", null),
                        Triple(
                            "MACD histogram",
                            ind.macdHistogram?.let { String.format(Locale.US, "%s%.4f", if (it > 0) "+" else "", it) } ?: "—",
                            null,
                        ),
                        Triple(
                            "Bollinger %B",
                            ind.bbPctB?.let { String.format(Locale.US, "%.2f", it) } ?: "—",
                            if (ind.bbLower != null && ind.bbUpper != null) {
                                "${ind.bbLower!!.money(asset.currency)} – ${ind.bbUpper!!.money(asset.currency)}"
                            } else null,
                        ),
                        Triple("SMA-50", ind.sma50?.money(asset.currency) ?: "—", null),
                        Triple("SMA-200", ind.sma200?.money(asset.currency) ?: "—", null),
                        Triple(
                            "Volume",
                            formatCompactNumber(ind.volume),
                            ind.volumeAvg20d?.let { avg ->
                                "Avg ${formatCompactNumber(avg)}${if (ind.volumeSpike) " · Spike" else ""}"
                            },
                        ),
                    )
                    tiles.chunked(2).forEach { pair ->
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            pair.forEach { (label, value, hint) ->
                                Surface(
                                    shape = RoundedCornerShape(12.dp),
                                    color = MaterialTheme.colorScheme.surfaceVariant,
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        Text(value, style = MaterialTheme.typography.titleMedium.tabular(), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        if (hint != null) {
                                            Text(hint, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Signal drivers
                    if (insight.reasons.isNotEmpty()) {
                        Text("SIGNAL DRIVERS", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Surface(
                            shape = RoundedCornerShape(14.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                insight.reasons.forEach { reason ->
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
                                        Box(
                                            modifier = Modifier
                                                .padding(top = 7.dp)
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(BrandEmerald),
                                        )
                                        Text(reason, style = MaterialTheme.typography.bodyMedium)
                                    }
                                }
                            }
                        }
                    }

                    actionError?.let { ErrorBanner(message = it) }

                    if (didUpdateValue) {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = BrandEmerald.copy(alpha = 0.13f),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(
                                modifier = Modifier.padding(12.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = BrandEmerald)
                                Text(
                                    "Updated ${asset.name} share value to ${roundedClose.money(asset.currency)} for today.",
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = BrandEmerald,
                                )
                            }
                        }
                    }

                    Row(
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
                            "Technical indicators, signals, and AI summaries are for informational purposes only and do not constitute financial, investment, or tax advice.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }

                    BrandButton(
                        text = "Update value to ${roundedClose.money(asset.currency)}",
                        isLoading = isSaving,
                        loadingText = "Updating…",
                        onClick = {
                            if (sessionState.investorProfileStanding == InvestorProfileStanding.MISSING ||
                                sessionState.investorProfileStanding == InvestorProfileStanding.EXPIRED
                            ) {
                                onDismiss()
                                coordinator.requireInvestorProfile(sessionState) {}
                                return@BrandButton
                            }
                            isSaving = true
                            actionError = null
                            didUpdateValue = false
                            scope.launch {
                                try {
                                    val input = CreateValuationInput(
                                        value = roundedClose,
                                        valuedAt = CalendarDay.today(),
                                        note = "Market close (${insight.ticker} · ${insight.signal.label})",
                                    )
                                    sessionStore.run { it.addValuation(asset.id, input) }
                                    syncService.notifyHoldingsChanged()
                                    didUpdateValue = true
                                } catch (e: ApiError) {
                                    actionError = e.errorDescription
                                } catch (t: Throwable) {
                                    actionError = t.localizedMessage ?: "Couldn’t update value."
                                } finally {
                                    isSaving = false
                                }
                            }
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun SignalPill(signal: EquitySignal, score: Int) {
    val color = when (signal) {
        EquitySignal.BUY -> BrandEmerald
        EquitySignal.HOLD -> StatusOrange
        EquitySignal.SELL -> StatusRed
    }
    val icon = when (signal) {
        EquitySignal.BUY -> Icons.AutoMirrored.Rounded.TrendingUp
        EquitySignal.HOLD -> Icons.Rounded.Remove
        EquitySignal.SELL -> Icons.AutoMirrored.Rounded.TrendingDown
    }
    val scoreText = if (score > 0) "+$score" else "$score"
    Surface(shape = CircleShape, color = color.copy(alpha = 0.14f)) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(14.dp))
            Text("${signal.label} · $scoreText", style = MaterialTheme.typography.labelMedium.tabular(), color = color)
        }
    }
}
