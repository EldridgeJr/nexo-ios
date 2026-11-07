import Foundation

enum NexoBackendError: LocalizedError {
    case notSignedIn
    case sessionExpired
    case rateLimited(String)
    case badURL
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return "Nicht angemeldet."
        case .sessionExpired:
            return "Sitzung abgelaufen. Bitte erneut anmelden."
        case .rateLimited(let message):
            return "Tageslimit erreicht: \(message)"
        case .badURL:
            return "Invalid backend URL."
        case .badResponse(let s, let b):
            return "Backend HTTP \(s): \(b.prefix(200))"
        case .decoding(let e):
            return "Decode error: \(e.localizedDescription)"
        case .transport(let e):
            return "Network error: \(e.localizedDescription)"
        }
    }
}

/// Talks to the Cloudflare Worker: auth, alert CRUD, device registration, and the
/// Claude/Finnhub proxies. Every call except sign-in carries the user's session token.
actor NexoBackendClient {
    static let shared = NexoBackendClient()

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: config)
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    private var baseURL: URL { AppConfig.backendURL }

    // MARK: - Auth

    struct AuthResponse: Decodable {
        let token: String
        let userId: String
        let isNew: Bool
    }

    struct MeResponse: Decodable {
        let userId: String
        let aiRequestsToday: Int
        let aiDailyLimit: Int
    }

    /// Exchanges a Sign in with Apple identity token for a Nexo session.
    func signInWithApple(identityToken: String) async throws -> AuthResponse {
        struct Body: Encodable { let identityToken: String }
        return try await request(
            path: "/auth/apple",
            method: "POST",
            body: Body(identityToken: identityToken),
            authenticated: false
        )
    }

    func me() async throws -> MeResponse {
        try await request(path: "/me", method: "GET")
    }

    /// Deletes the account and all server-side data (alerts, devices, usage).
    func deleteAccount() async throws {
        let _: EmptyResponse = try await request(path: "/account", method: "DELETE", expectEmpty: true)
    }

    // MARK: - Alerts

    func listAlerts() async throws -> [Alert] {
        try await request(path: "/alerts", method: "GET")
    }

    func createAlert(_ body: AlertCreateRequest) async throws -> Alert {
        try await request(path: "/alerts", method: "POST", body: body)
    }

    func updateAlert(id: Int, _ body: AlertUpdateRequest) async throws -> Alert {
        try await request(path: "/alerts/\(id)", method: "PATCH", body: body)
    }

    func deleteAlert(id: Int) async throws {
        let _: EmptyResponse = try await request(path: "/alerts/\(id)", method: "DELETE", expectEmpty: true)
    }

    // MARK: - Devices

    func registerDevice(token: String) async throws {
        struct Body: Encodable { let token: String; let environment: String }
        let _: RegisterResponse = try await request(
            path: "/devices/register",
            method: "POST",
            body: Body(token: token, environment: AppConfig.apnsEnvironment)
        )
    }

    func unregisterDevice(token: String) async throws {
        struct Body: Encodable { let token: String }
        let _: RegisterResponse = try await request(
            path: "/devices/unregister",
            method: "POST",
            body: Body(token: token)
        )
    }

    // MARK: - Proxies

    /// Claude Messages via the backend. Returns the raw response JSON
    /// (`{"content":[{"type":"text","text":...}]}`).
    func aiMessages(_ body: Encodable) async throws -> Data {
        try await send(path: "/ai/messages", method: "POST", body: body, authenticated: true)
    }

    /// Finnhub GET via the backend (which adds the API key). Returns the raw response JSON.
    func finnhub(path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents()
        components.path = "/finnhub" + path
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let relative = components.string else { throw NexoBackendError.badURL }
        return try await send(path: relative, method: "GET", body: nil, authenticated: true)
    }

    // MARK: - Core

    private struct EmptyResponse: Decodable {}
    private struct RegisterResponse: Decodable { let ok: Bool }

    private func request<T: Decodable>(
        path: String,
        method: String,
        body: Encodable? = nil,
        expectEmpty: Bool = false,
        authenticated: Bool = true
    ) async throws -> T {
        let data = try await send(path: path, method: method, body: body, authenticated: authenticated)

        if expectEmpty || data.isEmpty {
            // Decoder needs *something* — return a synthesized empty for `EmptyResponse`.
            return try decoder.decode(T.self, from: "{}".data(using: .utf8)!)
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw NexoBackendError.decoding(error)
        }
    }

    private func send(
        path: String,
        method: String,
        body: Encodable?,
        authenticated: Bool
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw NexoBackendError.badURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        if authenticated {
            guard let token = SessionStore.shared.token else { throw NexoBackendError.notSignedIn }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(AnyEncodable(body))
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw NexoBackendError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw NexoBackendError.badResponse(status: -1, body: "no http response")
        }
        if http.statusCode == 401 && authenticated {
            await MainActor.run {
                NotificationCenter.default.post(name: .nexoSessionExpired, object: nil)
            }
            throw NexoBackendError.sessionExpired
        }
        if http.statusCode == 429 {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "zu viele Anfragen"
            throw NexoBackendError.rateLimited(message)
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw NexoBackendError.badResponse(status: http.statusCode, body: bodyText)
        }
        return data
    }

    private struct ErrorBody: Decodable { let error: String }
}

/// Type-erasing wrapper so `request(body:)` can take any Encodable.
private struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}
