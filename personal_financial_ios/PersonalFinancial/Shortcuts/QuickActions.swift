import Observation
#if os(iOS)
import UIKit
#endif

/// Requests coming from outside the UI (Home Screen quick action, App Intents, the
/// New Expense menu command)
/// that the visible screen should act on.
@MainActor @Observable
final class QuickActionCenter {
    static let shared = QuickActionCenter()

    enum Action: String { case addExpense }

    /// Consumed by ExpensesView (also after signing in, if it arrived while signed out).
    var pending: Action?

    static let addExpenseShortcutType = "com.mtirao.PersonalFinancial.addExpense"

    #if os(iOS)
    func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type == Self.addExpenseShortcutType else { return false }
        pending = .addExpense
        return true
    }
    #endif
}

#if os(iOS)

/// Home Screen quick actions arrive through UIKit: at launch in the scene's
/// connection options, while running in the scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { _ = QuickActionCenter.shared.handle(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem) async -> Bool {
        QuickActionCenter.shared.handle(shortcutItem)
    }
}
#endif
