import Foundation

/// Everything closed in one calendar year, for the shareable year card.
struct YearSummary: Equatable {
    let year: Int
    let currency: PnLCurrency
    let amount: Double
    /// Result relative to the premium paid, fees included.
    let percent: Double?
    let closingCount: Int
    let quantity: Double
    /// Share of closings with a gain in USD, 0...1. Same definition as `MonthDetail.winRate`.
    let winRate: Double
    let firstDay: String
    let lastDay: String
    /// January to December.
    let monthAmounts: [Double]

    /// Nil when nothing was closed in the year.
    init?(year: Int, trades: [RealizedTrade], currency: PnLCurrency) {
        let closings = trades.filter { PnLRange.year(year).contains(day: $0.closeDay) }
        guard let firstDay = closings.map(\.closeDay).min(), let lastDay = closings.map(\.closeDay).max() else {
            return nil
        }
        self.year = year
        self.currency = currency
        self.amount = closings.reduce(0) { $0 + $1.amount(in: currency) }
        self.percent = closings.percentOfPremium
        self.closingCount = closings.count
        self.quantity = closings.reduce(0) { $0 + $1.quantity }
        self.winRate = closings.winRate
        self.firstDay = firstDay
        self.lastDay = lastDay
        var months = Array(repeating: 0.0, count: 12)
        for trade in closings {
            guard let month = YearMonth(day: trade.closeDay) else { continue }
            months[month.month - 1] += trade.amount(in: currency)
        }
        self.monthAmounts = months
    }
}
