import SwiftUI
import UniformTypeIdentifiers
import PersonalFinancialKit

struct ProfileView: View {
    @Environment(SessionStore.self) private var session

    @State private var isLoading = false
    @State private var loadError: String?
    @State private var editing = false
    @State private var currencyError: String?
    @State private var isSavingAI = false
    @State private var aiError: String?
    @State private var changingPassword = false
    @State private var confirmingLogoutAll = false
    @State private var deletingAccount = false
    @State private var resendingVerification = false
    @State private var securityBanner: String?
    @State private var securityError: String?
    @State private var isExportingData = false
    @State private var exportDocument: JSONExportDocument?
    @State private var exportFilename = "wanaka-account-export.json"
    @State private var showingFileExporter = false
    @State private var exportNotice: String?
    @State private var exportError: String?
    @State private var activeLegalDocument: LegalDocumentKind?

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

                Section {
                    Picker("Provider", selection: aiProviderBinding) {
                        ForEach(EquityAIProvider.allCases) { provider in
                            Text(provider.label).tag(provider)
                        }
                    }
                    .disabled(isSavingAI)

                    Picker("Model", selection: aiModelBinding) {
                        Text("Server default (\(session.preferences.equityAiProvider.defaultModel))").tag("")
                        ForEach(session.preferences.equityAiProvider.availableModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .disabled(isSavingAI)

                    if isSavingAI {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Saving AI engine…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Equity AI narrative")
                } footer: {
                    Text("\(session.preferences.equityAiProvider.detail) Changes apply immediately in Equity Insights.")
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
                    if let exportNotice {
                        Label(exportNotice, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color.brand)
                    }
                    if let exportError {
                        Label(exportError, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                    Button {
                        startExport()
                    } label: {
                        if isExportingData {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Preparing export…")
                            }
                        } else {
                            Label("Export my data (JSON)", systemImage: "square.and.arrow.up")
                        }
                    }
                    .disabled(isExportingData)
                    Button("Privacy Policy", systemImage: "checkmark.shield") {
                        activeLegalDocument = .privacyPolicy
                    }
                    Button("Terms of Service", systemImage: "doc.text") {
                        activeLegalDocument = .termsOfService
                    }
                } header: {
                    Text("Data & privacy")
                } footer: {
                    Text("Download a portable JSON archive of your profile, holdings, valuations, expenses, shopping lists, and nudges.")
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
        .sheet(item: $activeLegalDocument) { kind in
            LegalDocumentSheet(kind: kind)
        }
        .fileExporter(
            isPresented: $showingFileExporter,
            document: exportDocument ?? JSONExportDocument(),
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                exportError = nil
                exportNotice = "Exported \(exportFilename)."
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    exportNotice = nil
                    exportError = error.localizedDescription
                }
            }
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
        .alert("Couldn’t update AI engine", isPresented: Binding(
            get: { aiError != nil },
            set: { if !$0 { aiError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(aiError ?? "")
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

    private func startExport() {
        isExportingData = true
        exportNotice = nil
        exportError = nil
        Task {
            defer { isExportingData = false }
            do {
                let archive = try await session.exportAccountData()
                exportDocument = JSONExportDocument(data: archive.data)
                exportFilename = archive.filename
                showingFileExporter = true
            } catch {
                exportError = (error as? APIError)?.errorDescription ?? error.localizedDescription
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

    private var aiProviderBinding: Binding<EquityAIProvider> {
        Binding(
            get: { session.preferences.equityAiProvider },
            set: { provider in
                guard provider != session.preferences.equityAiProvider else { return }
                isSavingAI = true
                Task {
                    defer { isSavingAI = false }
                    do {
                        try await session.setEquityAI(provider: provider, model: nil)
                    } catch {
                        aiError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        )
    }

    private var aiModelBinding: Binding<String> {
        Binding(
            get: { session.preferences.equityAiModel ?? "" },
            set: { raw in
                let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                let nextModel = normalized.isEmpty ? nil : normalized
                guard nextModel != session.preferences.equityAiModel else { return }
                isSavingAI = true
                Task {
                    defer { isSavingAI = false }
                    do {
                        try await session.setEquityAI(provider: session.preferences.equityAiProvider, model: nextModel)
                    } catch {
                        aiError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    }
                }
            }
        )
    }
}
