import Foundation
import Testing
import PersonalFinancialKit

/// Opt-in end-to-end test against a running wanaka_bff (it creates and deletes one expense):
///
///     PF_LIVE_BFF=http://localhost:4000/api PF_LIVE_USER=… PF_LIVE_PASSWORD=… swift test
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PF_LIVE_BFF"] != nil))
struct LiveBFFTests {
    @Test func signInExpenseCrudSignOut() async throws {
        let env = ProcessInfo.processInfo.environment
        let config = URLSessionConfiguration.ephemeral           // its own in-memory cookie jar
        let api = BFFAPI(client: APIClient(baseURL: URL(string: env["PF_LIVE_BFF"]!)!, session: URLSession(configuration: config)))

        #expect(try await api.currentUser() == nil)
        let user = try await api.login(LoginCredentials(username: env["PF_LIVE_USER"] ?? "", password: env["PF_LIVE_PASSWORD"] ?? "", rememberMe: true))
        #expect(try await api.currentUser()?.id == user.id)        // the cookie session works

        let prefs = try await api.preferences()
        let fx = try await api.fxRates(base: prefs.baseCurrency)
        #expect(fx.base == prefs.baseCurrency)

        let today = CalendarDay.today()
        let created = try await api.createExpense(ExpenseInput(date: today, amount: Decimal(string: "9.99")!, currency: "USD",
                                                               category: .dining, description: "Live test coffee"))
        let month = Month.current()
        #expect(try await api.expenses(from: month.firstDay, to: month.lastDay).contains { $0.id == created.id })

        let updated = try await api.updateExpense(id: created.id, ExpenseInput(date: today, amount: 11, currency: "USD", category: .dining, description: nil))
        #expect(updated.amount == 11 && updated.description == nil)

        await #expect(throws: APIError.self) {
            try await api.createExpense(ExpenseInput(date: today, amount: Decimal(string: "1.555")!, currency: "USD", category: .other, description: nil))
        }

        try await api.deleteExpense(id: created.id)
        #expect(try await !api.expenses(from: month.firstDay, to: month.lastDay).contains { $0.id == created.id })

        try await api.logout()
        #expect(try await api.currentUser() == nil)
    }
}
