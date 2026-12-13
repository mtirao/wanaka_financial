import Foundation
import Network
import Observation
import PersonalFinancialKit

extension Notification.Name {
    /// Expenses changed outside the month screen (sync, Siri / Shortcuts): reload.
    static let expensesDidChange = Notification.Name("expensesDidChange")
    /// Assets, debts, or valuations changed: reload Overview & Holdings.
    static let holdingsDidChange = Notification.Name("holdingsDidChange")
}

/// The offline outbox for the signed-in user: what's waiting, connectivity, and
/// syncing — when the network comes back, the app becomes active, the user signs
/// in, or pulls to refresh. Shared by the UI and the App Intents (same process).
@MainActor @Observable
final class SyncService {
    static let shared = SyncService()

    let outbox = ExpenseOutbox(fileURL: URL.applicationSupportDirectory.appending(path: "outbox.json"))
    private(set) var pending: [PendingExpense] = []
    private(set) var isOnline = true
    private(set) var isSyncing = false

    private var userId: String?
    private weak var session: SessionStore?
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in SyncService.shared.setOnline(online) }
        }
        monitor.start(queue: DispatchQueue(label: "SyncService.network"))
    }

    var waitingCount: Int { pending.filter { !$0.isRejected }.count }

    func pendingItem(forExpenseId id: String) -> PendingExpense? {
        guard let uuid = PendingExpense.id(fromExpenseId: id) else { return nil }
        return pending.first { $0.id == uuid }
    }

    // MARK: - Session

    func signedIn(userId: String, session: SessionStore) async {
        self.userId = userId
        self.session = session
        await refresh()
        await syncNow()
    }

    func signedOut() {
        userId = nil
        pending = []                       // items stay on disk for when that user signs in again
    }

    // MARK: - Queue

    func refresh() async {
        guard let userId else { pending = []; return }
        pending = await outbox.items(for: userId)
    }

    func enqueue(_ input: ExpenseInput) async {
        guard let userId else { return }
        await outbox.add(input, userId: userId)
        await refresh()
    }

    func update(id: UUID, input: ExpenseInput) async {
        await outbox.update(id: id, input: input)
        await refresh()
        await syncNow()
    }

    func remove(id: UUID) async {
        await outbox.remove(id: id)
        await refresh()
    }

    // MARK: - Sync

    func syncNow() async {
        await refresh()
        guard let userId, let session, !isSyncing, waitingCount > 0 else { return }
        isSyncing = true
        defer { isSyncing = false }
        let report = await outbox.sync(userId: userId, api: session.api)
        await refresh()
        if report.synced > 0 { NotificationCenter.default.post(name: .expensesDidChange, object: nil) }
        if report.sessionExpired {
            session.signOutLocally(notice: "Your session has expired. Sign in to sync the expenses saved on this iPhone.")
        }
    }

    private func setOnline(_ online: Bool) {
        let cameBack = online && !isOnline
        isOnline = online
        if cameBack { Task { await syncNow() } }
    }
}
