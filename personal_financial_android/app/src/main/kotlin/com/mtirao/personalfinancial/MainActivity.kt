package com.mtirao.personalfinancial

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.mtirao.personalfinancial.core.model.SharedShoppingLinkParser
import com.mtirao.personalfinancial.data.AppContainer
import com.mtirao.personalfinancial.data.QuickAction
import com.mtirao.personalfinancial.data.QuickActionCenter
import com.mtirao.personalfinancial.data.SessionAuthState
import com.mtirao.personalfinancial.ui.auth.LoginScreen
import com.mtirao.personalfinancial.ui.auth.SplashScreen
import com.mtirao.personalfinancial.ui.navigation.MainShellScreen
import com.mtirao.personalfinancial.ui.shopping.SharedShoppingListScreen
import com.mtirao.personalfinancial.ui.theme.PersonalFinancialTheme

class MainActivity : ComponentActivity() {
    private val container: AppContainer
        get() = (application as PersonalFinancialApplication).container

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleIntent(intent)
        setContent {
            PersonalFinancialTheme {
                RootApp(container = container)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_VIEW) {
            SharedShoppingLinkParser.extractToken(intent.dataString)?.let { token ->
                container.quickActionCenter.openSharedShopping(token)
                return
            }
        }
        when (intent.action) {
            QuickActionCenter.ACTION_ADD_EXPENSE -> container.quickActionCenter.trigger(QuickAction.ADD_EXPENSE)
            QuickActionCenter.ACTION_OPEN_NUDGES -> container.quickActionCenter.trigger(QuickAction.OPEN_NUDGES)
        }
    }
}

@Composable
private fun RootApp(container: AppContainer) {
    val sessionState by container.sessionStore.state.collectAsState()
    val sharedToken by container.quickActionCenter.sharedShoppingToken.collectAsState()

    LaunchedEffect(Unit) {
        container.sessionStore.restore()
    }

    if (sharedToken != null) {
        SharedShoppingListScreen(
            token = sharedToken!!,
            preferences = container.preferences,
            onClose = { container.quickActionCenter.clearSharedShopping() },
        )
    } else {
        when (sessionState.authState) {
            SessionAuthState.Checking -> SplashScreen()
            SessionAuthState.SignedOut -> LoginScreen(sessionStore = container.sessionStore)
            is SessionAuthState.SignedIn -> MainShellScreen(container = container)
        }
    }
}
