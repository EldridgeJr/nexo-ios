import Foundation

/// Money paid into (positive) or out of (negative) the account.
struct CashFlow: Codable, Equatable {
    /// "yyyy-MM-dd"
    let day: String
    let amountEUR: Double
}

/// Account value at both ends of one imported statement, in the EUR base currency.
struct AccountPeriod: Codable, Equatable {
    let startDay: String
    let endDay: String
    /// Before the first day.
    let startValue: Double
    /// After the last day.
    let endValue: Double
}

/// Result of one month relative to the money in the account.
///
/// Deposits and withdrawals count for the share of days the money was there (Modified Dietz).
/// Always in EUR, because statements report the account value in the base currency only.
struct AccountReturn: Equatable {
    /// Average capital of the month.
    let capital: Double
    let percent: Double
    /// True when no statement starts or ends at the beginning of the month. The value is then
    /// carried forward from the last known one by deposits and realized results, and aligned
    /// with the next known one. It lacks open positions.
    let isEstimated: Bool

    /// Nil when nothing was closed, or the account value for the month was not imported.
    init?(
        month: YearMonth, trades: [RealizedTrade], openings: [OptionOpening], periods: [AccountPeriod], flows: [CashFlow]
    ) {
        let closings = trades.filter { YearMonth(day: $0.closeDay) == month }
        let reportDays = closings.compactMap { StatementDay.number($0.reportDay) }
        guard !closings.isEmpty, let monthStart = StatementDay.number(month.firstDay),
              let nextMonthStart = StatementDay.number(month.next.firstDay),
              let covered = Self.coveredRanges(periods).first(where: { range in reportDays.allSatisfy(range.contains) }),
              covered.lowerBound < nextMonthStart, covered.upperBound >= monthStart
        else { return nil }

        var start = max(monthStart, covered.lowerBound)
        let end = min(nextMonthStart - 1, covered.upperBound)

        // Closest known account values around the start; a later import wins for the same day.
        var known: (day: Int, value: Double)?
        var next: (day: Int, value: Double)?
        for period in periods {
            guard let first = StatementDay.number(period.startDay), let last = StatementDay.number(period.endDay) else { continue }
            for candidate in [(day: first, value: period.startValue), (day: last + 1, value: period.endValue)]
            where candidate.day >= covered.lowerBound && candidate.day <= covered.upperBound + 1 {
                if candidate.day <= start, candidate.day >= known?.day ?? .min { known = candidate }
                if candidate.day > start, candidate.day <= next?.day ?? .max { next = candidate }
            }
        }
        guard let known else { return nil }

        let flows = flows.compactMap { flow in StatementDay.number(flow.day).map { (day: $0, amount: flow.amountEUR) } }
        let results = trades.compactMap { trade in StatementDay.number(trade.reportDay).map { (day: $0, amount: trade.amountEUR) } }
        func value(before day: Int) -> Double {
            (flows + results).filter { (known.day..<day).contains($0.day) }.reduce(known.value) { $0 + $1.amount }
        }
        var startValue = value(before: start)
        // Interest, fees and currency effects are missing so far. The next known value reveals their
        // sum; it is spread by the size of the results, as these costs come with trading.
        if start > known.day, let next, !Self.hasOpenPositions(on: next.day, trades: trades, openings: openings) {
            let sizes = results.filter { (known.day..<next.day).contains($0.day) }
            let total = sizes.reduce(0) { $0 + abs($1.amount) }
            let before = sizes.filter { $0.day < start }.reduce(0) { $0 + abs($1.amount) }
            if total > 0 { startValue += (next.value - value(before: next.day)) * before / total }
        }

        let isEstimated = start > known.day
        let monthFlows = flows.filter { (start...end).contains($0.day) }
        // An empty account starts with its first deposit, otherwise a late one would inflate the result.
        if startValue < 0.01, let first = monthFlows.filter({ $0.amount > 0 }).map(\.day).min() { start = first }
        let days = Double(end - start + 1)
        let capital = monthFlows.reduce(startValue) { $0 + $1.amount * Double(end - max($1.day, start) + 1) / days }
        guard capital >= 0.01 else { return nil }

        self.capital = capital
        self.percent = closings.reduce(0) { $0 + $1.amountEUR } / capital * 100
        self.isEstimated = isEstimated
    }

    /// Open positions are part of the account value but not of the realized results, so the two cannot be compared.
    private static func hasOpenPositions(on day: Int, trades: [RealizedTrade], openings: [OptionOpening]) -> Bool {
        var quantities: [String: Double] = [:]
        for opening in openings where StatementDay.number(opening.reportDay) ?? .max < day {
            quantities[opening.symbol, default: 0] += opening.quantity
        }
        for trade in trades where StatementDay.number(trade.reportDay) ?? .max < day {
            quantities[trade.symbol, default: 0] -= trade.quantity
        }
        return quantities.values.contains { $0 > 0 }
    }

    /// Day ranges without a gap between statements.
    private static func coveredRanges(_ periods: [AccountPeriod]) -> [ClosedRange<Int>] {
        periods
            .compactMap { period -> ClosedRange<Int>? in
                guard let start = StatementDay.number(period.startDay), let end = StatementDay.number(period.endDay),
                      start <= end else { return nil }
                return start...end
            }
            .sorted { $0.lowerBound < $1.lowerBound }
            .reduce(into: []) { ranges, range in
                if let last = ranges.last, range.lowerBound <= last.upperBound + 1 {
                    ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
                } else {
                    ranges.append(range)
                }
            }
    }
}
