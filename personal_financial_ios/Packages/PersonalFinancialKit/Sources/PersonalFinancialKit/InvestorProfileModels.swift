import Foundation

public enum ExperienceLevel: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case beginner
    case intermediate
    case advanced

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        }
    }

    public var description: String {
        switch self {
        case .beginner: "New to investing"
        case .intermediate: "Some funds or shares"
        case .advanced: "Years of active investing"
        }
    }
}

public enum MarketDropReaction: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case sellEverything = "sell_everything"
    case sellSome = "sell_some"
    case hold
    case buyMore = "buy_more"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .sellEverything: "Sell everything"
        case .sellSome: "Sell some"
        case .hold: "Hold and wait"
        case .buyMore: "Buy more"
        }
    }

    public var description: String {
        switch self {
        case .sellEverything: "Get out before it gets worse"
        case .sellSome: "Reduce the risk a little"
        case .hold: "Stay put until it recovers"
        case .buyMore: "Prices are on sale"
        }
    }
}

public enum RiskTier: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case conservative
    case moderate
    case balanced
    case growth
    case aggressive

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .conservative: "Conservative"
        case .moderate: "Moderate"
        case .balanced: "Balanced"
        case .growth: "Growth"
        case .aggressive: "Aggressive"
        }
    }

    public var description: String {
        switch self {
        case .conservative: "Protecting what you have matters most. Expect steady, modest growth with small swings."
        case .moderate: "Mostly stability, with some growth. Short-term drops should stay limited."
        case .balanced: "An even trade-off between growth and stability; ups and downs along the way."
        case .growth: "Long-term growth comes first, accepting noticeable drops along the way."
        case .aggressive: "Maximum long-term growth, riding out large and frequent swings."
        }
    }

    public var fromScore: Int {
        switch self {
        case .conservative: 0
        case .moderate: 20
        case .balanced: 40
        case .growth: 60
        case .aggressive: 80
        }
    }
}

public struct FinancialCapacity: Codable, Equatable, Hashable, Sendable {
    public var timeHorizonYears: Int
    public var emergencyFundMonths: Int
    public var investableAmount: Decimal
    public var monthlyContribution: Decimal
    public var currency: String

    public init(
        timeHorizonYears: Int,
        emergencyFundMonths: Int,
        investableAmount: Decimal,
        monthlyContribution: Decimal,
        currency: String
    ) {
        self.timeHorizonYears = timeHorizonYears
        self.emergencyFundMonths = emergencyFundMonths
        self.investableAmount = investableAmount
        self.monthlyContribution = monthlyContribution
        self.currency = currency
    }
}

public struct RiskTolerance: Codable, Equatable, Hashable, Sendable {
    public var experienceLevel: ExperienceLevel
    public var maxAcceptableLossPct: Int
    public var marketDropReaction: MarketDropReaction
    public var esgPreference: Bool

    public init(
        experienceLevel: ExperienceLevel,
        maxAcceptableLossPct: Int,
        marketDropReaction: MarketDropReaction,
        esgPreference: Bool
    ) {
        self.experienceLevel = experienceLevel
        self.maxAcceptableLossPct = maxAcceptableLossPct
        self.marketDropReaction = marketDropReaction
        self.esgPreference = esgPreference
    }
}

public struct AllocationTarget: Codable, Equatable, Hashable, Sendable {
    public var equitiesPct: Int
    public var fixedIncomePct: Int
    public var alternativesPct: Int
    public var cashPct: Int

    public init(equitiesPct: Int, fixedIncomePct: Int, alternativesPct: Int, cashPct: Int) {
        self.equitiesPct = equitiesPct
        self.fixedIncomePct = fixedIncomePct
        self.alternativesPct = alternativesPct
        self.cashPct = cashPct
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let description: String
        public let pct: Int
    }

    /// Ranked largest first, matching the React `AllocationCard`.
    public var rankedRows: [Row] {
        [
            Row(id: "equitiesPct", label: "Equities", description: "Shares and stock funds", pct: equitiesPct),
            Row(id: "fixedIncomePct", label: "Fixed income", description: "Bonds and bond funds", pct: fixedIncomePct),
            Row(id: "alternativesPct", label: "Alternatives", description: "Real estate, commodities, crypto", pct: alternativesPct),
            Row(id: "cashPct", label: "Cash", description: "Savings and money market", pct: cashPct),
        ].sorted { $0.pct > $1.pct }
    }
}

public struct AssessmentInput: Equatable, Sendable {
    public var capacity: FinancialCapacity
    public var tolerance: RiskTolerance

    public init(capacity: FinancialCapacity, tolerance: RiskTolerance) {
        self.capacity = capacity
        self.tolerance = tolerance
    }
}

public struct InvestorProfile: Equatable, Sendable {
    public var capacity: FinancialCapacity
    public var tolerance: RiskTolerance
    public var capacityScore: Int
    public var toleranceScore: Int
    public var riskScore: Int
    public var riskTier: RiskTier
    public var targetAllocation: AllocationTarget
    public var createdAt: String
    public var updatedAt: String
    public var reviewDueAt: String
    public var reviewRequired: Bool

    public init(
        capacity: FinancialCapacity,
        tolerance: RiskTolerance,
        capacityScore: Int,
        toleranceScore: Int,
        riskScore: Int,
        riskTier: RiskTier,
        targetAllocation: AllocationTarget,
        createdAt: String,
        updatedAt: String,
        reviewDueAt: String,
        reviewRequired: Bool
    ) {
        self.capacity = capacity
        self.tolerance = tolerance
        self.capacityScore = capacityScore
        self.toleranceScore = toleranceScore
        self.riskScore = riskScore
        self.riskTier = riskTier
        self.targetAllocation = targetAllocation
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.reviewDueAt = reviewDueAt
        self.reviewRequired = reviewRequired
    }

    public var scoringNote: String {
        if capacityScore < toleranceScore {
            return "Your score is the lower of the two: your financial capacity sets the limit. A longer investment horizon or a bigger emergency fund would raise it."
        }
        if toleranceScore < capacityScore {
            return "Your score is the lower of the two: your comfort with risk sets it, even though your finances could handle more."
        }
        return "Your score is the lower of the two; here they match."
    }
}

// MARK: - Policy & Standing

public enum InvestorProfileStanding: Equatable, Sendable {
    case loading
    case unknown
    case missing
    case expired
    case dueSoon
    case current

    public var canRecord: Bool {
        self != .missing && self != .expired
    }
}

public enum InvestorProfilePolicy {
    public static let reviewReminderDays = 30

    public static func standing(of profile: InvestorProfile?, isLoading: Bool = false, loadFailed: Bool = false, now: Date = Date()) -> InvestorProfileStanding {
        if isLoading { return .loading }
        if loadFailed { return .unknown }
        guard let profile else { return .missing }
        guard let due = parseTimestamp(profile.reviewDueAt) else {
            return profile.reviewRequired ? .expired : .current
        }
        if profile.reviewRequired || now >= due {
            return .expired
        }
        let reminderWindow = TimeInterval(reviewReminderDays * 86_400)
        if due.timeIntervalSince(now) <= reminderWindow {
            return .dueSoon
        }
        return .current
    }

    public static func parseTimestamp(_ iso: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: iso) { return date }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: iso)
    }

    public static func formatReviewDate(_ iso: String) -> String {
        guard let date = parseTimestamp(iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Assessment Draft & Validation

public struct AssessmentDraft: Equatable, Sendable {
    public var timeHorizonText: String
    public var emergencyFundText: String
    public var investableAmountText: String
    public var monthlyContributionText: String
    public var currency: String
    public var experienceLevel: ExperienceLevel?
    public var maxAcceptableLossText: String
    public var marketDropReaction: MarketDropReaction?
    public var esgPreference: Bool

    public enum Field: String, Hashable, Sendable {
        case timeHorizonYears
        case emergencyFundMonths
        case investableAmount
        case monthlyContribution
        case currency
        case experienceLevel
        case maxAcceptableLossPct
        case marketDropReaction
    }

    public init(currency: String = "USD") {
        self.timeHorizonText = ""
        self.emergencyFundText = ""
        self.investableAmountText = ""
        self.monthlyContributionText = "0"
        self.currency = currency
        self.experienceLevel = nil
        self.maxAcceptableLossText = ""
        self.marketDropReaction = nil
        self.esgPreference = false
    }

    public init(profile: InvestorProfile, locale: Locale = .current) {
        self.timeHorizonText = String(profile.capacity.timeHorizonYears)
        self.emergencyFundText = String(profile.capacity.emergencyFundMonths)
        self.investableAmountText = ExpenseDraft.format(profile.capacity.investableAmount, locale: locale)
        self.monthlyContributionText = ExpenseDraft.format(profile.capacity.monthlyContribution, locale: locale)
        self.currency = profile.capacity.currency
        self.experienceLevel = profile.tolerance.experienceLevel
        self.maxAcceptableLossText = String(profile.tolerance.maxAcceptableLossPct)
        self.marketDropReaction = profile.tolerance.marketDropReaction
        self.esgPreference = profile.tolerance.esgPreference
    }

    public func validate(locale: Locale = .current) -> Result<AssessmentInput, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]

        let horizon = parseWholeNumber(timeHorizonText, min: 1, max: 60, unit: "years")
        if let e = horizon.error { errors[.timeHorizonYears] = e }

        let emergency = parseWholeNumber(emergencyFundText, min: 0, max: 120, unit: "months")
        if let e = emergency.error { errors[.emergencyFundMonths] = e }

        let investable = parseMoney(investableAmountText, allowZero: false, locale: locale)
        if let e = investable.error { errors[.investableAmount] = e }

        let monthly = parseMoney(monthlyContributionText, allowZero: true, locale: locale)
        if let e = monthly.error { errors[.monthlyContribution] = e }

        let trimmedCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCurrency.count != 3 { errors[.currency] = "Pick a currency" }

        if experienceLevel == nil { errors[.experienceLevel] = "Pick your experience" }

        let maxLoss = parseWholeNumber(maxAcceptableLossText, min: 0, max: 100, unit: "%")
        if let e = maxLoss.error { errors[.maxAcceptableLossPct] = e }

        if marketDropReaction == nil { errors[.marketDropReaction] = "Pick what you would do" }

        guard errors.isEmpty,
              let horizonVal = horizon.value,
              let emergencyVal = emergency.value,
              let investableVal = investable.value,
              let monthlyVal = monthly.value,
              let experienceLevel,
              let maxLossVal = maxLoss.value,
              let marketDropReaction
        else {
            return .failure(FieldValidationErrors(fields: errors))
        }

        return .success(AssessmentInput(
            capacity: FinancialCapacity(
                timeHorizonYears: horizonVal,
                emergencyFundMonths: emergencyVal,
                investableAmount: investableVal,
                monthlyContribution: monthlyVal,
                currency: trimmedCurrency
            ),
            tolerance: RiskTolerance(
                experienceLevel: experienceLevel,
                maxAcceptableLossPct: maxLossVal,
                marketDropReaction: marketDropReaction,
                esgPreference: esgPreference
            )
        ))
    }

    private func parseWholeNumber(_ raw: String, min: Int, max: Int, unit: String) -> (value: Int?, error: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, "Enter a number") }
        guard let number = Int(trimmed) else {
            if Double(trimmed.replacingOccurrences(of: ",", with: ".")) != nil {
                return (nil, "Use a whole number")
            }
            return (nil, "Enter a number")
        }
        if number < min { return (nil, "At least \(min) \(unit)") }
        if number > max { return (nil, "At most \(max) \(unit)") }
        return (number, nil)
    }

    private func parseMoney(_ raw: String, allowZero: Bool, locale: Locale) -> (value: Decimal?, error: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-"), ExpenseDraft.parseAmount(String(trimmed.dropFirst()), locale: locale) != nil {
            return (nil, allowZero ? "Can’t be negative" : "Must be more than 0")
        }
        guard let amount = ExpenseDraft.parseAmount(trimmed, locale: locale) else {
            return (nil, "Enter an amount")
        }
        if allowZero ? amount < 0 : amount <= 0 {
            return (nil, allowZero ? "Can’t be negative" : "Must be more than 0")
        }
        if amount > Decimal(1_000_000_000_000) {
            return (nil, "That amount is too large")
        }
        if !ExpenseDraft.hasAtMostTwoDecimals(amount) {
            return (nil, "Use at most 2 decimal places")
        }
        return (amount, nil)
    }
}
