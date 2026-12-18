import SwiftUI
import PersonalFinancialKit

/// Self-service sign-up sheet (adapts automatically to `invite` vs `open` mode).
struct RegisterSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let mode: RegistrationMode

    @State private var inviteCode = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var rememberMe = true
    @State private var showPassword = false
    @State private var fieldErrors: [Field: String] = [:]
    @State private var error: String?
    @State private var isSubmitting = false
    @State private var pendingVerificationEmail: String?
    @State private var activeLegalDocument: LegalDocumentKind?

    enum Field: Hashable { case inviteCode, email, password, confirmPassword }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let pendingEmail = pendingVerificationEmail {
                        VStack(alignment: .leading, spacing: 14) {
                            Label("Check your inbox", systemImage: "envelope.badge.shield.half.filled")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Color.brand)
                            Text("We sent a verification link to \(pendingEmail). Open it within 24 hours, then sign in with your new credentials.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        Text(mode == .invite
                             ? "Enter your beta invite code and email to create your account."
                             : "Create your Personal Financial account.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if let error {
                            ErrorBanner(message: error)
                        }

                        VStack(spacing: 16) {
                            if mode == .invite {
                                sheetField("Invite code", error: fieldErrors[.inviteCode]) {
                                    TextField("WNK-XXXX-XXXX", text: $inviteCode)
                                        .autocorrectionDisabled()
                                        .onChange(of: inviteCode) { fieldErrors[.inviteCode] = nil }
                                }
                            }

                            sheetField("Email", error: fieldErrors[.email]) {
                                TextField("you@example.com", text: $email)
                                    .textContentType(.emailAddress)
                                    .keyboard(.email)
                                    .noAutocapitalization()
                                    .autocorrectionDisabled()
                                    .onChange(of: email) { fieldErrors[.email] = nil }
                            }

                            sheetField("Password", error: fieldErrors[.password]) {
                                HStack {
                                    Group {
                                        if showPassword {
                                            TextField("At least 8 characters", text: $password)
                                        } else {
                                            SecureField("At least 8 characters", text: $password)
                                        }
                                    }
                                    .textContentType(.newPassword)
                                    .noAutocapitalization()
                                    .autocorrectionDisabled()
                                    .onChange(of: password) { fieldErrors[.password] = nil }

                                    Button {
                                        showPassword.toggle()
                                    } label: {
                                        Image(systemName: showPassword ? "eye.slash" : "eye")
                                            .foregroundStyle(.secondary)
                                    }
                                    .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                                }
                            }

                            sheetField("Confirm password", error: fieldErrors[.confirmPassword]) {
                                Group {
                                    if showPassword {
                                        TextField("Repeat password", text: $confirmPassword)
                                    } else {
                                        SecureField("Repeat password", text: $confirmPassword)
                                    }
                                }
                                .textContentType(.newPassword)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                                .onChange(of: confirmPassword) { fieldErrors[.confirmPassword] = nil }
                            }

                            Toggle("Keep me signed in", isOn: $rememberMe)
                                .font(.subheadline)
                                .tint(.brand)

                            HStack(spacing: 6) {
                                Text("By continuing, you agree to our")
                                Button("Terms") { activeLegalDocument = .termsOfService }
                                    .foregroundStyle(Color.brand)
                                Text("and")
                                Button("Privacy Policy") { activeLegalDocument = .privacyPolicy }
                                    .foregroundStyle(Color.brand)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Create account")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pendingVerificationEmail == nil ? "Cancel" : "Done") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    if pendingVerificationEmail != nil {
                        Button("Back to sign in") { dismiss() }
                            .buttonStyle(BrandButtonStyle())
                            .padding(16)
                    } else {
                        Button(action: submit) {
                            if isSubmitting {
                                HStack(spacing: 8) { ProgressView().tint(.white); Text("Creating account…") }
                            } else {
                                Text("Create account")
                            }
                        }
                        .buttonStyle(BrandButtonStyle())
                        .disabled(isSubmitting)
                        .padding(16)
                    }
                }
                .background(.bar)
            }
            .interactiveDismissDisabled(isSubmitting)
            .sheet(item: $activeLegalDocument) { kind in
                LegalDocumentSheet(kind: kind)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 500, idealHeight: 560)
        #endif
    }

    private func sheetField<Content: View>(_ label: String, error: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium))
            content()
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(error == nil ? Color.clear : Color.red.opacity(0.65))
                }
            if let error {
                Text(error).font(.caption.weight(.medium)).foregroundStyle(.red)
            }
        }
    }

    private func submit() {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInvite = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        var errors: [Field: String] = [:]
        if mode == .invite && trimmedInvite.isEmpty {
            errors[.inviteCode] = "An invite code is required"
        }
        if !trimmedEmail.contains("@") || !trimmedEmail.contains(".") {
            errors[.email] = "Enter a valid email address"
        }
        if password.count < 8 || password.count > 128 {
            errors[.password] = "Must be between 8 and 128 characters"
        }
        if confirmPassword != password {
            errors[.confirmPassword] = "Passwords do not match"
        }
        fieldErrors = errors
        guard errors.isEmpty, !isSubmitting else { return }

        error = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                let result = try await session.register(RegisterInput(
                    email: trimmedEmail,
                    password: password,
                    inviteCode: mode == .invite ? trimmedInvite : nil,
                    rememberMe: rememberMe
                ))
                if result.signedIn {
                    dismiss()
                } else {
                    pendingVerificationEmail = result.user.email.isEmpty ? trimmedEmail : result.user.email
                }
            } catch let apiError as APIError {
                self.error = apiError.errorDescription
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
