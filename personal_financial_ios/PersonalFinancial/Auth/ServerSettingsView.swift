#if DEBUG
import SwiftUI

/// Which backend server the app talks to in Debug builds. The Simulator reaches
/// the Mac as `localhost`; a physical device needs the Mac's name or address on
/// the same network. Excluded from Release builds.
struct ServerSettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var parsed: URL? { AppConfig.normalize(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://localhost:4000/api", text: $text)
                        .keyboard(.url)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                } header: {
                    Text("Server address")
                } footer: {
                    Text("On a device use your Mac’s name, e.g. http://Your-Mac.local:4000/api (Mac and phone on the same Wi-Fi, backend listening on all interfaces).")
                }
                Section {
                    Button("Use default (\(AppConfig.defaultServerURL.absoluteString))") {
                        session.setServerURL(nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Server")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        session.setServerURL(parsed)
                        dismiss()
                    }
                    .disabled(parsed == nil)
                }
            }
            .onAppear { text = session.serverURL.absoluteString }
        }
        .presentationDetents([.medium])
    }
}
#endif
