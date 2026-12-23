package com.mtirao.personalfinancial.ui.nudges

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Alarm
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.NotificationsOff
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseDraft
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.NudgeDashboard
import com.mtirao.personalfinancial.core.model.NudgeGoal
import com.mtirao.personalfinancial.core.model.NudgeGoalDraft
import com.mtirao.personalfinancial.core.model.NudgeLog
import com.mtirao.personalfinancial.core.model.NudgeOutcome
import com.mtirao.personalfinancial.core.model.NudgePrediction
import com.mtirao.personalfinancial.core.model.NudgeTriggerTime
import com.mtirao.personalfinancial.core.model.ResolveNudgeInput
import com.mtirao.personalfinancial.core.model.ResolveNudgeOutcome
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.AccountMenuButton
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.SheetHeader
import com.mtirao.personalfinancial.ui.components.SheetSwitchCard
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandSky
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.StatusRed
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.math.BigDecimal
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

data class NudgesUiState(
    val dashboard: NudgeDashboard? = null,
    val freshPrediction: NudgePrediction? = null,
    val isLoading: Boolean = false,
    val isAnalyzing: Boolean = false,
    val loadError: String? = null,
    val actionError: String? = null,
    val statusNotice: String? = null,
)

class NudgesController(
    private val sessionStore: SessionStore,
    private val scheduler: NudgeNotificationScheduler,
) {
    private val _state = MutableStateFlow(NudgesUiState())
    val state: StateFlow<NudgesUiState> = _state.asStateFlow()

    suspend fun load() {
        _state.update { it.copy(isLoading = true, loadError = null) }
        try {
            val dash = sessionStore.run { it.nudgeDashboard() }
            _state.update { it.copy(dashboard = dash, isLoading = false, loadError = null) }
            scheduler.refreshStatus()
        } catch (e: ApiError) {
            if (!e.isUnauthorized) _state.update { it.copy(isLoading = false, loadError = e.errorDescription) }
            else _state.update { it.copy(isLoading = false) }
        } catch (t: Throwable) {
            _state.update { it.copy(isLoading = false, loadError = t.localizedMessage ?: "Couldn’t load nudges.") }
        }
    }

    suspend fun analyze() {
        _state.update { it.copy(isAnalyzing = true, actionError = null, statusNotice = null) }
        try {
            val tzOffsetMinutes = TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60_000
            val prediction = sessionStore.run { it.analyzeNudges(tzOffsetMinutes = tzOffsetMinutes) }
            _state.update { it.copy(freshPrediction = prediction, isAnalyzing = false) }
            val goal = _state.value.dashboard?.goal
            if (goal == null || goal.notificationsEnabled) {
                val armed = scheduler.scheduleWeeklyNudge(prediction.triggerTime, prediction.suggestedMessage)
                if (armed) {
                    _state.update {
                        it.copy(statusNotice = "Weekly reminder armed for ${prediction.triggerTime.displaySchedule}.")
                    }
                }
            }
            load()
        } catch (e: ApiError) {
            _state.update { it.copy(isAnalyzing = false, actionError = e.errorDescription) }
        } catch (t: Throwable) {
            _state.update { it.copy(isAnalyzing = false, actionError = t.localizedMessage ?: "Analysis failed.") }
        }
    }

    suspend fun resolve(nudgeId: String, outcome: ResolveNudgeOutcome, actualSaved: BigDecimal? = null) {
        _state.update { it.copy(actionError = null) }
        try {
            sessionStore.run { it.resolveNudge(nudgeId, ResolveNudgeInput(outcome, actualSaved)) }
            load()
        } catch (e: ApiError) {
            _state.update { it.copy(actionError = e.errorDescription) }
        } catch (t: Throwable) {
            _state.update { it.copy(actionError = t.localizedMessage ?: "Couldn’t resolve nudge.") }
        }
    }
}

private data class ActiveWindow(
    val criticalDay: String,
    val criticalCategory: ExpenseCategory,
    val criticalHour: Int,
    val vulnerabilityScore: Double,
    val estimatedSaved: BigDecimal,
    val currency: String,
    val triggerTime: NudgeTriggerTime,
    val message: String,
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NudgesScreen(
    controller: NudgesController,
    scheduler: NudgeNotificationScheduler,
    sessionStore: SessionStore,
    onBack: (() -> Unit)? = null,
    onOpenProfile: () -> Unit,
) {
    val uiState by controller.state.collectAsState()
    val notifStatus by scheduler.status.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var showingGoalEditor by remember { mutableStateOf(false) }
    var resolvingSkipNudge by remember { mutableStateOf<NudgeLog?>(null) }
    var skipAmountText by remember { mutableStateOf("") }
    var pendingArmAction by remember { mutableStateOf<Pair<NudgeTriggerTime, String>?>(null) }

    val notifPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission(),
    ) { granted ->
        scope.launch {
            if (granted) {
                pendingArmAction?.let { (trigger, msg) ->
                    scheduler.scheduleWeeklyNudge(trigger, msg)
                }
            }
            pendingArmAction = null
            scheduler.refreshStatus()
        }
    }

    val baseCurrency = sessionState.preferences.baseCurrency

    LaunchedEffect(Unit) { controller.load() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Behavioral nudges") },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    }
                },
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
        PullToRefreshBox(
            isRefreshing = uiState.isLoading && uiState.dashboard != null,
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
                uiState.loadError?.let { msg ->
                    item {
                        SectionCard {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                ErrorBanner(message = msg)
                                TextButton(onClick = { scope.launch { controller.load() } }) { Text("Try again") }
                            }
                        }
                    }
                }
                uiState.actionError?.let { msg -> item { ErrorBanner(message = msg) } }
                uiState.statusNotice?.let { notice ->
                    item {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = BrandEmerald.copy(alpha = 0.12f),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(modifier = Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Icon(Icons.Rounded.NotificationsActive, contentDescription = null, tint = BrandEmerald)
                                Text(notice, style = MaterialTheme.typography.bodySmall, color = BrandEmerald)
                            }
                        }
                    }
                }

                val dashboard = uiState.dashboard
                if (dashboard == null && uiState.isLoading) {
                    item {
                        Box(modifier = Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator()
                        }
                    }
                } else if (dashboard != null) {
                    // KPI row
                    item {
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            KpiCard(
                                title = "Rescued cash",
                                value = dashboard.stats.rescuedCashTotal.money(dashboard.stats.currency),
                                subtitle = if (dashboard.stats.avoidedCount > 0) {
                                    "${dashboard.stats.avoidedCount} avoided · ${dashboard.stats.avoidanceRatePct}%"
                                } else {
                                    "From impulse leaks"
                                },
                                icon = Icons.Rounded.Savings,
                                accent = BrandEmerald,
                                modifier = Modifier.weight(1f),
                            )
                            val goal = dashboard.goal
                            KpiCard(
                                title = if (goal != null) "Goal progress" else "North Star goal",
                                value = if (goal != null) "${goal.progressPct}%" else "Set goal",
                                subtitle = goal?.goalName ?: "Tap to configure",
                                icon = Icons.Rounded.Flag,
                                accent = BrandSky,
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable { showingGoalEditor = true },
                            )
                        }
                    }

                    // Goal progress detail card
                    dashboard.goal?.let { goal ->
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(goal.goalName, style = MaterialTheme.typography.titleMedium)
                                        Surface(shape = CircleShape, color = BrandEmerald.copy(alpha = 0.12f)) {
                                            Text(
                                                "${goal.progressPct}%",
                                                style = MaterialTheme.typography.labelMedium.tabular(),
                                                color = BrandEmerald,
                                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                            )
                                        }
                                    }
                                    LinearProgressIndicator(
                                        progress = { (goal.progressPct / 100f).coerceIn(0f, 1f) },
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(8.dp)
                                            .clip(CircleShape),
                                        color = BrandEmerald,
                                        trackColor = MaterialTheme.colorScheme.surfaceVariant,
                                    )
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            "${goal.currentAmount.money(goal.currency)} of ${goal.targetAmount.money(goal.currency)}",
                                            style = MaterialTheme.typography.bodySmall.tabular(),
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        TextButton(onClick = { showingGoalEditor = true }) { Text("Edit") }
                                    }
                                }
                            }
                        }
                    }

                    // Analyze CTA
                    item {
                        BrandButton(
                            text = "Analyze spending patterns",
                            leadingIcon = Icons.Rounded.AutoAwesome,
                            isLoading = uiState.isAnalyzing,
                            loadingText = "Analyzing…",
                            onClick = { scope.launch { controller.analyze() } },
                        )
                    }

                    // Active predictive window + preventive alert
                    val active = uiState.freshPrediction?.let { p ->
                        ActiveWindow(
                            criticalDay = p.criticalDay,
                            criticalCategory = p.criticalCategory,
                            criticalHour = p.averageCriticalHour,
                            vulnerabilityScore = p.vulnerabilityScore,
                            estimatedSaved = p.estimatedSavings,
                            currency = p.currency,
                            triggerTime = p.triggerTime,
                            message = p.suggestedMessage,
                        )
                    } ?: dashboard.recentNudges.firstOrNull()?.let { n ->
                        ActiveWindow(
                            criticalDay = n.criticalDay,
                            criticalCategory = n.criticalCategory,
                            criticalHour = n.criticalHour,
                            vulnerabilityScore = n.vulnerabilityScore,
                            estimatedSaved = n.estimatedSaved,
                            currency = n.currency,
                            triggerTime = n.triggerTime,
                            message = n.nudgeMessage,
                        )
                    }

                    if (active != null) {
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text("Peak vulnerability window", style = MaterialTheme.typography.titleMedium)
                                    KeyValRow("Target day", active.criticalDay)
                                    KeyValRow("Impulsive category", active.criticalCategory.label)
                                    KeyValRow("Peak hour", String.format(Locale.US, "%02d:00", active.criticalHour))
                                    KeyValRow("Vulnerability score", "${(active.vulnerabilityScore * 100).roundToInt()} / 100")
                                    KeyValRow("Est. savings / run", active.estimatedSaved.money(active.currency), highlight = BrandEmerald)
                                }
                            }
                        }

                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Icon(Icons.Rounded.Alarm, contentDescription = null, tint = BrandSky)
                                        Text(
                                            "Trigger: ${active.triggerTime.displaySchedule} (30m prior)",
                                            style = MaterialTheme.typography.titleMedium,
                                        )
                                    }
                                    Text(
                                        "“${active.message}”",
                                        style = MaterialTheme.typography.bodyMedium,
                                        fontStyle = FontStyle.Italic,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    HorizontalDivider()
                                    when (val status = notifStatus) {
                                        is NudgeNotificationStatus.Armed -> {
                                            Row(
                                                modifier = Modifier.fillMaxWidth(),
                                                horizontalArrangement = Arrangement.SpaceBetween,
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                Text(
                                                    "Armed: ${status.schedule}",
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = BrandEmerald,
                                                    fontWeight = FontWeight.SemiBold,
                                                )
                                                TextButton(onClick = { scope.launch { scheduler.cancelScheduledNudge() } }) {
                                                    Icon(Icons.Rounded.NotificationsOff, contentDescription = null, modifier = Modifier.size(16.dp))
                                                    Text(" Turn off")
                                                }
                                            }
                                        }
                                        NudgeNotificationStatus.PermissionDenied -> {
                                            Row(
                                                modifier = Modifier.fillMaxWidth(),
                                                horizontalArrangement = Arrangement.SpaceBetween,
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                Text(
                                                    "Notification permission required",
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = StatusOrange,
                                                )
                                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                                    TextButton(
                                                        onClick = {
                                                            pendingArmAction = active.triggerTime to active.message
                                                            notifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                                        },
                                                    ) { Text("Allow") }
                                                }
                                            }
                                        }
                                        else -> {
                                            OutlinedButton(
                                                onClick = {
                                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !scheduler.hasNotificationPermission()) {
                                                        pendingArmAction = active.triggerTime to active.message
                                                        notifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                                    } else {
                                                        scope.launch { scheduler.scheduleWeeklyNudge(active.triggerTime, active.message) }
                                                    }
                                                },
                                            ) {
                                                Icon(Icons.Rounded.NotificationsActive, contentDescription = null, modifier = Modifier.size(18.dp))
                                                Text(" Arm weekly reminder")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Top clusters from fresh prediction
                    val clusters = uiState.freshPrediction?.topClusters.orEmpty()
                    if (clusters.size > 1) {
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text("Top spending hotspots", style = MaterialTheme.typography.titleMedium)
                                    clusters.forEach { cluster ->
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                        ) {
                                            Column {
                                                Text(
                                                    "${cluster.day} · ${String.format(Locale.US, "%02d:00", cluster.hour)}",
                                                    style = MaterialTheme.typography.bodyMedium,
                                                    fontWeight = FontWeight.Medium,
                                                )
                                                Text(
                                                    "${cluster.category.label} · ${cluster.transactionCount} visits",
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                )
                                            }
                                            Text(
                                                cluster.totalSpent.money(uiState.freshPrediction!!.currency),
                                                style = MaterialTheme.typography.bodyMedium.tabular(),
                                                fontWeight = FontWeight.SemiBold,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Recent nudges history
                    if (dashboard.recentNudges.isNotEmpty()) {
                        item {
                            Text("Recent nudges", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 4.dp))
                        }
                        items(dashboard.recentNudges, key = { it.id }) { nudge ->
                            NudgeHistoryCard(
                                nudge = nudge,
                                onSkipped = {
                                    resolvingSkipNudge = nudge
                                    skipAmountText = ExpenseDraft.format(nudge.estimatedSaved)
                                },
                                onSpent = { scope.launch { controller.resolve(nudge.id, ResolveNudgeOutcome.SPENT) } },
                                onDismiss = { scope.launch { controller.resolve(nudge.id, ResolveNudgeOutcome.DISMISSED) } },
                            )
                        }
                    }
                }
            }
        }
    }

    if (showingGoalEditor) {
        GoalEditorSheet(
            goal = uiState.dashboard?.goal,
            defaultCurrency = baseCurrency,
            sessionStore = sessionStore,
            onSaved = {
                showingGoalEditor = false
                scope.launch { controller.load() }
            },
            onDismiss = { showingGoalEditor = false },
        )
    }

    resolvingSkipNudge?.let { nudge ->
        AlertDialog(
            onDismissRequest = { resolvingSkipNudge = null },
            title = { Text("Nice save!") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("How much did you rescue by skipping ${nudge.criticalCategory.label}?")
                    OutlinedTextField(
                        value = skipAmountText,
                        onValueChange = { skipAmountText = it },
                        label = { Text("Amount saved (${nudge.currency})") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                    )
                }
            },
            dismissButton = { TextButton(onClick = { resolvingSkipNudge = null }) { Text("Cancel") } },
            confirmButton = {
                Button(
                    onClick = {
                        val parsed = ExpenseDraft.parseAmount(skipAmountText) ?: nudge.estimatedSaved
                        val id = nudge.id
                        resolvingSkipNudge = null
                        scope.launch { controller.resolve(id, ResolveNudgeOutcome.AVOIDED, parsed) }
                    },
                ) { Text("Credit savings") }
            },
        )
    }
}

@Composable
private fun KpiCard(
    title: String,
    value: String,
    subtitle: String,
    icon: ImageVector,
    accent: Color,
    modifier: Modifier = Modifier,
) {
    SectionCard(modifier = modifier, contentPadding = PaddingValues(14.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Box(
                modifier = Modifier
                    .size(30.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(accent.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(16.dp))
            }
            Text(title.uppercase(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(value, style = MaterialTheme.typography.titleLarge.tabular(), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun KeyValRow(label: String, value: String, highlight: Color? = null) {
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(
            value,
            style = MaterialTheme.typography.bodyMedium.tabular(),
            fontWeight = FontWeight.SemiBold,
            color = highlight ?: MaterialTheme.colorScheme.onSurface,
        )
    }
}

@Composable
private fun NudgeHistoryCard(
    nudge: NudgeLog,
    onSkipped: () -> Unit,
    onSpent: () -> Unit,
    onDismiss: () -> Unit,
) {
    val (pillText, pillColor) = when (nudge.outcome) {
        NudgeOutcome.PENDING -> "Pending" to StatusOrange
        NudgeOutcome.AVOIDED -> "Saved ${(nudge.actualSaved ?: nudge.estimatedSaved).money(nudge.currency)}" to BrandEmerald
        NudgeOutcome.SPENT -> "Spent" to StatusRed
        NudgeOutcome.DISMISSED -> "Dismissed" to MaterialTheme.colorScheme.onSurfaceVariant
    }

    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "${nudge.criticalDay} · ${nudge.criticalCategory.label}",
                    style = MaterialTheme.typography.titleMedium,
                )
                Surface(shape = CircleShape, color = pillColor.copy(alpha = 0.13f)) {
                    Text(
                        pillText,
                        style = MaterialTheme.typography.labelSmall.tabular(),
                        color = pillColor,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                    )
                }
            }
            Text(nudge.nudgeMessage, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (nudge.outcome == NudgeOutcome.PENDING) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = onSkipped, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)) {
                        Text("I skipped it!")
                    }
                    OutlinedButton(onClick = onSpent, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)) {
                        Text("I spent")
                    }
                    TextButton(onClick = onDismiss) { Text("Dismiss") }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun GoalEditorSheet(
    goal: NudgeGoal?,
    defaultCurrency: String,
    sessionStore: SessionStore,
    onSaved: () -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember(goal) {
        mutableStateOf(
            if (goal != null) NudgeGoalDraft.fromGoal(goal)
            else NudgeGoalDraft(currency = defaultCurrency)
        )
    }
    var errors by remember { mutableStateOf<Map<NudgeGoalDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }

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
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            SheetHeader(
                icon = Icons.Rounded.Flag,
                title = if (goal == null) "Set North Star goal" else "Edit savings goal",
                subtitle = "Connect preventive spending nudges to a concrete savings milestone.",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )
            serverError?.let { ErrorBanner(message = it) }

            Column {
                OutlinedTextField(
                    value = draft.goalName,
                    onValueChange = {
                        draft = draft.copy(goalName = it)
                        errors = errors - NudgeGoalDraft.Field.GOAL_NAME
                    },
                    label = { Text("Goal name") },
                    placeholder = { Text("e.g. Summer trip, Emergency cushion") },
                    singleLine = true,
                    isError = NudgeGoalDraft.Field.GOAL_NAME in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[NudgeGoalDraft.Field.GOAL_NAME])
            }

            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = draft.targetText,
                        onValueChange = {
                            draft = draft.copy(targetText = it)
                            errors = errors - NudgeGoalDraft.Field.TARGET_AMOUNT
                        },
                        label = { Text("Target amount") },
                        singleLine = true,
                        isError = NudgeGoalDraft.Field.TARGET_AMOUNT in errors,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.weight(1f),
                    )
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.clickable { pickingCurrency = true },
                    ) {
                        Text(draft.currency, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp))
                    }
                }
                FieldErrorText(errors[NudgeGoalDraft.Field.TARGET_AMOUNT])
            }

            Column {
                OutlinedTextField(
                    value = draft.currentText,
                    onValueChange = {
                        draft = draft.copy(currentText = it)
                        errors = errors - NudgeGoalDraft.Field.CURRENT_AMOUNT
                    },
                    label = { Text("Saved so far (${draft.currency})") },
                    singleLine = true,
                    isError = NudgeGoalDraft.Field.CURRENT_AMOUNT in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[NudgeGoalDraft.Field.CURRENT_AMOUNT])
            }

            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Monitored impulsive categories", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ExpenseCategory.entries.forEach { cat ->
                        val selected = cat in draft.targetCategories
                        FilterChip(
                            selected = selected,
                            onClick = {
                                val next = if (selected) draft.targetCategories - cat else draft.targetCategories + cat
                                draft = draft.copy(targetCategories = next)
                                errors = errors - NudgeGoalDraft.Field.TARGET_CATEGORIES
                            },
                            label = { Text(cat.label) },
                        )
                    }
                }
                FieldErrorText(errors[NudgeGoalDraft.Field.TARGET_CATEGORIES])
            }

            SheetSwitchCard(
                title = "Enable weekly nudge notifications",
                subtitle = "Get notified before habitual spending spikes.",
                checked = draft.notificationsEnabled,
                onCheckedChange = { draft = draft.copy(notificationsEnabled = it) },
            )

            BrandButton(
                text = "Save goal",
                isLoading = isSaving,
                onClick = {
                    val res = draft.validate()
                    res.onFailure { err ->
                        errors = (err as? FieldValidationErrors)?.typedFields() ?: emptyMap()
                        return@BrandButton
                    }
                    errors = emptyMap()
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            sessionStore.run { it.saveNudgeGoal(res.getOrThrow()) }
                            onSaved()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save goal."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }

    if (pickingCurrency) {
        CurrencyPickerDialog(
            title = "Currency",
            selected = draft.currency,
            onSelect = {
                draft = draft.copy(currency = it)
                pickingCurrency = false
            },
            onDismiss = { pickingCurrency = false },
        )
    }
}
