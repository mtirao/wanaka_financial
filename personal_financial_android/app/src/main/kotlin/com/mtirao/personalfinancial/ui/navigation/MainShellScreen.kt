package com.mtirao.personalfinancial.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.data.AppContainer
import com.mtirao.personalfinancial.data.QuickAction
import com.mtirao.personalfinancial.ui.components.InvestorProfileGateDialog
import com.mtirao.personalfinancial.ui.expenses.ExpensesController
import com.mtirao.personalfinancial.ui.expenses.ExpensesScreen
import com.mtirao.personalfinancial.ui.holdings.AssetDetailScreen
import com.mtirao.personalfinancial.ui.holdings.HoldingsController
import com.mtirao.personalfinancial.ui.holdings.HoldingsScreen
import com.mtirao.personalfinancial.ui.investorprofile.InvestorProfileScreen
import com.mtirao.personalfinancial.ui.networth.OverviewController
import com.mtirao.personalfinancial.ui.networth.OverviewScreen
import com.mtirao.personalfinancial.ui.nudges.NudgesController
import com.mtirao.personalfinancial.ui.nudges.NudgesScreen
import com.mtirao.personalfinancial.ui.profile.ProfileScreen
import com.mtirao.personalfinancial.ui.shopping.ProductPriceCompareScreen
import com.mtirao.personalfinancial.ui.shopping.ShoppingController
import com.mtirao.personalfinancial.ui.shopping.ShoppingListDetailScreen
import com.mtirao.personalfinancial.ui.shopping.ShoppingScreen
import com.mtirao.personalfinancial.ui.theme.money
import java.math.BigDecimal

private sealed interface DetailRoute {
    data class AssetDetail(val asset: Asset) : DetailRoute
    data object Shopping : DetailRoute
    data class ShoppingListDetail(val listId: String) : DetailRoute
    data class ProductPrices(val product: Product) : DetailRoute
    data object Nudges : DetailRoute
    data object Profile : DetailRoute
}

@Composable
fun MainShellScreen(container: AppContainer) {
    val sessionStore = container.sessionStore
    val syncService = container.syncService
    val quickActions = container.quickActionCenter
    val nudgeScheduler = container.nudgeScheduler

    val sessionState by sessionStore.state.collectAsState()
    val pendingQuickAction by quickActions.pending.collectAsState()
    val coordinator = remember { NavigationCoordinator() }

    val overviewController = remember { OverviewController(sessionStore) }
    val assetsController = remember { HoldingsController(AssetKind.ASSET, sessionStore) }
    val debtsController = remember { HoldingsController(AssetKind.LIABILITY, sessionStore) }
    val expensesController = remember { ExpensesController(sessionStore, syncService) }
    val shoppingController = remember { ShoppingController(sessionStore, syncService) }
    val nudgesController = remember { NudgesController(sessionStore, nudgeScheduler) }

    val nudgesState by nudgesController.state.collectAsState()
    val detailStack = remember { mutableStateListOf<DetailRoute>() }

    val isExpanded = LocalConfiguration.current.screenWidthDp >= 600

    LaunchedEffect(pendingQuickAction, isExpanded) {
        when (pendingQuickAction) {
            QuickAction.ADD_EXPENSE -> {
                detailStack.clear()
                coordinator.selection = AppSection.EXPENSES
            }
            QuickAction.OPEN_NUDGES -> {
                if (quickActions.consume(QuickAction.OPEN_NUDGES)) {
                    detailStack.clear()
                    if (isExpanded) {
                        coordinator.selection = AppSection.NUDGES
                    } else {
                        coordinator.selection = AppSection.EXPENSES
                        detailStack.add(DetailRoute.Nudges)
                    }
                }
            }
            null -> Unit
        }
    }

    BackHandler(enabled = detailStack.isNotEmpty()) {
        detailStack.removeAt(detailStack.lastIndex)
    }

    val rescuedCashSubtitle = remember(nudgesState.dashboard) {
        val stats = nudgesState.dashboard?.stats
        if (stats != null && stats.rescuedCashTotal > BigDecimal.ZERO) {
            "Rescued ${stats.rescuedCashTotal.money(stats.currency)}"
        } else {
            null
        }
    }

    fun openProfile() {
        if (isExpanded) {
            detailStack.clear()
            coordinator.selection = AppSection.PROFILE
        } else {
            detailStack.add(DetailRoute.Profile)
        }
    }

    @Composable
    fun CurrentContent(modifier: Modifier = Modifier) {
        Box(modifier = modifier.fillMaxSize()) {
            val topDetail = detailStack.lastOrNull()
            if (topDetail != null) {
                when (topDetail) {
                    is DetailRoute.AssetDetail -> AssetDetailScreen(
                        initialAsset = topDetail.asset,
                        sessionStore = sessionStore,
                        syncService = syncService,
                        coordinator = coordinator,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                    )
                    DetailRoute.Shopping -> ShoppingScreen(
                        controller = shoppingController,
                        sessionStore = sessionStore,
                        coordinator = coordinator,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                        onOpenList = { id -> detailStack.add(DetailRoute.ShoppingListDetail(id)) },
                        onOpenProductPrices = { product -> detailStack.add(DetailRoute.ProductPrices(product)) },
                        onOpenProfile = ::openProfile,
                    )
                    is DetailRoute.ShoppingListDetail -> ShoppingListDetailScreen(
                        listId = topDetail.listId,
                        controller = shoppingController,
                        sessionStore = sessionStore,
                        coordinator = coordinator,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                        onOpenList = { id ->
                            detailStack[detailStack.lastIndex] = DetailRoute.ShoppingListDetail(id)
                        },
                    )
                    is DetailRoute.ProductPrices -> ProductPriceCompareScreen(
                        product = topDetail.product,
                        controller = shoppingController,
                        baseCurrency = sessionState.preferences.baseCurrency,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                    )
                    DetailRoute.Nudges -> NudgesScreen(
                        controller = nudgesController,
                        scheduler = nudgeScheduler,
                        sessionStore = sessionStore,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                        onOpenProfile = ::openProfile,
                    )
                    DetailRoute.Profile -> ProfileScreen(
                        sessionStore = sessionStore,
                        onBack = { detailStack.removeAt(detailStack.lastIndex) },
                    )
                }
            } else {
                when (coordinator.selection) {
                    AppSection.OVERVIEW -> OverviewScreen(
                        controller = overviewController,
                        sessionStore = sessionStore,
                        syncService = syncService,
                        coordinator = coordinator,
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.ASSETS -> HoldingsScreen(
                        controller = assetsController,
                        sessionStore = sessionStore,
                        syncService = syncService,
                        coordinator = coordinator,
                        onSelectAsset = { detailStack.add(DetailRoute.AssetDetail(it)) },
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.DEBTS -> HoldingsScreen(
                        controller = debtsController,
                        sessionStore = sessionStore,
                        syncService = syncService,
                        coordinator = coordinator,
                        onSelectAsset = { detailStack.add(DetailRoute.AssetDetail(it)) },
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.EXPENSES -> ExpensesScreen(
                        controller = expensesController,
                        sessionStore = sessionStore,
                        syncService = syncService,
                        quickActionCenter = quickActions,
                        coordinator = coordinator,
                        showCompactQuickLinks = !isExpanded,
                        rescuedCashSubtitle = rescuedCashSubtitle,
                        onOpenShopping = { detailStack.add(DetailRoute.Shopping) },
                        onOpenNudges = { detailStack.add(DetailRoute.Nudges) },
                        onOpenShoppingList = { listId -> detailStack.add(DetailRoute.ShoppingListDetail(listId)) },
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.SHOPPING -> ShoppingScreen(
                        controller = shoppingController,
                        sessionStore = sessionStore,
                        coordinator = coordinator,
                        onBack = null,
                        onOpenList = { id -> detailStack.add(DetailRoute.ShoppingListDetail(id)) },
                        onOpenProductPrices = { product -> detailStack.add(DetailRoute.ProductPrices(product)) },
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.NUDGES -> NudgesScreen(
                        controller = nudgesController,
                        scheduler = nudgeScheduler,
                        sessionStore = sessionStore,
                        onBack = null,
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.INVESTING -> InvestorProfileScreen(
                        sessionStore = sessionStore,
                        coordinator = coordinator,
                        onOpenProfile = ::openProfile,
                    )
                    AppSection.PROFILE -> ProfileScreen(
                        sessionStore = sessionStore,
                        onBack = null,
                    )
                }
            }
        }
    }

    if (isExpanded) {
        Row(modifier = Modifier.fillMaxSize()) {
            NavigationRail(modifier = Modifier.fillMaxHeight()) {
                AppSection.sidebarCases.forEach { section ->
                    NavigationRailItem(
                        selected = coordinator.selection == section && detailStack.isEmpty(),
                        onClick = {
                            detailStack.clear()
                            coordinator.selection = section
                        },
                        icon = { Icon(section.icon, contentDescription = section.title) },
                        label = { Text(section.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    )
                }
                HorizontalDivider(modifier = Modifier.padding(vertical = 8.dp))
                NavigationRailItem(
                    selected = coordinator.selection == AppSection.PROFILE && detailStack.isEmpty(),
                    onClick = {
                        detailStack.clear()
                        coordinator.selection = AppSection.PROFILE
                    },
                    icon = { Icon(AppSection.PROFILE.icon, contentDescription = AppSection.PROFILE.title) },
                    label = { Text(AppSection.PROFILE.title) },
                )
            }
            CurrentContent(modifier = Modifier.weight(1f))
        }
    } else {
        Scaffold(
            bottomBar = {
                if (detailStack.isEmpty()) {
                    NavigationBar {
                        AppSection.primaryCases.forEach { section ->
                            NavigationBarItem(
                                selected = coordinator.selection == section,
                                onClick = { coordinator.selection = section },
                                icon = { Icon(section.icon, contentDescription = section.title) },
                                label = {
                                    Text(
                                        text = section.title,
                                        style = MaterialTheme.typography.labelSmall,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                },
                            )
                        }
                    }
                }
            },
        ) { innerPadding ->
            CurrentContent(modifier = Modifier.padding(bottom = innerPadding.calculateBottomPadding()))
        }
    }

    coordinator.gateReason?.let { reason ->
        InvestorProfileGateDialog(
            reason = reason,
            onDismiss = { coordinator.gateReason = null },
            onGoToAssessment = {
                coordinator.gateReason = null
                detailStack.clear()
                coordinator.navigate(AppSection.INVESTING, openAssessment = true)
            },
        )
    }
}
