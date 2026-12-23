import SwiftUI
import PersonalFinancialKit

struct ProfileEditorSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let profile: Profile?
    @State private var draft: ProfileDraft
    @State private var errors: [ProfileDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false

    init(profile: Profile?, initialEmail: String = "") {
        self.profile = profile
        _draft = State(initialValue: ProfileDraft(profile: profile, initialEmail: initialEmail))
    }

    private var mode: SessionStore.ProfileSaveMode {
        profile == nil ? .create : .update
    }

    private var genderOptions: [String] {
        if !draft.gender.isEmpty && !supportedGenders.contains(draft.gender) {
            return supportedGenders + [draft.gender]
        }
        return supportedGenders
    }

    private var liveFullName: String {
        let joined = [draft.firstname, draft.lastname]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return joined.isEmpty ? "Your Profile" : joined
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if mode == .create {
                        SheetIntroHeader(
                            symbol: "person.crop.circle.badge.plus",
                            description: "Add your name and contact details. Only your first and last name are required."
                        )
                    } else {
                        SheetIdentityCard(
                            symbol: "person.crop.circle.fill",
                            title: liveFullName,
                            subtitle: draft.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "Personal details & contact info"
                                : draft.email
                        )
                    }

                    if let serverError {
                        ErrorBanner(message: serverError)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        SheetField("First name", error: errors[.firstname]) {
                            TextField("", text: $draft.firstname, prompt: Text("First name"))
                                .textFieldStyle(.plain)
                                .textContentType(.givenName)
                        }
                        .onChange(of: draft.firstname) { _, _ in errors[.firstname] = nil }

                        SheetField("Last name", error: errors[.lastname]) {
                            TextField("", text: $draft.lastname, prompt: Text("Last name"))
                                .textFieldStyle(.plain)
                                .textContentType(.familyName)
                        }
                        .onChange(of: draft.lastname) { _, _ in errors[.lastname] = nil }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Contact")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        SheetField("Email", trailing: "Optional", error: errors[.email]) {
                            TextField("", text: $draft.email, prompt: Text("you@example.com"))
                                .textFieldStyle(.plain)
                                .keyboard(.email)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                                .textContentType(.emailAddress)
                        }
                        .onChange(of: draft.email) { _, _ in errors[.email] = nil }

                        SheetField("Mobile", trailing: "Optional", error: errors[.cellphone]) {
                            TextField("", text: $draft.cellphone, prompt: Text("+1 555 0100"))
                                .textFieldStyle(.plain)
                                .textContentType(.telephoneNumber)
                        }
                        .onChange(of: draft.cellphone) { _, _ in errors[.cellphone] = nil }

                        SheetField("Phone", trailing: "Optional", error: errors[.phone]) {
                            TextField("", text: $draft.phone, prompt: Text("Home or work phone"))
                                .textFieldStyle(.plain)
                                .textContentType(.telephoneNumber)
                        }
                        .onChange(of: draft.phone) { _, _ in errors[.phone] = nil }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Details")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        SheetField("Gender", trailing: "Optional") {
                            Menu {
                                Picker("Gender", selection: $draft.gender) {
                                    Text("Not set").tag("")
                                    ForEach(genderOptions, id: \.self) { Text($0).tag($0) }
                                }
                            } label: {
                                HStack {
                                    Text(draft.gender.isEmpty ? "Not set" : draft.gender)
                                        .foregroundStyle(draft.gender.isEmpty ? .secondary : .primary)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        SheetField("Address", trailing: "Optional", error: errors[.address]) {
                            TextField("", text: $draft.address, prompt: Text("Street address"))
                                .textFieldStyle(.plain)
                                .textContentType(.fullStreetAddress)
                        }
                        .onChange(of: draft.address) { _, _ in errors[.address] = nil }

                        SheetField("City", trailing: "Optional", error: errors[.city]) {
                            TextField("", text: $draft.city, prompt: Text("City"))
                                .textFieldStyle(.plain)
                                .textContentType(.addressCity)
                        }
                        .onChange(of: draft.city) { _, _ in errors[.city] = nil }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode == .create ? "Create your profile" : "Edit profile")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(mode == .create ? "Create" : "Save", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: mode == .create ? "Create profile" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving,
                    action: save
                )
            }
            .interactiveDismissDisabled(isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 620)
        #endif
    }

    private func save() {
        guard !isSaving else { return }
        switch draft.validate() {
        case .failure(let validation):
            errors = validation.fields
        case .success(let validProfile):
            errors = [:]
            serverError = nil
            isSaving = true
            Task {
                defer { isSaving = false }
                do {
                    try await session.saveProfile(validProfile, mode: mode)
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}
