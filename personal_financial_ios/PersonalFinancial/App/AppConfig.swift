import Foundation

/// Where the backend API lives. Default: the `PFServerURL` Info.plist value (build setting
/// `PF_SERVER_URL`: `http://localhost:4000/api` in Debug, `https://finance.wanaka.com.ar/api`
/// in Release). In Debug builds, you can override the server on the login screen (e.g.
/// `http://Your-Mac.local:4000/api` on a physical device); Release builds always use the
/// compiled production HTTPS URL and ignore any stored override.
enum AppConfig {
    #if DEBUG
    private static let key = "serverURL"
    private static let fallbackServerURL = "http://localhost:4000/api"
    #else
    private static let fallbackServerURL = "https://finance.wanaka.com.ar/api"
    #endif

    static var defaultServerURL: URL {
        let configured = Bundle.main.object(forInfoDictionaryKey: "PFServerURL") as? String
        return URL(string: configured ?? "") ?? URL(string: fallbackServerURL)!
    }

    static var serverURL: URL {
        #if DEBUG
        UserDefaults.standard.string(forKey: key).flatMap(URL.init(string:)) ?? defaultServerURL
        #else
        defaultServerURL
        #endif
    }

    #if DEBUG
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
    #endif
}
