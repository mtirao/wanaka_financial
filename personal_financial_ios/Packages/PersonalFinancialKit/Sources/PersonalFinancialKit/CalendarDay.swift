import Foundation

/// Calendar dates as the BFF sends them: `YYYY-MM-DD` strings meaning a local day
/// (never parsed as UTC midnight — same rule as the React app's `parseIsoDate`).
public enum CalendarDay {
    static var calendar: Calendar { Calendar.current }

    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func date(from day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    public static func today(calendar: Calendar = .current) -> String {
        string(from: Date(), calendar: calendar)
    }

    public static func monthsAgo(_ months: Int, from date: Date = Date(), calendar: Calendar = .current) -> String {
        let shifted = calendar.date(byAdding: .month, value: -months, to: date) ?? date
        return string(from: shifted, calendar: calendar)
    }
}

/// A calendar month, identified like the React app's `?month=YYYY-MM`.
public struct Month: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// The month containing `day` (`YYYY-MM-DD`).
    public init?(day: String) {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        self.init(year: parts[0], month: parts[1])
    }

    public static func current(calendar: Calendar = .current) -> Month {
        Month(day: CalendarDay.today(calendar: calendar))!
    }

    public var description: String { String(format: "%04d-%02d", year, month) }

    public func adding(_ months: Int) -> Month {
        let index = year * 12 + (month - 1) + months
        return Month(year: index / 12, month: index % 12 + 1)
    }

    public var dayCount: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: year, month: month, day: 1))!
        return calendar.range(of: .day, in: .month, for: date)!.count
    }

    public var firstDay: String { "\(self)-01" }
    public var lastDay: String { String(format: "%@-%02d", description, dayCount) }

    public func day(_ n: Int) -> String { String(format: "%@-%02d", description, n) }

    public func contains(day: String) -> Bool { day.hasPrefix(description + "-") }

    public static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
}
