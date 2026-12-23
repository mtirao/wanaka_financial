import SwiftUI
import PersonalFinancialKit

struct ChangePasswordSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetIntroHeader(
                        symbol: "key.fill",
                        description: "Changing your password will immediately sign out all active sessions across your devices."
                    )

                    if let error {
                        ErrorBanner(message: error)
                    }

                    VStack(spacing: 16) {
                        SheetField("Current password") {
                            SecureField("Current password", text: $currentPassword)
                                .textFieldStyle(.plain)
                                .textContentType(.password)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }

                        SheetField("New password") {
                            SecureField("At least 8 characters", text: $newPassword)
                                .textFieldStyle(.plain)
                                .textContentType(.newPassword)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }

                        SheetField("Confirm new password") {
                            SecureField("Repeat new password", text: $confirmPassword)
                                .textFieldStyle(.plain)
                                .textContentType(.newPassword)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Change password")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: "Update password",
                    savingTitle: "Updating…",
                    isSaving: isSaving,
                    action: submit
                )
            }
            .interactiveDismissDisabled(isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 460, idealHeight: 500)
        #endif
    }

    private func submit() {
        error = nil
        guard !currentPassword.isEmpty else { error = "Enter your current password."; return }
        guard newPassword.count >= 8, newPassword.count <= 128 else { error = "New password must be between 8 and 128 characters."; return }
        guard newPassword != currentPassword else { error = "New password must be different from your current password."; return }
        guard newPassword == confirmPassword else { error = "Passwords do not match."; return }

        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await session.changePassword(currentPassword: currentPassword, newPassword: newPassword)
                dismiss()
            } catch {
                self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
