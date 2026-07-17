import Foundation

/// Call or put.
enum OptionRight: String, Codable, CaseIterable, Identifiable {
    case call
    case put

    var id: String { rawValue }
    var label: String { self == .call ? "Call" : "Put" }
    var suffix: String { self == .call ? "C" : "P" }
}

/// A *closed* option trade the user has logged, to generate a shareable P&L card.
/// Buy/sell premiums are entered manually — nothing is fetched live.
struct Trade: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var symbol: String
    var companyName: String?
    var logoURLString: String?

    var right: OptionRight
    var strike: Double
    var expiration: Date

    /// Premium paid / received, per share (×100 per contract).
    var entryPremium: Double
    var exitPremium: Double
    var contracts: Int

    /// Optional exact total amounts (e.g. incl. fees). When set, these override the
    /// premium×100×contracts computation for cost basis / proceeds.
    var entryCostOverride: Double?
    var exitProceedsOverride: Double?

    /// Optional broker commissions (total, in USD). Added to cost / subtracted from
    /// proceeds when no exact override is set. Optional for backward-compat decoding.
    var entryCommission: Double?
    var exitCommission: Double?

    var openDate: Date
    var closeDate: Date

    /// Filename (in Documents/card_bg) of a custom share-card background photo, if set.
    var backgroundImageName: String?
    /// When a custom background photo is set: keep it in full color instead of the
    /// default desaturated (grayscale) treatment. Optional for backward-compat decoding
    /// (nil → false → grayscale, the original behaviour).
    var backgroundInColor: Bool?
    /// When a custom background photo is set: overlay a subtle film-grain texture.
    var backgroundGrain: Bool?

    init(
        id: String = UUID().uuidString,
        symbol: String,
        companyName: String? = nil,
        logoURLString: String? = nil,
        right: OptionRight,
        strike: Double,
        expiration: Date,
        entryPremium: Double,
        exitPremium: Double,
        contracts: Int,
        entryCostOverride: Double? = nil,
        exitProceedsOverride: Double? = nil,
        entryCommission: Double? = nil,
        exitCommission: Double? = nil,
        openDate: Date,
        closeDate: Date,
        backgroundImageName: String? = nil,
        backgroundInColor: Bool? = nil,
        backgroundGrain: Bool? = nil
    ) {
        self.id = id
        self.symbol = symbol
        self.companyName = companyName
        self.logoURLString = logoURLString
        self.right = right
        self.strike = strike
        self.expiration = expiration
        self.entryPremium = entryPremium
        self.exitPremium = exitPremium
        self.contracts = contracts
        self.entryCostOverride = entryCostOverride
        self.exitProceedsOverride = exitProceedsOverride
        self.entryCommission = entryCommission
        self.exitCommission = exitCommission
        self.openDate = openDate
        self.closeDate = closeDate
        self.backgroundImageName = backgroundImageName
        self.backgroundInColor = backgroundInColor
        self.backgroundGrain = backgroundGrain
    }

    // MARK: - Derived

    /// US options: 100 shares per contract.
    static let multiplier: Double = 100

    var logoURL: URL? { logoURLString.flatMap { URL(string: $0) } }

    /// Exact paid amount if provided, else premium×100×contracts plus commission.
    var costBasis: Double {
        entryCostOverride ?? (entryPremium * Self.multiplier * Double(contracts) + (entryCommission ?? 0))
    }
    /// Exact received amount if provided, else premium×100×contracts minus commission.
    var proceeds: Double {
        exitProceedsOverride ?? (exitPremium * Self.multiplier * Double(contracts) - (exitCommission ?? 0))
    }
    var pnlAbsolute: Double { proceeds - costBasis }
    var pnlPercent: Double { costBasis > 0 ? pnlAbsolute / costBasis * 100 : 0 }
    var isWin: Bool { pnlAbsolute >= 0 }

    /// Whole calendar days held (min 0).
    var holdingDays: Int {
        max(0, Calendar.current.dateComponents([.day], from: openDate, to: closeDate).day ?? 0)
    }

    var holdingLabel: String {
        let d = holdingDays
        if d == 0 { return "Intraday" }
        if d == 1 { return "1 Tag" }
        return "\(d) Tage"
    }

    /// "17APR $120C" — OCC-style contract label.
    var contractLabel: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "ddMMM"
        let dateStr = df.string(from: expiration).uppercased()
        let strikeStr = strike == floor(strike) ? "\(Int(strike))" : String(format: "%.1f", strike)
        return "\(dateStr) $\(strikeStr)\(right.suffix)"
    }

    /// "17APR $120C · 2 Kontrakte"
    var subtitle: String {
        "\(contractLabel) · \(contracts) Kontrakt\(contracts == 1 ? "" : "e")"
    }
}
