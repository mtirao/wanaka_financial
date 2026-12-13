import SwiftUI

@main
struct PersonalFinancialApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate   // Home Screen quick actions
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: SessionStore

    init() {
        #if DEBUG
        // UI tests start signed out with default quick-entry choices.
        if ProcessInfo.processInfo.arguments.contains("-PFResetState") {
            HTTPCookieStorage.shared.cookies?.forEach(HTTPCookieStorage.shared.deleteCookie)
            ["lastCategory", "lastCurrency", "cachedUser", "cachedBaseCurrency"].forEach(UserDefaults.standard.removeObject(forKey:))
            SessionCookieVault.clearAll()
            try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "outbox.json"))
        }
        #endif
        _session = State(initialValue: SessionStore())
    }

    /// DEBUG `-PFForceDark` (screenshots; the headless simulator ignores `simctl ui appearance`).
    private static var forcedColorScheme: ColorScheme? {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-PFForceDark") ? .dark : nil
        #else
        nil
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .tint(.brand)
                .preferredColorScheme(Self.forcedColorScheme)
                #if os(macOS)
                .frame(minWidth: 960, minHeight: 640)
                #endif
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await SyncService.shared.syncNow() } }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1120, height: 760)
        #endif
        .commands {
            // File ▸ New Expense (⌘N) on the Mac, and on iPad with a keyboard.
            CommandGroup(replacing: .newItem) {
                Button("New Expense") { QuickActionCenter.shared.pending = .addExpense }
                    .keyboardShortcut("n")
            }
        }
    }
}
