package com.mtirao.personalfinancial.data

import android.content.Context
import com.mtirao.personalfinancial.ui.nudges.NudgeNotificationScheduler

/** Simple manual DI container owned by [com.mtirao.personalfinancial.PersonalFinancialApplication]. */
class AppContainer(context: Context) {
    val appContext: Context = context.applicationContext
    val preferences = AppPreferences(appContext)
    val cookieVault = EncryptedCookieVault(appContext)
    val syncService = SyncService(appContext)
    val sessionStore = SessionStore(preferences, cookieVault, syncService)
    val quickActionCenter = QuickActionCenter()
    val nudgeScheduler = NudgeNotificationScheduler(appContext, preferences)
}
