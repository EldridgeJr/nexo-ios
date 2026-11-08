import Foundation
import SwiftUI

/// Persisted shape of the briefing cache file.
private struct BriefingState: Codable {
    var ratings: [String: String]                    // raw values of AnalystRating
    var headlines: [String: [NewsArticle]]           // up to 5 most-recent per symbol
    var earnings: [EarningsCalendarEvent]
    var macroBriefing: MacroBriefing?
    var optionsSignals: [String: OptionsSignal]?
    var stockSummaries: [String: String]?
    /// Symbols whose rating fetch returned no analyst data (ETFs, micro-caps).
    /// Persisted so we don't re-show "Analysiere …" forever or re-poll on every open.
    var noRatingSymbols: [String]?
    var lastDailyRefresh: Date?
}

/// Backs `BriefingScreen` — owns the daily-cached portion of the briefing
/// (analyst ratings + earnings calendar) and the per-open portion (headlines).
///
/// Cache boundary is **09:00 Europe/Berlin**: ratings + earnings are re-fetched
/// only if `lastDailyRefresh` is before the most recent 09:00 tick. Headlines
/// always refresh on screen open (URLCache absorbs in-session repeats).
@MainActor
final class BriefingStore: ObservableObject {
    @Published private(set) var ratings: [String: AnalystRating] = [:]
    @Published private(set) var headlines: [String: [NewsArticle]] = [:]
    @Published private(set) var earnings: [EarningsCalendarEvent] = []
    @Published private(set) var macroBriefing: MacroBriefing?
    @Published private(set) var optionsSignals: [String: OptionsSignal] = [:]
    @Published private(set) var stockSummaries: [String: String] = [:]
    @Published private(set) var loadingSymbols: Set<String> = []
    @Published private(set) var noRatingSymbols: Set<String> = []
    @Published private(set) var lastDailyRefresh: Date?
    /// User-facing note when the AI part could not run (e.g. daily limit reached).
    @Published private(set) var aiNotice: String?
    /// True while the user-triggered "Neu analysieren" is running.
    @Published private(set) var isReanalyzing = false

    private let client = FinnhubClient.shared
    private var briefingFile: URL { Self.defaultFile() }

    init() {
        if let state = Self.load(from: Self.defaultFile()) {
            self.ratings = state.ratings.compactMapValues { AnalystRating(rawValue: $0) }
            self.headlines = state.headlines
            self.earnings = state.earnings
            self.macroBriefing = state.macroBriefing
            self.optionsSignals = state.optionsSignals ?? [:]
            self.stockSummaries = state.stockSummaries ?? [:]
            self.noRatingSymbols = Set(state.noRatingSymbols ?? [])
            self.lastDailyRefresh = state.lastDailyRefresh
        }
    }

    // MARK: - Public API

    /// Refresh the briefing for the given watchlist symbols.
    /// Headlines always refresh; ratings + earnings only when the daily cache is stale.
    func refresh(symbols: [String]) async {
        guard !symbols.isEmpty else {
            earnings = []
            macroBriefing = nil
            optionsSignals = [:]
            stockSummaries = [:]
            persist()
            return
        }

        let needsDaily = !isDailyFresh
        // Newly-added symbols (no cached rating yet) must fetch even when the daily
        // cache is fresh — otherwise their briefing card is stuck on "Analysiere …".
        let hasNewSymbols = symbols.contains { ratings[$0] == nil && !noRatingSymbols.contains($0) }
        var dailySucceeded = false

        // Daily boundary crossed → re-attempt symbols we'd previously marked as
        // "no analyst data" (in case coverage was added).
        if needsDaily { noRatingSymbols.removeAll() }

        await withTaskGroup(of: Bool.self) { group in
            for symbol in symbols {
                loadingSymbols.insert(symbol)
                group.addTask { [weak self] in
                    await self?.fetchHeadline(symbol: symbol) ?? false
                }
                // Skip symbols already confirmed-empty (ETFs, micro-caps without coverage)
                // unless the daily boundary just cleared the set above.
                if needsDaily || (ratings[symbol] == nil && !noRatingSymbols.contains(symbol)) {
                    group.addTask { [weak self] in
                        await self?.fetchRating(symbol: symbol) ?? false
                    }
                }
                if needsDaily || optionsSignals[symbol] == nil {
                    group.addTask { [weak self] in
                        await self?.fetchOptionsSignal(symbol: symbol) ?? false
                    }
                }
            }
            // Earnings: refetch when the daily cache is stale OR when a new symbol
            // was added (its earnings would be missing from the cached list).
            if needsDaily || hasNewSymbols {
                group.addTask { [weak self] in
                    await self?.fetchEarnings(symbols: symbols) ?? false
                }
            }
            if needsDaily {
                group.addTask { [weak self] in
                    await self?.fetchMacroBriefing() ?? false
                }
            }
            for await ok in group where ok { dailySucceeded = true }
        }

        if needsDaily && dailySucceeded {
            lastDailyRefresh = Date()
        }
        // Drop earnings/ratings/headlines for symbols no longer on the watchlist.
        prune(toKeep: Set(symbols))

        // Summaries run last — they depend on headlines + ratings + options + macro being populated.
        // Only summarize symbols that actually need it: full set on daily boundary, otherwise just the missing ones.
        let missing = symbols.filter { stockSummaries[$0] == nil }
        let summarySymbols = needsDaily ? symbols : missing
        if !summarySymbols.isEmpty {
            await fetchStockSummaries(symbols: summarySymbols)
        }
        // Now we can clear the loading flags — summaries are populated (or failed).
        loadingSymbols.removeAll()
        persist()
    }

    @discardableResult
    private func fetchStockSummaries(symbols: [String]) async -> Bool {
        let inputs: [StockSummaryInput] = symbols.map { symbol in
            let signal = optionsSignals[symbol]
            let articles = headlines[symbol] ?? []
            let now = Date()
            let headlineContexts: [HeadlineContext] = articles.map { article in
                let hoursAgo = max(1, Int(now.timeIntervalSince1970 - article.datetime) / 3600)
                return HeadlineContext(
                    source: article.source ?? "News",
                    headline: article.headline,
                    summary: article.summary,
                    hoursAgo: hoursAgo
                )
            }
            return StockSummaryInput(
                symbol: symbol,
                name: "",  // name filled from watchlist profile below
                price: nil,
                dailyDelta: nil,
                analystRating: ratings[symbol]?.rawValue,
                atmIV: signal?.atmIV,
                unusualStrikes: signal?.unusualStrikes ?? [],
                earningsDays: Self.daysToNextEarnings(symbol: symbol, events: earnings),
                headlines: headlineContexts,
                macroContext: macroBriefing?.summary
            )
        }

        do {
            let summaries = try await withRetry {
                try await ClaudeClient.shared.stockSummaries(for: inputs)
            }
            for (symbol, summary) in summaries {
                stockSummaries[symbol] = summary
            }
            aiNotice = nil
            return true
        } catch {
            noteAIError(error)
            return false
        }
    }

    nonisolated private static func daysToNextEarnings(symbol: String, events: [EarningsCalendarEvent]) -> Int? {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        let now = Calendar.current.startOfDay(for: Date())

        let upcoming = events
            .filter { $0.symbol == symbol }
            .compactMap { parser.date(from: $0.date) }
            .filter { $0 >= now }
            .sorted()

        guard let next = upcoming.first,
              let days = Calendar.current.dateComponents([.day], from: now, to: next).day else {
            return nil
        }
        return days
    }

    /// Re-runs the AI analysis regardless of the daily cache. Only triggered by the explicit
    /// "Neu analysieren" button: it costs AI requests from the user's daily limit,
    /// so pull-to-refresh deliberately does not call this.
    func reanalyze(symbols: [String]) async {
        guard !isReanalyzing else { return }
        isReanalyzing = true
        defer { isReanalyzing = false }
        lastDailyRefresh = nil
        await refresh(symbols: symbols)
    }

    // MARK: - Daily boundary

    /// Returns the most recent 09:00 Europe/Berlin tick at or before `now`.
    static func mostRecentDailyBoundary(_ now: Date = Date()) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        let today = cal.startOfDay(for: now)
        let todayAt9 = cal.date(bySettingHour: 9, minute: 0, second: 0, of: today) ?? today
        return now < todayAt9 ? cal.date(byAdding: .day, value: -1, to: todayAt9) ?? todayAt9 : todayAt9
    }

    var isDailyFresh: Bool {
        guard let last = lastDailyRefresh else { return false }
        return last >= Self.mostRecentDailyBoundary()
    }

    // MARK: - Fetchers (return true on success so refresh() can stamp lastDailyRefresh)

    @discardableResult
    private func fetchHeadline(symbol: String) async -> Bool {
        let cal = Calendar.current
        let to = Date()
        let from = cal.date(byAdding: .day, value: -7, to: to) ?? to

        async let finnhubArticles = fetchFinnhubCompanyNews(symbol: symbol, from: from, to: to)
        async let yahooArticles = fetchYahooCompanyNews(symbol: symbol)
        let (finnhub, yahoo) = await (finnhubArticles, yahooArticles)

        var seen = Set<String>()
        let combined = (finnhub + yahoo)
            .filter { article in
                guard !seen.contains(article.url) else { return false }
                seen.insert(article.url)
                return true
            }
            .sorted { $0.datetime > $1.datetime }

        loadingSymbols.remove(symbol)
        // Keep up to 3 most-recent articles per symbol — used as input to the Claude summary.
        let top = Array(combined.prefix(3))
        if !top.isEmpty {
            headlines[symbol] = top
            return true
        }
        return false
    }

    private func fetchFinnhubCompanyNews(symbol: String, from: Date, to: Date) async -> [NewsArticle] {
        do {
            return try await withRetry {
                try await self.client.companyNews(symbol: symbol, from: from, to: to)
            }
        } catch {
            return []
        }
    }

    private func fetchYahooCompanyNews(symbol: String) async -> [NewsArticle] {
        do {
            return try await withRetry {
                try await YahooNewsClient.shared.news(symbol: symbol)
            }
        } catch {
            return []
        }
    }

    @discardableResult
    private func fetchRating(symbol: String) async -> Bool {
        do {
            let trends = try await withRetry {
                try await self.client.recommendations(symbol: symbol)
            }
            if let rating = trends.first?.rating {
                ratings[symbol] = rating
                noRatingSymbols.remove(symbol)
                return true
            }
            // Successful call, no analyst data — flag so UI stops showing "Analysiere …".
            noRatingSymbols.insert(symbol)
            return false
        } catch {
            return false
        }
    }

    @discardableResult
    private func fetchOptionsSignal(symbol: String) async -> Bool {
        do {
            let signal = try await withRetry {
                try await YahooOptionsClient.shared.signal(symbol: symbol)
            }
            optionsSignals[symbol] = signal
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    private func fetchMacroBriefing() async -> Bool {
        do {
            let news = try await withRetry {
                try await self.client.generalNews()
            }
            let summary = try await withRetry {
                try await ClaudeClient.shared.macroBriefing(from: news)
            }
            macroBriefing = MacroBriefing(summary: summary, generatedAt: Date())
            aiNotice = nil
            return true
        } catch {
            noteAIError(error)
            return false
        }
    }

    /// Companies are considered "important" if their revenue estimate is at or above
    /// this threshold (~mid-cap+). Most S&P 500 names clear this; small/micro-caps don't.
    private static let majorRevenueThreshold: Double = 250_000_000  // $250M / quarter — captures mid-caps

    /// Always-show options-popular names that may have revenue below the threshold
    /// but still matter to options traders (high volume, retail attention).
    private static let popularOptionsNames: Set<String> = [
        "HOOD", "RBLX", "PLTR", "RIVN", "LCID", "NIO", "SOFI", "COIN", "U",
        "DKNG", "BYND", "AFRM", "UPST", "CHWY", "MARA", "RIOT", "MSTR",
        "ARKK", "GME", "AMC", "BB", "BBBY", "WISH", "OPEN",
    ]

    @discardableResult
    private func fetchEarnings(symbols: [String]) async -> Bool {
        let cal = Calendar.current
        let today = Date()
        let chunkDays = 3
        let totalDays = 60

        // Finnhub free tier caps each response at ~1000 events. A 30-day request
        // during earnings season silently truncates and drops the earliest dates.
        // Split into 3-day windows fetched in parallel — each well under the cap.
        let chunks: [(Date, Date)] = stride(from: 0, to: totalDays, by: chunkDays).compactMap { offset in
            guard let from = cal.date(byAdding: .day, value: offset, to: today),
                  let to = cal.date(byAdding: .day, value: min(offset + chunkDays - 1, totalDays - 1), to: today)
            else { return nil }
            return (from, to)
        }

        var allEvents: [EarningsCalendarEvent] = []
        await withTaskGroup(of: [EarningsCalendarEvent].self) { group in
            for (from, to) in chunks {
                group.addTask { [weak self] in
                    guard let self else { return [] }
                    return (try? await self.client.earningsCalendar(from: from, to: to)) ?? []
                }
            }
            for await batch in group {
                allEvents.append(contentsOf: batch)
            }
        }

        guard !allEvents.isEmpty else { return false }

        let watchlistSet = Set(symbols)
        let filtered = allEvents.filter { event in
            watchlistSet.contains(event.symbol) ||
            Self.popularOptionsNames.contains(event.symbol) ||
            (event.revenueEstimate ?? 0) >= Self.majorRevenueThreshold
        }

        // Dedupe in case chunk boundaries overlap (they shouldn't, but be safe).
        var seen = Set<String>()
        let deduped = filtered.filter { event in
            let key = "\(event.symbol)-\(event.date)"
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }

        earnings = deduped.sorted { $0.date < $1.date }
        return true
    }

    private func noteAIError(_ error: Error) {
        if case ClaudeError.dailyLimitReached = error {
            aiNotice = "KI-Tageslimit erreicht. Neue Analysen gibt es morgen."
        }
    }

    // MARK: - Retry

    /// Errors that won't go away by asking again a second later. Retrying them would only
    /// burn AI requests from the user's daily limit.
    nonisolated private static func isPermanent(_ error: Error) -> Bool {
        switch error {
        case ClaudeError.dailyLimitReached, ClaudeError.emptyResponse, ClaudeError.decoding:
            return true
        case ClaudeError.badResponse(let status, _), FinnhubError.badResponse(let status, _):
            return (400..<500).contains(status) && status != 429
        case ClaudeError.backend(let inner), FinnhubError.backend(let inner):
            if case NexoBackendError.sessionExpired = inner { return true }
            if case NexoBackendError.notSignedIn = inner { return true }
            if case NexoBackendError.rateLimited = inner { return true }
            return false
        default:
            return false
        }
    }

    /// Exponential-backoff retry: 3 attempts, 0.4s → 0.8s → 1.6s. Permanent errors fail fast.
    private func withRetry<T>(
        attempts: Int = 3,
        baseDelay: Duration = .milliseconds(400),
        _ op: () async throws -> T
    ) async throws -> T {
        var lastError: Error?
        for attempt in 0..<attempts {
            do {
                return try await op()
            } catch {
                lastError = error
                if Self.isPermanent(error) { break }
                if attempt < attempts - 1 {
                    try? await Task.sleep(for: baseDelay * (1 << attempt))
                }
            }
        }
        throw lastError ?? FinnhubError.transport(
            NSError(domain: "BriefingStore.retry", code: -1)
        )
    }

    // MARK: - Pruning

    private func prune(toKeep symbols: Set<String>) {
        ratings = ratings.filter { symbols.contains($0.key) }
        headlines = headlines.filter { symbols.contains($0.key) }
        // earnings is the full-market list (used by the earnings calendar); keep as-is.
        optionsSignals = optionsSignals.filter { symbols.contains($0.key) }
        stockSummaries = stockSummaries.filter { symbols.contains($0.key) }
        noRatingSymbols = noRatingSymbols.filter { symbols.contains($0) }
    }

    // MARK: - Persistence

    private static func defaultFile() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("briefing.json")
    }

    private static func load(from url: URL) -> BriefingState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BriefingState.self, from: data)
    }

    private func persist() {
        let state = BriefingState(
            ratings: ratings.mapValues { $0.rawValue },
            headlines: headlines,
            earnings: earnings,
            macroBriefing: macroBriefing,
            optionsSignals: optionsSignals,
            stockSummaries: stockSummaries,
            noRatingSymbols: Array(noRatingSymbols),
            lastDailyRefresh: lastDailyRefresh
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let encoded = try? encoder.encode(state) else { return }
        try? encoded.write(to: briefingFile, options: [.atomic])
    }
}
