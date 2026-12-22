import Foundation

/// The signed-in user as the app knows it (mapped from the backend's `{ id, username, emailVerified }`).
public struct User: Codable, Equatable, Sendable {
    public let id: String
    public let email: String
    public let name: String
    public let emailVerified: Bool

    public init(id: String, email: String, name: String, emailVerified: Bool = true) {
        self.id = id
        self.email = email
        self.name = name
        self.emailVerified = emailVerified
    }

    private enum CodingKeys: String, CodingKey {
        case id, email, name, emailVerified
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        email = try c.decode(String.self, forKey: .email)
        name = try c.decode(String.self, forKey: .name)
        emailVerified = try c.decodeIfPresent(Bool.self, forKey: .emailVerified) ?? true
    }
}

public enum RegistrationMode: String, Codable, Equatable, Sendable {
    case invite
    case open
    case closed
}

public struct AuthConfig: Codable, Equatable, Sendable {
    public let registrationMode: RegistrationMode
    public let emailVerificationRequired: Bool

    public init(registrationMode: RegistrationMode, emailVerificationRequired: Bool) {
        self.registrationMode = registrationMode
        self.emailVerificationRequired = emailVerificationRequired
    }
}

public struct RegisterInput: Sendable, Equatable {
    public var email: String
    public var password: String
    public var inviteCode: String?
    public var rememberMe: Bool

    public init(email: String, password: String, inviteCode: String? = nil, rememberMe: Bool = true) {
        self.email = email
        self.password = password
        self.inviteCode = inviteCode
        self.rememberMe = rememberMe
    }
}

public struct RegisterResult: Equatable, Sendable {
    public let user: User
    public let emailVerificationRequired: Bool
    public let signedIn: Bool

    public init(user: User, emailVerificationRequired: Bool, signedIn: Bool) {
        self.user = user
        self.emailVerificationRequired = emailVerificationRequired
        self.signedIn = signedIn
    }
}

public struct AccountExportFile: Equatable, Sendable {
    public let data: Data
    public let filename: String

    public init(data: Data, filename: String) {
        self.data = data
        self.filename = filename
    }
}

public struct LoginCredentials: Encodable, Sendable {
    public var username: String
    public var password: String
    public var rememberMe: Bool

    public init(username: String, password: String, rememberMe: Bool) {
        self.username = username
        self.password = password
        self.rememberMe = rememberMe
    }
}

/// The user's profile — every field served by `/profile` (empty strings = not set).
public struct Profile: Codable, Equatable, Sendable {
    public var firstname: String
    public var lastname: String
    public var email: String
    public var cellphone: String
    public var phone: String
    public var gender: String
    public var address: String
    public var city: String

    public init(
        firstname: String = "",
        lastname: String = "",
        email: String = "",
        cellphone: String = "",
        phone: String = "",
        gender: String = "",
        address: String = "",
        city: String = ""
    ) {
        self.firstname = firstname
        self.lastname = lastname
        self.email = email
        self.cellphone = cellphone
        self.phone = phone
        self.gender = gender
        self.address = address
        self.city = city
    }

    public var fullName: String {
        [firstname, lastname].filter { !$0.isEmpty }.joined(separator: " ")
    }

    public static func displayName(profile: Profile?, fallback: String) -> String {
        let full = profile?.fullName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return full.isEmpty ? fallback : full
    }

    public static func initials(of name: String) -> String {
        name.split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
    }
}

public struct FieldValidationErrors<Field: Hashable & Sendable>: Error, Equatable, Sendable {
    public let fields: [Field: String]

    public init(fields: [Field: String]) {
        self.fields = fields
    }
}

public struct Expense: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    /// Calendar day the money was spent, `YYYY-MM-DD` (local, no time zone).
    public var date: String
    /// Optional local 24-hour time (`HH:MM`) used for behavioral nudge analysis.
    public var spentTime: String?
    public var amount: Decimal
    public var currency: String
    public var category: ExpenseCategory
    public var description: String?
    /// Present when this expense was created by completing a shopping list.
    public var shoppingListId: String?
    public let createdAt: String
    public let updatedAt: String

    public init(id: String, date: String, spentTime: String? = nil, amount: Decimal, currency: String, category: ExpenseCategory,
                description: String?, shoppingListId: String? = nil, createdAt: String, updatedAt: String) {
        self.id = id
        self.date = date
        self.spentTime = spentTime
        self.amount = amount
        self.currency = currency
        self.category = category
        self.description = description
        self.shoppingListId = shoppingListId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Body for creating or updating (PATCH with every field) an expense.
public struct ExpenseInput: Codable, Equatable, Sendable {
    public var date: String
    public var spentTime: String?
    public var amount: Decimal
    public var currency: String
    public var category: ExpenseCategory
    public var description: String?

    public init(date: String, spentTime: String? = nil, amount: Decimal, currency: String, category: ExpenseCategory, description: String?) {
        self.date = date
        self.spentTime = spentTime
        self.amount = amount
        self.currency = currency
        self.category = category
        self.description = description
    }

    private enum CodingKeys: String, CodingKey { case date, spentTime, amount, currency, category, description }

    /// `description` and `spentTime` are always sent — `null` when empty.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(date, forKey: .date)
        try container.encode(spentTime, forKey: .spentTime)
        try container.encode(amount, forKey: .amount)
        try container.encode(currency, forKey: .currency)
        try container.encode(category, forKey: .category)
        try container.encode(description, forKey: .description)   // encodes nil as null
    }
}

public enum EquityAIProvider: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case anthropic
    case gemini
    case antigravity

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .anthropic: "Anthropic (Claude)"
        case .gemini: "Google Gemini API"
        case .antigravity: "Antigravity Agent"
        }
    }

    public var shortLabel: String {
        switch self {
        case .anthropic: "Anthropic"
        case .gemini: "Gemini API"
        case .antigravity: "Antigravity Agent"
        }
    }

    public var detail: String {
        switch self {
        case .anthropic: "Fast single-turn narrative via Anthropic Messages API."
        case .gemini: "Fast direct HTTP narrative via Gemini Interactions API (v1)."
        case .antigravity: "Managed agent in a remote sandbox with web access."
        }
    }

    public var defaultModel: String {
        switch self {
        case .anthropic: "claude-sonnet-5-5"
        case .gemini: "gemini-4-hydrogen"
        case .antigravity: "gemini-4-hydrogen"
        }
    }

    public var availableModels: [String] {
        switch self {
        case .anthropic:
            ["claude-sonnet-5-5", "claude-opus-4-6", "claude-haiku-4-5"]
        case .gemini:
            ["gemini-4-hydrogen", "gemini-helium", "gemini-4-neon", "gemini-4-carbon", "gemini-3.5-flash-lite"]
        case .antigravity:
            ["gemini-4-hydrogen", "gemini-4-neon", "gemini-4-carbon"]
        }
    }

    public static func fromWire(_ raw: String?) -> EquityAIProvider {
        guard let raw else { return .anthropic }
        return EquityAIProvider(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .anthropic
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    public var baseCurrency: String
    public var equityAiProvider: EquityAIProvider
    public var equityAiModel: String?

    public init(
        baseCurrency: String,
        equityAiProvider: EquityAIProvider = .anthropic,
        equityAiModel: String? = nil
    ) {
        self.baseCurrency = baseCurrency
        self.equityAiProvider = equityAiProvider
        self.equityAiModel = equityAiModel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    public var effectiveAiModel: String {
        equityAiModel ?? equityAiProvider.defaultModel
    }

    public static let `default` = Preferences(baseCurrency: "USD")
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// `rates[X]` = units of X per 1 `base`.
public struct FxRates: Codable, Equatable, Sendable {
    public let base: String
    public let asOf: String
    public let source: String
    public let rates: [String: Double]

    public init(base: String, asOf: String, source: String, rates: [String: Double]) {
        self.base = base
        self.asOf = asOf
        self.source = source
        self.rates = rates
    }

    /// `amount` in `currency` converted to `base`; nil when there's no rate.
    public func convert(_ amount: Decimal, from currency: String) -> Decimal? {
        if currency == base { return amount }
        guard let rate = rates[currency], rate > 0 else { return nil }
        return amount / Decimal(rate)
    }
}

/// Same currency list as the React app.
public let supportedCurrencies = ["USD", "EUR", "GBP", "ARS", "BRL", "MXN", "CAD", "AUD", "CHF", "JPY"]
