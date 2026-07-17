import Foundation
import SwiftUI

/// App-wide cache for Finnhub company profiles (logos + names). Persists to disk
/// so logos fetched once stay forever — no more "first open of the month" slowness
/// in the earnings calendar.
@MainActor
final class CompanyProfileStore: ObservableObject {
    @Published private(set) var profiles: [String: CompanyProfile] = [:]

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("company_profiles.json")
    }

    init() {
        load()
    }

    func profile(for symbol: String) -> CompanyProfile? {
        profiles[symbol]
    }

    /// Fetches profiles for any symbols not already in the cache. Runs in
    /// parallel batches and persists once the whole set finishes.
    func ensure(symbols: [String], batchSize: Int = 20) async {
        let needed = Array(Set(symbols).subtracting(profiles.keys))
        guard !needed.isEmpty else { return }

        for chunkStart in stride(from: 0, to: needed.count, by: batchSize) {
            let batch = Array(needed[chunkStart..<min(chunkStart + batchSize, needed.count)])
            await withTaskGroup(of: (String, CompanyProfile?).self) { group in
                for symbol in batch {
                    group.addTask {
                        let p = try? await FinnhubClient.shared.profile(symbol: symbol)
                        return (symbol, p)
                    }
                }
                for await (symbol, p) in group {
                    if let p { profiles[symbol] = p }
                }
            }
        }
        persist()
    }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: CompanyProfile].self, from: data)
        else { return }
        self.profiles = dict
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
