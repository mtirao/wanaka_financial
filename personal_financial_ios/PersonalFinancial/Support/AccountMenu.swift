import SwiftUI
import PersonalFinancialKit

/// Account menu: user display name, link to Profile, base currency ("Show in"), sign out.
struct AccountMenu: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showingProfileSheet = false
    @State private var error: String?

    private var usesSidebar: Bool {
        #if os(macOS)
        return true
        #else
        return horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        Menu {
            Section(session.displayName) {
                Button("Your profile", systemImage: "person.crop.circle") {
                    if usesSidebar {
                        coordinator.navigate(to: .profile)
                    } else {
                        showingProfileSheet = true
                    }
                }
                Picker("Show in", selection: currencyBinding) {
                    ForEach(supportedCurrencies, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                Task { await session.logout() }
            }
        } label: {
            Text(initials)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(.brandGradient, in: Circle())
        }
        .accessibilityLabel("Account: \(session.displayName)")
        .accessibilityIdentifier("account.menu")
        .sheet(isPresented: $showingProfileSheet) {
            NavigationStack {
                ProfileView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showingProfileSheet = false }
                        }
                    }
            }
        }
        .alert("Couldn’t change the currency", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private var initials: String {
        let computed = Profile.initials(of: session.displayName)
        return computed.isEmpty ? "?" : computed
    }

    private var currencyBinding: Binding<String> {
        Binding(
            get: { session.preferences.baseCurrency },
            set: { code in
                Task {
                    do { try await session.setBaseCurrency(code) } catch {
                        self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        )
    }
}
