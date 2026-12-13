import Foundation
import Observation
import PersonalFinancialKit

@MainActor @Observable
final class OverviewModel {
    private let session: SessionStore

    private(set) var summary: NetWorthSummary?
    private(set) var isLoading = false
    var loadError: String?

    init(session: SessionStore) {
        self.session = session
    }

    var baseCurrency: String { session.preferences.baseCurrency }

    func load() async {
        let currency = baseCurrency
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await session.run { try await $0.netWorth(currency: currency) }
            guard currency == baseCurrency else { return }
            summary = loaded
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
