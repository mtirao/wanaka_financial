import Foundation
import Testing
@testable import PersonalFinancialKit

/// Answers requests from per-stub closures and records them. Each `Stub` gets its
/// own URLSession (tagged with a header), so suites can run in parallel.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    /// status -1 = the request fails like an unreachable server
    typealias Handler = @Sendable (URLRequest) -> (Int, String)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var log: [String: [(method: String, url: URL, body: String)]] = [:]

    static func set(_ id: String, _ handler: Handler?) { lock.withLock { handlers[id] = handler } }
    static func requests(_ id: String) -> [(method: String, url: URL, body: String)] { lock.withLock { log[id] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Stub-Id") ?? ""
        var body = ""
        if let data = request.httpBody { body = String(decoding: data, as: UTF8.self) }
        else if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
            while true { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
            body = String(decoding: data, as: UTF8.self)
        }
        let handler = Self.lock.withLock { () -> Handler? in
            Self.log[id, default: []].append((request.httpMethod ?? "", request.url!, body))
            return Self.handlers[id]
        }
        let (status, json) = handler?(request) ?? (500, "{}")
        if status < 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// A BFFAPI wired to its own stub handler.
struct Stub {
    let id = UUID().uuidString
    let api: BFFAPI

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        config.httpAdditionalHeaders = ["X-Stub-Id": id]
        api = BFFAPI(client: APIClient(baseURL: URL(string: "http://bff.test/api")!, session: URLSession(configuration: config)))
    }

    func respond(_ handler: StubProtocol.Handler?) { StubProtocol.set(id, handler) }
    var requests: [(method: String, url: URL, body: String)] { StubProtocol.requests(id) }
}

@Suite struct BFFAPITests {
    let stub = Stub()
    var api: BFFAPI { stub.api }

    @Test func loginPostsCredentialsAndMapsUser() async throws {
        stub.respond({ _ in (200, #"{"user":{"id":"user-7","username":"ana","emailVerified":true}}"#) })
        let user = try await api.login(LoginCredentials(username: "ana", password: "pw", rememberMe: true))
        #expect(user == User(id: "user-7", email: "", name: "ana", emailVerified: true))
        let req = try #require(stub.requests.first)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "http://bff.test/api/auth/login")
        let sent = try JSONSerialization.jsonObject(with: Data(req.body.utf8)) as? [String: Any]
        #expect(sent?["username"] as? String == "ana")
        #expect(sent?["rememberMe"] as? Bool == true)
    }

    @Test func loginErrorsAreFriendly() async {
        stub.respond({ _ in (401, #"{"errorCode":"INVALID_CREDENTIALS","errorMessage":"Username or password is incorrect."}"#) })
        await #expect(throws: APIError(status: 401, code: "INVALID_CREDENTIALS", message: "Incorrect username or password")) {
            try await api.login(LoginCredentials(username: "a", password: "b", rememberMe: false))
        }
        stub.respond({ _ in (502, #"{"error":"auth_unavailable"}"#) })
        do {
            _ = try await api.login(LoginCredentials(username: "a", password: "b", rememberMe: false))
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error.message.contains("unavailable"))
        } catch { Issue.record("unexpected \(error)") }
    }

    @Test func currentUserIsNilWhenSignedOut() async throws {
        stub.respond({ _ in (401, #"{"error":"unauthorized","message":"Valid session required"}"#) })
        #expect(try await api.currentUser() == nil)
    }

    @Test func accountLifecycleEndpointsMapRequestsAndResponses() async throws {
        stub.respond({ req in
            switch (req.httpMethod ?? "", req.url?.path ?? "") {
            case ("GET", "/api/auth/config"):
                return (200, #"{"registrationMode":"invite","emailVerificationRequired":false}"#)
            case ("POST", "/api/auth/register"):
                return (201, #"{"user":{"id":"u-9","username":"carol@example.com","emailVerified":false},"emailVerificationRequired":false,"signedIn":true}"#)
            case ("POST", "/api/auth/change-password"):
                return (200, #"{"ok":true}"#)
            case ("POST", "/api/auth/logout-all"):
                return (200, #"{"ok":true}"#)
            case ("POST", "/api/account/delete-confirmation"):
                return (200, #"{"confirmationToken":"del-tok-123","expiresAt":"2026-12-18T12:00:00Z"}"#)
            case ("DELETE", "/api/account"):
                return (200, #"{"ok":true}"#)
            default:
                return (404, #"{"errorCode":"NOT_FOUND","errorMessage":"nope","errorDetails":null}"#)
            }
        })

        let cfg = try await api.authConfig()
        #expect(cfg == AuthConfig(registrationMode: .invite, emailVerificationRequired: false))

        let reg = try await api.register(RegisterInput(email: "carol@example.com", password: "password123", inviteCode: "WNK-1234"))
        #expect(reg.signedIn == true)
        #expect(reg.user == User(id: "u-9", email: "carol@example.com", name: "carol", emailVerified: false))

        try await api.changePassword(currentPassword: "password123", newPassword: "newpassword456")
        try await api.logoutAll()
        try await api.deleteAccount(password: "newpassword456")

        let deleteReq = try #require(stub.requests.last)
        #expect(deleteReq.method == "DELETE")
        #expect(deleteReq.url.path == "/api/account")
    }

    @Test func expensesRoundTrip() async throws {
        let expense = #"{"id":"e1","date":"2026-12-02","amount":12.5,"currency":"USD","category":"transportation","description":"Uber","createdAt":"2026-12-02T10:00:00Z","updatedAt":"2026-12-02T10:00:00Z"}"#
        stub.respond({ req in
            switch (req.httpMethod, req.url!.path) {
            case ("GET", "/api/expenses"): (200, "[\(expense)]")
            case ("POST", "/api/expenses"): (201, expense)
            case ("PUT", "/api/expenses/e1"): (200, expense)
            case ("DELETE", "/api/expenses/e1"): (204, "")
            default: (404, "{}")
            }
        })
        let list = try await api.expenses(from: "2026-11-01", to: "2026-12-31")
        #expect(list.first?.amount == Decimal(string: "12.5"))
        #expect(list.first?.category == .transportation)
        #expect(stub.requests.last?.url.query == "from=2026-11-01&to=2026-12-31")

        let input = ExpenseInput(date: "2026-12-02", amount: Decimal(string: "12.5")!, currency: "USD", category: .transportation, description: "Uber")
        _ = try await api.createExpense(input)
        let body = try JSONSerialization.jsonObject(with: Data(stub.requests.last!.body.utf8)) as? [String: Any]
        #expect(body?["amount"] as? Double == 12.5)
        #expect(body?["category"] as? String == "transportation")

        _ = try await api.updateExpense(id: "e1", ExpenseInput(date: "2026-12-02", amount: 1, currency: "USD", category: .other, description: nil))
        // PUT replaces every field: leaving description out stores null (clears it)
        #expect(stub.requests.last?.method == "PUT")
        let updated = try JSONSerialization.jsonObject(with: Data(stub.requests.last!.body.utf8)) as? [String: Any]
        #expect(updated?["description"] == nil || updated?["description"] is NSNull)
        try await api.deleteExpense(id: "e1")
        #expect(stub.requests.last?.method == "DELETE")
    }

    @Test func validationErrorsCarryFields() async {
        stub.respond({ _ in (422, #"{"errorCode":"VALIDATION_FAILED","errorMessage":"Some fields are invalid.","errorDetails":{"fields":{"amount":"Use at most 2 decimal places"}}}"#) })
        do {
            _ = try await api.createExpense(ExpenseInput(date: "2026-12-02", amount: 1, currency: "USD", category: .other, description: nil))
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error.status == 422)
            #expect(error.fields["amount"] == "Use at most 2 decimal places")
        } catch { Issue.record("unexpected \(error)") }
    }

    @Test func investorProfileGateIsRecognized() async {
        stub.respond({ _ in (403, #"{"errorCode":"INVESTOR_PROFILE_EXPIRED","errorMessage":"Your investor profile is more than a year old: review it before adding information.","errorDetails":{"reviewDueAt":"2026-12-05T15:59:02Z"}}"#) })
        do {
            _ = try await api.createExpense(ExpenseInput(date: "2026-12-02", amount: 1, currency: "USD", category: .other, description: nil))
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error.isInvestorProfileRequired)
            #expect(error.message.contains("more than a year old"))
        } catch { Issue.record("unexpected \(error)") }
    }

    /// The spec documents e.g. 404 on PUT /expenses/{id} without a body; the server's
    /// envelope must still come through.
    @Test func errorEnvelopeForStatusesDocumentedWithoutBody() async {
        stub.respond({ _ in (404, #"{"errorCode":"EXPENSE_NOT_FOUND","errorMessage":"No expense with this id.","errorDetails":null}"#) })
        do {
            _ = try await api.updateExpense(id: "00000000-0000-0000-0000-000000000000", ExpenseInput(date: "2026-12-02", amount: 1, currency: "USD", category: .other, description: nil))
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error == APIError(status: 404, code: "EXPENSE_NOT_FOUND", message: "No expense with this id."))
        } catch { Issue.record("unexpected \(error)") }
    }

    @Test func unexpectedBodyIsADecodingFailure() async {
        stub.respond({ _ in (200, #"{"not":"a list"}"#) })
        do {
            _ = try await api.expenses(from: "2026-12-01", to: "2026-12-31")
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error.code == "DECODING_FAILED")
            #expect(!error.isNetworkFailure)
        } catch { Issue.record("unexpected \(error)") }
    }

    @Test func moneyRoundTripsExactly() {
        for text in ["0.1", "12.1", "19.99", "1000000.01", "0"] {
            let value = Decimal(string: text)!
            #expect(Decimal(apiNumber: value.apiNumber) == value)
        }
    }

    @Test func unreachableServer() async {
        stub.respond(nil)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        let offline = BFFAPI(client: APIClient(baseURL: URL(string: "http://127.0.0.1:9")!, session: URLSession(configuration: config)))
        do {
            _ = try await offline.preferences()
            Issue.record("expected an error")
        } catch let error as APIError {
            #expect(error.status == nil)
        } catch { Issue.record("unexpected \(error)") }
    }
}
