import Foundation

/// Where the BFF lives. Default: the `PFServerURL` Info.plist value (build setting
/// `PF_SERVER_URL`, `http://localhost:4000/api` — right for the Simulator). On a
/// device, set it on the login screen to the Mac running wanaka_bff, e.g.
/// `http://Your-Mac.local:4000/api`; the choice is kept in UserDefaults.
enum AppConfig {
    private static let key = "serverURL"

    static var defaultServerURL: URL {
        let configured = Bundle.main.object(forInfoDictionaryKey: "PFServerURL") as? String
        return URL(string: configured ?? "") ?? URL(string: "http://localhost:4000/api")!
    }

    static var serverURL: URL {
        UserDefaults.standard.string(forKey: key).flatMap(URL.init(string:)) ?? defaultServerURL
    }

    static func setServerURL(_ url: URL?) {
        if let url, url != defaultServerURL {
            UserDefaults.standard.set(url.absoluteString, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// Accepts "host:port", "http://host:port" or a full ".../api" URL.
    static func normalize(_ text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard var components = URLComponents(string: value), let scheme = components.scheme,
              ["http", "https"].contains(scheme), components.host?.isEmpty == false else { return nil }
        if components.path.isEmpty || components.path == "/" { components.path = "/api" }
        return components.url
    }
}
