import Foundation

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
