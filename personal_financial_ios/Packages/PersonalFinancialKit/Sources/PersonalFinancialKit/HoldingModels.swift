import Foundation

/// Splits holdings into what the user owns (`.asset`) and what they owe (`.liability`).
public enum AssetKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case asset
    case liability

    public var id: String { rawValue }

    public var singular: String {
        switch self {
        case .asset: "asset"
        case .liability: "debt"
        }
    }

    public var plural: String {
        switch self {
        case .asset: "assets"
        case .liability: "debts"
        }
    }

    public var title: String {
        switch self {
        case .asset: "Assets"
        case .liability: "Debts"
        }
    }

    public var valueNoun: String {
        switch self {
        case .asset: "value"
        case .liability: "balance"
        }
    }

    public var capitalizedValueNoun: String {
        switch self {
        case .asset: "Value"
        case .liability: "Balance"
        }
    }

    public var createDescription: String {
        switch self {
        case .asset: "Anything you own that has value: cash, accounts, stocks, a car, a house…"
        case .liability: "Anything you owe: a mortgage, loans, credit card balances…"
        }
    }

    public var namePlaceholder: String {
        switch self {
        case .asset: "e.g. Toyota Corolla, Savings account"
        case .liability: "e.g. Home mortgage, Visa card"
        }
    }

    public var notesPlaceholder: String {
        switch self {
        case .asset: "Plate, broker, account number…"
        case .liability: "Lender, interest rate, end date…"
        }
    }

    public var valuationNotePlaceholder: String {
        switch self {
        case .asset: "e.g. Appraisal, monthly statement"
        case .liability: "e.g. Monthly payment, statement"
        }
    }
}

/// Asset and debt categories, matching the React app's `ASSET_CATEGORIES` and `CATEGORY_META`.
public enum AssetCategory: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    // Owned
    case cash
    case bankAccount = "bank_account"
    case equity
    case crypto
    case retirement
    case realEstate = "real_estate"
    case vehicle
    case other
    // Debts
    case mortgage
    case carLoan = "car_loan"
    case personalLoan = "personal_loan"
    case creditCard = "credit_card"
    case studentLoan = "student_loan"
    case otherDebt = "other_debt"

    public var id: String { rawValue }

    public static let ownedCases: [AssetCategory] = [
        .cash, .bankAccount, .equity, .crypto, .retirement, .realEstate, .vehicle, .other,
    ]

    public static let debtCases: [AssetCategory] = [
        .mortgage, .carLoan, .personalLoan, .creditCard, .studentLoan, .otherDebt,
    ]

    public static func cases(for kind: AssetKind) -> [AssetCategory] {
        switch kind {
        case .asset: ownedCases
        case .liability: debtCases
        }
    }

    public var kind: AssetKind {
        Self.ownedCases.contains(self) ? .asset : .liability
    }

    public var label: String {
        switch self {
        case .cash: "Cash"
        case .bankAccount: "Bank account"
        case .equity: "Stocks & equity"
        case .crypto: "Crypto"
        case .retirement: "Retirement fund"
        case .realEstate: "Real estate"
        case .vehicle: "Vehicle"
        case .other: "Other"
        case .mortgage: "Mortgage"
        case .carLoan: "Car loan"
        case .personalLoan: "Personal loan"
        case .creditCard: "Credit card"
        case .studentLoan: "Student loan"
        case .otherDebt: "Other debt"
        }
    }

    public var symbol: String {
        switch self {
        case .cash: "banknote"
        case .bankAccount: "building.columns"
        case .equity: "chart.line.uptrend.xyaxis"
        case .crypto: "bitcoinsign.circle"
        case .retirement: "shield.lefthalf.filled"
        case .realEstate: "house"
        case .vehicle: "car"
        case .other: "shippingbox"
        case .mortgage: "key"
        case .carLoan: "car.side"
        case .personalLoan: "hand.raised"
        case .creditCard: "creditcard"
        case .studentLoan: "graduationcap"
        case .otherDebt: "receipt"
        }
    }
}

public struct Asset: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let kind: AssetKind
    public var name: String
    public var category: AssetCategory
    public let currency: String
    public var notes: String?
    public var quantity: Decimal?
    public var currentValue: Decimal
    public var currentValueDate: String
    public var previousValue: Decimal?
    public let createdAt: String
    public let updatedAt: String

    public init(
        id: String,
        kind: AssetKind,
        name: String,
        category: AssetCategory,
        currency: String,
        notes: String?,
        quantity: Decimal? = nil,
        currentValue: Decimal,
        currentValueDate: String,
        previousValue: Decimal?,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.category = category
        self.currency = currency
        self.notes = notes
        self.quantity = quantity
        self.currentValue = currentValue
        self.currentValueDate = currentValueDate
        self.previousValue = previousValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Position multiplier: `quantity` for equity assets when set, otherwise `1`.
    public var effectiveQuantity: Decimal {
        category == .equity ? (quantity ?? 1) : 1
    }

    /// Total position value for a given individual valuation (`unitValue * quantity` for equities, rounded to 2 decimals).
    public func totalValue(for unitValue: Decimal) -> Decimal {
        guard category == .equity, let quantity else { return unitValue }
        return (unitValue * quantity).roundedToCurrency()
    }

    /// Total current value shown in lists, summaries, and detail headers (`currentValue * quantity` for equities).
    public var totalCurrentValue: Decimal {
        totalValue(for: currentValue)
    }

    /// Total previous value for change badges (`previousValue * quantity` for equities).
    public var totalPreviousValue: Decimal? {
        previousValue.map(totalValue(for:))
    }
}

public struct Valuation: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let assetId: String
    public var value: Decimal
    public var valuedAt: String
    public var note: String?
    public let createdAt: String

    public init(
        id: String,
        assetId: String,
        value: Decimal,
        valuedAt: String,
        note: String?,
        createdAt: String
    ) {
        self.id = id
        self.assetId = assetId
        self.value = value
        self.valuedAt = valuedAt
        self.note = note
        self.createdAt = createdAt
    }
}

public struct CreateAssetInput: Equatable, Sendable {
    public var kind: AssetKind
    public var name: String
    public var category: AssetCategory
    public var currency: String
    public var notes: String?
    public var quantity: Decimal?
    public var value: Decimal
    public var valuedAt: String

    public init(
        kind: AssetKind,
        name: String,
        category: AssetCategory,
        currency: String,
        notes: String?,
        quantity: Decimal? = nil,
        value: Decimal,
        valuedAt: String
    ) {
        self.kind = kind
        self.name = name
        self.category = category
        self.currency = currency
        self.notes = notes
        self.quantity = quantity
        self.value = value
        self.valuedAt = valuedAt
    }
}

public struct UpdateAssetInput: Equatable, Sendable {
    public var name: String
    public var category: AssetCategory
    public var notes: String?
    public var quantity: Decimal?

    public init(name: String, category: AssetCategory, notes: String?, quantity: Decimal? = nil) {
        self.name = name
        self.category = category
        self.notes = notes
        self.quantity = quantity
    }
}

public struct CreateValuationInput: Equatable, Sendable {
    public var value: Decimal
    public var valuedAt: String
    public var note: String?

    public init(value: Decimal, valuedAt: String, note: String?) {
        self.value = value
        self.valuedAt = valuedAt
        self.note = note
    }
}

// MARK: - Net Worth

public enum NetWorthRange: String, CaseIterable, Identifiable, Sendable {
    case threeMonths = "3m"
    case oneYear = "1y"
    case all = "all"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .threeMonths: "3M"
        case .oneYear: "1Y"
        case .all: "All"
        }
    }

    public var months: Int? {
        switch self {
        case .threeMonths: 3
        case .oneYear: 12
        case .all: nil
        }
    }
}

public struct NetWorthPoint: Equatable, Hashable, Sendable {
    public let date: String
    public let assets: Decimal
    public let liabilities: Decimal
    public let expenses: Decimal
    public let netWorth: Decimal

    public init(date: String, assets: Decimal, liabilities: Decimal, expenses: Decimal = 0, netWorth: Decimal) {
        self.date = date
        self.assets = assets
        self.liabilities = liabilities
        self.expenses = expenses
        self.netWorth = netWorth
    }
}

public struct CategoryTotal: Equatable, Hashable, Sendable, Identifiable {
    public let kind: AssetKind
    public let category: AssetCategory
    public let value: Decimal
    public let count: Int

    public var id: String { "\(kind.rawValue).\(category.rawValue)" }

    public init(kind: AssetKind, category: AssetCategory, value: Decimal, count: Int) {
        self.kind = kind
        self.category = category
        self.value = value
        self.count = count
    }
}

public struct FxInfo: Equatable, Hashable, Sendable {
    public let asOf: String
    public let source: String

    public init(asOf: String, source: String) {
        self.asOf = asOf
        self.source = source
    }
}

public struct NetWorthSummary: Equatable, Sendable {
    public let currency: String
    public let asOf: String?
    public let totalAssets: Decimal
    public let totalLiabilities: Decimal
    public let totalExpenses: Decimal
    public let netWorth: Decimal
    public let assetCount: Int
    public let liabilityCount: Int
    public let expenseCount: Int
    public let byCategory: [CategoryTotal]
    public let history: [NetWorthPoint]
    public let missingRates: [String]
    public let fx: FxInfo

    public init(
        currency: String,
        asOf: String?,
        totalAssets: Decimal,
        totalLiabilities: Decimal,
        totalExpenses: Decimal = 0,
        netWorth: Decimal,
        assetCount: Int,
        liabilityCount: Int,
        expenseCount: Int = 0,
        byCategory: [CategoryTotal],
        history: [NetWorthPoint],
        missingRates: [String],
        fx: FxInfo
    ) {
        self.currency = currency
        self.asOf = asOf
        self.totalAssets = totalAssets
        self.totalLiabilities = totalLiabilities
        self.totalExpenses = totalExpenses
        self.netWorth = netWorth
        self.assetCount = assetCount
        self.liabilityCount = liabilityCount
        self.expenseCount = expenseCount
        self.byCategory = byCategory
        self.history = history
        self.missingRates = missingRates
        self.fx = fx
    }

    /// Points inside `range`. The latest point before the cutoff is carried in at the cutoff
    /// date so the chart starts where net worth actually stood on that date (same as `OverviewPage`).
    public func sliceHistory(range: NetWorthRange, today: Date = Date(), calendar: Calendar = .current) -> [NetWorthPoint] {
        guard let months = range.months else { return history }
        let cutoff = CalendarDay.monthsAgo(months, from: today, calendar: calendar)
        let before = history.last(where: { $0.date < cutoff })
        let inside = history.filter { $0.date >= cutoff }
        if let before, inside.first?.date != cutoff {
            return [NetWorthPoint(date: cutoff, assets: before.assets, liabilities: before.liabilities, expenses: before.expenses, netWorth: before.netWorth)] + inside
        }
        return inside
    }
}

// MARK: - Drafts & Validation

private enum HoldingValidation {
    static let maxValue: Decimal = Decimal(string: "1000000000000000")! // 1e15
    static let maxQuantity: Decimal = Decimal(string: "1000000000000")! // 1e12

    static func validateName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Give it a name" }
        if trimmed.count > 80 { return "Keep it under 80 characters" }
        return nil
    }

    static func validateNotes(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 500 { return "Keep it under 500 characters" }
        return nil
    }

    static func validateQuantity(_ text: String, category: AssetCategory, locale: Locale) -> (Decimal?, String?) {
        guard category == .equity else { return (nil, nil) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return (nil, nil) }
        let sep = locale.decimalSeparator ?? "."
        let normalized = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: sep, with: ".")
            .replacingOccurrences(of: ",", with: ".")
        guard normalized.range(of: #"^\d+(\.\d{1,6})?$"#, options: .regularExpression) != nil,
              let parsed = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              parsed > 0,
              parsed <= maxQuantity else {
            return (nil, "Enter a positive number (up to 6 decimals)")
        }
        return (parsed, nil)
    }

    static func validateValue(_ text: String, locale: Locale) -> (Decimal?, String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-") {
            let unsigned = String(trimmed.dropFirst())
            if ExpenseDraft.parseAmount(unsigned, locale: locale) != nil {
                return (nil, "Can’t be negative")
            }
        }
        guard let value = ExpenseDraft.parseAmount(trimmed, locale: locale) else {
            return (nil, "Enter a value")
        }
        if value < 0 { return (nil, "Can’t be negative") }
        if value > maxValue { return (nil, "That value is too large") }
        return (value, nil)
    }

    static func validateDate(_ date: Date, today: Date, calendar: Calendar) -> (String, String?) {
        let day = CalendarDay.string(from: date, calendar: calendar)
        if day > CalendarDay.string(from: today, calendar: calendar) {
            return (day, "Date can’t be in the future")
        }
        return (day, nil)
    }

    static func emptyToNull(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct CreateAssetDraft: Equatable, Sendable {
    public var kind: AssetKind
    public var name: String
    public var category: AssetCategory
    public var currency: String
    public var notes: String
    public var quantityText: String
    public var valueText: String
    public var valuedAt: Date

    public enum Field: String, Hashable, Sendable { case name, category, currency, quantity, value, valuedAt, notes }

    public init(
        kind: AssetKind,
        name: String = "",
        category: AssetCategory? = nil,
        currency: String = "USD",
        notes: String = "",
        quantityText: String = "",
        valueText: String = "",
        valuedAt: Date = Date()
    ) {
        self.kind = kind
        self.name = name
        self.category = category ?? AssetCategory.cases(for: kind)[0]
        self.currency = currency
        self.notes = notes
        self.quantityText = quantityText
        self.valueText = valueText
        self.valuedAt = valuedAt
    }

    public func validate(today: Date = Date(), locale: Locale = .current, calendar: Calendar = .current) -> Result<CreateAssetInput, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]
        if let e = HoldingValidation.validateName(name) { errors[.name] = e }
        if category.kind != kind { errors[.category] = "Pick a category" }
        let trimmedCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCurrency.count != 3 { errors[.currency] = "Pick a currency" }
        let (quantity, quantityError) = HoldingValidation.validateQuantity(quantityText, category: category, locale: locale)
        if let quantityError { errors[.quantity] = quantityError }
        let (value, valueError) = HoldingValidation.validateValue(valueText, locale: locale)
        if let valueError { errors[.value] = valueError }
        let (day, dateError) = HoldingValidation.validateDate(valuedAt, today: today, calendar: calendar)
        if let dateError { errors[.valuedAt] = dateError }
        if let e = HoldingValidation.validateNotes(notes) { errors[.notes] = e }

        guard errors.isEmpty, let value else { return .failure(FieldValidationErrors(fields: errors)) }
        return .success(CreateAssetInput(
            kind: kind,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            currency: trimmedCurrency,
            notes: HoldingValidation.emptyToNull(notes),
            quantity: quantity,
            value: value,
            valuedAt: day
        ))
    }
}

public struct UpdateAssetDraft: Equatable, Sendable {
    public let kind: AssetKind
    public var name: String
    public var category: AssetCategory
    public var notes: String
    public var quantityText: String

    public enum Field: String, Hashable, Sendable { case name, category, quantity, notes }

    public init(asset: Asset) {
        self.kind = asset.kind
        self.name = asset.name
        self.category = asset.category
        self.notes = asset.notes ?? ""
        self.quantityText = asset.quantity.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
    }

    public func validate(locale: Locale = .current) -> Result<UpdateAssetInput, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]
        if let e = HoldingValidation.validateName(name) { errors[.name] = e }
        if category.kind != kind { errors[.category] = "Pick a category" }
        let (quantity, quantityError) = HoldingValidation.validateQuantity(quantityText, category: category, locale: locale)
        if let quantityError { errors[.quantity] = quantityError }
        if let e = HoldingValidation.validateNotes(notes) { errors[.notes] = e }
        guard errors.isEmpty else { return .failure(FieldValidationErrors(fields: errors)) }
        return .success(UpdateAssetInput(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            notes: HoldingValidation.emptyToNull(notes),
            quantity: quantity
        ))
    }
}

public extension Decimal {
    /// Human-readable share count for equity holdings (e.g. "10 shares", "1 share", "2.5 shares").
    var sharesLabel: String {
        sharesLabel(locale: .current)
    }

    func sharesLabel(locale: Locale) -> String {
        let formatted = formatted(.number.locale(locale).precision(.fractionLength(0...6)))
        return "\(formatted) \(self == 1 ? "share" : "shares")"
    }
}

public struct ValuationDraft: Equatable, Sendable {
    public var valueText: String
    public var valuedAt: Date
    public var note: String

    public enum Field: String, Hashable, Sendable { case value, valuedAt, note }

    public init(valueText: String = "", valuedAt: Date = Date(), note: String = "") {
        self.valueText = valueText
        self.valuedAt = valuedAt
        self.note = note
    }

    public func validate(today: Date = Date(), locale: Locale = .current, calendar: Calendar = .current) -> Result<CreateValuationInput, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]
        let (value, valueError) = HoldingValidation.validateValue(valueText, locale: locale)
        if let valueError { errors[.value] = valueError }
        let (day, dateError) = HoldingValidation.validateDate(valuedAt, today: today, calendar: calendar)
        if let dateError { errors[.valuedAt] = dateError }
        if let e = HoldingValidation.validateNotes(note) { errors[.note] = e }

        guard errors.isEmpty, let value else { return .failure(FieldValidationErrors(fields: errors)) }
        return .success(CreateValuationInput(
            value: value,
            valuedAt: day,
            note: HoldingValidation.emptyToNull(note)
        ))
    }
}
