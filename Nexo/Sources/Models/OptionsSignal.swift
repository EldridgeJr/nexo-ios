import Foundation

/// Per-symbol options-market snapshot — drives the options pill row on briefing cards.
struct OptionsSignal: Codable, Equatable {
    let atmIV: Double?                    // e.g. 0.42 = 42%, nil if unavailable
    let unusualStrikes: [UnusualStrike]   // top 1-2 unusual-activity strikes
}

/// A specific strike flagged as having unusual options activity (volume >> open interest).
struct UnusualStrike: Codable, Equatable, Hashable {
    let strike: Double
    let expiration: Date
    let isCall: Bool
    let volume: Int
    let openInterest: Int

    var ratio: Double {
        openInterest > 0 ? Double(volume) / Double(openInterest) : 0
    }

    /// Format "17APR $85C" — matches OCC symbology used by IBKR and most flow tools.
    var shortLabel: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "ddMMM"
        let dateStr = df.string(from: expiration).uppercased()

        let strikeInt = floor(strike) == strike
        let strikeStr = strikeInt ? "\(Int(strike))" : String(format: "%.1f", strike)

        return "\(dateStr) $\(strikeStr)\(isCall ? "C" : "P")"
    }
}
