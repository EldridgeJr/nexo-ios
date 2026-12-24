import Foundation

/// How the imported trades of one range performed.
///
/// Counted per position: all closings of one contract inside the range. IBKR reports the
/// euro result per contract only, so a single closing has no reliable euro amount. Whether
/// a position won is decided by its USD result, which is exact for every closing.
struct TradeAnalysis: Equatable {
    struct Group: Identifiable, Equatable {
        let name: String
        let amount: Double
        let positionCount: Int
        let winCount: Int

        var id: String { name }
        var winRate: Double { positionCount == 0 ? 0 : Double(winCount) / Double(positionCount) }
    }

    /// Everything in the range.
    let all: Group
    /// One group per underlying, best result first.
    let stocks: [Group]
    /// Nil when there were none.
    let calls: Group?
    let puts: Group?
    let averageWin: Double?
    /// Negative.
    let averageLoss: Double?
    /// Mean over positions, each weighted by quantity.
    let averageHoldingDays: Double?
    /// Positions left out of the holding time because their opening was not imported.
    let positionsWithoutOpening: Int

    private struct Position {
        let ticker: String
        let right: OptionRight?
        let amount: Double
        let amountUSD: Double
        let holdingDays: Double?
    }

    /// Nil when nothing was closed in the range.
    init?(trades: [RealizedTrade], openings: [OptionOpening], range: PnLRange, currency: PnLCurrency) {
        let openingsBySymbol = Dictionary(grouping: openings, by: \.symbol)
        let positions = Dictionary(grouping: trades, by: \.symbol).compactMap { symbol, trades in
            Self.position(symbol, trades: trades, openings: openingsBySymbol[symbol] ?? [],
                          range: range, currency: currency)
        }
        guard !positions.isEmpty else { return nil }

        func group(_ name: String, _ positions: [Position]) -> Group {
            Group(name: name, amount: positions.reduce(0) { $0 + $1.amount },
                  positionCount: positions.count, winCount: positions.filter { $0.amountUSD > 0 }.count)
        }
        func average(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        all = group("Gesamt", positions)
        stocks = Dictionary(grouping: positions, by: \.ticker).map(group)
            .sorted { ($1.amount, $0.name) < ($0.amount, $1.name) }
        let calls = positions.filter { $0.right == .call }
        let puts = positions.filter { $0.right == .put }
        self.calls = calls.isEmpty ? nil : group("Calls", calls)
        self.puts = puts.isEmpty ? nil : group("Puts", puts)
        averageWin = average(positions.filter { $0.amountUSD > 0 }.map(\.amount))
        averageLoss = average(positions.filter { $0.amountUSD < 0 }.map(\.amount))
        let holdings = positions.compactMap(\.holdingDays)
        averageHoldingDays = average(holdings)
        positionsWithoutOpening = positions.count - holdings.count
    }

    /// Matches across all imported trades, then keeps the closings inside the range.
    private static func position(
        _ symbol: String, trades: [RealizedTrade], openings: [OptionOpening], range: PnLRange, currency: PnLCurrency
    ) -> Position? {
        let matching = OptionMatching(closings: trades, openings: openings)
        let included = Set(matching.closings.indices.filter { range.contains(day: matching.closings[$0].closeDay) })
        guard !included.isEmpty else { return nil }
        let closings = included.map { matching.closings[$0] }
        let contract = OptionContract(symbol: symbol)

        var holdingDays: Double?
        if included.isDisjoint(with: matching.closingsWithoutOpening) {
            var days = 0.0
            var quantity = 0.0
            for match in matching.matches where included.contains(match.closing) {
                let opening = matching.openings[match.opening], closing = matching.closings[match.closing]
                guard let start = StatementDay.moment(opening.day, opening.time),
                      let end = StatementDay.moment(closing.closeDay, closing.closeTime ?? "") else { continue }
                days += (end - start) * match.quantity
                quantity += match.quantity
            }
            if quantity > 0 { holdingDays = days / quantity }
        }

        return Position(
            ticker: contract?.ticker ?? symbol,
            right: contract?.right,
            amount: closings.reduce(0) { $0 + $1.amount(in: currency) },
            amountUSD: closings.reduce(0) { $0 + $1.amountUSD },
            holdingDays: holdingDays
        )
    }
}

/// Calculations on the day and time strings of a statement, without a time zone.
enum StatementDay {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Running day number of "yyyy-MM-dd".
    static func number(_ day: String) -> Int? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    /// Day number plus the elapsed part of the day from "HH:mm:ss".
    static func moment(_ day: String, _ time: String) -> Double? {
        guard let number = number(day) else { return nil }
        let parts = time.split(separator: ":").compactMap { Double($0) } + [0, 0, 0]
        return Double(number) + (parts[0] * 3600 + parts[1] * 60 + parts[2]) / 86_400
    }
}
