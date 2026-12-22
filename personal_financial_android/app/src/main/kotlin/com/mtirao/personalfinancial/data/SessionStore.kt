package com.mtirao.personalfinancial.data

import com.mtirao.personalfinancial.BuildConfig
import com.mtirao.personalfinancial.core.model.AccountExportPayload
import com.mtirao.personalfinancial.core.model.AssessmentInput
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.InvestorProfilePolicy
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.core.model.LoginCredentials
import com.mtirao.personalfinancial.core.model.EquityAiProvider
import com.mtirao.personalfinancial.core.model.Preferences
import com.mtirao.personalfinancial.core.model.Profile
import com.mtirao.personalfinancial.core.model.RegisterInput
import com.mtirao.personalfinancial.core.model.RegisterResult
import com.mtirao.personalfinancial.core.model.User
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.network.BffApi
import com.mtirao.personalfinancial.core.network.WanakaApiClient
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

sealed interface SessionAuthState {
    data object Checking : SessionAuthState
    data object SignedOut : SessionAuthState
    data class SignedIn(val user: User) : SessionAuthState
}

enum class ProfileSaveMode { CREATE, UPDATE }

data class SessionUiState(
    val authState: SessionAuthState = SessionAuthState.Checking,
    val serverUrl: String = "",
    val profile: Profile? = null,
    val profileLoaded: Boolean = false,
    val investorProfile: InvestorProfile? = null,
    val investorProfileLoaded: Boolean = false,
    val investorProfileLoadFailed: Boolean = false,
    val preferences: Preferences = Preferences.DEFAULT,
    val notice: String? = null,
    val isOfflineSession: Boolean = false,
) {
    val user: User?
        get() = (authState as? SessionAuthState.SignedIn)?.user

    val displayName: String
        get() = user?.let { Profile.displayName(profile, it.name) }.orEmpty()

    val investorProfileStanding: InvestorProfileStanding
        get() = InvestorProfilePolicy.standing(
            profile = investorProfile,
            isLoading = !investorProfileLoaded && !investorProfileLoadFailed,
            loadFailed = investorProfileLoadFailed,
        )
}

/**
 * App-wide authenticated session state (mirrors iOS `SessionStore.swift`):
 * - Opens immediately into cached user while validating `/auth/me` in the background.
 * - Treats any `401` on any data call as signed out.
 * - Falls back to offline session mode when unreachable at launch.
 */
class SessionStore(
    val preferencesStore: AppPreferences,
    val cookieVault: EncryptedCookieVault,
    val syncService: SyncService,
) {
    private val _state = MutableStateFlow(SessionUiState(serverUrl = preferencesStore.defaultServerUrl))
    val state: StateFlow<SessionUiState> = _state.asStateFlow()

    @Volatile
    var api: BffApi = createApi(preferencesStore.defaultServerUrl)
        private set

    private fun createApi(url: String): BffApi =
        BffApi(WanakaApiClient(baseUrl = url, cookieJar = cookieVault))

    suspend fun restore() {
        val url = preferencesStore.getServerUrl()
        api = createApi(url)
        val cachedUser = preferencesStore.getCachedUser()
        val cachedCurrency = preferencesStore.getCachedBaseCurrency() ?: Preferences.DEFAULT.baseCurrency

        if (cachedUser != null) {
            _state.update {
                it.copy(
                    serverUrl = url,
                    preferences = Preferences(cachedCurrency),
                    authState = SessionAuthState.SignedIn(cachedUser),
                )
            }
        } else {
            _state.update { it.copy(serverUrl = url, authState = SessionAuthState.Checking) }
        }

        try {
            val current = api.currentUser()
            if (current != null) {
                signedIn(current)
            } else {
                val msg = if (cachedUser == null) null else "Your session has expired. Please sign in again."
                signOutLocally(notice = msg)
            }
        } catch (error: ApiError) {
            if (error.isNetworkFailure && cachedUser != null) {
                _state.update { it.copy(isOfflineSession = true) }
                syncService.signedIn(cachedUser.id, this)
            } else {
                _state.update {
                    it.copy(
                        notice = error.errorDescription,
                        authState = SessionAuthState.SignedOut,
                    )
                }
            }
        } catch (t: Throwable) {
            _state.update {
                it.copy(
                    notice = t.localizedMessage ?: "Unable to connect to server.",
                    authState = SessionAuthState.SignedOut,
                )
            }
        }
    }

    suspend fun login(credentials: LoginCredentials) {
        val user = api.login(credentials)
        resetUserData()
        _state.update { it.copy(notice = null) }
        signedIn(user)
    }

    suspend fun register(input: RegisterInput): RegisterResult {
        val result = api.register(input)
        if (result.signedIn) {
            resetUserData()
            _state.update { it.copy(notice = null) }
            signedIn(result.user)
        }
        return result
    }

    suspend fun resendVerification() {
        run { it.resendVerification() }
    }

    suspend fun changePassword(currentPassword: String, newPassword: String) {
        run { it.changePassword(currentPassword, newPassword) }
        signOutLocally(
            notice = "Password updated and all sessions were signed out. Please sign in with your new password.",
        )
    }

    private suspend fun signedIn(user: User) {
        preferencesStore.setCachedUser(user)
        _state.update {
            it.copy(
                isOfflineSession = false,
                authState = SessionAuthState.SignedIn(user),
            )
        }
        loadUserData()
        syncService.signedIn(user.id, this)
    }

    suspend fun logout() {
        runCatching { api.logout() }
        signOutLocally()
    }

    suspend fun logoutAll() {
        run { it.logoutAll() }
        signOutLocally(notice = "You have been signed out from all devices.")
    }

    suspend fun exportAccountData(): AccountExportPayload =
        run { it.exportAccountData() }

    suspend fun deleteAccount(password: String) {
        run { it.deleteAccount(password) }
        signOutLocally(notice = "Your account and all associated data have been permanently deleted.")
    }

    fun setNotice(message: String?) {
        _state.update { it.copy(notice = message) }
    }

    suspend fun signOutLocally(notice: String? = null) {
        resetUserData()
        preferencesStore.setCachedUser(null)
        _state.value.serverUrl.toHttpUrlOrNull()?.host?.let { cookieVault.clearForHost(it) }
        syncService.signedOut()
        _state.update {
            it.copy(
                isOfflineSession = false,
                notice = notice,
                authState = SessionAuthState.SignedOut,
            )
        }
    }

    /** Executes a backend call; any 401 automatically signs the user out. */
    suspend fun <T> run(operation: suspend (BffApi) -> T): T {
        return try {
            operation(api)
        } catch (error: ApiError) {
            if (error.isUnauthorized) {
                signOutLocally(notice = "Your session has expired. Please sign in again.")
            }
            throw error
        }
    }

    suspend fun setServerUrl(url: String?) {
        if (!BuildConfig.DEBUG) return
        signOutLocally()
        preferencesStore.setServerUrl(url)
        val effective = preferencesStore.getServerUrl()
        api = createApi(effective)
        _state.update { it.copy(serverUrl = effective) }
    }

    suspend fun setBaseCurrency(code: String) {
        val previous = _state.value.preferences
        val next = previous.copy(baseCurrency = code)
        _state.update { it.copy(preferences = next) }
        try {
            val saved = run { it.updatePreferences(next) }
            _state.update { it.copy(preferences = saved) }
            preferencesStore.setCachedBaseCurrency(saved.baseCurrency)
        } catch (t: Throwable) {
            _state.update { it.copy(preferences = previous) }
            throw t
        }
    }

    suspend fun setEquityAi(provider: EquityAiProvider, model: String?) {
        val previous = _state.value.preferences
        val normalizedModel = model?.trim()?.takeIf { it.isNotEmpty() }
        val next = previous.copy(equityAiProvider = provider, equityAiModel = normalizedModel)
        _state.update { it.copy(preferences = next) }
        try {
            val saved = run { it.updatePreferences(next) }
            _state.update { it.copy(preferences = saved) }
        } catch (t: Throwable) {
            _state.update { it.copy(preferences = previous) }
            throw t
        }
    }

    suspend fun refreshProfile(): Profile? {
        val loaded = run { it.profile() }
        _state.update { it.copy(profile = loaded, profileLoaded = true) }
        return loaded
    }

    suspend fun saveProfile(newProfile: Profile, mode: ProfileSaveMode) {
        try {
            when (mode) {
                ProfileSaveMode.CREATE -> run { it.createProfile(newProfile) }
                ProfileSaveMode.UPDATE -> run { it.updateProfile(newProfile) }
            }
            _state.update { it.copy(profile = newProfile, profileLoaded = true) }
        } catch (error: ApiError) {
            if (error.status == 409) {
                runCatching { refreshProfile() }
                throw ApiError(
                    status = 409,
                    code = error.code,
                    message = "You already have a profile. Close this to see it, then edit it.",
                )
            }
            if (error.status == 404 && mode == ProfileSaveMode.UPDATE) {
                runCatching { refreshProfile() }
                throw ApiError(
                    status = 404,
                    code = error.code,
                    message = "Your profile no longer exists. Close this to create it again.",
                )
            }
            val status = error.status
            if (status == null || status >= 500) {
                throw ApiError(
                    status = status,
                    code = error.code,
                    message = "The profile service is unavailable right now. Please try again in a moment.",
                )
            }
            throw error
        }
    }

    suspend fun refreshInvestorProfile(): InvestorProfile? {
        return try {
            val loaded = run { it.investorProfile() }
            _state.update {
                it.copy(
                    investorProfile = loaded,
                    investorProfileLoaded = true,
                    investorProfileLoadFailed = false,
                )
            }
            loaded
        } catch (t: Throwable) {
            _state.update { it.copy(investorProfileLoadFailed = true) }
            throw t
        }
    }

    suspend fun assessInvestorProfile(input: AssessmentInput): InvestorProfile {
        return try {
            val saved = run { it.assessInvestorProfile(input) }
            _state.update {
                it.copy(
                    investorProfile = saved,
                    investorProfileLoaded = true,
                    investorProfileLoadFailed = false,
                )
            }
            saved
        } catch (error: ApiError) {
            val status = error.status
            if (status == null || status >= 500) {
                throw ApiError(
                    status = status,
                    code = error.code,
                    message = "The assessment couldn’t be saved right now. Please try again in a moment.",
                )
            }
            throw error
        }
    }

    private suspend fun loadUserData() = coroutineScope {
        val prefsDeferred = async { runCatching { this@SessionStore.run { it.preferences() } }.getOrNull() }
        val profileDeferred = async { runCatching { this@SessionStore.run { it.profile() } } }
        val investorDeferred = async { runCatching { this@SessionStore.run { it.investorProfile() } } }

        val loadedPrefs = prefsDeferred.await()
        val profileRes = profileDeferred.await()
        val investorRes = investorDeferred.await()

        if (_state.value.user == null) return@coroutineScope

        if (loadedPrefs != null) {
            preferencesStore.setCachedBaseCurrency(loadedPrefs.baseCurrency)
        }

        _state.update { current ->
            var next = current
            if (loadedPrefs != null) next = next.copy(preferences = loadedPrefs)
            profileRes.onSuccess { p -> next = next.copy(profile = p, profileLoaded = true) }
            investorRes
                .onSuccess { inv ->
                    next = next.copy(
                        investorProfile = inv,
                        investorProfileLoaded = true,
                        investorProfileLoadFailed = false,
                    )
                }
                .onFailure {
                    next = next.copy(investorProfileLoadFailed = true)
                }
            next
        }
    }

    private fun resetUserData() {
        _state.update {
            it.copy(
                profile = null,
                profileLoaded = false,
                investorProfile = null,
                investorProfileLoaded = false,
                investorProfileLoadFailed = false,
                preferences = Preferences.DEFAULT,
            )
        }
    }
}
