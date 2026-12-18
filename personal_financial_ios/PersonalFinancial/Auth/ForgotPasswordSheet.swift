import SwiftUI
import PersonalFinancialKit

/// Two-mode password reset sheet: request a reset email, or enter a single-use token + new password.
struct ForgotPasswordSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    enum Step: String, CaseIterable, Identifiable {
        case request = "Send link"
        case reset = "Enter token"
        var id: String { rawValue }
    }

    @State private var step: Step = .request
    @State private var email = ""
    @State private var token = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var error: String?
    @State private var successMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Mode", selection: $step) {
                        ForEach(Step.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: step) {
                        error = nil
                        successMessage = nil
                    }

                    if let error {
                        ErrorBanner(message: error)
                    }

                    if let successMessage {
                        Label(successMessage, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color.brand)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if step == .request {
                        Text("Enter your email address and we’ll send a single-use password reset link valid for 1 hour.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        field("Email address") {
                            TextField("you@example.com", text: $email)
                                .textContentType(.emailAddress)
                                .keyboard(.email)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }
                    } else {
                        Text("Paste the single-use token from your reset email and choose a new password. All existing sessions will be signed out.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        field("Reset token") {
                            TextField("Paste token", text: $token)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }

                        field("New password") {
                            SecureField("At least 8 characters", text: $newPassword)
                                .textContentType(.newPassword)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }

                        field("Confirm new password") {
                            SecureField("Repeat new password", text: $confirmPassword)
                                .textContentType(.newPassword)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Reset password")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    Button(action: submit) {
                        if isSubmitting {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text(step == .request ? "Sending…" : "Updating…")
                            }
                        } else {
                            Text(step == .request ? "Send reset email" : "Update password")
                        }
                    }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(isSubmitting)
                    .padding(16)
                }
                .background(.bar)
            }
            .interactiveDismissDisabled(isSubmitting)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 460, idealHeight: 520)
        #endif
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium))
            content()
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func submit() {
        error = nil
        successMessage = nil
        if step == .request {
            let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.contains("@"), trimmed.contains(".") else {
                error = "Enter a valid email address."
                return
            }
            isSubmitting = true
            Task {
                defer { isSubmitting = false }
                do {
                    try await session.api.forgotPassword(email: trimmed)
                    successMessage = "If an account exists for \(trimmed), a reset email has been sent. Switch to “Enter token” once you have it."
                } catch {
                    self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        } else {
            let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedToken.isEmpty else { error = "Paste the reset token from your email."; return }
            guard newPassword.count >= 8, newPassword.count <= 128 else { error = "Password must be between 8 and 128 characters."; return }
            guard newPassword == confirmPassword else { error = "Passwords do not match."; return }
            isSubmitting = true
            Task {
                defer { isSubmitting = false }
                do {
                    try await session.api.resetPassword(token: trimmedToken, newPassword: newPassword)
                    session.notice = "Your password has been updated. Please sign in with your new password."
                    dismiss()
                } catch {
                    self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}
