import Foundation

// MARK: - Errors

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized(String?)
    case server(status: Int, message: String)
    case network(Error)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid request URL"
        case .unauthorized(let message):
            return message ?? "Session expired, please sign in again"
        case .server(_, let message):
            return message
        case .network(let error):
            return Self.friendlyNetworkDescription(for: error)
        case .decoding(let error):
            return "Unexpected server response: \(error.localizedDescription)"
        }
    }

    private static func friendlyNetworkDescription(for error: Error) -> String {
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? true
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return isChinese ? "网络请求超时，请稍后重试" : "Request timed out. Please try again."
            case .notConnectedToInternet, .dataNotAllowed:
                return isChinese ? "当前无网络连接，请检查网络设置" : "No internet connection. Please check your network."
            case .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                return isChinese ? "网络连接不稳定，请稍后重试" : "Network connection unstable. Please try again."
            default:
                break
            }
        }
        return error.localizedDescription
    }

    /// True when the app should drop the session and return to guest mode.
    var isAuthExpired: Bool {
        if case .unauthorized = self { return true }
        return false
    }
}

// MARK: - Endpoint

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case patch = "PATCH"
    case put = "PUT"
    case delete = "DELETE"
}

struct Endpoint {
    var path: String
    var method: HTTPMethod = .get
    var query: [String: String] = [:]
    var body: Data?
    var requiresAuth: Bool = false
    /// Uses the refresh token in the Authorization header (POST /auth/refresh).
    var isRefreshCall: Bool = false
    /// Optional per-request timeout override for long-running endpoints (e.g. AI image generation).
    var timeoutInterval: TimeInterval? = nil
    /// Optional per-request HTTP headers (e.g. Idempotency-Key).
    var extraHeaders: [String: String] = [:]

    private static let sharedEncoder = MettageJSON.makeEncoder()
    private static let encoderLock = NSLock()

    private static func encodeJSON<T: Encodable>(_ value: T) -> Data? {
        encoderLock.lock()
        defer { encoderLock.unlock() }
        return try? sharedEncoder.encode(value)
    }

    static func json<T: Encodable>(
        _ method: HTTPMethod,
        _ path: String,
        body: T,
        query: [String: String] = [:],
        requiresAuth: Bool = false,
        timeoutInterval: TimeInterval? = nil,
        extraHeaders: [String: String] = [:]
    ) -> Endpoint {
        var endpoint = Endpoint(
            path: path,
            method: method,
            query: query,
            requiresAuth: requiresAuth,
            timeoutInterval: timeoutInterval,
            extraHeaders: extraHeaders
        )
        endpoint.body = encodeJSON(body)
        return endpoint
    }

    static func get(
        _ path: String,
        query: [String: String] = [:],
        requiresAuth: Bool = false,
        extraHeaders: [String: String] = [:]
    ) -> Endpoint {
        Endpoint(
            path: path,
            method: .get,
            query: query,
            requiresAuth: requiresAuth,
            extraHeaders: extraHeaders
        )
    }

    static func send(
        _ method: HTTPMethod,
        _ path: String,
        query: [String: String] = [:],
        requiresAuth: Bool = false,
        extraHeaders: [String: String] = [:]
    ) -> Endpoint {
        Endpoint(
            path: path,
            method: method,
            query: query,
            requiresAuth: requiresAuth,
            extraHeaders: extraHeaders
        )
    }
}

// MARK: - Client

/// Thin JSON API client over the NestJS backend.
/// Holds auth tokens, transparently refreshes them once on 401 and replays the request.
@MainActor
final class APIClient {
    private let baseURL: URL
    private let urlSession: URLSession
    private let injectedLongTimeoutSession: URLSession?
    private var resolvedLongTimeoutSession: URLSession?
    private let decoder = MettageJSON.makeDecoder()

    private(set) var token: String?
    private(set) var refreshToken: String?
    /// Monotonically incremented on every session boundary transition (sign-in, account switch,
    /// sign-out, session expiration). In-session token refreshes keep the same generation so
    /// in-flight 401s from a previous account can never replay under a new account's token.
    private(set) var sessionGeneration: UInt64 = 0

    /// Fired when both tokens are dead — the app should drop back to guest mode.
    var onSessionExpired: (() -> Void)?

    /// Fired whenever the access token changes (login, refresh, logout, expiration)
    /// so image/media loaders stay synchronized with the latest Bearer token.
    /// Cache invalidation is handled separately on auth boundary transitions
    /// (sign-out, account deletion, session expiration, or user switch).
    var onTokenChanged: ((String?) -> Void)?

    /// Single-flight refresh so parallel 401s only hit /auth/refresh once.
    private var refreshTask: Task<Void, Error>?
    private var refreshTaskGeneration: UInt64?

    nonisolated static func makeDefaultSessionConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        return config
    }

    nonisolated static func makeDefaultSession() -> URLSession {
        URLSession(configuration: makeDefaultSessionConfiguration())
    }

    nonisolated static func makeLongTimeoutSession() -> URLSession {
        APIClientLongTimeout.makeSession()
    }

    init(
        baseURL: URL = AppConfig.apiBaseURL,
        urlSession: URLSession = APIClient.makeDefaultSession(),
        longTimeoutSession: URLSession? = nil
    ) {
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.injectedLongTimeoutSession = longTimeoutSession
    }

    private var longTimeoutSession: URLSession {
        if let resolvedLongTimeoutSession { return resolvedLongTimeoutSession }
        let session = APIClientLongTimeout.resolve(injectedLongTimeoutSession)
        resolvedLongTimeoutSession = session
        return session
    }

    func updateTokens(token: String?, refreshToken: String?) {
        let previousToken = self.token
        sessionGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        refreshTaskGeneration = nil
        self.token = token
        self.refreshToken = refreshToken
        if previousToken != token {
            onTokenChanged?(token)
        }
    }

    func canRetryAfterUnauthorized(sentToken: String?, sentGeneration: UInt64) -> Bool {
        sessionGeneration == sentGeneration && token != sentToken && token != nil
    }

    private func applyRefreshedTokens(
        token: String,
        refreshToken: String,
        expectedGeneration: UInt64
    ) -> Bool {
        guard sessionGeneration == expectedGeneration else {
            return false
        }
        let previousToken = self.token
        self.token = token
        self.refreshToken = refreshToken
        if previousToken != token {
            onTokenChanged?(token)
        }
        return true
    }

    // MARK: Requests

    func send<T: Decodable>(_ endpoint: Endpoint, as type: T.Type) async throws -> T {
        let (data, _) = try await sendRaw(endpoint)
        return try await Self.decodeOffMainActor(T.self, from: data)
    }

    /// Fire-and-forget variant for 204 endpoints; returns the HTTP status.
    @discardableResult
    func send(_ endpoint: Endpoint) async throws -> Int {
        try await sendRaw(endpoint, expectBody: false).1
    }

    private func sendRaw(_ endpoint: Endpoint, expectBody: Bool = true) async throws -> (Data, Int) {
        let sentToken = self.token
        let sentGeneration = self.sessionGeneration
        do {
            return try await perform(endpoint, expectBody: expectBody)
        } catch let error as APIError where error.isAuthExpired && endpoint.requiresAuth && !endpoint.isRefreshCall {
            guard self.sessionGeneration == sentGeneration else {
                throw error
            }
            if canRetryAfterUnauthorized(sentToken: sentToken, sentGeneration: sentGeneration) {
                return try await perform(endpoint, expectBody: expectBody)
            }
            try await refreshIfNeeded(forGeneration: sentGeneration)
            guard self.sessionGeneration == sentGeneration, self.token != nil else {
                throw error
            }
            return try await perform(endpoint, expectBody: expectBody)
        }
    }

    private func perform(_ endpoint: Endpoint, expectBody: Bool) async throws -> (Data, Int) {
        let request = try buildRequest(endpoint)
        let activeSession = endpoint.timeoutInterval != nil ? longTimeoutSession : urlSession

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await activeSession.data(for: request)
        } catch {
            throw APIError.network(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.network(URLError(.badServerResponse))
        }

        guard (200..<300).contains(http.statusCode) else {
            throw makeError(status: http.statusCode, data: data)
        }
        return (data, http.statusCode)
    }

    func buildRequest(_ endpoint: Endpoint) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(endpoint.path), resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL
        }
        if !endpoint.query.isEmpty {
            components.queryItems = endpoint.query
                .sorted(by: { $0.key < $1.key })
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.httpBody = endpoint.body
        if let timeoutInterval = endpoint.timeoutInterval {
            request.timeoutInterval = timeoutInterval
        }
        if endpoint.body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if !endpoint.extraHeaders.isEmpty {
            for (field, value) in endpoint.extraHeaders.sorted(by: { $0.key < $1.key }) {
                guard !field.isEmpty,
                      field.caseInsensitiveCompare("Authorization") != .orderedSame else {
                    continue
                }
                request.setValue(value, forHTTPHeaderField: field)
            }
        }
        if endpoint.requiresAuth || endpoint.isRefreshCall {
            let bearer = endpoint.isRefreshCall ? refreshToken : token
            if let bearer {
                request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
            }
        }
        return request
    }

    private func makeError(status: Int, data: Data) -> APIError {
        struct NestErrorBody: Decodable {
            let message: String?
        }
        let message = (try? decoder.decode(NestErrorBody.self, from: data))?.message
            ?? (String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 })
            ?? "Server error (\(status))"
        if status == 401 {
            return .unauthorized(message)
        }
        return .server(status: status, message: message)
    }

    // MARK: Refresh

    private func refreshIfNeeded(forGeneration generation: UInt64) async throws {
        guard self.sessionGeneration == generation else {
            throw APIError.unauthorized(nil)
        }
        if let refreshTask, refreshTaskGeneration == generation {
            try await refreshTask.value
            guard self.sessionGeneration == generation else {
                throw APIError.unauthorized(nil)
            }
            return
        }
        guard self.refreshToken != nil else {
            expireSession(expectedGeneration: generation)
            throw APIError.unauthorized(nil)
        }

        let task = Task<Void, Error> { [weak self] in
            guard let self else { return }
            let endpoint = Endpoint(path: "auth/refresh", method: .post, isRefreshCall: true)
            let response: RefreshResponseDto = try await self.performAndDecode(endpoint)
            guard self.applyRefreshedTokens(
                token: response.token,
                refreshToken: response.refreshToken,
                expectedGeneration: generation
            ) else {
                throw APIError.unauthorized(nil)
            }
        }
        refreshTask = task
        refreshTaskGeneration = generation
        defer {
            if refreshTaskGeneration == generation {
                refreshTask = nil
                refreshTaskGeneration = nil
            }
        }

        do {
            try await task.value
        } catch {
            expireSession(expectedGeneration: generation)
            throw error
        }
    }

    private func performAndDecode<T: Decodable>(_ endpoint: Endpoint) async throws -> T {
        let (data, _) = try await perform(endpoint, expectBody: true)
        return try await Self.decodeOffMainActor(T.self, from: data)
    }

    private nonisolated static func decodeOffMainActor<T: Decodable>(_ type: T.Type, from data: Data) async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            do {
                let decoder = MettageJSON.makeDecoder()
                return try decoder.decode(T.self, from: data)
            } catch {
                throw APIError.decoding(error)
            }
        }.value
    }

    private func expireSession(expectedGeneration: UInt64? = nil) {
        if let expectedGeneration, sessionGeneration != expectedGeneration {
            return
        }
        let hadToken = token != nil
        sessionGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        refreshTaskGeneration = nil
        token = nil
        refreshToken = nil
        if hadToken {
            onTokenChanged?(nil)
        }
        onSessionExpired?()
    }
}
