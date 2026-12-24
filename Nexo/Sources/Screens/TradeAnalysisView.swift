import SwiftUI

/// "Auswertung" below the month list: what worked and what did not in the selected range.
struct TradeAnalysisView: View {
    let analysis: TradeAnalysis
    let currency: PnLCurrency

    @State private var showsAllStocks = false

    /// Longer lists start with this many best and worst stocks.
    private static let edgeCount = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                NexoLabel(text: "Auswertung")
                metrics
            }
            VStack(alignment: .leading, spacing: 10) {
                NexoLabel(text: "Calls gegen Puts")
                rows([analysis.calls, analysis.puts].compactMap { $0 })
            }
            stocks
            Text(footnote)
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Metrics

    private var metrics: some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                MetricTile(title: "Trefferquote", value: Self.wholePercent(analysis.all.winRate),
                           note: "\(analysis.all.winCount) von \(analysis.all.positionCount) im Plus")
                MetricTile(title: "Ø Haltedauer", value: analysis.averageHoldingDays.map(Self.duration) ?? "–",
                           note: analysis.positionsWithoutOpening == 0
                               ? "Öffnung bis Schließung" : "\(analysis.positionsWithoutOpening) ohne Öffnung")
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 2) {
                MetricTile(title: "Ø Gewinn", value: analysis.averageWin.map { MonthlyPnLView.money($0, currency) } ?? "–",
                           note: winToLoss, color: MonthlyPnLView.color(analysis.averageWin ?? 0))
                MetricTile(title: "Ø Verlust", value: analysis.averageLoss.map { MonthlyPnLView.money($0, currency) } ?? "–",
                           note: "je Verlustposition", color: MonthlyPnLView.color(analysis.averageLoss ?? 0))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var winToLoss: String {
        guard let win = analysis.averageWin, let loss = analysis.averageLoss, win > 0, loss < 0 else {
            return "je Gewinnposition"
        }
        return "\(MonthlyPnLView.number(win / -loss, digits: 1))× so groß wie Ø Verlust"
    }

    // MARK: - Stocks

    @ViewBuilder
    private var stocks: some View {
        let all = analysis.stocks
        if all.count <= Self.edgeCount * 2 || showsAllStocks {
            section("Aktien, beste zuerst", all)
        } else {
            section("Beste Aktien", Array(all.prefix(Self.edgeCount)))
            section("Schlechteste Aktien", Array(all.suffix(Self.edgeCount).reversed()))
        }
        if all.count > Self.edgeCount * 2 {
            NexoButton(title: showsAllStocks ? "Weniger anzeigen" : "Alle \(all.count) Aktien",
                       icon: showsAllStocks ? "chevron.up" : "chevron.down", variant: .secondary, block: true) {
                showsAllStocks.toggle()
            }
        }
    }

    private func section(_ title: String, _ groups: [TradeAnalysis.Group]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NexoLabel(text: title)
            rows(groups)
        }
    }

    private func rows(_ groups: [TradeAnalysis.Group]) -> some View {
        VStack(spacing: 2) {
            ForEach(groups) { GroupRow(group: $0, currency: currency) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Text

    private var footnote: String {
        var text = "Eine Position umfasst alle Schließungen desselben Kontrakts im Zeitraum, weil IBKR den Euro-Betrag nur je Kontrakt nennt."
        if analysis.positionsWithoutOpening > 0 {
            text += " Positionen ohne importierte Öffnung fehlen in der Haltedauer."
        }
        return text
    }

    static func wholePercent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }

    /// "3,2 Tage", "5 Std." or "12 Min."
    static func duration(_ days: Double) -> String {
        let minutes = Int((days * 1440).rounded())
        if minutes < 60 { return "\(minutes) Min." }
        let hours = Int((days * 24).rounded())
        if hours < 24 { return "\(hours) Std." }
        let text = MonthlyPnLView.number(days, digits: 1)
        return text == "1,0" ? "1 Tag" : "\(text) Tage"
    }
}

// MARK: - Tile

/// A figure with its name above and what it means below. Tiles in one row share their height.
struct MetricTile: View {
    let title: String
    let value: String
    let note: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NexoLabel(text: title, tracking: 0.12)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(NexoFont.space(20, weight: .black))
                .tracking(-0.02 * 20)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(note)
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NexoColor.surfaceCard)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Row

private struct GroupRow: View {
    let group: TradeAnalysis.Group
    let currency: PnLCurrency

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name)
                    .font(NexoFont.space(14, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(group.positionCount == 1 ? "1 Position" : "\(group.positionCount) Positionen") · \(TradeAnalysisView.wholePercent(group.winRate)) im Plus")
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
            Spacer(minLength: 0)
            Text(MonthlyPnLView.money(group.amount, currency))
                .font(NexoFont.mono(16, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(MonthlyPnLView.color(group.amount))
        }
        .lineLimit(1)
        .padding(16)
        .background(NexoColor.surfaceCard)
        .accessibilityElement(children: .combine)
    }
}
