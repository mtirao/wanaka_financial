package com.mtirao.personalfinancial.ui.navigation

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PieChart
import androidx.compose.material.icons.rounded.Scale
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.ImageVector
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.data.SessionUiState
import com.mtirao.personalfinancial.ui.components.GateReason

enum class AppSection(
    val title: String,
    val icon: ImageVector,
) {
    OVERVIEW("Overview", Icons.Rounded.Scale),
    ASSETS("Assets", Icons.Rounded.AccountBalance),
    DEBTS("Debts", Icons.Rounded.CreditCard),
    EXPENSES("Expenses", Icons.AutoMirrored.Rounded.ReceiptLong),
    SHOPPING("Shopping", Icons.Rounded.ShoppingCart),
    NUDGES("Nudges", Icons.Rounded.NotificationsActive),
    INVESTING("Investing", Icons.Rounded.PieChart),
    PROFILE("Profile", Icons.Rounded.Person),
    ;

    companion object {
        /** 5 primary tabs on compact phones (Shopping & Nudges linked from Expenses; Profile from AccountMenu). */
        val primaryCases: List<AppSection> = listOf(OVERVIEW, ASSETS, DEBTS, EXPENSES, INVESTING)

        /** All 7 main sections for tablet/desktop NavigationRail or NavigationDrawer (+ Account -> PROFILE). */
        val sidebarCases: List<AppSection> = listOf(OVERVIEW, ASSETS, DEBTS, EXPENSES, SHOPPING, NUDGES, INVESTING)
    }
}

class NavigationCoordinator {
    var selection by mutableStateOf(AppSection.EXPENSES)
    var gateReason by mutableStateOf<GateReason?>(null)
    var openAssessmentOnInvesting by mutableStateOf(false)

    fun navigate(to: AppSection, openAssessment: Boolean = false) {
        selection = to
        if (openAssessment && to == AppSection.INVESTING) {
            openAssessmentOnInvesting = true
        }
    }

    /**
     * Enforces the yearly investor-profile gate before write actions (mirrors iOS
     * `NavigationCoordinator.requireInvestorProfile`).
     */
    fun requireInvestorProfile(
        session: SessionUiState,
        allowOfflineBypass: Boolean = false,
        action: () -> Unit,
    ) {
        if (allowOfflineBypass && session.isOfflineSession) {
            action()
            return
        }
        when (session.investorProfileStanding) {
            InvestorProfileStanding.MISSING -> gateReason = GateReason.Missing
            InvestorProfileStanding.EXPIRED -> gateReason = GateReason.Expired(
                session.investorProfile?.updatedAt.orEmpty(),
            )
            else -> action()
        }
    }
}
