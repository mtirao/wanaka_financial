import Foundation
import Security

/// Keeps the BFF's session cookie in the Keychain.
///
/// `HTTPCookieStorage` writes cookies to disk lazily, so a cookie set shortly before
/// the process is killed (swiped away, or terminated in the background) can be lost
/// and the user would have to sign in again. After sign-in the cookies for the BFF
/// host are saved here, and at launch any that the cookie store lost are put back.
enum SessionCookieVault {
    private static let service = "com.mtirao.PersonalFinancial.session"

    private struct StoredCookie: Codable {
        let name, value, domain, path: String
        let expires: Date?
        let secure: Bool
    }

    static func save(for url: URL) {
        guard let host = url.host() else { return }
        let cookies = (HTTPCookieStorage.shared.cookies(for: url) ?? []).map {
            StoredCookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path, expires: $0.expiresDate, secure: $0.isSecure)
        }
        guard !cookies.isEmpty, let data = try? JSONEncoder().encode(cookies) else { return clear(for: url) }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: host]
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
    }

    /// Puts back saved, unexpired cookies that the cookie store no longer has.
    static func restore(for url: URL) {
        guard let host = url.host() else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: host,
                                    kSecReturnData as String: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) else { return }
        let present = Set((HTTPCookieStorage.shared.cookies(for: url) ?? []).map(\.name))
        for cookie in stored where !present.contains(cookie.name) && (cookie.expires ?? .distantFuture) > Date() {
            var properties: [HTTPCookiePropertyKey: Any] = [.name: cookie.name, .value: cookie.value,
                                                            .domain: cookie.domain, .path: cookie.path]
            if let expires = cookie.expires { properties[.expires] = expires }
            if cookie.secure { properties[.secure] = "TRUE" }
            if let restored = HTTPCookie(properties: properties) { HTTPCookieStorage.shared.setCookie(restored) }
        }
    }

    static func clear(for url: URL) {
        guard let host = url.host() else { return }
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service,
                       kSecAttrAccount as String: host] as CFDictionary)
    }

    static func clearAll() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}
