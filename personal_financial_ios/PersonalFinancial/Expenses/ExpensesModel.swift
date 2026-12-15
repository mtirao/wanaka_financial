import Foundation
import Observation
import PersonalFinancialKit

/// One month of expenses (plus the previous month, for the comparison) and the
/// rates to convert them into the user's base currency.
@MainActor @Observable
final class ExpensesModel {
    private let session: SessionStore

    private(set) var month = Month.current()
    private(set) var expenses: [Expense] = []
    private(set) var fx: FxRates?
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var loadError: String?
    /// The last load failed because the server couldn't be reached.
    private(set) var isOffline = false
    /// Short confirmation shown over the list (e.g. "Saved on this iPhone…").
    var toast: String?

    private let sync = SyncService.shared

    init(session: SessionStore) { self.session = session }

    /// Server expenses plus the ones waiting in the outbox. Offline without rates
    /// yet, only base-currency items can be totalled.
    var stats: MonthStats? {
        guard fx != nil || !sync.pending.isEmpty || isOffline else { return nil }
        let rates = fx ?? FxRates(base: baseCurrency, asOf: CalendarDay.today(), source: "no rates offline", rates: [baseCurrency: 1])
        return MonthStats(month: month, expenses: expenses + sync.pending.map(\.asExpense), fx: rates)
    }

    enum SaveOutcome { case saved, savedOffline }

    var isCurrentMonth: Bool { month == Month.current() }
    var baseCurrency: String { session.preferences.baseCurrency }

    func show(_ month: Month) async {
        guard month <= Month.current() else { return }
        self.month = month
        await load()
    }

    func load() async {
        let month = month
        let base = baseCurrency
        isLoading = true
        defer { isLoading = false }
        do {
            async let list = session.run { try await $0.expenses(from: month.adding(-1).firstDay, to: month.lastDay) }
            async let rates = session.run { try await $0.fxRates(base: base) }
            let (loaded, loadedRates) = try await (list, rates)
            guard month == self.month, base == baseCurrency else { return }   // a newer load wins
            expenses = loaded
            fx = loadedRates
            loadError = nil
            isOffline = false
            hasLoaded = true
        } catch let error as APIError where error.isNetworkFailure {
            isOffline = true                                           // keep what we have; offline banner
            loadError = nil
        } catch {
            isOffline = false
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// New expenses that can't reach the server go to the outbox; waiting items are
    /// edited in place. Editing a synced expense needs a connection.
    @discardableResult
    func save(_ input: ExpenseInput, editing: Expense?) async throws -> SaveOutcome {
        if let editing, let pendingId = PendingExpense.id(fromExpenseId: editing.id) {
            await sync.update(id: pendingId, input: input)
            return .savedOffline
        }
        if let editing {
            _ = try await session.run { try await $0.updateExpense(id: editing.id, input) }
            await load()
            NotificationCenter.default.post(name: .expensesDidChange, object: self)
            return .saved
        }
        do {
            _ = try await session.run { try await $0.createExpense(input) }
            await load()
            NotificationCenter.default.post(name: .expensesDidChange, object: self)
            return .saved
        } catch let error as APIError where error.isNetworkFailure {
            await sync.enqueue(input)
            isOffline = true
            toast = "Saved on this iPhone — it will sync when you’re back online."
            return .savedOffline
        }
    }

    func delete(_ expense: Expense) async throws {
        if let pendingId = PendingExpense.id(fromExpenseId: expense.id) {
            await sync.remove(id: pendingId)
            return
        }
        try await session.run { try await $0.deleteExpense(id: expense.id) }
        expenses.removeAll { $0.id == expense.id }                    // feels instant
        await load()
        NotificationCenter.default.post(name: .expensesDidChange, object: self)
    }
}
