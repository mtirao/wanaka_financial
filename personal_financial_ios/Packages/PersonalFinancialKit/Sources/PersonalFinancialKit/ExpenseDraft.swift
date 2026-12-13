import Foundation

/// The add/edit form's state and its rules — the React app's `expenseSchema`
/// plus wanaka_financial's "at most 2 decimal places".
public struct ExpenseDraft: Equatable, Sendable {
    public var amountText: String
    public var currency: String
    public var category: ExpenseCategory
    public var date: Date
    public var includeTime: Bool
    public var time: Date
    public var description: String

    public init(
        amountText: String = "",
        currency: String,
        category: ExpenseCategory,
        date: Date = Date(),
        includeTime: Bool = false,
        time: Date = Date(),
        description: String = ""
    ) {
        self.amountText = amountText
        self.currency = currency
        self.category = category
        self.date = date
        self.includeTime = includeTime
        self.time = time
        self.description = description
    }

    public init(expense: Expense, locale: Locale = .current) {
        let parsedTime = expense.spentTime.flatMap { ExpenseDraft.parseTime($0) }
        self.init(
            amountText: ExpenseDraft.format(expense.amount, locale: locale),
            currency: expense.currency,
            category: expense.category,
            date: CalendarDay.date(from: expense.date) ?? Date(),
            includeTime: parsedTime != nil,
            time: parsedTime ?? Date(),
            description: expense.description ?? ""
        )
    }

    public enum Field: String, Sendable { case amount, date, description }

    /// The input to send, or the problems per field.
    public func validate(today: Date = Date(), locale: Locale = .current, calendar: Calendar = .current) -> Result<ExpenseInput, ValidationErrors> {
        var errors: [Field: String] = [:]
        let amount = ExpenseDraft.parseAmount(amountText, locale: locale)
        if let amount {
            if amount <= 0 { errors[.amount] = "Must be more than 0" }
            else if amount > 1_000_000_000_000 { errors[.amount] = "That amount is too large" }
            else if !ExpenseDraft.hasAtMostTwoDecimals(amount) { errors[.amount] = "Use at most 2 decimal places" }
        } else {
            errors[.amount] = "Enter an amount"
        }
        let day = CalendarDay.string(from: date, calendar: calendar)
        if day > CalendarDay.string(from: today, calendar: calendar) { errors[.date] = "Date can’t be in the future" }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 120 { errors[.description] = "Keep it under 120 characters" }

        guard errors.isEmpty, let amount else { return .failure(ValidationErrors(fields: errors)) }
        let spentTime = includeTime ? ExpenseDraft.formatTime(time, calendar: calendar) : nil
        return .success(ExpenseInput(date: day, spentTime: spentTime, amount: amount, currency: currency, category: category,
                                     description: text.isEmpty ? nil : text))
    }

    public static func formatTime(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    public static func parseTime(_ hm: String, calendar: Calendar = .current) -> Date? {
        let parts = hm.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return calendar.date(bySettingHour: h, minute: m, second: 0, of: Date())
    }

    /// Accepts the locale's decimal separator ("12,50" in es/de/fr…) and also a dot
    /// ("12.50"), as the decimal pad shows the locale's separator. Spaces are ignored.
    public static func parseAmount(_ text: String, locale: Locale = .current) -> Decimal? {
        var s = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        guard !s.isEmpty else { return nil }
        let separator = locale.decimalSeparator ?? "."
        if separator != ".", s.contains(separator) {
            s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: separator, with: ".")
        } else if separator == "." {
            s = s.replacingOccurrences(of: ",", with: "")
        }
        guard s.range(of: #"^(\d+(\.\d*)?|\.\d+)$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func hasAtMostTwoDecimals(_ value: Decimal) -> Bool {
        var scaled = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return rounded == scaled
    }

    static func format(_ value: Decimal, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter.string(from: value as NSDecimalNumber) ?? "\(value)"
    }
}

public struct ValidationErrors: Error, Equatable, Sendable {
    public let fields: [ExpenseDraft.Field: String]
}
