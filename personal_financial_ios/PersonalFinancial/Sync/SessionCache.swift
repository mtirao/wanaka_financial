import Foundation
import PersonalFinancialKit

/// The last signed-in user and their base currency, kept so the app can open in
/// offline mode and App Intents can log expenses without the UI running.
/// (Identity only — the credential is still the BFF's cookie.)
enum SessionCache {
    private static let userKey = "cachedUser"
    private static let currencyKey = "cachedBaseCurrency"

    static var user: User? {
        get { UserDefaults.standard.data(forKey: userKey).flatMap { try? JSONDecoder().decode(User.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: userKey)
            } else {
                UserDefaults.standard.removeObject(forKey: userKey)
            }
        }
    }

    static var baseCurrency: String? {
        get { UserDefaults.standard.string(forKey: currencyKey) }
        set { UserDefaults.standard.set(newValue, forKey: currencyKey) }
    }

    /// Currency for quick logging: the last one used in the add sheet, else the base currency.
    static var quickLogCurrency: String {
        let last = UserDefaults.standard.string(forKey: "lastCurrency") ?? ""
        return supportedCurrencies.contains(last) ? last : (baseCurrency ?? "USD")
    }
}
