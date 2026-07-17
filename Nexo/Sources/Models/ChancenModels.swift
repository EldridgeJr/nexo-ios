import Foundation

/// The 25-ticker universe scanned by the Chancen screen. Curated for high options liquidity.
/// Names hardcoded to avoid 25 profile API calls per refresh.
enum OpportunityUniverse {
    static let entries: [(symbol: String, name: String)] = [
        ("AAPL",  "Apple Inc."),
        ("NVDA",  "NVIDIA Corporation"),
        ("TSLA",  "Tesla, Inc."),
        ("AMD",   "Advanced Micro Devices"),
        ("META",  "Meta Platforms"),
        ("MSFT",  "Microsoft Corporation"),
        ("GOOGL", "Alphabet Inc."),
        ("AMZN",  "Amazon.com, Inc."),
        ("SPY",   "SPDR S&P 500 ETF"),
        ("QQQ",   "Invesco QQQ Trust"),
        ("NFLX",  "Netflix, Inc."),
        ("AVGO",  "Broadcom Inc."),
        ("JPM",   "JPMorgan Chase"),
        ("COIN",  "Coinbase Global"),
        ("PLTR",  "Palantir Technologies"),
        ("MU",    "Micron Technology"),
        ("WMT",   "Walmart Inc."),
        ("BA",    "Boeing Company"),
        ("DIS",   "Walt Disney Company"),
        ("SHOP",  "Shopify Inc."),
        ("PYPL",  "PayPal Holdings"),
        ("UBER",  "Uber Technologies"),
        ("RBLX",  "Roblox Corporation"),
        ("NIO",   "NIO Inc."),
        ("F",     "Ford Motor Company"),
    ]

    static var symbols: [String] { entries.map { $0.symbol } }
    static var nameBySymbol: [String: String] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.symbol, $0.name) })
    }
}

/// Options strategy Claude can suggest for a given opportunity.
enum OpportunityStrategy: String, Codable, CaseIterable {
    case longCall     // Bullish directional
    case longPut      // Bearish directional
    case sellPremium  // High IV + earnings — sell straddle/iron condor
    case buyPremium   // Low IV + catalyst — buy straddle
    case skip         // No clear setup

    var label: String {
        switch self {
        case .longCall:     return "Bullish Setup: Long Call"
        case .longPut:      return "Bearish Setup: Long Put"
        case .sellPremium:  return "Prämie verkaufen"
        case .buyPremium:   return "Prämie kaufen"
        case .skip:         return "Kein Setup"
        }
    }

    var shortLabel: String {
        switch self {
        case .longCall:     return "Long Call"
        case .longPut:      return "Long Put"
        case .sellPremium:  return "Sell Premium"
        case .buyPremium:   return "Buy Premium"
        case .skip:         return "Skip"
        }
    }

    var isBullish: Bool { self == .longCall }
    var isBearish: Bool { self == .longPut }
}

/// Fully-formed per-symbol opportunity displayed on Chancen.
struct Opportunity: Codable, Equatable, Identifiable {
    let symbol: String
    let name: String
    let price: Double
    let dailyDelta: Double
    let score: Int                    // 0–100
    let strategy: OpportunityStrategy
    let rationale: String             // 1-2 German sentences from Claude
    let signalTags: [String]          // short human-readable signal names

    var id: String { symbol }
}

/// Raw signal bundle fed to the scoring engine and to Claude for strategy selection.
struct OpportunityInput: Codable, Equatable {
    let symbol: String
    let name: String
    let dailyDelta: Double
    let earningsDays: Int?
    let atmIV: Double?
    let unusualStrikes: [UnusualStrike]
    let analystTrend: String?         // e.g. "strengthening bullish" or nil
    let score: Int
    let signalTags: [String]
}

/// Strategy decision returned by Claude for a single symbol.
struct StrategyDecision: Codable, Equatable {
    let strategy: OpportunityStrategy
    let rationale: String
}

/// Input bundle sent to Claude when generating a per-stock briefing summary.
struct StockSummaryInput: Codable, Equatable {
    let symbol: String
    let name: String
    let price: Double?
    let dailyDelta: Double?
    let analystRating: String?       // "Starker Kauf" / "Neutral" / "Untergewichten"
    let atmIV: Double?
    let unusualStrikes: [UnusualStrike]
    let earningsDays: Int?
    let headlines: [HeadlineContext]
    let macroContext: String?        // today's macro briefing summary
}

struct HeadlineContext: Codable, Equatable {
    let source: String
    let headline: String
    let summary: String?
    let hoursAgo: Int
}
