import Foundation
import Testing
@testable import PersonalFinancialKit
import WanakaAPI

@Suite struct ErrorParsingTests {
    @Test func bffEnvelope() {
        let e = APIClient.error(status: 401, body: Data(#"{"error":"session_expired","message":"Your session has expired."}"#.utf8))
        #expect(e == APIError(status: 401, code: "session_expired", message: "Your session has expired."))
        #expect(e.isUnauthorized)
    }

    @Test func serviceEnvelopeWithFields() {
        let body = #"{"errorCode":"VALIDATION_FAILED","errorMessage":"Some fields are invalid.","errorDetails":{"fields":{"amount":"Use at most 2 decimal places"}}}"#
        let e = APIClient.error(status: 422, body: Data(body.utf8))
        #expect(e.code == "VALIDATION_FAILED")
        #expect(e.errorDescription == "Some fields are invalid. amount: Use at most 2 decimal places")
    }

    @Test func nonJSONBody() {
        let e = APIClient.error(status: 502, body: Data("Bad Gateway".utf8))
        #expect(e.status == 502)
        #expect(!e.message.isEmpty)
    }
}

@Suite struct UserMappingTests {
    @Test func claimsUserWithEmailLogin() {
        let u = Components.Schemas.UserDTO(emailVerified: true, id: "user-1", username: "ana@example.com").toUser()
        #expect(u == User(id: "user-1", email: "ana@example.com", name: "ana"))
    }

    @Test func plainUsername() {
        let u = Components.Schemas.UserDTO(emailVerified: true, id: "tenant-9", username: "marcos").toUser()
        #expect(u == User(id: "tenant-9", email: "", name: "marcos"))
    }
}

@Suite struct MonthTests {
    @Test func arithmeticAndBounds() {
        let m = Month(year: 2026, month: 1)
        #expect(m.adding(-1) == Month(year: 2025, month: 12))
        #expect(m.adding(13) == Month(year: 2027, month: 2))
        #expect(Month(year: 2028, month: 2).dayCount == 29)
        #expect(Month(year: 2026, month: 12).lastDay == "2026-12-31")
        #expect(Month(day: "2026-11-05") == Month(year: 2026, month: 11))
        #expect(m.contains(day: "2026-01-31") && !m.contains(day: "2026-02-01"))
    }

    @Test func localDayRoundTrip() {
        let date = CalendarDay.date(from: "2026-03-29")!
        #expect(CalendarDay.string(from: date) == "2026-03-29")
    }
}

@Suite struct MonthStatsTests {
    static func expense(_ id: String, _ date: String, _ amount: Decimal, _ category: ExpenseCategory, _ currency: String = "USD") -> Expense {
        Expense(id: id, date: date, amount: amount, currency: currency, category: category, description: nil,
                createdAt: date + "T10:00:00Z", updatedAt: date + "T10:00:00Z")
    }

    static let fx = FxRates(base: "USD", asOf: "2026-12-02", source: "test", rates: ["USD": 1, "EUR": 0.92])

    // Same fixture as the React app's expenses e2e test.
    static let fixture = [
        expense("a", "2026-12-01", Decimal(string: "85.4")!, .groceries),
        expense("b", "2026-12-02", 12, .transportation),
        expense("c", "2026-12-02", 50, .entertainment, "EUR"),
        expense("d", "2026-11-02", 100, .groceries),
        expense("f", "2026-11-15", 45, .fitness),
        expense("x", "2026-12-02", 7, .other, "XYZ"),
    ]

    @Test func currentMonthTotalsAndComparison() {
        let stats = MonthStats(month: Month(year: 2026, month: 12), expenses: Self.fixture, fx: Self.fx, today: "2026-12-02")
        #expect(stats.isCurrentMonth)
        #expect(stats.expenses.count == 4)
        #expect(abs(NSDecimalNumber(decimal: stats.total).doubleValue - 151.75) < 0.005)
        #expect(stats.previousTotal == 100)                      // only Nov 1–2 count month-to-date
        #expect(abs((stats.change ?? 0) - 0.5175) < 0.0001)
        #expect(stats.elapsedDays == 2)
        #expect(stats.topCategory?.category == .groceries)
        #expect(stats.missingCurrencies == ["XYZ"])
        #expect(stats.days.map(\.day) == ["2026-12-02", "2026-12-01"])
    }

    @Test func pastMonthUsesWholeMonths() {
        let stats = MonthStats(month: Month(year: 2026, month: 11), expenses: Self.fixture, fx: Self.fx, today: "2026-12-02")
        #expect(!stats.isCurrentMonth)
        #expect(stats.total == 145)
        #expect(stats.previousTotal == nil)
        #expect(stats.elapsedDays == 30)
    }
}

@Suite struct DraftTests {
    let us = Locale(identifier: "en_US")
    let es = Locale(identifier: "es_AR")

    @Test func parsesLocaleAmounts() {
        #expect(ExpenseDraft.parseAmount("12.50", locale: us) == Decimal(string: "12.5"))
        #expect(ExpenseDraft.parseAmount("1,234.5", locale: us) == Decimal(string: "1234.5"))
        #expect(ExpenseDraft.parseAmount("12,50", locale: es) == Decimal(string: "12.5"))
        #expect(ExpenseDraft.parseAmount("12.50", locale: es) == Decimal(string: "12.5"))
        #expect(ExpenseDraft.parseAmount("12a", locale: us) == nil)
        #expect(ExpenseDraft.parseAmount("", locale: us) == nil)
    }

    @Test func validatesLikeTheWebForm() throws {
        let today = CalendarDay.date(from: "2026-12-02")!
        var draft = ExpenseDraft(amountText: "", currency: "USD", category: .groceries, date: today)
        guard case .failure(let e1) = draft.validate(today: today, locale: us) else { Issue.record("expected failure"); return }
        #expect(e1.fields[.amount] == "Enter an amount")

        draft.amountText = "1.555"
        draft.date = CalendarDay.date(from: "2026-12-05")!
        draft.description = String(repeating: "x", count: 121)
        guard case .failure(let e2) = draft.validate(today: today, locale: us) else { Issue.record("expected failure"); return }
        #expect(e2.fields == [.amount: "Use at most 2 decimal places", .date: "Date can’t be in the future", .description: "Keep it under 120 characters"])

        draft = ExpenseDraft(amountText: "12.5", currency: "EUR", category: .dining, date: today, description: "  Lunch ")
        let input = try draft.validate(today: today, locale: us).get()
        #expect(input == ExpenseInput(date: "2026-12-02", amount: Decimal(string: "12.5")!, currency: "EUR", category: .dining, description: "Lunch"))
    }

    @Test func editingPrefillsTheForm() {
        let e = MonthStatsTests.expense("a", "2026-12-01", Decimal(string: "85.4")!, .groceries)
        let draft = ExpenseDraft(expense: e, locale: es)
        #expect(draft.amountText == "85,4")
        #expect(CalendarDay.string(from: draft.date) == "2026-12-01")
    }
}

@Suite struct FxTests {
    @Test func converts() {
        let fx = FxRates(base: "EUR", asOf: "", source: "", rates: ["EUR": 1, "USD": 1 / 0.92])
        #expect(fx.convert(100, from: "EUR") == 100)
        #expect(abs(NSDecimalNumber(decimal: fx.convert(100, from: "USD")!).doubleValue - 92) < 0.0001)
        #expect(fx.convert(1, from: "XYZ") == nil)
    }
}
