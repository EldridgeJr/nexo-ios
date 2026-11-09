import Foundation
import SwiftUI

/// Persisted shape of the earnings cache file.
private struct EarningsState: Codable {
    var events: [EarningsCalendarEvent]
    var surprises: [String: [EarningsSurprise]]
    var fetchedForSymbols: [String]
    var windowStart: Date?
    var windowEnd: Date?
    var lastRefresh: Date?
}

/// Backs the Earnings tab: the earnings calendar (from the start of the current month
/// to 60 days ahead) and the last four EPS surprises for each watchlist symbol.
/// Everything comes from Finnhub's free tier through the Nexo backend.
///
/// Cached on disk and refreshed once per day after 09:00 Europe/Berlin, when a
/// watchlist symbol is added, or on pull-to-refresh.
@MainActor
final class EarningsStore: ObservableObject {
    @Published private(set) var events: [EarningsCalendarEvent] = [] {
        didSet { rebuildIndex() }
    }
    @Published private(set) var surprises: [String: [EarningsSurprise]] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var loadFailed = false
    @Published private(set) var windowStart: Date?
    @Published private(set) var windowEnd: Date?

    /// "yyyy-MM-dd" → events on that day, largest revenue estimate first.
    private(set) var eventsByDay: [String: [EarningsCalendarEvent]] = [:]

    private var lastRefresh: Date?
    /// Watchlist symbols the cached calendar was filtered for. A symbol that isn't in here
    /// may have been filtered out as too small, so adding it forces a refetch.
    private var fetchedForSymbols: Set<String> = []

    private let client = FinnhubClient.shared

    /// Earnings with at least this quarterly revenue estimate show up for everyone
    /// (roughly mid-cap and up); smaller companies only when they're on the watchlist.
    static let majorRevenueThreshold: Double = 250_000_000
    /// "Große Werte" in the day list.
    static let bigRevenueThreshold: Double = 10_000_000_000

    /// Names options traders follow even when their revenue is below the threshold.
    private static let popularOptionsNames: Set<String> = [
        "HOOD", "RBLX", "PLTR", "RIVN", "LCID", "NIO", "SOFI", "COIN", "U",
        "DKNG", "AFRM", "UPST", "CHWY", "MARA", "RIOT", "MSTR", "GME", "AMC", "OPEN",
    ]

    static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    init() {
        Self.removeLegacyBriefingCache()
        if let state = Self.load() {
            events = state.events
            surprises = state.surprises
            fetchedForSymbols = Set(state.fetchedForSymbols)
            windowStart = state.windowStart
            windowEnd = state.windowEnd
            lastRefresh = state.lastRefresh
            rebuildIndex()
        }
    }

    // MARK: - Public API

    func events(on date: Date) -> [EarningsCalendarEvent] {
        eventsByDay[Self.dayKeyFormatter.string(from: date)] ?? []
    }

    /// Loads what's missing. `force` (pull-to-refresh) reloads everything.
    func refresh(watchlist symbols: [String], force: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let watchlist = Set(symbols)
        let calendarStale = force || !isDailyFresh || !watchlist.isSubset(of: fetchedForSymbols)
            || !windowCoversToday
        if calendarStale {
            let ok = await fetchCalendar(watchlist: watchlist)
            loadFailed = !ok && events.isEmpty
            if ok {
                fetchedForSymbols = watchlist
                lastRefresh = Date()
            }
        }

        let missing = calendarStale ? symbols : symbols.filter { surprises[$0] == nil }
        if !missing.isEmpty {
            await fetchSurprises(symbols: missing)
        }
        surprises = surprises.filter { watchlist.contains($0.key) }
        persist()
    }

    // MARK: - Freshness

    /// Most recent 09:00 Europe/Berlin tick at or before `now`.
    private static func mostRecentDailyBoundary(_ now: Date = Date()) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        let today = cal.startOfDay(for: now)
        let todayAt9 = cal.date(bySettingHour: 9, minute: 0, second: 0, of: today) ?? today
        return now < todayAt9 ? cal.date(byAdding: .day, value: -1, to: todayAt9) ?? todayAt9 : todayAt9
    }

    private var isDailyFresh: Bool {
        guard let lastRefresh else { return false }
        return lastRefresh >= Self.mostRecentDailyBoundary()
    }

    /// A new month started since the last load → the window no longer begins on the 1st.
    private var windowCoversToday: Bool {
        guard let windowStart else { return false }
        return Calendar.current.isDate(windowStart, equalTo: Date(), toGranularity: .month)
    }

    // MARK: - Fetching

    private func fetchCalendar(watchlist: Set<String>) async -> Bool {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.dateInterval(of: .month, for: today)?.start ?? today
        guard let end = cal.date(byAdding: .day, value: 60, to: today) else { return false }

        // Finnhub's free tier caps a response at ~1000 events, which a month in earnings
        // season exceeds. Fetch 3-day windows in parallel; each stays well under the cap.
        var chunks: [(Date, Date)] = []
        var from = start
        while from <= end {
            let to = min(cal.date(byAdding: .day, value: 2, to: from) ?? end, end)
            chunks.append((from, to))
            from = cal.date(byAdding: .day, value: 3, to: from) ?? end.addingTimeInterval(86_400)
        }

        var all: [EarningsCalendarEvent] = []
        var failures = 0
        await withTaskGroup(of: [EarningsCalendarEvent]?.self) { group in
            for (from, to) in chunks {
                group.addTask { [client] in
                    try? await client.earningsCalendar(from: from, to: to)
                }
            }
            for await batch in group {
                if let batch { all.append(contentsOf: batch) } else { failures += 1 }
            }
        }
        // Keep the old calendar if most of the chunks failed (offline, backend down).
        guard failures * 2 < chunks.count else { return false }

        var seen = Set<String>()
        events = all
            .filter { event in
                watchlist.contains(event.symbol)
                    || Self.popularOptionsNames.contains(event.symbol)
                    || (event.revenueEstimate ?? 0) >= Self.majorRevenueThreshold
            }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.date < $1.date }
        windowStart = start
        windowEnd = end
        return true
    }

    private func fetchSurprises(symbols: [String]) async {
        let results = await withTaskGroup(of: (String, [EarningsSurprise]?).self) { group in
            for symbol in symbols {
                group.addTask { [client] in
                    (symbol, try? await client.earningsSurprises(symbol: symbol))
                }
            }
            var out: [(String, [EarningsSurprise]?)] = []
            for await result in group { out.append(result) }
            return out
        }
        for (symbol, list) in results {
            guard let list else { continue }
            // Oldest → newest, last four quarters.
            surprises[symbol] = Array(list.sorted { $0.period < $1.period }.suffix(4))
        }
    }

    // MARK: - Index

    private func rebuildIndex() {
        var index: [String: [EarningsCalendarEvent]] = [:]
        for event in events { index[event.date, default: []].append(event) }
        for key in index.keys {
            index[key]?.sort { ($0.revenueEstimate ?? 0) > ($1.revenueEstimate ?? 0) }
        }
        eventsByDay = index
    }

    // MARK: - Persistence

    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("earnings.json")
    }

    /// The Briefing tab (removed) cached AI texts in briefing.json; delete it once.
    private static func removeLegacyBriefingCache() {
        let legacy = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("briefing.json")
        try? FileManager.default.removeItem(at: legacy)
    }

    private static func load() -> EarningsState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(EarningsState.self, from: data)
    }

    private func persist() {
        let state = EarningsState(
            events: events,
            surprises: surprises,
            fetchedForSymbols: Array(fetchedForSymbols),
            windowStart: windowStart,
            windowEnd: windowEnd,
            lastRefresh: lastRefresh
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: Self.fileURL, options: [.atomic])
    }
}
