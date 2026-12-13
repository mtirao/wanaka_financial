import Foundation
import Testing
@testable import PersonalFinancialKit

@Suite struct OutboxTests {
    let stub = Stub()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("outbox-\(UUID().uuidString).json")

    func input(_ amount: Decimal = 12, description: String? = "Taxi") -> ExpenseInput {
        ExpenseInput(date: "2026-12-04", amount: amount, currency: "USD", category: .transportation, description: description)
    }

    static func serverExpense(_ input: ExpenseInput, createdAt: String) -> String {
        let description = input.description.map { "\"\($0)\"" } ?? "null"
        return #"{"id":"s1","date":"\#(input.date)","amount":\#(input.amount),"currency":"\#(input.currency)","category":"\#(input.category.rawValue)","description":\#(description),"createdAt":"\#(createdAt)","updatedAt":"\#(createdAt)"}"#
    }

    @Test func persistsPerUserAcrossInstances() async {
        let outbox = ExpenseOutbox(fileURL: file)
        await outbox.add(input(), userId: "ana")
        await outbox.add(input(5), userId: "bob")
        let reopened = ExpenseOutbox(fileURL: file)
        #expect(await reopened.items(for: "ana").count == 1)
        #expect(await reopened.items(for: "bob").first?.input.amount == 5)
        let item = await reopened.items(for: "ana")[0]
        #expect(PendingExpense.id(fromExpenseId: item.asExpense.id) == item.id)
    }

    @Test func syncSendsInOrderAndEmptiesTheQueue() async {
        let outbox = ExpenseOutbox(fileURL: file)
        await outbox.add(input(1), userId: "ana")
        await outbox.add(input(2), userId: "ana")
        await outbox.add(input(3), userId: "bob")                      // not ana's: untouched
        stub.respond { req in (201, OutboxTests.serverExpense(ExpenseInput(date: "2026-12-04", amount: 1, currency: "USD", category: .transportation, description: nil), createdAt: "2026-12-04T10:00:00Z")) }
        let report = await outbox.sync(userId: "ana", api: stub.api)
        #expect(report.synced == 2 && report.remaining == 0 && !report.offline)
        #expect(stub.requests.map(\.method) == ["POST", "POST"])
        let firstBody = stub.requests.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.body.utf8)) as? [String: Any] }
        #expect(firstBody?["amount"] as? Double == 1)
        #expect(await outbox.items(for: "bob").count == 1)
    }

    @Test func offlineKeepsItemsAndCountsTheAttempt() async {
        let outbox = ExpenseOutbox(fileURL: file)
        await outbox.add(input(), userId: "ana")
        await outbox.add(input(7), userId: "ana")
        stub.respond { _ in (-1, "") }
        let report = await outbox.sync(userId: "ana", api: stub.api)
        #expect(report.offline && report.synced == 0 && report.remaining == 2)
        #expect(stub.requests.count == 1)                              // stopped at the first failure
        #expect(await outbox.items(for: "ana").map(\.attempts) == [1, 0])
    }

    @Test func retryDoesNotDuplicateWhenTheFirstSendArrived() async {
        let outbox = ExpenseOutbox(fileURL: file)
        let queued = Date()
        let item = await outbox.add(input(), userId: "ana", now: queued)
        stub.respond { _ in (-1, "") }
        _ = await outbox.sync(userId: "ana", api: stub.api)             // response "lost"
        let created = ISO8601DateFormatter().string(from: queued.addingTimeInterval(1))
        stub.respond { req in
            req.httpMethod == "GET" ? (200, "[\(OutboxTests.serverExpense(item.input, createdAt: created))]") : (201, "{}")
        }
        let report = await outbox.sync(userId: "ana", api: stub.api)
        #expect(report.synced == 1 && report.remaining == 0)
        #expect(stub.requests.filter { $0.method == "POST" }.count == 1)  // only the original, "lost" send
        #expect(stub.requests.last?.method == "GET")                    // found on the server: no second POST
    }

    @Test func rejectedItemIsMarkedAndSkippedUntilEdited() async {
        let outbox = ExpenseOutbox(fileURL: file)
        let item = await outbox.add(input(Decimal(string: "1.555")!), userId: "ana")
        stub.respond { _ in (422, #"{"errorCode":"VALIDATION_FAILED","errorMessage":"Some fields are invalid.","errorDetails":{"fields":{"amount":"Use at most 2 decimal places"}}}"#) }
        let first = await outbox.sync(userId: "ana", api: stub.api)
        #expect(first.rejected == 1 && first.remaining == 1)
        #expect(await outbox.items(for: "ana").first?.rejection?.contains("2 decimal places") == true)

        let before = stub.requests.count
        _ = await outbox.sync(userId: "ana", api: stub.api)
        #expect(stub.requests.count == before)                          // skipped while rejected

        await outbox.update(id: item.id, input: input(Decimal(string: "1.55")!))
        stub.respond { _ in (201, OutboxTests.serverExpense(ExpenseInput(date: "2026-12-04", amount: 1, currency: "USD", category: .transportation, description: nil), createdAt: "2026-12-04T10:00:00Z")) }
        #expect(await outbox.sync(userId: "ana", api: stub.api).synced == 1)
    }

    @Test func expiredSessionStopsAndKeepsEverything() async {
        let outbox = ExpenseOutbox(fileURL: file)
        await outbox.add(input(), userId: "ana")
        stub.respond { _ in (401, #"{"error":"session_expired","message":"Your session has expired."}"#) }
        let report = await outbox.sync(userId: "ana", api: stub.api)
        #expect(report.sessionExpired && report.remaining == 1)
        #expect(await outbox.items(for: "ana").first?.isRejected == false)
    }
}
