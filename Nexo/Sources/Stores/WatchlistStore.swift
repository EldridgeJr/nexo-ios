import Foundation
import SwiftUI

/// Per-ticker state: the profile (fetched once, cached) and latest quote (refreshed on poll).
struct StockData: Identifiable, Equatable {
    let symbol: String
    var profile: CompanyProfile?
    var quote: FinnhubQuote?
    var extendedQuote: ExtendedQuote?
    var lastError: String?

    var id: String { symbol }
    var displayName: String { profile?.name ?? symbol }
    var logoURL: URL? { profile?.logoURL.flatMap { URL(string: $0) } }
}

enum WatchlistSortMode: String, CaseIterable, Identifiable, Codable {
    case manual
    case tickerAZ
    case nameAZ
    case changeDesc
    case changeAsc
    case priceDesc
    case priceAsc

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual:     return "Manuell"
        case .tickerAZ:   return "Ticker A–Z"
        case .nameAZ:     return "Name A–Z"
        case .changeDesc: return "Veränderung (höchste zuerst)"
        case .changeAsc:  return "Veränderung (niedrigste zuerst)"
        case .priceDesc:  return "Kurs (höchster zuerst)"
        case .priceAsc:   return "Kurs (niedrigster zuerst)"
        }
    }

    var icon: String {
        switch self {
        case .manual:     return "line.3.horizontal"
        case .tickerAZ:   return "textformat.abc"
        case .nameAZ:     return "textformat"
        case .changeDesc: return "arrow.down.right.circle"
        case .changeAsc:  return "arrow.up.right.circle"
        case .priceDesc:  return "arrow.down"
        case .priceAsc:   return "arrow.up"
        }
    }
}

/// Serialised shape of the persisted watchlist file.
private struct WatchlistState: Codable {
    var symbols: [String]
    var sortMode: WatchlistSortMode
}

@MainActor
final class WatchlistStore: ObservableObject {
    @Published private(set) var symbols: [String]
    @Published private(set) var data: [String: StockData] = [:]
    @Published var sortMode: WatchlistSortMode {
        didSet { persist() }
    }

    private let legacyStorageKey = "nexo_watchlist_symbols"
    private let legacySortKey    = "nexo_watchlist_sort"
    private let defaults = UserDefaults.standard
    private let client = FinnhubClient.shared

    private var pollTask: Task<Void, Never>?
    private let pollInterval: Duration = .seconds(30)

    /// Atomic JSON file — survives force-kill when UserDefaults hasn't flushed yet.
    private var watchlistFile: URL { Self.defaultWatchlistFile() }

    init() {
        if let state = Self.loadState(from: Self.defaultWatchlistFile()) {
            // Preferred path: structured file with symbols + sort mode.
            self.symbols = state.symbols
            self.sortMode = state.sortMode
        } else if let legacyArray = Self.loadLegacySymbolsArray(from: Self.defaultWatchlistFile()) {
            // Previous file format was a bare [String] — migrate.
            self.symbols = legacyArray
            self.sortMode = defaults.string(forKey: legacySortKey)
                .flatMap { WatchlistSortMode(rawValue: $0) } ?? .tickerAZ
        } else if let legacy = defaults.array(forKey: legacyStorageKey) as? [String] {
            // Very first version stored symbols in UserDefaults — migrate.
            self.symbols = legacy
            self.sortMode = defaults.string(forKey: legacySortKey)
                .flatMap { WatchlistSortMode(rawValue: $0) } ?? .tickerAZ
        } else {
            // Fresh install.
            self.symbols = []
            self.sortMode = .tickerAZ
        }

        // Migrate any previously-saved `.manual` mode to the new default.
        if self.sortMode == .manual { self.sortMode = .tickerAZ }

        for s in symbols { data[s] = StockData(symbol: s) }

        // Always write on init so the file reflects the canonical state
        // (covers first launch and any migration path).
        persist()
    }

    private static func defaultWatchlistFile() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("watchlist.json")
    }

    private static func loadState(from url: URL) -> WatchlistState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WatchlistState.self, from: data)
    }

    private static func loadLegacySymbolsArray(from url: URL) -> [String]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    /// Symbols in their currently-selected display order.
    var orderedSymbols: [String] {
        switch sortMode {
        case .manual:
            return symbols
        case .tickerAZ:
            return symbols.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        case .nameAZ:
            return symbols.sorted {
                let a = data[$0]?.displayName ?? $0
                let b = data[$1]?.displayName ?? $1
                return a.localizedStandardCompare(b) == .orderedAscending
            }
        case .changeDesc:
            return symbols.sorted { (data[$0]?.quote?.percentChange ?? -.infinity) > (data[$1]?.quote?.percentChange ?? -.infinity) }
        case .changeAsc:
            return symbols.sorted { (data[$0]?.quote?.percentChange ?? .infinity) < (data[$1]?.quote?.percentChange ?? .infinity) }
        case .priceDesc:
            return symbols.sorted { (data[$0]?.quote?.currentPrice ?? -.infinity) > (data[$1]?.quote?.currentPrice ?? -.infinity) }
        case .priceAsc:
            return symbols.sorted { (data[$0]?.quote?.currentPrice ?? .infinity) < (data[$1]?.quote?.currentPrice ?? .infinity) }
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard pollTask == nil else { return }
        // Kick off both Finnhub hydrate (profiles + regular quote) and Yahoo extended
        // quotes (pre/post-market) immediately. Without this, extended-hours prices
        // only appeared after the first 30s poll cycle — and Yahoo's first-call crumb
        // handshake added another ~1s on top.
        Task { await hydrateAll() }
        Task { await refreshYahooExtendedQuotes() }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.pollInterval ?? .seconds(30))
                await self?.refreshQuotes()
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Mutations

    func add(_ symbol: String) {
        let upper = symbol.uppercased()
        guard !upper.isEmpty, !symbols.contains(upper) else { return }
        symbols.append(upper)
        data[upper] = StockData(symbol: upper)
        persist()
        Task { await hydrate(symbol: upper) }
    }

    func remove(_ symbol: String) {
        symbols.removeAll { $0 == symbol }
        data.removeValue(forKey: symbol)
        persist()
    }

    func remove(symbols toRemove: Set<String>) {
        symbols.removeAll { toRemove.contains($0) }
        for s in toRemove { data.removeValue(forKey: s) }
        persist()
    }

    func remove(atOffsets offsets: IndexSet) {
        let targets = offsets.map { symbols[$0] }
        for s in targets { remove(s) }
    }

    func move(from source: IndexSet, to destination: Int) {
        symbols.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func refresh() async {
        await refreshQuotes()
    }

    // MARK: - Fetchers

    private func hydrateAll() async {
        await withTaskGroup(of: Void.self) { group in
            for symbol in symbols {
                group.addTask { [weak self] in await self?.hydrate(symbol: symbol) }
            }
        }
    }

    private func hydrate(symbol: String) async {
        await fetchProfileIfNeeded(symbol: symbol)
        await fetchQuote(symbol: symbol)
    }

    private func refreshQuotes() async {
        async let finnhub: () = refreshFinnhubQuotes()
        async let yahoo: () = refreshYahooExtendedQuotes()
        _ = await (finnhub, yahoo)
    }

    private func refreshFinnhubQuotes() async {
        await withTaskGroup(of: Void.self) { group in
            for symbol in symbols {
                group.addTask { [weak self] in await self?.fetchQuote(symbol: symbol) }
            }
        }
    }

    private func refreshYahooExtendedQuotes() async {
        guard !symbols.isEmpty else { return }
        do {
            let quotes = try await YahooOptionsClient.shared.quotes(symbols: symbols)
            for q in quotes {
                if var entry = data[q.symbol] {
                    entry.extendedQuote = q
                    data[q.symbol] = entry
                }
            }
        } catch {
            // Extended-hours data is optional — silently skip on failure.
        }
    }

    private func fetchProfileIfNeeded(symbol: String) async {
        if data[symbol]?.profile != nil { return }
        do {
            let p = try await client.profile(symbol: symbol)
            var entry = data[symbol] ?? StockData(symbol: symbol)
            entry.profile = p
            data[symbol] = entry
        } catch {
            // Profile is optional — don't surface as error to user, just log.
            print("profile \(symbol) failed: \(error.localizedDescription)")
        }
    }

    private func fetchQuote(symbol: String) async {
        do {
            let q = try await client.quote(symbol: symbol)
            var entry = data[symbol] ?? StockData(symbol: symbol)
            entry.quote = q
            entry.lastError = q.isValid ? nil : "Kein Kurs verfügbar"
            data[symbol] = entry
        } catch {
            var entry = data[symbol] ?? StockData(symbol: symbol)
            entry.lastError = error.localizedDescription
            data[symbol] = entry
        }
    }

    // MARK: - Persistence

    private func persist() {
        let state = WatchlistState(symbols: symbols, sortMode: sortMode)
        guard let encoded = try? JSONEncoder().encode(state) else { return }
        do {
            try encoded.write(to: watchlistFile, options: [.atomic])
            // Clear legacy keys once the new file write succeeds so we don't
            // re-migrate stale values later.
            if defaults.array(forKey: legacyStorageKey) != nil {
                defaults.removeObject(forKey: legacyStorageKey)
            }
            if defaults.string(forKey: legacySortKey) != nil {
                defaults.removeObject(forKey: legacySortKey)
            }
        } catch {
            print("watchlist persist failed: \(error.localizedDescription)")
        }
    }
}
