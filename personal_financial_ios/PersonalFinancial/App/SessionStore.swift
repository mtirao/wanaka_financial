import Foundation
import Observation
import PersonalFinancialKit

/// Who is signed in, plus the per-user data every screen needs (profile name,
/// base currency). The session itself is the BFF's httpOnly cookie, kept by
/// `HTTPCookieStorage.shared` across launches; `restore()` asks the BFF who we are.
@MainActor @Observable
final class SessionStore {
    enum State: Equatable {
        case checking
        case signedOut
        case signedIn(User)
    }

    private(set) var state: State = .checking
    private(set) var api: BFFAPI
    private(set) var serverURL: URL
    private(set) var profile: Profile?
    private(set) var profileLoaded = false
    private(set) var investorProfile: InvestorProfile?
    private(set) var investorProfileLoaded = false
    private(set) var investorProfileLoadFailed = false
    private(set) var preferences: Preferences = .default
    /// Shown on the login screen when the previous session ended on its own.
    var notice: String?
    /// Opened from the cached user because the BFF couldn't be reached at launch;
    /// expenses are saved offline until a call gets through.
    private(set) var isOfflineSession = false

    enum ProfileSaveMode { case create, update }

    init() {
        let url = AppConfig.serverURL
        serverURL = url
        api = BFFAPI(client: APIClient(baseURL: url))
        SessionCookieVault.restore(for: url)
    }

    var user: User? {
        if case .signedIn(let user) = state { return user }
        return nil
    }

    /// Profile name when there is one, else the name used to sign in.
    var displayName: String {
        guard let user else { return "" }
        return Profile.displayName(profile: profile, fallback: user.name)
    }

    var investorProfileStanding: InvestorProfileStanding {
        InvestorProfilePolicy.standing(
            of: investorProfile,
            isLoading: !investorProfileLoaded && !investorProfileLoadFailed,
            loadFailed: investorProfileLoadFailed
        )
    }

    // MARK: - Session

    /// At launch. With a previous user the app opens on their expenses right away
    /// (logging an expense shouldn't wait for the network) and the BFF session is
    /// checked in the background: gone → login, unreachable → offline mode.
    func restore() async {
        if let cached = SessionCache.user {
            preferences = Preferences(baseCurrency: SessionCache.baseCurrency ?? Preferences.default.baseCurrency)
            state = .signedIn(cached)
        } else {
            state = .checking
        }
        do {
            if let user = try await api.currentUser() {
                await signedIn(user)
            } else {
                signOutLocally(notice: SessionCache.user == nil ? nil : "Your session has expired. Please sign in again.")
            }
        } catch let error as APIError where error.isNetworkFailure && SessionCache.user != nil {
            // No connection at launch: stay with the last user so expenses can still be logged.
            isOfflineSession = true
            await SyncService.shared.signedIn(userId: SessionCache.user!.id, session: self)
        } catch {
            notice = (error as? APIError)?.errorDescription ?? error.localizedDescription
            state = .signedOut
        }
    }

    func login(_ credentials: LoginCredentials) async throws {
        let user = try await api.login(credentials)
        resetUserData()
        notice = nil
        await signedIn(user)
    }

    @discardableResult
    func register(_ input: RegisterInput) async throws -> RegisterResult {
        let result = try await api.register(input)
        if result.signedIn {
            resetUserData()
            notice = nil
            await signedIn(result.user)
        }
        return result
    }

    func resendVerification() async throws {
        try await run { try await $0.resendVerification() }
    }

    func changePassword(currentPassword: String, newPassword: String) async throws {
        try await run { try await $0.changePassword(currentPassword: currentPassword, newPassword: newPassword) }
        signOutLocally(notice: "Password updated and all sessions were signed out. Please sign in with your new password.")
    }

    private func signedIn(_ user: User) async {
        isOfflineSession = false
        SessionCache.user = user
        SessionCookieVault.save(for: serverURL)
        state = .signedIn(user)
        await loadUserData()
        await SyncService.shared.signedIn(userId: user.id, session: self)
    }

    func logout() async {
        try? await api.logout()
        signOutLocally()
    }

    func logoutAll() async throws {
        try await run { try await $0.logoutAll() }
        signOutLocally(notice: "You have been signed out from all devices.")
    }

    func exportAccountData() async throws -> AccountExportFile {
        try await run { try await $0.exportAccountData() }
    }

    func legalPageURL(path: String) -> URL? {
        guard var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        components.path = normalized
        components.query = nil
        components.fragment = nil
        return components.url
    }

    func deleteAccount(password: String) async throws {
        try await run { try await $0.deleteAccount(password: password) }
        signOutLocally(notice: "Your account and all associated data have been permanently deleted.")
    }

    /// Forget the user (a 401 from any call means the BFF session is gone).
    func signOutLocally(notice: String? = nil) {
        resetUserData()
        isOfflineSession = false
        SessionCache.user = nil
        SessionCookieVault.clear(for: serverURL)
        SyncService.shared.signedOut()
        self.notice = notice
        state = .signedOut
    }

    /// Runs a BFF call; a 401 signs the user out, like the React app's interceptor.
    func run<T: Sendable>(_ operation: @Sendable (BFFAPI) async throws -> T) async throws -> T {
        do {
            return try await operation(api)
        } catch let error as APIError where error.isUnauthorized {
            signOutLocally(notice: "Your session has expired. Please sign in again.")
            throw error
        }
    }

    #if DEBUG
    // MARK: - Server

    func setServerURL(_ url: URL?) {
        signOutLocally()
        AppConfig.setServerURL(url)
        serverURL = AppConfig.serverURL
        api = BFFAPI(client: APIClient(baseURL: serverURL))
    }
    #endif

    // MARK: - Per-user data

    func setBaseCurrency(_ code: String) async throws {
        let previous = preferences
        let next = Preferences(
            baseCurrency: code,
            equityAiProvider: previous.equityAiProvider,
            equityAiModel: previous.equityAiModel
        )
        preferences = next               // optimistic, like the web app
        do {
            preferences = try await run { try await $0.updatePreferences(next) }
            SessionCache.baseCurrency = preferences.baseCurrency
        } catch {
            preferences = previous
            throw error
        }
    }

    func setEquityAI(provider: EquityAIProvider, model: String?) async throws {
        let previous = preferences
        let next = Preferences(
            baseCurrency: previous.baseCurrency,
            equityAiProvider: provider,
            equityAiModel: model
        )
        preferences = next
        do {
            preferences = try await run { try await $0.updatePreferences(next) }
        } catch {
            preferences = previous
            throw error
        }
    }

    @discardableResult
    func refreshProfile() async throws -> Profile? {
        let loaded = try await run { try await $0.profile() }
        profile = loaded
        profileLoaded = true
        return loaded
    }

    func saveProfile(_ newProfile: Profile, mode: ProfileSaveMode) async throws {
        do {
            switch mode {
            case .create:
                try await run { try await $0.createProfile(newProfile) }
            case .update:
                try await run { try await $0.updateProfile(newProfile) }
            }
            profile = newProfile
            profileLoaded = true
        } catch let error as APIError {
            if error.status == 409 {
                _ = try? await refreshProfile()
                throw APIError(status: 409, code: error.code, message: "You already have a profile. Close this to see it, then edit it.")
            }
            if error.status == 404 && mode == .update {
                _ = try? await refreshProfile()
                throw APIError(status: 404, code: error.code, message: "Your profile no longer exists. Close this to create it again.")
            }
            if error.status == nil || (error.status ?? 0) >= 500 {
                throw APIError(status: error.status, code: error.code, message: "The profile service is unavailable right now. Please try again in a moment.")
            }
            throw error
        }
    }

    @discardableResult
    func refreshInvestorProfile() async throws -> InvestorProfile? {
        do {
            let loaded = try await run { try await $0.investorProfile() }
            investorProfile = loaded
            investorProfileLoaded = true
            investorProfileLoadFailed = false
            return loaded
        } catch {
            investorProfileLoadFailed = true
            throw error
        }
    }

    @discardableResult
    func assessInvestorProfile(_ input: AssessmentInput) async throws -> InvestorProfile {
        do {
            let saved = try await run { try await $0.assessInvestorProfile(input) }
            investorProfile = saved
            investorProfileLoaded = true
            investorProfileLoadFailed = false
            return saved
        } catch let error as APIError where error.status == nil || (error.status ?? 0) >= 500 {
            throw APIError(status: error.status, code: error.code, message: "The assessment couldn’t be saved right now. Please try again in a moment.")
        }
    }

    private func loadUserData() async {
        async let prefs = try? run { try await $0.preferences() }
        async let loadedProfileResult: Result<Profile?, Error> = {
            do { return .success(try await run { try await $0.profile() }) }
            catch { return .failure(error) }
        }()
        async let loadedInvestorResult: Result<InvestorProfile?, Error> = {
            do { return .success(try await run { try await $0.investorProfile() }) }
            catch { return .failure(error) }
        }()

        let (loadedPrefs, profileRes, investorRes) = await (prefs, loadedProfileResult, loadedInvestorResult)
        guard user != nil else { return }                            // signed out meanwhile
        if let loadedPrefs {
            preferences = loadedPrefs
            SessionCache.baseCurrency = loadedPrefs.baseCurrency
        }
        if case .success(let loadedProfile) = profileRes {
            self.profile = loadedProfile
            self.profileLoaded = true
        }
        switch investorRes {
        case .success(let loadedInvestor):
            self.investorProfile = loadedInvestor
            self.investorProfileLoaded = true
            self.investorProfileLoadFailed = false
        case .failure:
            self.investorProfileLoadFailed = true
        }
    }

    private func resetUserData() {
        profile = nil
        profileLoaded = false
        investorProfile = nil
        investorProfileLoaded = false
        investorProfileLoadFailed = false
        preferences = .default
    }
}
