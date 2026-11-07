import Foundation

enum FinnhubError: LocalizedError {
    case backend(Error)
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .backend(let err):
            return err.localizedDescription
        case .badResponse(let status, let body):
            return "Finnhub HTTP \(status): \(body.prefix(200))"
        case .decoding(let err):
            return "Decode error: \(err.localizedDescription)"
        case .transport(let err):
            return "Network error: \(err.localizedDescription)"
        }
    }
}

/// Finnhub market data via the Nexo backend proxy (`/finnhub/...`), which adds the API key
/// and caches responses at the edge so all users share one upstream rate limit budget.
actor FinnhubClient {
    static let shared = FinnhubClient()

    private let decoder = JSONDecoder()

    private init() {}

    // MARK: - Endpoints

    func quote(symbol: String) async throws -> FinnhubQuote {
        try await get("/quote", query: ["symbol": symbol])
    }

    func profile(symbol: String) async throws -> CompanyProfile {
        try await get("/stock/profile2", query: ["symbol": symbol])
    }

    func search(query: String) async throws -> SymbolSearchResponse {
        try await get("/search", query: ["q": query])
    }

    func companyNews(symbol: String, from: Date, to: Date) async throws -> [NewsArticle] {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withFullDate]
        return try await get(
            "/company-news",
            query: [
                "symbol": symbol,
                "from": fmt.string(from: from),
                "to": fmt.string(from: to),
            ]
        )
    }

    func recommendations(symbol: String) async throws -> [RecommendationTrend] {
        try await get("/stock/recommendation", query: ["symbol": symbol])
    }

    func metrics(symbol: String) async throws -> CompanyMetrics {
        try await get("/stock/metric", query: ["symbol": symbol, "metric": "all"])
    }

    func generalNews() async throws -> [NewsArticle] {
        try await get("/news", query: ["category": "general"])
    }

    func earningsCalendar(from: Date, to: Date) async throws -> [EarningsCalendarEvent] {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withFullDate]
        let response: EarningsCalendarResponse = try await get(
            "/calendar/earnings",
            query: [
                "from": fmt.string(from: from),
                "to":   fmt.string(from: to),
            ]
        )
        return response.earningsCalendar
    }

    // MARK: - Core

    private func get<T: Decodable>(_ path: String, query: [String: String]) async throws -> T {
        let data: Data
        do {
            data = try await NexoBackendClient.shared.finnhub(path: path, query: query)
        } catch NexoBackendError.badResponse(let status, let body) {
            throw FinnhubError.badResponse(status: status, body: body)
        } catch NexoBackendError.transport(let err) {
            throw FinnhubError.transport(err)
        } catch {
            throw FinnhubError.backend(error)
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw FinnhubError.decoding(error)
        }
    }
}
