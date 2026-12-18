import SwiftUI
import PersonalFinancialKit

struct ProfileView: View {
    @Environment(SessionStore.self) private var session

    @State private var isLoading = false
    @State private var loadError: String?
    @State private var editing = false
    @State private var currencyError: String?
    @State private var changingPassword = false
    @State private var confirmingLogoutAll = false
    @State private var deletingAccount = false
    @State private var resendingVerification = false
    @State private var securityBanner: String?
    @State private var securityError: String?

    var body: some View {
        List {
            Section {
                Text("Personal details linked to your account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            if isLoading && !session.profileLoaded {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            } else if let loadError, !session.profileLoaded {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Try again") { Task { await refresh() } }
                }
            } else if let profile = session.profile {
                summarySection(profile)
                contactDetailsSection(profile)
            } else {
                Section {
                    ContentUnavailableView {
                        Label("No profile yet", systemImage: "person.crop.circle")
                    } description: {
                        Text("Add your name and contact details so they show up across the app.")
                    } actions: {
                        Button {
                            editing = true
                        } label: {
                            Label("Create profile", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brand)
                    }
                    .listRowBackground(Color.clear)
                }
            }

            if let user = session.user {
                Section("Account") {
                    detailRow(icon: "person", label: "Signed in as", value: user.email.isEmpty ? user.name : user.email)
                    detailRow(icon: "person.text.rectangle", label: "User ID", value: user.id, monospaced: true)
                    HStack(spacing: 12) {
                        Image(systemName: user.emailVerified ? "checkmark.seal.fill" : "exclamationmark.shield")
                            .font(.subheadline)
                            .foregroundStyle(user.emailVerified ? Color.brand : Color.orange)
                            .frame(width: 28, height: 28)
                            .background((user.emailVerified ? Color.brand : Color.orange).opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Email verification")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(user.emailVerified ? "Verified" : "Not verified")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    if !user.emailVerified {
                        Button {
                            resendVerification()
                        } label: {
                            if resendingVerification {
                                HStack(spacing: 8) { ProgressView(); Text("Sending verification email…") }
                            } else {
                                Label("Resend verification email", systemImage: "envelope.arrow.triangle.branch")
                            }
                        }
                        .disabled(resendingVerification)
                    }
                    Picker("Base currency", selection: currencyBinding) {
                        ForEach(supportedCurrencies, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("Security") {
                    if let securityBanner {
                        Label(securityBanner, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color.brand)
                    }
                    if let securityError {
                        Label(securityError, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                    Button("Change password", systemImage: "key") {
                        changingPassword = true
                    }
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right") {
                        Task { await session.logout() }
                    }
                    Button("Sign out everywhere", systemImage: "iphone.and.arrow.forward", role: .destructive) {
                        confirmingLogoutAll = true
                    }
                }

                Section {
                    Button("Delete account", systemImage: "trash", role: .destructive) {
                        deletingAccount = true
                    }
                } header: {
                    Text("Danger Zone")
                } footer: {
                    Text("Permanently erases your account and all financial data across devices.")
                }
            }
        }
        .insetGroupedList()
        .navigationTitle("Your profile")
        .toolbar {
            if session.profile != nil {
                ToolbarItem(placement: .trailingAction) {
                    Button {
                        editing = true
                    } label: {
                        Label("Edit profile", systemImage: "pencil")
                    }
                }
            }
        }
        .refreshable { await refresh() }
        .task {
            if !session.profileLoaded {
                await refresh()
            }
        }
        .sheet(isPresented: $editing) {
            ProfileEditorSheet(
                profile: session.profile,
                initialEmail: session.user?.email ?? ""
            )
        }
        .sheet(isPresented: $changingPassword) {
            ChangePasswordSheet()
        }
        .sheet(isPresented: $deletingAccount) {
            DeleteAccountSheet()
        }
        .confirmationDialog("Sign out everywhere?", isPresented: $confirmingLogoutAll, titleVisibility: .visible) {
            Button("Sign out all devices", role: .destructive) {
                Task {
                    securityError = nil
                    do {
                        try await session.logoutAll()
                    } catch {
                        securityError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This signs you out on every phone, tablet, computer, and browser where you are currently signed in.")
        }
        .alert("Couldn’t change the currency", isPresented: Binding(
            get: { currencyError != nil },
            set: { if !$0 { currencyError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(currencyError ?? "")
        }
    }

    private func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await session.refreshProfile()
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func summarySection(_ profile: Profile) -> some View {
        let name = Profile.displayName(profile: profile, fallback: "Unnamed")
        let location = [profile.address, profile.city].filter { !$0.isEmpty }.joined(separator: ", ")
        return Section {
            HStack(spacing: 14) {
                Text(Profile.initials(of: name))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.brandGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.title3.weight(.semibold))
                    if !profile.email.isEmpty {
                        Text(profile.email)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !location.isEmpty {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func contactDetailsSection(_ profile: Profile) -> some View {
        Section("Contact details") {
            detailRow(icon: "envelope", label: "Email", value: profile.email)
            detailRow(icon: "iphone", label: "Mobile", value: profile.cellphone)
            detailRow(icon: "phone", label: "Phone", value: profile.phone)
            detailRow(icon: "person", label: "Gender", value: profile.gender)
            detailRow(icon: "house", label: "Address", value: profile.address)
            detailRow(icon: "building.2", label: "City", value: profile.city)
        }
    }

    private func detailRow(icon: String, label: String, value: String, monospaced: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if value.isEmpty {
                    Text("Not set")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                } else {
                    Text(value)
                        .font(monospaced ? .caption.monospaced() : .subheadline.weight(.medium))
                }
            }
        }
    }

    private func resendVerification() {
        resendingVerification = true
        securityError = nil
        securityBanner = nil
        Task {
            defer { resendingVerification = false }
            do {
                try await session.resendVerification()
                securityBanner = "Verification email sent. Check your inbox."
            } catch {
                securityError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private var currencyBinding: Binding<String> {
        Binding(
            get: { session.preferences.baseCurrency },
            set: { code in
                Task {
                    do { try await session.setBaseCurrency(code) } catch {
                        currencyError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        )
    }
}
