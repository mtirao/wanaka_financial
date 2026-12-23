import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession
import WanakaAPI

/// An error from the backend, normalized like the React app's `ApiError`.
///
/// Every backend error is `{ errorCode, errorMessage, errorDetails }`, where 422
/// `VALIDATION_FAILED` carries `errorDetails.fields = { field: message }`. (`{ error, message }`
/// is still read, for proxies and older servers.)
public struct APIError: Error, LocalizedError, Equatable, Sendable {
    /// HTTP status; `nil` when the server couldn't be reached.
    public let status: Int?
    public let code: String?
    public let message: String
    public let fields: [String: String]

    public init(status: Int?, code: String? = nil, message: String, fields: [String: String] = [:]) {
        self.status = status
        self.code = code
        self.message = message
        self.fields = fields
    }

    public var errorDescription: String? {
        guard !fields.isEmpty else { return message }
        let details = fields.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        return "\(message) \(details)"
    }

    public var isUnauthorized: Bool { status == 401 }

    /// The server couldn't be reached (offline, DNS, refused, timed out) — the request
    /// may not have arrived, or arrived but the response was lost.
    public var isNetworkFailure: Bool { status == nil && code != "DECODING_FAILED" }

    /// Recording information was refused because the investor profile is missing or
    /// more than a year old (403 INVESTOR_PROFILE_REQUIRED / INVESTOR_PROFILE_EXPIRED).
    public var isInvestorProfileRequired: Bool {
        status == 403 && (code == "INVESTOR_PROFILE_REQUIRED" || code == "INVESTOR_PROFILE_EXPIRED")
    }

    static let network = APIError(status: nil, message: "Can't reach the server. Check your connection and try again.")
    static let decoding = APIError(status: nil, code: "DECODING_FAILED", message: "The server sent an unexpected response.")
}

/// Connection to the backend (wanaka_personal_financial). `api` is the client generated
/// from its OpenAPI spec (target WanakaAPI); use it through `call`, which turns every failure
/// into an `APIError`.
///
/// Authentication is the backend's httpOnly `wanaka_session` cookie, kept by the session's
/// `HTTPCookieStorage` — the app never sees or stores a token.
public final class APIClient: Sendable {
    public let baseURL: URL
    public let session: URLSession
    public let api: WanakaAPI.Client

    /// Shared cookie storage (the default configuration's) and a 135-second request timeout
    /// (gives upstream Yahoo Finance + Anthropic / Gemini / Antigravity Agent requests room to finish).
    public static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 135
        return URLSession(configuration: configuration)
    }()

    /// - Parameter baseURL: the API root, e.g. `http://localhost:4000/api`.
    public init(baseURL: URL, session: URLSession = APIClient.defaultSession) {
        self.baseURL = baseURL
        self.session = session
        api = WanakaAPI.Client(
            serverURL: baseURL,
            transport: URLSessionTransport(configuration: .init(session: session)),
            middlewares: [ErrorEnvelopeMiddleware()]
        )
    }

    /// Executes a direct JSON HTTP request relative to `baseURL` with the same
    /// cookie storage and `APIError` normalization as generated client calls.
    public func requestData(
        method: String,
        path: String,
        body: Data? = nil
    ) async throws -> Data {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let url = baseURL.appendingPathComponent(trimmed)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw APIError.network }
            guard (200..<300).contains(http.statusCode) else {
                throw APIClient.error(status: http.statusCode, body: data)
            }
            return data
        } catch let error as APIError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.network
        }
    }

    /// Runs generated-client calls; every failure comes out as an `APIError`:
    /// an error response (any non-2xx) → its envelope, no response → `isNetworkFailure`,
    /// anything else (undecodable body, unexpected status) → `DECODING_FAILED`.
    public func call<T: Sendable>(_ operation: (WanakaAPI.Client) async throws -> T) async throws -> T {
        do {
            return try await operation(api)
        } catch let error as APIError {
            throw error
        } catch let error as ClientError {
            if let apiError = error.underlyingError as? APIError { throw apiError }
            if error.underlyingError is CancellationError { throw CancellationError() }
            throw error.response == nil ? APIError.network : APIError.decoding
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // e.g. a throwing `.ok` accessor on a documented-but-unexpected success status
            throw APIError.decoding
        }
    }

    /// The `APIError` for an error response.
    static func error(status: Int, body: Data) -> APIError {
        struct Envelope: Decodable {
            struct Details: Decodable { let fields: [String: String]? }
            let message: String?
            let error: String?
            let errorMessage: String?
            let errorCode: String?
            let errorDetails: Details?
        }
        let envelope = try? JSONDecoder().decode(Envelope.self, from: body)
        let message = envelope?.message ?? envelope?.errorMessage ?? HTTPURLResponse.localizedString(forStatusCode: status).capitalized
        return APIError(
            status: status,
            code: envelope?.errorCode ?? envelope?.error,
            message: message,
            fields: envelope?.errorDetails?.fields ?? [:]
        )
    }
}

/// Turns every non-2xx response into an `APIError` from its JSON envelope, whatever the spec
/// documents for that status (many error statuses are documented without a body).
struct ErrorEnvelopeMiddleware: ClientMiddleware {
    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, responseBody) = try await next(request, body, baseURL)
        guard !(200..<300).contains(response.status.code) else { return (response, responseBody) }
        var data = Data()
        if let responseBody { data = (try? await Data(collecting: responseBody, upTo: 1 << 20)) ?? Data() }
        throw APIClient.error(status: response.status.code, body: data)
    }
}

// MARK: - Money

/// The spec types amounts as JSON numbers (`Double` in the generated code); the app keeps
/// money as `Decimal`. Amounts have at most 2 decimals, so going through the shortest
/// round-tripping text of the `Double` ("12.1", not 12.0999…) is exact.
extension Decimal {
    init(apiNumber value: Double) {
        self = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(value)
    }

    var apiNumber: Double { Double(description) ?? NSDecimalNumber(decimal: self).doubleValue }
}
