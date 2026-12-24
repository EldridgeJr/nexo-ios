import Foundation

/// Realized option P&L imported from IBKR statements. Persisted to its own JSON file;
/// the manually logged trades in `TradesStore` / trades.json are never touched.
@MainActor
final class RealizedPnLStore: ObservableObject {
    @Published private(set) var trades: [RealizedTrade]
    @Published private(set) var openings: [OptionOpening]
    @Published private(set) var isImporting = false

    private let file: URL

    private struct Archive: Codable {
        var trades: [RealizedTrade]
        var openings: [OptionOpening]
    }

    init(file: URL? = nil) {
        let file = file ?? Self.defaultFile()
        self.file = file
        let archive = Self.load(from: file)
        self.trades = archive?.trades ?? []
        self.openings = archive?.openings ?? []
    }

    /// Imports a statement picked in the file importer. On any error the existing data stays as it was.
    func importStatement(from url: URL) async throws -> IBKRStatement {
        isImporting = true
        defer { isImporting = false }
        // Off the main actor: iCloud files may have to download first.
        let statement = try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { throw IBKRStatementError.unreadable }
            return try IBKRStatementParser.parse(data)
        }.value
        try apply(statement)
        return statement
    }

    /// Replaces everything reported within the statement period, so importing the same
    /// or an overlapping statement never creates duplicates.
    func apply(_ statement: IBKRStatement) throws {
        let period = statement.startDay...statement.endDay
        let updated = Archive(
            trades: (trades.filter { !period.contains($0.reportDay) } + statement.trades)
                .sorted { $0.closeDay < $1.closeDay },
            openings: openings.filter { !period.contains($0.reportDay) } + statement.openings
        )
        try JSONEncoder().encode(updated).write(to: file, options: [.atomic])
        trades = updated.trades
        openings = updated.openings
    }

    // MARK: - Persistence

    private static func defaultFile() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("realized_pnl.json")
    }

    private static func load(from url: URL) -> Archive? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        if let archive = try? decoder.decode(Archive.self, from: data) { return archive }
        // First version of the file: a plain list of closings.
        return (try? decoder.decode([RealizedTrade].self, from: data)).map { Archive(trades: $0, openings: []) }
    }
}
