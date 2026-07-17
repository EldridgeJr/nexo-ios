import Foundation

enum FinnhubError: LocalizedError {
    case missingKey
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Finnhub API key not set. Open Secrets.swift and paste your key."
        case .badResponse(let status, let body):
            return "Finnhub HTTP \(status): \(body.prefix(200))"
        case .decoding(let err):
            return "Decode error: \(err.localizedDescription)"
        case .transport(let err):
            return "Network error: \(err.localizedDescription)"
        }
    }
}

actor FinnhubClient {
    static let shared = FinnhubClient()

    private let base = URL(string: "https://finnhub.io/api/v1")!
    private let session: URLSession
    private let decoder: JSONDecoder

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.urlCache = URLCache(memoryCapacity: 2 * 1024 * 1024, diskCapacity: 16 * 1024 * 1024)
        config.requestCachePolicy = .useProtocolCachePolicy
        self.session = URLSession(configuration: config)
        self.decoder = JSONDecoder()
    }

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
        let key = Secrets.finnhubAPIKey
        guard !key.isEmpty, key != "PASTE_YOUR_FINNHUB_KEY_HERE" else {
            throw FinnhubError.missingKey
        }

        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "token", value: key))
        components.queryItems = items

        let url = components.url!
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw FinnhubError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw FinnhubError.badResponse(status: -1, body: "no http response")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw FinnhubError.badResponse(status: http.statusCode, body: body)
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw FinnhubError.decoding(error)
        }
    }
}
