import SwiftUI
import PersonalFinancialKit

/// Self-service permanent account deletion sheet (GDPR & Apple App Store Guideline 5.1.1(v)).
struct DeleteAccountSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirmationText = ""
    @State private var isDeleting = false
    @State private var error: String?

    private var canSubmit: Bool {
        !password.isEmpty && confirmationText.trimmingCharacters(in: .whitespacesAndNewlines) == "DELETE" && !isDeleting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Permanent account deletion", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(.red)
                        Text("Deleting your account permanently erases your profile, assets, debts, valuations, expenses, shopping lists, behavioral nudges, investor profile, and all active sessions. This action cannot be undone.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if let error {
                        ErrorBanner(message: error)
                    }

                    VStack(spacing: 16) {
                        field("Current password") {
                            SecureField("Enter your password", text: $password)
                                .textContentType(.password)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }

                        field("Type DELETE to confirm") {
                            TextField("DELETE", text: $confirmationText)
                                .autocorrectionDisabled()
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Delete account")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isDeleting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    Button(role: .destructive, action: submit) {
                        HStack(spacing: 8) {
                            if isDeleting {
                                ProgressView().tint(.white)
                                Text("Deleting account…")
                            } else {
                                Image(systemName: "trash")
                                Text("Delete account permanently")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.red.opacity(canSubmit ? 1.0 : 0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .padding(16)
                }
                .background(.bar)
            }
            .interactiveDismissDisabled(isDeleting)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 480, idealHeight: 520)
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
        guard canSubmit else { return }
        error = nil
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await session.deleteAccount(password: password)
                dismiss()
            } catch {
                self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
