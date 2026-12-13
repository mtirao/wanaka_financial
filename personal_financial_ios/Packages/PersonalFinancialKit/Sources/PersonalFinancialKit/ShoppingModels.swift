import Foundation

public enum PricingUnit: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case unit
    case kg
    case g
    case lb
    case oz

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .unit: "Unit / Each"
        case .kg: "Kilogram (kg)"
        case .g: "Gram (g)"
        case .lb: "Pound (lb)"
        case .oz: "Ounce (oz)"
        }
    }

    public var shortLabel: String { rawValue }

    public var isWeight: Bool { self != .unit }

    public var kgFactor: Double? {
        switch self {
        case .unit: nil
        case .kg: 1.0
        case .g: 0.001
        case .lb: 0.45359237
        case .oz: 0.028349523125
        }
    }
}

public enum ShoppingListStatus: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case open
    case completed
}

public struct Store: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var address: String?
    public var latitude: Double?
    public var longitude: Double?
    public let createdAt: String
    public let updatedAt: String

    public init(
        id: String,
        name: String,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var hasCoordinates: Bool { latitude != nil && longitude != nil }
}

public struct StoreInput: Equatable, Sendable {
    public var name: String
    public var address: String?
    public var latitude: Double?
    public var longitude: Double?

    public init(name: String, address: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct Product: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var brand: String?
    public var presentation: String?
    public var defaultUnit: PricingUnit
    public let createdAt: String
    public let updatedAt: String

    public init(
        id: String,
        name: String,
        brand: String?,
        presentation: String?,
        defaultUnit: PricingUnit,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.presentation = presentation
        self.defaultUnit = defaultUnit
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var subtitle: String? {
        let parts = [brand, presentation].compactMap { value -> String? in
            guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return v
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

public struct ProductInput: Equatable, Sendable {
    public var name: String
    public var brand: String?
    public var presentation: String?
    public var defaultUnit: PricingUnit

    public init(name: String, brand: String? = nil, presentation: String? = nil, defaultUnit: PricingUnit = .unit) {
        self.name = name
        self.brand = brand
        self.presentation = presentation
        self.defaultUnit = defaultUnit
    }
}

public struct ShoppingListItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let shoppingListId: String
    public var product: Product
    public var unit: PricingUnit
    public var quantity: Decimal
    public var unitPrice: Decimal?
    public var totalPrice: Decimal?
    public var purchased: Bool
    public var notes: String?
    public var position: Int
    public let createdAt: String
    public let updatedAt: String

    public init(
        id: String,
        shoppingListId: String,
        product: Product,
        unit: PricingUnit,
        quantity: Decimal,
        unitPrice: Decimal?,
        totalPrice: Decimal?,
        purchased: Bool,
        notes: String?,
        position: Int,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.shoppingListId = shoppingListId
        self.product = product
        self.unit = unit
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.purchased = purchased
        self.notes = notes
        self.position = position
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CreateShoppingItemInput: Equatable, Sendable {
    public var productId: String
    public var unit: PricingUnit?
    public var quantity: Decimal
    public var unitPrice: Decimal?
    public var totalPrice: Decimal?
    public var purchased: Bool
    public var notes: String?

    public init(
        productId: String,
        unit: PricingUnit? = nil,
        quantity: Decimal = 1,
        unitPrice: Decimal? = nil,
        totalPrice: Decimal? = nil,
        purchased: Bool = false,
        notes: String? = nil
    ) {
        self.productId = productId
        self.unit = unit
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.purchased = purchased
        self.notes = notes
    }
}

public struct UpdateShoppingItemInput: Equatable, Sendable {
    public var unit: PricingUnit
    public var quantity: Decimal
    public var unitPrice: Decimal?
    public var totalPrice: Decimal?
    public var purchased: Bool
    public var notes: String?

    public init(
        unit: PricingUnit,
        quantity: Decimal,
        unitPrice: Decimal?,
        totalPrice: Decimal?,
        purchased: Bool,
        notes: String?
    ) {
        self.unit = unit
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.purchased = purchased
        self.notes = notes
    }
}

public struct ShoppingListSummary: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var store: Store
    public var title: String?
    public var shoppingDate: String
    public var currency: String
    public var category: ExpenseCategory
    public var status: ShoppingListStatus
    public var expenseId: String?
    public var itemCount: Int
    public var purchasedCount: Int
    public var totalAmount: Decimal
    public let createdAt: String
    public let updatedAt: String
    public let completedAt: String?

    public init(
        id: String,
        store: Store,
        title: String?,
        shoppingDate: String,
        currency: String,
        category: ExpenseCategory,
        status: ShoppingListStatus,
        expenseId: String?,
        itemCount: Int,
        purchasedCount: Int,
        totalAmount: Decimal,
        createdAt: String,
        updatedAt: String,
        completedAt: String?
    ) {
        self.id = id
        self.store = store
        self.title = title
        self.shoppingDate = shoppingDate
        self.currency = currency
        self.category = category
        self.status = status
        self.expenseId = expenseId
        self.itemCount = itemCount
        self.purchasedCount = purchasedCount
        self.totalAmount = totalAmount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
    }

    public var displayTitle: String {
        if let title, !title.isEmpty { return "\(store.name) — \(title)" }
        return store.name
    }
}

public struct ShoppingListDetail: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var store: Store
    public var title: String?
    public var shoppingDate: String
    public var currency: String
    public var category: ExpenseCategory
    public var status: ShoppingListStatus
    public var expenseId: String?
    public var notes: String?
    public var itemCount: Int
    public var purchasedCount: Int
    public var totalAmount: Decimal
    public var items: [ShoppingListItem]
    public let createdAt: String
    public let updatedAt: String
    public let completedAt: String?

    public init(
        id: String,
        store: Store,
        title: String?,
        shoppingDate: String,
        currency: String,
        category: ExpenseCategory,
        status: ShoppingListStatus,
        expenseId: String?,
        notes: String?,
        itemCount: Int,
        purchasedCount: Int,
        totalAmount: Decimal,
        items: [ShoppingListItem],
        createdAt: String,
        updatedAt: String,
        completedAt: String?
    ) {
        self.id = id
        self.store = store
        self.title = title
        self.shoppingDate = shoppingDate
        self.currency = currency
        self.category = category
        self.status = status
        self.expenseId = expenseId
        self.notes = notes
        self.itemCount = itemCount
        self.purchasedCount = purchasedCount
        self.totalAmount = totalAmount
        self.items = items
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
    }

    public var displayTitle: String {
        if let title, !title.isEmpty { return "\(store.name) — \(title)" }
        return store.name
    }
}

public struct CreateShoppingListInput: Equatable, Sendable {
    public var storeId: String
    public var title: String?
    public var shoppingDate: String
    public var currency: String
    public var category: ExpenseCategory
    public var notes: String?
    public var items: [CreateShoppingItemInput]

    public init(
        storeId: String,
        title: String? = nil,
        shoppingDate: String,
        currency: String,
        category: ExpenseCategory = .groceries,
        notes: String? = nil,
        items: [CreateShoppingItemInput] = []
    ) {
        self.storeId = storeId
        self.title = title
        self.shoppingDate = shoppingDate
        self.currency = currency
        self.category = category
        self.notes = notes
        self.items = items
    }
}

public struct UpdateShoppingListInput: Equatable, Sendable {
    public var storeId: String
    public var title: String?
    public var shoppingDate: String
    public var currency: String
    public var category: ExpenseCategory
    public var notes: String?

    public init(
        storeId: String,
        title: String?,
        shoppingDate: String,
        currency: String,
        category: ExpenseCategory,
        notes: String?
    ) {
        self.storeId = storeId
        self.title = title
        self.shoppingDate = shoppingDate
        self.currency = currency
        self.category = category
        self.notes = notes
    }
}

public struct PriceObservation: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let shoppingListId: String
    public let date: String
    public let unit: PricingUnit
    public let quantity: Decimal
    public let unitPrice: Decimal
    public let totalPrice: Decimal
    public let currency: String
    public let normalizedUnitPrice: Decimal

    public var id: String { "\(shoppingListId)-\(date)-\(unitPrice)" }

    public init(
        shoppingListId: String,
        date: String,
        unit: PricingUnit,
        quantity: Decimal,
        unitPrice: Decimal,
        totalPrice: Decimal,
        currency: String,
        normalizedUnitPrice: Decimal
    ) {
        self.shoppingListId = shoppingListId
        self.date = date
        self.unit = unit
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.currency = currency
        self.normalizedUnitPrice = normalizedUnitPrice
    }
}

public struct StorePriceSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let store: Store
    public let latestNormalizedPrice: Decimal
    public let minNormalizedPrice: Decimal
    public let avgNormalizedPrice: Decimal
    public let observationCount: Int
    public let lastPurchasedAt: String
    public let latestUnit: PricingUnit
    public let latestUnitPrice: Decimal
    public let latestCurrency: String
    public let observations: [PriceObservation]

    public var id: String { store.id }

    public init(
        store: Store,
        latestNormalizedPrice: Decimal,
        minNormalizedPrice: Decimal,
        avgNormalizedPrice: Decimal,
        observationCount: Int,
        lastPurchasedAt: String,
        latestUnit: PricingUnit,
        latestUnitPrice: Decimal,
        latestCurrency: String,
        observations: [PriceObservation]
    ) {
        self.store = store
        self.latestNormalizedPrice = latestNormalizedPrice
        self.minNormalizedPrice = minNormalizedPrice
        self.avgNormalizedPrice = avgNormalizedPrice
        self.observationCount = observationCount
        self.lastPurchasedAt = lastPurchasedAt
        self.latestUnit = latestUnit
        self.latestUnitPrice = latestUnitPrice
        self.latestCurrency = latestCurrency
        self.observations = observations
    }
}

public struct ProductPriceComparison: Equatable, Hashable, Sendable {
    public let product: Product
    public let currency: String
    public let normalizedUnit: String
    public let cheapestStoreId: String?
    public let stores: [StorePriceSummary]
    public let missingRates: [String]
    public let fx: FxInfo

    public init(
        product: Product,
        currency: String,
        normalizedUnit: String,
        cheapestStoreId: String?,
        stores: [StorePriceSummary],
        missingRates: [String],
        fx: FxInfo
    ) {
        self.product = product
        self.currency = currency
        self.normalizedUnit = normalizedUnit
        self.cheapestStoreId = cheapestStoreId
        self.stores = stores
        self.missingRates = missingRates
        self.fx = fx
    }
}

public enum ShoppingPricing {
    public static func round(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .plain)
        return result
    }

    public static func totalPrice(quantity: Decimal, unitPrice: Decimal) -> Decimal {
        round(quantity * unitPrice, scale: 2)
    }

    public static func unitPrice(quantity: Decimal, totalPrice: Decimal) -> Decimal? {
        guard quantity > 0 else { return nil }
        return round(totalPrice / quantity, scale: 4)
    }

    public static func parseDecimal(_ raw: String) -> Decimal? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func formatQuantity(_ quantity: Decimal, unit: PricingUnit) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 3
        let num = formatter.string(from: quantity as NSDecimalNumber) ?? "\(quantity)"
        return "\(num) \(unit.shortLabel)"
    }
}
