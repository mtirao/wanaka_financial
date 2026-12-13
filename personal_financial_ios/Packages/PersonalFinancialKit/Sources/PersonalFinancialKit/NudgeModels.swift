import Foundation

public let defaultImpulsiveCategories: [ExpenseCategory] = [.dining, .shopping, .entertainment]

public struct NudgeTriggerTime: Codable, Equatable, Hashable, Sendable {
    public let day: String
    public let hour: Int
    public let minute: Int

    public init(day: String, hour: Int, minute: Int) {
        self.day = day
        self.hour = hour
        self.minute = minute
    }

    /// Apple Calendar weekday integer (Sunday = 1 ... Saturday = 7).
    public var calendarWeekday: Int? {
        switch day {
        case "Sunday": 1
        case "Monday": 2
        case "Tuesday": 3
        case "Wednesday": 4
        case "Thursday": 5
        case "Friday": 6
        case "Saturday": 7
        default: nil
        }
    }

    public var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public var displaySchedule: String {
        "\(day) at \(formattedTime)"
    }
}

public struct RiskCluster: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(day)-\(category.rawValue)-\(hour)" }
    public let day: String
    public let category: ExpenseCategory
    public let hour: Int
    public let transactionCount: Int
    public let totalSpent: Decimal
    public let averageSpent: Decimal
    public let vulnerabilityScore: Double

    public init(
        day: String,
        category: ExpenseCategory,
        hour: Int,
        transactionCount: Int,
        totalSpent: Decimal,
        averageSpent: Decimal,
        vulnerabilityScore: Double
    ) {
        self.day = day
        self.category = category
        self.hour = hour
        self.transactionCount = transactionCount
        self.totalSpent = totalSpent
        self.averageSpent = averageSpent
        self.vulnerabilityScore = vulnerabilityScore
    }
}

public struct NudgeGoal: Codable, Equatable, Hashable, Sendable {
    public var goalName: String
    public var targetAmount: Decimal
    public var currentAmount: Decimal
    public var rescuedCashTotal: Decimal
    public var currency: String
    public var targetCategories: [ExpenseCategory]
    public var notificationsEnabled: Bool
    public var progressPct: Int
    public let createdAt: String
    public let updatedAt: String

    public init(
        goalName: String,
        targetAmount: Decimal,
        currentAmount: Decimal,
        rescuedCashTotal: Decimal,
        currency: String,
        targetCategories: [ExpenseCategory],
        notificationsEnabled: Bool,
        progressPct: Int,
        createdAt: String,
        updatedAt: String
    ) {
        self.goalName = goalName
        self.targetAmount = targetAmount
        self.currentAmount = currentAmount
        self.rescuedCashTotal = rescuedCashTotal
        self.currency = currency
        self.targetCategories = targetCategories
        self.notificationsEnabled = notificationsEnabled
        self.progressPct = progressPct
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct UpsertNudgeGoalInput: Equatable, Sendable {
    public var goalName: String
    public var targetAmount: Decimal
    public var currentAmount: Decimal?
    public var currency: String
    public var targetCategories: [ExpenseCategory]
    public var notificationsEnabled: Bool

    public init(
        goalName: String,
        targetAmount: Decimal,
        currentAmount: Decimal? = nil,
        currency: String,
        targetCategories: [ExpenseCategory] = defaultImpulsiveCategories,
        notificationsEnabled: Bool = true
    ) {
        self.goalName = goalName
        self.targetAmount = targetAmount
        self.currentAmount = currentAmount
        self.currency = currency
        self.targetCategories = targetCategories
        self.notificationsEnabled = notificationsEnabled
    }
}

public struct NudgePrediction: Codable, Equatable, Hashable, Sendable {
    public let loggedNudgeId: String
    public let calculatedAt: String
    public let currency: String
    public let analyzedExpensesCount: Int
    public let criticalDay: String
    public let criticalCategory: ExpenseCategory
    public let averageCriticalHour: Int
    public let vulnerabilityScore: Double
    public let estimatedSavings: Decimal
    public let triggerTime: NudgeTriggerTime
    public let suggestedMessage: String
    public let topClusters: [RiskCluster]
    public let missingRates: [String]

    public init(
        loggedNudgeId: String,
        calculatedAt: String,
        currency: String,
        analyzedExpensesCount: Int,
        criticalDay: String,
        criticalCategory: ExpenseCategory,
        averageCriticalHour: Int,
        vulnerabilityScore: Double,
        estimatedSavings: Decimal,
        triggerTime: NudgeTriggerTime,
        suggestedMessage: String,
        topClusters: [RiskCluster],
        missingRates: [String]
    ) {
        self.loggedNudgeId = loggedNudgeId
        self.calculatedAt = calculatedAt
        self.currency = currency
        self.analyzedExpensesCount = analyzedExpensesCount
        self.criticalDay = criticalDay
        self.criticalCategory = criticalCategory
        self.averageCriticalHour = averageCriticalHour
        self.vulnerabilityScore = vulnerabilityScore
        self.estimatedSavings = estimatedSavings
        self.triggerTime = triggerTime
        self.suggestedMessage = suggestedMessage
        self.topClusters = topClusters
        self.missingRates = missingRates
    }
}

public enum NudgeOutcome: String, Codable, Equatable, Hashable, Sendable {
    case pending
    case avoided
    case spent
    case dismissed
}

public enum ResolveNudgeOutcome: String, Codable, Equatable, Hashable, Sendable {
    case avoided
    case spent
    case dismissed
}

public struct NudgeLog: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let criticalDay: String
    public let criticalCategory: ExpenseCategory
    public let criticalHour: Int
    public let triggerTime: NudgeTriggerTime
    public let vulnerabilityScore: Double
    public let nudgeMessage: String
    public let estimatedSaved: Decimal
    public let currency: String
    public let outcome: NudgeOutcome
    public let actualSaved: Decimal?
    public let createdAt: String
    public let resolvedAt: String?

    public init(
        id: String,
        criticalDay: String,
        criticalCategory: ExpenseCategory,
        criticalHour: Int,
        triggerTime: NudgeTriggerTime,
        vulnerabilityScore: Double,
        nudgeMessage: String,
        estimatedSaved: Decimal,
        currency: String,
        outcome: NudgeOutcome,
        actualSaved: Decimal?,
        createdAt: String,
        resolvedAt: String?
    ) {
        self.id = id
        self.criticalDay = criticalDay
        self.criticalCategory = criticalCategory
        self.criticalHour = criticalHour
        self.triggerTime = triggerTime
        self.vulnerabilityScore = vulnerabilityScore
        self.nudgeMessage = nudgeMessage
        self.estimatedSaved = estimatedSaved
        self.currency = currency
        self.outcome = outcome
        self.actualSaved = actualSaved
        self.createdAt = createdAt
        self.resolvedAt = resolvedAt
    }
}

public struct ResolveNudgeInput: Equatable, Sendable {
    public var outcome: ResolveNudgeOutcome
    public var actualSaved: Decimal?

    public init(outcome: ResolveNudgeOutcome, actualSaved: Decimal? = nil) {
        self.outcome = outcome
        self.actualSaved = actualSaved
    }
}

public struct NudgeStats: Codable, Equatable, Hashable, Sendable {
    public let totalNudges: Int
    public let pendingCount: Int
    public let avoidedCount: Int
    public let spentCount: Int
    public let dismissedCount: Int
    public let avoidanceRatePct: Int
    public let rescuedCashTotal: Decimal
    public let currency: String

    public init(
        totalNudges: Int,
        pendingCount: Int,
        avoidedCount: Int,
        spentCount: Int,
        dismissedCount: Int,
        avoidanceRatePct: Int,
        rescuedCashTotal: Decimal,
        currency: String
    ) {
        self.totalNudges = totalNudges
        self.pendingCount = pendingCount
        self.avoidedCount = avoidedCount
        self.spentCount = spentCount
        self.dismissedCount = dismissedCount
        self.avoidanceRatePct = avoidanceRatePct
        self.rescuedCashTotal = rescuedCashTotal
        self.currency = currency
    }
}

public struct NudgeDashboard: Codable, Equatable, Hashable, Sendable {
    public let goal: NudgeGoal?
    public let stats: NudgeStats
    public let recentNudges: [NudgeLog]

    public init(goal: NudgeGoal?, stats: NudgeStats, recentNudges: [NudgeLog]) {
        self.goal = goal
        self.stats = stats
        self.recentNudges = recentNudges
    }
}

public struct NudgeGoalDraft: Equatable, Sendable {
    public var goalName: String
    public var targetText: String
    public var currentText: String
    public var currency: String
    public var targetCategories: Set<ExpenseCategory>
    public var notificationsEnabled: Bool

    public init(
        goalName: String = "",
        targetText: String = "",
        currentText: String = "0",
        currency: String = "USD",
        targetCategories: Set<ExpenseCategory> = Set(defaultImpulsiveCategories),
        notificationsEnabled: Bool = true
    ) {
        self.goalName = goalName
        self.targetText = targetText
        self.currentText = currentText
        self.currency = currency
        self.targetCategories = targetCategories
        self.notificationsEnabled = notificationsEnabled
    }

    public init(goal: NudgeGoal, locale: Locale = .current) {
        self.init(
            goalName: goal.goalName,
            targetText: ExpenseDraft.format(goal.targetAmount, locale: locale),
            currentText: ExpenseDraft.format(goal.currentAmount, locale: locale),
            currency: goal.currency,
            targetCategories: Set(goal.targetCategories),
            notificationsEnabled: goal.notificationsEnabled
        )
    }

    public enum Field: String, Hashable, Sendable {
        case goalName, targetAmount, currentAmount, targetCategories
    }

    public func validate(locale: Locale = .current) -> Result<UpsertNudgeGoalInput, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]
        let trimmedName = goalName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            errors[.goalName] = "Give your savings goal a name"
        } else if trimmedName.count > 80 {
            errors[.goalName] = "Keep it under 80 characters"
        }

        let target = ExpenseDraft.parseAmount(targetText, locale: locale)
        if let target {
            if target <= 0 { errors[.targetAmount] = "Must be more than 0" }
            else if target > 1_000_000_000_000 { errors[.targetAmount] = "That amount is too large" }
            else if !ExpenseDraft.hasAtMostTwoDecimals(target) { errors[.targetAmount] = "Use at most 2 decimal places" }
        } else {
            errors[.targetAmount] = "Enter a target amount"
        }

        let current: Decimal?
        if currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current = 0
        } else if let parsed = ExpenseDraft.parseAmount(currentText, locale: locale) {
            if parsed < 0 { errors[.currentAmount] = "Cannot be negative" }
            else if parsed > 1_000_000_000_000 { errors[.currentAmount] = "That amount is too large" }
            else if !ExpenseDraft.hasAtMostTwoDecimals(parsed) { errors[.currentAmount] = "Use at most 2 decimal places" }
            current = parsed
        } else {
            errors[.currentAmount] = "Enter a valid number"
            current = nil
        }

        if targetCategories.isEmpty {
            errors[.targetCategories] = "Select at least one category to monitor"
        }

        guard errors.isEmpty, let target, let current else {
            return .failure(FieldValidationErrors(fields: errors))
        }

        let orderedCats = ExpenseCategory.allCases.filter { targetCategories.contains($0) }
        return .success(UpsertNudgeGoalInput(
            goalName: trimmedName,
            targetAmount: target,
            currentAmount: current,
            currency: currency,
            targetCategories: orderedCats,
            notificationsEnabled: notificationsEnabled
        ))
    }
}
