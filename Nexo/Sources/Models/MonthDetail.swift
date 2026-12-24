import Foundation

/// Parts of an IBKR contract label such as "ABC 17APR26 120 C".
struct OptionContract: Equatable {
    let ticker: String
    /// "17APR"
    let expiration: String
    let strike: String
    let right: OptionRight

    init?(symbol: String) {
        let parts = symbol.split(separator: " ").map(String.init)
        guard parts.count >= 4,
              let right = parts.last == "C" ? OptionRight.call : parts.last == "P" ? .put : nil,
              Double(parts[parts.count - 2]) != nil else { return nil }
        self.ticker = parts.dropLast(3).joined(separator: " ")
        self.expiration = String(parts[parts.count - 3].prefix(5))
        self.strike = parts[parts.count - 2]
        self.right = right
    }

    /// Same style as `Trade.contractLabel`: "17APR $120C".
    var label: String { "\(expiration) $\(strike)\(right.suffix)" }
}

/// Everything closed in one month, grouped by contract.
///
/// IBKR reports the euro result per contract, not per transaction. Grouping keeps that
/// amount exact; the single transactions below it show their own USD result.
struct MonthDetail: Equatable {
    struct Leg: Equatable {
        let isOpening: Bool
        let day: String
        let time: String
        let quantity: Double
        let price: Double?
        /// Closings only.
        let amountUSD: Double?
    }

    struct Contract: Identifiable, Equatable {
        let symbol: String
        let amount: Double
        /// Result relative to the premium paid, fees included.
        let percent: Double?
        let quantity: Double
        let legs: [Leg]
        /// Part of the position was opened before the imported period.
        let isOpeningMissing: Bool

        var id: String { symbol }
    }

    let currency: PnLCurrency
    let amount: Double
    let percent: Double?
    let closingCount: Int
    let quantity: Double
    /// Share of closings with a gain in USD, 0...1.
    let winRate: Double
    let firstDay: String
    let lastDay: String
    /// Most recently closed first.
    let contracts: [Contract]
    /// False for data imported before opening trades and prices were stored.
    let hasDetails: Bool

    /// Nil when nothing was closed in the month.
    init?(month: YearMonth, trades: [RealizedTrade], openings: [OptionOpening], currency: PnLCurrency) {
        let closings = trades.filter { YearMonth(day: $0.closeDay) == month }
        guard let firstDay = closings.map(\.closeDay).min(), let lastDay = closings.map(\.closeDay).max() else {
            return nil
        }
        self.currency = currency
        self.amount = closings.reduce(0) { $0 + $1.amount(in: currency) }
        self.percent = Self.percent(closings)
        self.closingCount = closings.count
        self.quantity = closings.reduce(0) { $0 + $1.quantity }
        self.winRate = Double(closings.filter { $0.amountUSD > 0 }.count) / Double(closings.count)
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.hasDetails = closings.allSatisfy { $0.price != nil }

        let tradesBySymbol = Dictionary(grouping: trades, by: \.symbol)
        let openingsBySymbol = Dictionary(grouping: openings, by: \.symbol)
        self.contracts = Set(closings.map(\.symbol))
            .map { symbol in
                Self.contract(symbol, month: month, trades: tradesBySymbol[symbol] ?? [],
                              openings: openingsBySymbol[symbol] ?? [], currency: currency)
            }
            .sorted { a, b in
                let (x, y) = (a.legs.last, b.legs.last)
                return (x?.day ?? "", x?.time ?? "", b.symbol) > (y?.day ?? "", y?.time ?? "", a.symbol)
            }
    }

    private static func percent(_ closings: [RealizedTrade]) -> Double? {
        let costs = closings.compactMap(\.costUSD)
        let cost = costs.reduce(0, +)
        guard costs.count == closings.count, cost > 0 else { return nil }
        return closings.reduce(0) { $0 + $1.amountUSD } / cost * 100
    }

    /// Matches closings to openings first in, first out, across all months, and keeps
    /// what belongs to the closings of `month`.
    private static func contract(
        _ symbol: String, month: YearMonth, trades: [RealizedTrade], openings: [OptionOpening], currency: PnLCurrency
    ) -> Contract {
        let openings = openings.sorted { ($0.day, $0.time) < ($1.day, $1.time) }
        let trades = trades.sorted { ($0.closeDay, $0.closeTime ?? "") < ($1.closeDay, $1.closeTime ?? "") }
        var remaining = openings.map(\.quantity)
        var used = openings.map { _ in 0.0 }
        var next = 0
        var closings: [RealizedTrade] = []
        var isOpeningMissing = false

        for trade in trades {
            let isInMonth = YearMonth(day: trade.closeDay) == month
            if isInMonth { closings.append(trade) }
            var open = trade.quantity
            while open > 0, next < openings.count {
                let matched = min(open, remaining[next])
                remaining[next] -= matched
                open -= matched
                if isInMonth { used[next] += matched }
                if remaining[next] <= 0 { next += 1 }
            }
            if isInMonth, open > 0 { isOpeningMissing = true }
        }

        let openingLegs = zip(openings, used).filter { $0.1 > 0 }.map { opening, quantity in
            Leg(isOpening: true, day: opening.day, time: opening.time,
                quantity: quantity, price: opening.price, amountUSD: nil)
        }
        let closingLegs = closings.map {
            Leg(isOpening: false, day: $0.closeDay, time: $0.closeTime ?? "",
                quantity: $0.quantity, price: $0.price, amountUSD: $0.amountUSD)
        }
        // Chronological; an opening comes before a closing at the same second.
        let legs = (openingLegs + closingLegs).enumerated()
            .sorted { ($0.element.day, $0.element.time, $0.offset) < ($1.element.day, $1.element.time, $1.offset) }
            .map(\.element)

        return Contract(
            symbol: symbol,
            amount: closings.reduce(0) { $0 + $1.amount(in: currency) },
            percent: percent(closings),
            quantity: closings.reduce(0) { $0 + $1.quantity },
            legs: legs,
            isOpeningMissing: isOpeningMissing
        )
    }
}
