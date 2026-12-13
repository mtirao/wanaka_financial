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

    var body: some View {
        NavigationStack {
            Form {
                if mode == .create {
                    Section {
                        Text("Add your name and contact details. Only your name is required.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if let serverError {
                    Section {
                        ErrorBanner(message: serverError)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section("Name") {
                    validatedField("First name", text: $draft.firstname, error: errors[.firstname])
                        .textContentType(.givenName)
                    validatedField("Last name", text: $draft.lastname, error: errors[.lastname])
                        .textContentType(.familyName)
                }

                Section("Contact") {
                    validatedField("Email", text: $draft.email, prompt: "you@example.com", error: errors[.email])
                        .keyboard(.email)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                    validatedField("Mobile", text: $draft.cellphone, prompt: "+1 555 0100", error: errors[.cellphone])
                        .textContentType(.telephoneNumber)
                    validatedField("Phone", text: $draft.phone, error: errors[.phone])
                        .textContentType(.telephoneNumber)
                }

                Section("Details") {
                    Picker("Gender", selection: $draft.gender) {
                        Text("Not set").tag("")
                        ForEach(genderOptions, id: \.self) { Text($0).tag($0) }
                    }
                    validatedField("Address", text: $draft.address, error: errors[.address])
                        .textContentType(.fullStreetAddress)
                    validatedField("City", text: $draft.city, error: errors[.city])
                        .textContentType(.addressCity)
                }
            }
            .navigationTitle(mode == .create ? "Create your profile" : "Edit profile")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : (mode == .create ? "Create profile" : "Save changes")) {
                        save()
                    }
                    .disabled(isSaving)
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func validatedField(
        _ title: String,
        text: Binding<String>,
        prompt: String? = nil,
        error: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: text, prompt: prompt.map(Text.init))
            if let error {
                Text(error).font(.caption.weight(.medium)).foregroundStyle(.red)
            }
        }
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
