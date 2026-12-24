import Foundation

/// Currency the monthly P&L overview is shown in.
enum PnLCurrency: String, CaseIterable, Identifiable {
    case eur, usd

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

/// One closing option transaction imported from an IBKR activity statement.
/// Deliberately separate from `Trade`, which holds the manually logged trades.
struct RealizedTrade: Identifiable, Codable, Equatable {
    let id: UUID
    /// IBKR contract label, e.g. "ABC 17APR26 120 C".
    let symbol: String
    /// Closing day exactly as printed in the statement ("yyyy-MM-dd"). Kept as text so
    /// no time-zone conversion can move a trade into another month.
    let closeDay: String
    /// Day inside the statement period this trade was reported under. Usually equal to
    /// `closeDay`; differs when an evening session is booked on the next trading day.
    /// Re-imports replace by this day.
    let reportDay: String
    let quantity: Double
    /// "Realized P/L" of the closing row, fees included.
    let amountUSD: Double
    /// Share of the contract's "Realized Total" in the EUR base currency.
    let amountEUR: Double
    /// Details for the month view. Nil in files imported before these were stored.
    let closeTime: String?
    let price: Double?
    /// Premium this closing was opened for, fees included ("Basis", unsigned).
    let costUSD: Double?

    init(
        id: UUID = UUID(),
        symbol: String,
        closeDay: String,
        reportDay: String,
        quantity: Double,
        amountUSD: Double,
        amountEUR: Double,
        closeTime: String? = nil,
        price: Double? = nil,
        costUSD: Double? = nil
    ) {
        self.id = id
        self.symbol = symbol
        self.closeDay = closeDay
        self.reportDay = reportDay
        self.quantity = quantity
        self.amountUSD = amountUSD
        self.amountEUR = amountEUR
        self.closeTime = closeTime
        self.price = price
        self.costUSD = costUSD
    }

    func amount(in currency: PnLCurrency) -> Double {
        currency == .eur ? amountEUR : amountUSD
    }
}

extension [RealizedTrade] {
    /// Result relative to the premium paid, fees included. Nil when a cost is unknown.
    var percentOfPremium: Double? {
        let costs = compactMap(\.costUSD)
        let cost = costs.reduce(0, +)
        guard costs.count == count, cost > 0 else { return nil }
        return reduce(0) { $0 + $1.amountUSD } / cost * 100
    }

    /// Share of closings with a gain in USD, 0...1.
    var winRate: Double {
        isEmpty ? 0 : Double(filter { $0.amountUSD > 0 }.count) / Double(count)
    }
}

/// One opening option transaction from an IBKR statement, kept to show how a trade was entered.
struct OptionOpening: Codable, Equatable {
    let symbol: String
    let day: String
    let time: String
    /// See `RealizedTrade.reportDay`.
    let reportDay: String
    let quantity: Double
    let price: Double
}

/// Calendar month without a time zone.
struct YearMonth: Hashable, Comparable, Identifiable {
    let year: Int
    /// 1...12
    let month: Int

    var id: String { String(format: "%04d-%02d", year, month) }

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// Parses the leading "yyyy-MM" of a day string.
    init?(day: String) {
        let parts = day.split(separator: "-")
        guard parts.count >= 2, let year = Int(parts[0]), let month = Int(parts[1]),
              (1...12).contains(month) else { return nil }
        self.init(year: year, month: month)
    }

    var next: YearMonth {
        month == 12 ? YearMonth(year: year + 1, month: 1) : YearMonth(year: year, month: month + 1)
    }

    var firstDay: String { "\(id)-01" }

    static func < (a: YearMonth, b: YearMonth) -> Bool {
        (a.year, a.month) < (b.year, b.month)
    }

    private static let names = [
        "Januar", "Februar", "März", "April", "Mai", "Juni",
        "Juli", "August", "September", "Oktober", "November", "Dezember",
    ]

    var name: String { Self.names[month - 1] }
    var shortName: String { String(name.prefix(3)) }
}

/// Which months the overview covers.
enum PnLRange: Hashable {
    /// First to last month with trades.
    case active
    case year(Int)

    func contains(day: String) -> Bool {
        guard case .year(let year) = self else { return true }
        return YearMonth(day: day)?.year == year
    }
}

/// Monthly totals for one range and currency. Amounts stay unrounded; only the
/// display rounds, so the total can differ by a cent from the sum of rounded months.
struct MonthlyPnL: Equatable {
    struct Entry: Identifiable, Equatable {
        let month: YearMonth
        let amount: Double
        /// Balance after this month, starting at zero in the first month of the range.
        let running: Double
        let tradeCount: Int

        var id: String { month.id }
    }

    /// Every month from the first to the last one with trades inside the range,
    /// including months without trades in between.
    let entries: [Entry]
    /// Months on the chart axis: the full calendar year, or the same months as `entries`.
    let axisMonths: [YearMonth]
    let total: Double
    let tradeCount: Int

    init(trades: [RealizedTrade], range: PnLRange, currency: PnLCurrency) {
        var byMonth: [YearMonth: [RealizedTrade]] = [:]
        for trade in trades {
            guard let month = YearMonth(day: trade.closeDay) else { continue }
            if case .year(let year) = range, month.year != year { continue }
            byMonth[month, default: []].append(trade)
        }

        var entries: [Entry] = []
        var running = 0.0
        var count = 0
        if let first = byMonth.keys.min(), let last = byMonth.keys.max() {
            var month = first
            while month <= last {
                let monthTrades = byMonth[month] ?? []
                let amount = monthTrades.reduce(0) { $0 + $1.amount(in: currency) }
                running += amount
                count += monthTrades.count
                entries.append(Entry(month: month, amount: amount, running: running, tradeCount: monthTrades.count))
                month = month.next
            }
        }

        self.entries = entries
        self.total = running
        self.tradeCount = count
        switch range {
        case .active:         axisMonths = entries.map(\.month)
        case .year(let year): axisMonths = (1...12).map { YearMonth(year: year, month: $0) }
        }
    }

    /// Years with imported trades, newest first.
    static func years(in trades: [RealizedTrade]) -> [Int] {
        Set(trades.compactMap { YearMonth(day: $0.closeDay)?.year }).sorted(by: >)
    }
}
