import Foundation
import SwiftUI

/// Stores the user's logged closed trades. Persisted to an atomic JSON file in
/// Documents (same pattern as WatchlistStore). No polling — closed trades are static.
@MainActor
final class TradesStore: ObservableObject {
    @Published private(set) var trades: [Trade]

    private var file: URL { Self.defaultFile() }

    init() {
        self.trades = Self.load(from: Self.defaultFile()) ?? []
    }

    private static func defaultFile() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("trades.json")
    }

    private static func load(from url: URL) -> [Trade]? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([Trade].self, from: data)
    }

    /// Newest closes first.
    var ordered: [Trade] {
        trades.sorted { $0.closeDate > $1.closeDate }
    }

    // MARK: - Mutations

    func add(_ trade: Trade) {
        trades.append(trade)
        persist()
    }

    func update(_ trade: Trade) {
        guard let idx = trades.firstIndex(where: { $0.id == trade.id }) else { return }
        trades[idx] = trade
        persist()
    }

    func remove(_ trade: Trade) {
        if let name = trade.backgroundImageName {
            try? FileManager.default.removeItem(at: Self.bgDir().appendingPathComponent(name))
        }
        trades.removeAll { $0.id == trade.id }
        persist()
    }

    // MARK: - Card background image

    /// Directory holding per-trade custom card backgrounds.
    private static func bgDir() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("card_bg", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func backgroundURL(for trade: Trade) -> URL? {
        guard let name = trade.backgroundImageName else { return nil }
        return bgDir().appendingPathComponent(name)
    }

    /// Loads the saved background image for a trade, if any.
    func backgroundImage(for trade: Trade) -> UIImage? {
        guard let url = Self.backgroundURL(for: trade),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// Stores a new background photo for the trade (replacing any previous one) and
    /// persists the filename on the trade.
    func setBackgroundImage(_ image: UIImage, for trade: Trade) {
        guard let idx = trades.firstIndex(where: { $0.id == trade.id }) else { return }
        // Remove the old file if present.
        if let old = trades[idx].backgroundImageName {
            try? FileManager.default.removeItem(at: Self.bgDir().appendingPathComponent(old))
        }
        let name = "\(trade.id)-\(Int(Date().timeIntervalSince1970)).jpg"
        let url = Self.bgDir().appendingPathComponent(name)
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        do {
            try data.write(to: url, options: [.atomic])
            trades[idx].backgroundImageName = name
            persist()
        } catch {
            print("card bg save failed: \(error.localizedDescription)")
        }
    }

    /// Clears the custom background, reverting to the abstract geometry. Also resets
    /// the per-photo style flags (they only apply while a photo is set).
    func clearBackgroundImage(for trade: Trade) {
        guard let idx = trades.firstIndex(where: { $0.id == trade.id }) else { return }
        if let old = trades[idx].backgroundImageName {
            try? FileManager.default.removeItem(at: Self.bgDir().appendingPathComponent(old))
        }
        trades[idx].backgroundImageName = nil
        trades[idx].backgroundInColor = nil
        trades[idx].backgroundGrain = nil
        persist()
    }

    /// Persists the background photo style flags (color vs. grayscale, film grain).
    func setBackgroundStyle(inColor: Bool, grain: Bool, for trade: Trade) {
        guard let idx = trades.firstIndex(where: { $0.id == trade.id }) else { return }
        trades[idx].backgroundInColor = inColor
        trades[idx].backgroundGrain = grain
        persist()
    }

    // MARK: - Profile lookup (name + logo for the card)

    /// Best-effort fetch of company name + logo for a symbol. Returns nil on failure;
    /// the card falls back to just the ticker.
    func lookupProfile(symbol: String) async -> (name: String?, logo: String?)? {
        if let profile = try? await FinnhubClient.shared.profile(symbol: symbol),
           let name = profile.name, !name.isEmpty {
            let logo = profile.logoURL?.isEmpty == false ? profile.logoURL : nil
            return (name, logo)
        }
        // Free-tier profile2 returns {} for ETFs/ETNs (SPY, USO, BNO …) — fall back
        // to symbol search and use the listing description. No logo on this path.
        guard let response = try? await FinnhubClient.shared.search(query: symbol),
              let match = response.result.first(where: {
                  $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame
              })
        else { return nil }
        guard let name = Self.displayName(fromListing: match.description) else { return nil }
        return (name, nil)
    }

    /// Finnhub search descriptions are ALL CAPS ("UNITED STATES OIL FUND LP").
    /// Title-case them for display, keeping common finance acronyms uppercase.
    private static let acronyms: Set<String> = ["ETF", "ETN", "ETP", "LP", "PLC", "REIT", "SPDR"]

    private static func displayName(fromListing description: String) -> String? {
        var cleaned = description.trimmingCharacters(in: .whitespaces)
        if cleaned.hasSuffix("-US") { cleaned = String(cleaned.dropLast(3)) }
        guard !cleaned.isEmpty else { return nil }
        return cleaned.split(separator: " ")
            .map { word in acronyms.contains(String(word)) ? String(word) : String(word).capitalized }
            .joined(separator: " ")
    }

    // MARK: - Persistence

    private func persist() {
        guard let encoded = try? JSONEncoder().encode(trades) else { return }
        do {
            try encoded.write(to: file, options: [.atomic])
        } catch {
            print("trades persist failed: \(error.localizedDescription)")
        }
    }
}
