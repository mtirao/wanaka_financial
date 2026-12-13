import SwiftUI

/// Login or the app, depending on the BFF session (checked at launch).
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @State private var splashHoldElapsed = false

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
        .task { await session.restore() }
        .task {
            if QuickActionCenter.shared.pending == nil {
                try? await Task.sleep(for: .milliseconds(900))
            }
            splashHoldElapsed = true
        }
    }
}
