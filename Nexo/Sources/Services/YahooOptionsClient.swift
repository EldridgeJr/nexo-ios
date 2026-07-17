import Foundation

enum YahooOptionsError: LocalizedError {
    case crumbUnavailable
    case badResponse(status: Int)
    case transport(Error)
    case noData

    var errorDescription: String? {
        switch self {
        case .crumbUnavailable:   return "Could not fetch Yahoo crumb token."
        case .badResponse(let s): return "Yahoo options HTTP \(s)."
        case .transport(let err):
            let ns = err as NSError
            return "Network error: \(err.localizedDescription) [\(ns.domain) \(ns.code)]"
        case .noData:             return "No options data for symbol."
        }
    }
}

/// Fetches free options-chain data from Yahoo Finance and derives an OptionsSignal
/// (ATM IV + unusual-activity strikes) for the briefing card. No API key.
///
/// Yahoo now requires a crumb + cookie handshake — first request to `fc.yahoo.com`
/// sets cookies, then `/v1/test/getcrumb` returns a token used as a query param.
actor YahooOptionsClient {
    static let shared = YahooOptionsClient()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private var crumb: String?
    private var lastCrumbFetch: Date?

    // Tuning — what counts as "unusual" options activity.
    private let minVolume = 500
    private let minRatio = 3.0
    private let maxUnusualPerSymbol = 2

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = URLCache(memoryCapacity: 1 * 1024 * 1024, diskCapacity: 8 * 1024 * 1024)
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
        ]
        self.session = URLSession(configuration: config)
    }

    /// Fetches regular + pre/post-market prices for multiple symbols in a single request.
    func quotes(symbols: [String]) async throws -> [ExtendedQuote] {
        guard !symbols.isEmpty else { return [] }
        let crumb = try await ensureCrumb()
        var comps = URLComponents(string: "https://query1.finance.yahoo.com/v7/finance/quote")!
        comps.queryItems = [
            URLQueryItem(name: "symbols", value: symbols.joined(separator: ",")),
            URLQueryItem(name: "crumb", value: crumb),
        ]
        guard let url = comps.url else { throw YahooOptionsError.noData }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw YahooOptionsError.transport(error)
        }

        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            self.crumb = nil
            return try await quotes(symbols: symbols)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw YahooOptionsError.badResponse(status: http.statusCode)
        }

        let decoded: YahooQuoteResponse
        do {
            decoded = try decoder.decode(YahooQuoteResponse.self, from: data)
        } catch {
            throw YahooOptionsError.noData
        }

        return (decoded.quoteResponse.result ?? []).map {
            ExtendedQuote(
                symbol: $0.symbol,
                marketState: MarketSession(rawValue: $0.marketState ?? "CLOSED") ?? .closed,
                regularPrice: $0.regularMarketPrice,
                regularChangePercent: $0.regularMarketChangePercent,
                preMarketPrice: $0.preMarketPrice,
                preMarketChangePercent: $0.preMarketChangePercent,
                postMarketPrice: $0.postMarketPrice,
                postMarketChangePercent: $0.postMarketChangePercent
            )
        }
    }

    func signal(symbol: String) async throws -> OptionsSignal {
        let crumb = try await ensureCrumb()
        var comps = URLComponents(string: "https://query1.finance.yahoo.com/v7/finance/options/\(symbol)")!
        comps.queryItems = [URLQueryItem(name: "crumb", value: crumb)]
        guard let url = comps.url else { throw YahooOptionsError.noData }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw YahooOptionsError.transport(error)
        }

        // On 401, crumb expired — refresh and retry once.
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            self.crumb = nil
            return try await signal(symbol: symbol)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw YahooOptionsError.badResponse(status: http.statusCode)
        }

        let decoded: YahooResponse
        do {
            decoded = try decoder.decode(YahooResponse.self, from: data)
        } catch {
            throw YahooOptionsError.noData
        }

        guard let result = decoded.optionChain.result?.first,
              let optionsBlock = result.options?.first else {
            throw YahooOptionsError.noData
        }

        let spot = result.quote?.regularMarketPrice
        let atmIV = Self.atmIV(block: optionsBlock, spot: spot)
        let unusual = Self.unusualStrikes(
            block: optionsBlock,
            minVolume: minVolume,
            minRatio: minRatio,
            max: maxUnusualPerSymbol
        )

        return OptionsSignal(atmIV: atmIV, unusualStrikes: unusual)
    }

    // MARK: - Crumb handshake

    private func ensureCrumb() async throws -> String {
        if let crumb, let last = lastCrumbFetch, Date().timeIntervalSince(last) < 1800 {
            return crumb
        }
        // Step 1: GET fc.yahoo.com to establish A1/A3 cookies.
        if let cookieURL = URL(string: "https://fc.yahoo.com/") {
            _ = try? await session.data(from: cookieURL)
        }
        // Step 2: GET crumb.
        guard let crumbURL = URL(string: "https://query1.finance.yahoo.com/v1/test/getcrumb") else {
            throw YahooOptionsError.crumbUnavailable
        }
        let (data, _) = try await session.data(from: crumbURL)
        guard let token = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            throw YahooOptionsError.crumbUnavailable
        }
        self.crumb = token
        self.lastCrumbFetch = Date()
        return token
    }

    // MARK: - Signal extraction

    private static func atmIV(block: YahooResponse.OptionsBlock, spot: Double?) -> Double? {
        guard let spot, spot > 0 else { return nil }
        let atmCall = block.calls.min { abs($0.strike - spot) < abs($1.strike - spot) }
        return atmCall?.impliedVolatility
    }

    private static func unusualStrikes(
        block: YahooResponse.OptionsBlock,
        minVolume: Int,
        minRatio: Double,
        max: Int
    ) -> [UnusualStrike] {
        let all = block.calls.map { ($0, true) } + block.puts.map { ($0, false) }
        let candidates: [UnusualStrike] = all.compactMap { (contract, isCall) in
            guard let volume = contract.volume, volume >= minVolume,
                  let oi = contract.openInterest, oi > 0 else { return nil }
            let ratio = Double(volume) / Double(oi)
            guard ratio >= minRatio else { return nil }
            return UnusualStrike(
                strike: contract.strike,
                expiration: Date(timeIntervalSince1970: TimeInterval(contract.expiration)),
                isCall: isCall,
                volume: volume,
                openInterest: oi
            )
        }
        return Array(candidates.sorted { $0.ratio > $1.ratio }.prefix(max))
    }

    // MARK: - Yahoo response shapes

    private struct YahooQuoteResponse: Decodable {
        let quoteResponse: QuoteResponse

        struct QuoteResponse: Decodable {
            let result: [Quote]?
        }

        struct Quote: Decodable {
            let symbol: String
            let marketState: String?
            let regularMarketPrice: Double?
            let regularMarketChangePercent: Double?
            let preMarketPrice: Double?
            let preMarketChangePercent: Double?
            let postMarketPrice: Double?
            let postMarketChangePercent: Double?
        }
    }

    private struct YahooResponse: Decodable {
        let optionChain: OptionChain

        struct OptionChain: Decodable {
            let result: [Result]?
        }

        struct Result: Decodable {
            let quote: Quote?
            let options: [OptionsBlock]?
        }

        struct Quote: Decodable {
            let regularMarketPrice: Double?
        }

        struct OptionsBlock: Decodable {
            let expirationDate: Int
            let calls: [Contract]
            let puts: [Contract]
        }

        struct Contract: Decodable {
            let strike: Double
            let expiration: Int
            let volume: Int?
            let openInterest: Int?
            let impliedVolatility: Double?
        }
    }
}
