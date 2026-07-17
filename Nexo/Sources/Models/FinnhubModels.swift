import Foundation

// MARK: - Quote  (GET /quote)

struct FinnhubQuote: Codable, Equatable {
    let currentPrice: Double
    let change: Double
    let percentChange: Double
    let dayHigh: Double
    let dayLow: Double
    let dayOpen: Double
    let previousClose: Double
    let timestamp: TimeInterval

    enum CodingKeys: String, CodingKey {
        case currentPrice  = "c"
        case change        = "d"
        case percentChange = "dp"
        case dayHigh       = "h"
        case dayLow        = "l"
        case dayOpen       = "o"
        case previousClose = "pc"
        case timestamp     = "t"
    }

    /// A just-returned Finnhub quote with `currentPrice == 0` means either a market-closed
    /// reading before first trade or an unknown symbol. Treat as "no data" either way.
    var isValid: Bool { currentPrice > 0 }
}

// MARK: - Company Profile  (GET /stock/profile2)

struct CompanyProfile: Codable, Equatable {
    let ticker: String?
    let name: String?
    let exchange: String?
    let currency: String?
    let country: String?
    let logoURL: String?
    let weburl: String?

    enum CodingKeys: String, CodingKey {
        case ticker
        case name
        case exchange
        case currency
        case country
        case logoURL = "logo"
        case weburl
    }
}

// MARK: - Symbol search  (GET /search?q=)

struct SymbolSearchResponse: Codable {
    let count: Int
    let result: [SymbolSearchResult]
}

struct SymbolSearchResult: Codable, Identifiable, Equatable {
    let symbol: String
    let description: String
    let displaySymbol: String
    let type: String

    var id: String { symbol }
}

// MARK: - Company news  (GET /company-news?symbol=X&from=Y&to=Z)

struct NewsArticle: Codable, Identifiable, Equatable {
    let id: Int
    let category: String?
    let datetime: TimeInterval
    let headline: String
    let image: String?
    let related: String?
    let source: String?
    let summary: String?
    let url: String
}

// MARK: - Analyst recommendation  (GET /stock/recommendation?symbol=X)

struct RecommendationTrend: Codable, Equatable {
    let symbol: String
    let period: String
    let strongBuy: Int
    let buy: Int
    let hold: Int
    let sell: Int
    let strongSell: Int

    /// Map analyst consensus to the three rating buckets used in Briefing cards.
    var rating: AnalystRating {
        let bullish = strongBuy + buy
        let bearish = sell + strongSell
        let total = bullish + hold + bearish
        guard total > 0 else { return .neutral }

        if Double(bullish) / Double(total) >= 0.5 { return .strongBuy }
        if Double(bearish) / Double(total) >= 0.4 { return .underweight }
        return .neutral
    }
}

enum AnalystRating: String {
    case strongBuy   = "Starker Kauf"
    case neutral     = "Neutral"
    case underweight = "Untergewichten"
}

// MARK: - Earnings calendar  (GET /calendar/earnings?from=Y&to=Z)

struct EarningsCalendarResponse: Codable, Equatable {
    let earningsCalendar: [EarningsCalendarEvent]
}

struct EarningsCalendarEvent: Codable, Equatable, Identifiable {
    let symbol: String
    let date: String          // "2026-04-23"
    let hour: String?         // "bmo" | "amc" | "dmh" | ""
    let quarter: Int?
    let year: Int?
    let epsActual: Double?
    let epsEstimate: Double?
    let revenueActual: Double?
    let revenueEstimate: Double?

    var id: String { "\(symbol)-\(date)" }

    /// Localised window label for the briefing card.
    var sessionLabel: String? {
        switch hour {
        case "bmo": return "Vor Börseneröffnung"
        case "amc": return "Nach Börsenschluss"
        case "dmh": return "Während Handelszeiten"
        default:    return nil
        }
    }

    /// Analyst-covered events have an EPS or revenue estimate. Used to surface
    /// the "important" earnings in the calendar and sink micro-caps to the bottom.
    var isCovered: Bool {
        epsEstimate != nil || revenueEstimate != nil
    }
}

// MARK: - Basic financials  (GET /stock/metric?symbol=X&metric=all)

struct CompanyMetrics: Codable, Equatable {
    let metric: Values?

    struct Values: Codable, Equatable {
        let weekHigh52:     Double?
        let weekLow52:      Double?
        let weekHighDate52: String?
        let weekLowDate52:  String?
        let peBasicExclExtraTTM: Double?
        let beta:           Double?

        enum CodingKeys: String, CodingKey {
            case weekHigh52         = "52WeekHigh"
            case weekLow52          = "52WeekLow"
            case weekHighDate52     = "52WeekHighDate"
            case weekLowDate52      = "52WeekLowDate"
            case peBasicExclExtraTTM = "peBasicExclExtraTTM"
            case beta               = "beta"
        }
    }
}
