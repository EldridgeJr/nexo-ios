import Foundation

enum NexoBackendError: LocalizedError {
    case notConfigured
    case badURL
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Backend URL or shared secret not set in Secrets.swift."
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

/// Talks to the Cloudflare Worker — alert CRUD + device token registration.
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

    private var baseURL: URL? { URL(string: Secrets.nexoBackendURL) }

    private var isConfigured: Bool {
        !Secrets.nexoBackendURL.isEmpty &&
        !Secrets.nexoBackendURL.contains("PASTE_") &&
        !Secrets.nexoBackendSecret.isEmpty &&
        !Secrets.nexoBackendSecret.contains("PASTE_")
    }

    // MARK: - Endpoints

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

    func registerDevice(token: String) async throws {
        struct Body: Encodable { let token: String }
        let _: RegisterResponse = try await request(
            path: "/devices/register",
            method: "POST",
            body: Body(token: token)
        )
    }

    // MARK: - Core

    private struct EmptyResponse: Decodable {}
    private struct RegisterResponse: Decodable { let ok: Bool }

    private func request<T: Decodable>(
        path: String,
        method: String,
        body: Encodable? = nil,
        expectEmpty: Bool = false
    ) async throws -> T {
        guard isConfigured else { throw NexoBackendError.notConfigured }
        guard let baseURL,
              let url = URL(string: path, relativeTo: baseURL) else {
            throw NexoBackendError.badURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(Secrets.nexoBackendSecret)", forHTTPHeaderField: "Authorization")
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
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw NexoBackendError.badResponse(status: http.statusCode, body: bodyText)
        }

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
}

/// Type-erasing wrapper so `request(body:)` can take any Encodable.
private struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}
