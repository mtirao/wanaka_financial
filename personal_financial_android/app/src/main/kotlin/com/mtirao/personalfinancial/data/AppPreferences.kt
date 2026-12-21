package com.mtirao.personalfinancial.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.mtirao.personalfinancial.BuildConfig
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.User
import kotlinx.coroutines.flow.first
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private val Context.appDataStore: DataStore<Preferences> by preferencesDataStore(name = "personal_financial_prefs")

data class ScheduledNudgePrefs(
    val day: String,
    val hour: Int,
    val minute: Int,
    val message: String,
    val nextFireEpochMs: Long,
)

class AppPreferences(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true }

    val defaultServerUrl: String = BuildConfig.DEFAULT_SERVER_URL

    suspend fun getServerUrl(): String {
        val stored = if (BuildConfig.DEBUG) context.appDataStore.data.first()[KEY_SERVER_URL] else null
        return resolveEffectiveServerUrl(stored = stored, defaultUrl = defaultServerUrl, isDebug = BuildConfig.DEBUG)
    }

    suspend fun setServerUrl(url: String?) {
        if (!BuildConfig.DEBUG) return
        context.appDataStore.edit { prefs ->
            if (url == null || url == defaultServerUrl) {
                prefs.remove(KEY_SERVER_URL)
            } else {
                prefs[KEY_SERVER_URL] = url
            }
        }
    }

    suspend fun getCachedUser(): User? {
        val raw = context.appDataStore.data.first()[KEY_CACHED_USER] ?: return null
        return runCatching { json.decodeFromString<User>(raw) }.getOrNull()
    }

    suspend fun setCachedUser(user: User?) {
        context.appDataStore.edit { prefs ->
            if (user == null) {
                prefs.remove(KEY_CACHED_USER)
            } else {
                prefs[KEY_CACHED_USER] = json.encodeToString(user)
            }
        }
    }

    suspend fun getCachedBaseCurrency(): String? =
        context.appDataStore.data.first()[KEY_BASE_CURRENCY]

    suspend fun setCachedBaseCurrency(code: String) {
        context.appDataStore.edit { prefs -> prefs[KEY_BASE_CURRENCY] = code }
    }

    suspend fun getLastExpenseCategory(): ExpenseCategory {
        val raw = context.appDataStore.data.first()[KEY_LAST_EXPENSE_CATEGORY]
        return raw?.let(ExpenseCategory::fromRawValue) ?: ExpenseCategory.GROCERIES
    }

    suspend fun setLastExpenseCategory(category: ExpenseCategory) {
        context.appDataStore.edit { prefs -> prefs[KEY_LAST_EXPENSE_CATEGORY] = category.rawValue }
    }

    suspend fun getLastExpenseCurrency(): String? =
        context.appDataStore.data.first()[KEY_LAST_EXPENSE_CURRENCY]

    suspend fun setLastExpenseCurrency(currency: String) {
        context.appDataStore.edit { prefs -> prefs[KEY_LAST_EXPENSE_CURRENCY] = currency }
    }

    suspend fun getScheduledNudge(): ScheduledNudgePrefs? {
        val prefs = context.appDataStore.data.first()
        val day = prefs[KEY_NUDGE_DAY] ?: return null
        val hour = prefs[KEY_NUDGE_HOUR] ?: return null
        val minute = prefs[KEY_NUDGE_MINUTE] ?: return null
        val message = prefs[KEY_NUDGE_MESSAGE] ?: return null
        val nextFire = prefs[KEY_NUDGE_NEXT_FIRE] ?: 0L
        return ScheduledNudgePrefs(day, hour, minute, message, nextFire)
    }

    suspend fun setScheduledNudge(nudge: ScheduledNudgePrefs?) {
        context.appDataStore.edit { prefs ->
            if (nudge == null) {
                prefs.remove(KEY_NUDGE_DAY)
                prefs.remove(KEY_NUDGE_HOUR)
                prefs.remove(KEY_NUDGE_MINUTE)
                prefs.remove(KEY_NUDGE_MESSAGE)
                prefs.remove(KEY_NUDGE_NEXT_FIRE)
            } else {
                prefs[KEY_NUDGE_DAY] = nudge.day
                prefs[KEY_NUDGE_HOUR] = nudge.hour
                prefs[KEY_NUDGE_MINUTE] = nudge.minute
                prefs[KEY_NUDGE_MESSAGE] = nudge.message
                prefs[KEY_NUDGE_NEXT_FIRE] = nudge.nextFireEpochMs
            }
        }
    }

    companion object {
        private val KEY_SERVER_URL = stringPreferencesKey("server_url")
        private val KEY_CACHED_USER = stringPreferencesKey("cached_user")
        private val KEY_BASE_CURRENCY = stringPreferencesKey("base_currency")
        private val KEY_LAST_EXPENSE_CATEGORY = stringPreferencesKey("last_expense_category")
        private val KEY_LAST_EXPENSE_CURRENCY = stringPreferencesKey("last_expense_currency")
        private val KEY_NUDGE_DAY = stringPreferencesKey("nudge_day")
        private val KEY_NUDGE_HOUR = intPreferencesKey("nudge_hour")
        private val KEY_NUDGE_MINUTE = intPreferencesKey("nudge_minute")
        private val KEY_NUDGE_MESSAGE = stringPreferencesKey("nudge_message")
        private val KEY_NUDGE_NEXT_FIRE = longPreferencesKey("nudge_next_fire")

        /**
         * Resolves the effective server URL: Release builds always enforce [defaultUrl]
         * and ignore any previously stored override.
         */
        fun resolveEffectiveServerUrl(stored: String?, defaultUrl: String, isDebug: Boolean): String {
            if (!isDebug) return defaultUrl
            return stored?.takeIf { it.isNotBlank() } ?: defaultUrl
        }

        /**
         * Accepts `"host:port"`, `"http://host:port"`, or a full `".../api"` URL,
         * matching iOS `AppConfig.normalize`.
         */
        fun normalizeServerUrl(text: String): String? {
            var value = text.trim()
            if (value.isEmpty()) return null
            if (!value.contains("://")) value = "http://$value"
            val parsed = value.toHttpUrlOrNull() ?: return null
            if (parsed.scheme !in setOf("http", "https") || parsed.host.isBlank()) return null
            val path = parsed.encodedPath
            val normalized = if (path.isEmpty() || path == "/") {
                parsed.newBuilder().encodedPath("/api").build()
            } else {
                parsed
            }
            return normalized.toString().trimEnd('/')
        }
    }
}
