package com.mtirao.personalfinancial.ui.investorprofile

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.GppMaybe
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.PieChart
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.InvestorProfilePolicy
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.AccountMenuButton
import com.mtirao.personalfinancial.ui.components.EmptyStateView
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandSky
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InvestorProfileScreen(
    sessionStore: SessionStore,
    coordinator: NavigationCoordinator,
    onOpenProfile: () -> Unit,
) {
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var isLoading by remember { mutableStateOf(false) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var showingAssessment by remember { mutableStateOf(false) }

    val profile = sessionState.investorProfile
    val standing = sessionState.investorProfileStanding
    val baseCurrency = sessionState.preferences.baseCurrency

    suspend fun refresh() {
        isLoading = true
        try {
            sessionStore.refreshInvestorProfile()
            loadError = null
        } catch (e: ApiError) {
            if (!e.isUnauthorized) loadError = e.errorDescription
        } catch (t: Throwable) {
            loadError = t.localizedMessage ?: "Failed to load investor profile."
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(Unit) {
        if (!sessionState.investorProfileLoaded) refresh()
    }

    LaunchedEffect(coordinator.openAssessmentOnInvesting) {
        if (coordinator.openAssessmentOnInvesting) {
            coordinator.openAssessmentOnInvesting = false
            showingAssessment = true
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Investor profile") },
                actions = {
                    if (profile != null) {
                        IconButton(onClick = { showingAssessment = true }) {
                            Icon(Icons.Rounded.Refresh, contentDescription = "Retake assessment")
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
            isRefreshing = isLoading && sessionState.investorProfileLoaded,
            onRefresh = { scope.launch { refresh() } },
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
                    Text(
                        "How much investment risk suits you, and how to split your money.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                when {
                    isLoading && !sessionState.investorProfileLoaded -> {
                        item {
                            Box(modifier = Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
                                CircularProgressIndicator()
                            }
                        }
                    }
                    loadError != null && !sessionState.investorProfileLoaded -> {
                        item {
                            SectionCard {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    ErrorBanner(message = loadError!!)
                                    TextButton(onClick = { scope.launch { refresh() } }) { Text("Try again") }
                                }
                            }
                        }
                    }
                    profile == null -> {
                        item {
                            EmptyStateView(
                                icon = Icons.Rounded.PieChart,
                                title = "Discover your investor profile",
                                description = "Answer eight quick questions about your finances and your comfort with risk to get a risk profile and a suggested asset allocation. It’s required before you add assets, debts or expenses, and you’ll review it once a year.",
                                primaryActionLabel = "Take the assessment",
                                onPrimaryAction = { showingAssessment = true },
                            )
                        }
                        item {
                            Row(
                                modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(Icons.Rounded.Info, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                Text(
                                    "Investor profile results and suggested allocations are general informational guidance, not personal financial, investment, or tax advice.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                    else -> {
                        item { ReviewStatusCard(profile = profile, standing = standing, onReview = { showingAssessment = true }) }
                        item { RiskProfileCard(profile = profile) }
                        item { AllocationCard(profile = profile) }
                        item { AnswersCard(profile = profile) }
                        item {
                            val assessed = InvestorProfilePolicy.formatReviewDate(profile.updatedAt)
                            Row(
                                modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(Icons.Rounded.Info, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                Text(
                                    "Last assessed $assessed. This is general guidance based on your answers, not personal financial advice.",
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

    if (showingAssessment) {
        AssessmentSheet(
            profile = profile,
            defaultCurrency = baseCurrency,
            sessionStore = sessionStore,
            onDismiss = { showingAssessment = false },
        )
    }
}

@Composable
private fun ReviewStatusCard(
    profile: InvestorProfile,
    standing: InvestorProfileStanding,
    onReview: () -> Unit,
) {
    val due = InvestorProfilePolicy.formatReviewDate(profile.reviewDueAt)
    SectionCard {
        if (standing == InvestorProfileStanding.EXPIRED) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                    Icon(Icons.Rounded.GppMaybe, contentDescription = null, tint = StatusOrange)
                    Text(
                        "Your yearly review was due on $due. Until you retake the assessment you can still see and delete your information, but not add or change it.",
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
                Button(
                    onClick = onReview,
                    colors = ButtonDefaults.buttonColors(containerColor = StatusOrange),
                ) {
                    Text("Review now")
                }
            }
        } else {
            val isDueSoon = standing == InvestorProfileStanding.DUE_SOON
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = if (isDueSoon) Icons.Rounded.Schedule else Icons.Rounded.VerifiedUser,
                    contentDescription = null,
                    tint = if (isDueSoon) StatusOrange else BrandEmerald,
                )
                Text(
                    text = if (isDueSoon) {
                        "Your yearly review is due on $due (within ${InvestorProfilePolicy.REVIEW_REMINDER_DAYS} days). Retake the assessment before then to keep adding information."
                    } else {
                        "Up to date. Your investor profile is reviewed once a year; next review by $due."
                    },
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun RiskProfileCard(profile: InvestorProfile) {
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Your risk profile", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(profile.riskTier.label, style = MaterialTheme.typography.headlineMedium)
                Surface(shape = CircleShape, color = BrandEmerald.copy(alpha = 0.13f)) {
                    Text(
                        "${profile.riskScore} / 100",
                        style = MaterialTheme.typography.labelMedium.tabular(),
                        color = BrandEmerald,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                    )
                }
            }
            Text(profile.riskTier.description, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            LinearProgressIndicator(
                progress = { (profile.riskScore / 100f).coerceIn(0f, 1f) },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(10.dp)
                    .clip(CircleShape),
                color = BrandEmerald,
                trackColor = MaterialTheme.colorScheme.surfaceVariant,
            )
            HorizontalDivider()
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Column {
                    Text("Financial capacity", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text("${profile.capacityScore} / 100", style = MaterialTheme.typography.titleMedium.tabular())
                }
                Column(horizontalAlignment = Alignment.End) {
                    Text("Risk tolerance", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text("${profile.toleranceScore} / 100", style = MaterialTheme.typography.titleMedium.tabular())
                }
            }
            Text(profile.scoringNote, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun AllocationCard(profile: InvestorProfile) {
    val colors = mapOf(
        "equitiesPct" to BrandEmerald,
        "fixedIncomePct" to BrandSky,
        "alternativesPct" to Color(0xFF8B5CF6),
        "cashPct" to StatusOrange,
    )
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Suggested target allocation", style = MaterialTheme.typography.titleMedium)
            profile.targetAllocation.rankedRows.forEach { row ->
                val color = colors[row.id] ?: BrandEmerald
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Column {
                            Text(row.label, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                            Text(row.description, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Text("${row.pct}%", style = MaterialTheme.typography.titleMedium.tabular(), color = color)
                    }
                    LinearProgressIndicator(
                        progress = { (row.pct / 100f).coerceIn(0f, 1f) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(7.dp)
                            .clip(CircleShape),
                        color = color,
                        trackColor = MaterialTheme.colorScheme.surfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun AnswersCard(profile: InvestorProfile) {
    SectionCard {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Your answers", style = MaterialTheme.typography.titleMedium)
            AnswerRow("Time horizon", "${profile.capacity.timeHorizonYears} years")
            AnswerRow("Emergency fund", "${profile.capacity.emergencyFundMonths} months")
            AnswerRow("Investable amount", profile.capacity.investableAmount.money(profile.capacity.currency))
            AnswerRow("Monthly contribution", profile.capacity.monthlyContribution.money(profile.capacity.currency))
            HorizontalDivider()
            AnswerRow("Experience", profile.tolerance.experienceLevel.label)
            AnswerRow("Max acceptable loss", "${profile.tolerance.maxAcceptableLossPct}%")
            AnswerRow("Market drop reaction", profile.tolerance.marketDropReaction.label)
            AnswerRow("ESG preference", if (profile.tolerance.esgPreference) "Yes" else "No")
        }
    }
}

@Composable
private fun AnswerRow(label: String, value: String) {
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.bodyMedium.tabular(), fontWeight = FontWeight.Medium)
    }
}
