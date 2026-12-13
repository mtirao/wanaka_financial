import Foundation
import Observation
import PersonalFinancialKit

@MainActor @Observable
final class HoldingsModel {
    private let session: SessionStore
    let kind: AssetKind

    private(set) var items: [Asset] = []
    private(set) var fx: FxRates?
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var loadError: String?

    init(kind: AssetKind, session: SessionStore) {
        self.kind = kind
        self.session = session
    }

    var baseCurrency: String { session.preferences.baseCurrency }

    var sortedItems: [Asset] {
        items.sorted { a, b in
            let va = convertedValue(for: a) ?? a.totalCurrentValue
            let vb = convertedValue(for: b) ?? b.totalCurrentValue
            if va != vb { return va > vb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    var totalSummary: (total: Decimal, missing: [String]) {
        var sum: Decimal = 0
        var missing = Set<String>()
        for item in items {
            if let converted = convertedValue(for: item) {
                sum += converted
            } else {
                missing.insert(item.currency)
            }
        }
        return (sum, missing.sorted())
    }

    var latestItem: Asset? {
        items.max { $0.currentValueDate < $1.currentValueDate }
    }

    var categoryCount: Int {
        Set(items.map(\.category)).count
    }

    var mixedCurrencies: Bool {
        items.contains { $0.currency != baseCurrency }
    }

    func convertedValue(for item: Asset) -> Decimal? {
        guard let fx else { return nil }
        return fx.convert(item.totalCurrentValue, from: item.currency)
    }

    func load() async {
        let base = baseCurrency
        let kind = kind
        isLoading = true
        defer { isLoading = false }
        do {
            async let loadedItems = session.run { try await $0.assets(kind: kind) }
            async let loadedFx = session.run { try await $0.fxRates(base: base) }
            let (list, rates) = try await (loadedItems, loadedFx)
            guard base == baseCurrency else { return }
            items = list
            fx = rates
            loadError = nil
            hasLoaded = true
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

@MainActor @Observable
final class AssetDetailModel {
    private let session: SessionStore
    let assetId: String
    let fallbackKind: AssetKind

    private(set) var asset: Asset?
    private(set) var valuations: [Valuation] = []
    private(set) var isLoading = false
    private(set) var isNotFound = false
    var loadError: String?

    init(assetId: String, fallbackKind: AssetKind, session: SessionStore) {
        self.assetId = assetId
        self.fallbackKind = fallbackKind
        self.session = session
    }

    var kind: AssetKind { asset?.kind ?? fallbackKind }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let loadedAsset = session.run { try await $0.asset(id: assetId) }
            async let loadedValuations = session.run { try await $0.valuations(assetId: assetId) }
            let (fetchedAsset, fetchedValuations) = try await (loadedAsset, loadedValuations)
            asset = fetchedAsset
            valuations = fetchedValuations
            isNotFound = false
            loadError = nil
        } catch let error as APIError where error.status == 404 {
            isNotFound = true
            loadError = "This \(kind.singular) doesn’t exist or was deleted."
        } catch {
            isNotFound = false
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func deleteAsset() async throws {
        try await session.run { try await $0.deleteAsset(id: assetId) }
        NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
    }

    func deleteValuation(_ valuation: Valuation) async throws {
        try await session.run { try await $0.deleteValuation(assetId: assetId, valuationId: valuation.id) }
        NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
        await load()
    }
}
