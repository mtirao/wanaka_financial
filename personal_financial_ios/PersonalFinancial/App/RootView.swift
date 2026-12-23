import PersonalFinancialKit
import SwiftUI

private struct SharedTokenTarget: Identifiable {
    let id: String
}

/// Login or the app, depending on the BFF session (checked at launch).
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @State private var splashHoldElapsed = false
    @State private var sharedListTarget: SharedTokenTarget?

    private var showSplash: Bool {
        session.state == .checking || !splashHoldElapsed
    }

    var body: some View {
        ZStack {
            Group {
                switch session.state {
                case .checking:
                    Color.clear
                case .signedOut:
                    LoginView()
                        .transition(.opacity)
                case .signedIn(let user):
                    // .id: a new user gets fresh models (no previous user's data).
                    MainShellView(session: session)
                        .id(user.id)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: session.state)

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeOut(duration: 0.3), value: showSplash)
        .onOpenURL { url in
            if let token = SharedShoppingLinkParser.extractToken(from: url) {
                sharedListTarget = SharedTokenTarget(id: token)
            }
        }
        .sheet(item: $sharedListTarget) { target in
            SharedShoppingListSheet(token: target.id)
        }
        .task { await session.restore() }
        .task {
            if QuickActionCenter.shared.pending == nil {
                try? await Task.sleep(for: .milliseconds(900))
            }
            splashHoldElapsed = true
        }
    }
}
