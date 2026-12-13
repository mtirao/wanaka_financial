import Foundation

/// An expense recorded without a connection, waiting to be sent to the BFF.
public struct PendingExpense: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Owner (the session user's id): items are only synced for that user.
    public let userId: String
    public var input: ExpenseInput
    public let queuedAt: Date
    /// Send attempts that may have reached the server (used to avoid duplicates).
    public var attempts: Int
    /// The server refused it (e.g. 422); not retried until edited.
    public var rejection: String?

    public var isRejected: Bool { rejection != nil }

    /// Shown in lists and totals next to synced expenses.
    public var asExpense: Expense {
        let stamp = ISO8601DateFormatter().string(from: queuedAt)
        return Expense(id: PendingExpense.idPrefix + id.uuidString, date: input.date, amount: input.amount,
                       currency: input.currency, category: input.category, description: input.description,
                       createdAt: stamp, updatedAt: stamp)
    }

    public static let idPrefix = "pending:"

    /// The outbox id behind an `asExpense` id, if it is one.
    public static func id(fromExpenseId expenseId: String) -> UUID? {
        guard expenseId.hasPrefix(idPrefix) else { return nil }
        return UUID(uuidString: String(expenseId.dropFirst(idPrefix.count)))
    }
}

public struct SyncReport: Equatable, Sendable {
    public var synced = 0
    public var rejected = 0
    public var remaining = 0
    /// Stopped because the server couldn't be reached.
    public var offline = false
    /// Stopped because the session is gone (401) — sign in again, items are kept.
    public var sessionExpired = false

    public init() {}
}

/// Expenses created offline, persisted as JSON so they survive restarts, and sent
/// in order when `sync` runs. An actor: the app UI, App Intents and network
/// callbacks may all use it.
public actor ExpenseOutbox {
    private let fileURL: URL
    private var items: [PendingExpense]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        items = (try? JSONDecoder.outbox.decode([PendingExpense].self, from: Data(contentsOf: fileURL))) ?? []
    }

    public func items(for userId: String) -> [PendingExpense] {
        items.filter { $0.userId == userId }
    }

    @discardableResult
    public func add(_ input: ExpenseInput, userId: String, now: Date = Date()) -> PendingExpense {
        let item = PendingExpense(id: UUID(), userId: userId, input: input, queuedAt: now, attempts: 0, rejection: nil)
        items.append(item)
        persist()
        return item
    }

    /// Edit a waiting item (clears a rejection so it is retried).
    public func update(id: UUID, input: ExpenseInput) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].input = input
        items[index].rejection = nil
        persist()
    }

    public func remove(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    /// Sends the user's waiting items, oldest first. Stops at the first network
    /// failure or 401 (keeping the rest); a refused item (4xx) is marked and skipped.
    public func sync(userId: String, api: BFFAPI) async -> SyncReport {
        var report = SyncReport()
        for item in items(for: userId) where !item.isRejected {
            // A previous attempt may have reached the server with the response lost.
            if item.attempts > 0 {
                do {
                    if try await alreadyOnServer(item, api: api) {
                        remove(id: item.id)
                        report.synced += 1
                        continue
                    }
                } catch let error as APIError {
                    if stop(on: error, report: &report) { break }
                } catch {}
            }

            do {
                _ = try await api.createExpense(item.input)
                remove(id: item.id)
                report.synced += 1
            } catch let error as APIError {
                if error.isNetworkFailure || (error.status ?? 0) >= 500 {
                    mutate(item.id) { $0.attempts += 1 }
                }
                if stop(on: error, report: &report) { break }
                if let status = error.status, (400..<500).contains(status) {
                    mutate(item.id) { $0.rejection = error.errorDescription ?? error.message }
                    report.rejected += 1
                }
            } catch {
                mutate(item.id) { $0.attempts += 1 }
                report.offline = true
                break
            }
        }
        report.remaining = items(for: userId).count
        return report
    }

    // MARK: - Helpers

    /// True when the error means: stop syncing for now.
    private func stop(on error: APIError, report: inout SyncReport) -> Bool {
        if error.isNetworkFailure { report.offline = true; return true }
        if error.isUnauthorized { report.sessionExpired = true; return true }
        if (error.status ?? 0) >= 500 { report.offline = true; return true }
        return false
    }

    /// Same fields, created on the server around or after the time it was queued.
    private func alreadyOnServer(_ item: PendingExpense, api: BFFAPI) async throws -> Bool {
        let sameDay = try await api.expenses(from: item.input.date, to: item.input.date)
        let earliest = item.queuedAt.addingTimeInterval(-120)
        return sameDay.contains { e in
            e.amount == item.input.amount && e.currency == item.input.currency && e.category == item.input.category
                && (e.description ?? "") == (item.input.description ?? "")
                && (ExpenseOutbox.parse(e.createdAt).map { $0 >= earliest } ?? false)
        }
    }

    private func mutate(_ id: UUID, _ change: (inout PendingExpense) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.outbox.encode(items).write(to: fileURL, options: Self.writeOptions)
        } catch {
            // Keep working from memory; the next change retries the write.
        }
    }

    #if os(iOS)
    private static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #else
    private static let writeOptions: Data.WritingOptions = [.atomic]
    #endif

    static func parse(_ timestamp: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
    }
}

private extension JSONEncoder {
    static var outbox: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
}

private extension JSONDecoder {
    static var outbox: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
