import SwiftUI
import PersonalFinancialKit

/// Same flow as the React login page: email or username, password (show/hide),
/// "Keep me signed in", friendly errors, session cookie set by the BFF.
struct LoginView: View {
    @Environment(SessionStore.self) private var session

    @State private var username = ""
    @State private var password = ""
    @State private var rememberMe = true
    @State private var showPassword = false
    @State private var fieldErrors: [Field: String] = [:]
    @State private var error: String?
    @State private var isSigningIn = false
    #if DEBUG
    @State private var editingServer = false
    #endif
    @State private var showingRegister = false
    @State private var showingForgotPassword = false
    @State private var activeLegalDocument: LegalDocumentKind?
    @State private var authConfig: AuthConfig?
    @FocusState private var focus: Field?

    enum Field: Hashable { case username, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome back").font(.largeTitle.bold())
                    Text("Sign in to keep track of your money.").foregroundStyle(.secondary)
                }

                if let message = error ?? session.notice {
                    ErrorBanner(message: message)
                }

                VStack(spacing: 18) {
                    field("Email or username", error: fieldErrors[.username]) {
                        TextField("you@example.com", text: $username)
                            .textContentType(.username)
                            .keyboard(.email)
                            .noAutocapitalization()
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                            .accessibilityIdentifier("login.username")
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }

                    field("Password", error: fieldErrors[.password]) {
                        HStack {
                            Group {
                                if showPassword {
                                    TextField("Password", text: $password)
                                } else {
                                    SecureField("Password", text: $password)
                                }
                            }
                            .textContentType(.password)
                            .noAutocapitalization()
                            .autocorrectionDisabled()
                            .focused($focus, equals: .password)
                            .accessibilityIdentifier("login.password")
                            .submitLabel(.go)
                            .onSubmit(signIn)

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(.secondary)
                            }
                            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                        }
                    }

                    Toggle("Keep me signed in", isOn: $rememberMe)
                        .font(.subheadline)
                        .tint(.brand)

                    HStack {
                        Button("Forgot password?") {
                            showingForgotPassword = true
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.brand)
                        Spacer()
                        if (authConfig?.registrationMode ?? .invite) != .closed {
                            Button("Create account") {
                                showingRegister = true
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.brand)
                        }
                    }
                }

                Button(action: signIn) {
                    if isSigningIn {
                        HStack(spacing: 8) { ProgressView().tint(.white); Text("Signing in…") }
                    } else {
                        Text("Sign in")
                    }
                }
                .buttonStyle(BrandButtonStyle())
                .disabled(isSigningIn)
                .accessibilityIdentifier("login.signIn")

                VStack(spacing: 10) {
                    Label("Your session is protected with secure, httpOnly cookies.", systemImage: "checkmark.shield")
                    #if DEBUG
                    Button {
                        editingServer = true
                    } label: {
                        Label("Server: \(session.serverURL.host() ?? "")\(session.serverURL.port.map { ":\($0)" } ?? "")", systemImage: "server.rack")
                    }
                    #endif
                    HStack(spacing: 12) {
                        Button("Privacy Policy") {
                            activeLegalDocument = .privacyPolicy
                        }
                        Text("·").accessibilityHidden(true)
                        Button("Terms of Service") {
                            activeLegalDocument = .termsOfService
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        #if DEBUG
        .sheet(isPresented: $editingServer) { ServerSettingsView() }
        #endif
        .sheet(isPresented: $showingRegister) {
            RegisterSheet(mode: authConfig?.registrationMode ?? .invite)
        }
        .sheet(isPresented: $showingForgotPassword) {
            ForgotPasswordSheet()
        }
        .sheet(item: $activeLegalDocument) { kind in
            LegalDocumentSheet(kind: kind)
        }
        .task(id: session.serverURL) {
            authConfig = try? await session.api.authConfig()
        }
        .onAppear { if username.isEmpty { focus = .username } }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.brandGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .brand.opacity(0.3), radius: 10, y: 4)
            Text("Personal Financial").font(.title3.weight(.semibold))
        }
        .padding(.top, 24)
        .accessibilityElement(children: .combine)
    }

    private func field<Content: View>(_ label: String, error: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium))
            content()
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(error == nil ? Color.clear : Color.red.opacity(0.7))
                }
            if let error {
                Text(error).font(.caption.weight(.medium)).foregroundStyle(.red)
            }
        }
    }

    private func signIn() {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        var errors: [Field: String] = [:]
        if name.isEmpty { errors[.username] = "Enter your email or username" }
        if password.isEmpty { errors[.password] = "Password is required" }
        fieldErrors = errors
        guard errors.isEmpty, !isSigningIn else { return }

        error = nil
        isSigningIn = true
        Task {
            defer { isSigningIn = false }
            do {
                try await session.login(LoginCredentials(username: name, password: password, rememberMe: rememberMe))
            } catch {
                self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
