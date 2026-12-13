import Foundation

/// Everything the Expenses screen shows for one month — the same numbers as the
/// React app's `ExpensesPage` (`MonthView`). Amounts are in `fx.base`; expenses in
/// a currency without a rate are left out of the totals and listed in `missingCurrencies`.
public struct MonthStats: Sendable {
    public struct CategoryTotal: Identifiable, Sendable, Equatable {
        public let category: ExpenseCategory
        public let total: Decimal
        public let count: Int
        public var id: ExpenseCategory { category }
    }

    public struct DayGroup: Identifiable, Sendable {
        public let day: String
        public let expenses: [Expense]
        public let total: Decimal
        public var id: String { day }
    }

    public let month: Month
    public let isCurrentMonth: Bool
    /// This month's expenses, newest first.
    public let expenses: [Expense]
    public let total: Decimal
    /// Same days of last month for the current month (month to date), the whole
    /// previous month otherwise; nil when there was nothing to compare with.
    public let previousTotal: Decimal?
    public let elapsedDays: Int
    public let byDay: [String: Decimal]
    public let categories: [CategoryTotal]
    public let days: [DayGroup]
    public let missingCurrencies: [String]

    public var dailyAverage: Decimal { elapsedDays > 0 ? total / Decimal(elapsedDays) : 0 }
    public var topCategory: CategoryTotal? { categories.first }

    /// Relative change vs `previousTotal` (0.25 = +25%).
    public var change: Double? {
        guard let previousTotal, previousTotal > 0 else { return nil }
        return NSDecimalNumber(decimal: (total - previousTotal) / previousTotal).doubleValue
    }

    /// - Parameter expenses: this month's and the previous month's expenses (one request).
    public init(month: Month, expenses all: [Expense], fx: FxRates, today: String = CalendarDay.today()) {
        self.month = month
        let current = Month(day: today) ?? month
        isCurrentMonth = month == current
        let todayNumber = Int(today.suffix(2)) ?? 1

        let inMonth = all
            .filter { month.contains(day: $0.date) }
            .sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
        expenses = inMonth

        var missing = Set<String>()
        func converted(_ e: Expense) -> Decimal? {
            let value = fx.convert(e.amount, from: e.currency)
            if value == nil { missing.insert(e.currency) }
            return value
        }

        var total: Decimal = 0
        var byDay: [String: Decimal] = [:]
        var byCategory: [ExpenseCategory: (Decimal, Int)] = [:]
        var dayTotals: [String: Decimal] = [:]
        for e in inMonth {
            guard let value = converted(e) else { continue }
            total += value
            byDay[e.date, default: 0] += value
            dayTotals[e.date, default: 0] += value
            let entry = byCategory[e.category] ?? (0, 0)
            byCategory[e.category] = (entry.0 + value, entry.1 + 1)
        }
        self.total = total
        self.byDay = byDay

        // Month to date vs the same days of last month; whole months otherwise.
        let previousMonth = month.adding(-1)
        let dayLimit = isCurrentMonth ? todayNumber : 31
        let previous = all.filter { previousMonth.contains(day: $0.date) && (Int($0.date.suffix(2)) ?? 0) <= dayLimit }
        let previousSum = previous.compactMap(converted).reduce(0, +)
        previousTotal = previous.isEmpty ? nil : previousSum

        elapsedDays = isCurrentMonth ? todayNumber : month.dayCount
        categories = byCategory
            .map { CategoryTotal(category: $0.key, total: $0.value.0, count: $0.value.1) }
            .sorted { $0.total > $1.total || ($0.total == $1.total && $0.category.rawValue < $1.category.rawValue) }
        days = Dictionary(grouping: inMonth, by: \.date)
            .map { DayGroup(day: $0.key, expenses: $0.value, total: dayTotals[$0.key] ?? 0) }
            .sorted { $0.day > $1.day }
        missingCurrencies = missing.sorted()
    }
}
