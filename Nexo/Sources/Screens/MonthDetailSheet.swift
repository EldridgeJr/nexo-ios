import SwiftUI

/// One month of the overview: shareable P&L card and the trades behind it.
struct MonthDetailSheet: View {
    let month: YearMonth

    @EnvironmentObject private var store: RealizedPnLStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("nexo_pnl_currency") private var currency: PnLCurrency = .eur
    @AppStorage(PnLCardData.hidesAmountsKey) private var hidesAmounts = false
    @State private var section: Section = .card

    private enum Section { case card, trades }
    private let backgrounds = MonthCardStore()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SegmentedControl(options: [(Section.card, "Karte"), (.trades, "Trades")], selection: $section)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                if let detail = MonthDetail(month: month, trades: store.trades,
                                            openings: store.openings, currency: currency) {
                    switch section {
                    case .card:
                        PnLCardEditor(
                            data: PnLCardData(month: detail, hidesAmounts: hidesAmounts),
                            background: backgrounds.background(for: month.id),
                            onPhoto: { backgrounds.setPhoto($0, for: month.id) },
                            onStyle: { backgrounds.setStyle(inColor: $0, grain: $1, for: month.id) }
                        )
                    case .trades:
                        tradeList(detail)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle(Text(verbatim: "\(month.name) \(month.year)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                        .foregroundStyle(NexoColor.primaryFixed)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func tradeList(_ detail: MonthDetail) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(MonthlyPnLView.money(detail.amount, currency))
                        .font(NexoFont.space(28, weight: .black))
                        .tracking(-0.03 * 28)
                        .monospacedDigit()
                        .foregroundStyle(MonthlyPnLView.color(detail.amount))
                    Text("\(MonthlyPnLView.closings(detail.closingCount)) · \(Int((detail.winRate * 100).rounded())) % im Plus")
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                }

                returns(detail)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                if !detail.hasDetails {
                    Text("Öffnungen und Kurse fehlen noch. Importiere den Auszug einmal neu, dann erscheinen sie hier.")
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.neutral)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 6)
                }

                ForEach(detail.contracts) { contract in
                    ContractCard(contract: contract, currency: currency)
                }

                Text("Kurse und Einzelergebnisse in USD, Uhrzeiten wie im IBKR-Auszug (New York). Den Euro-Betrag nennt IBKR nur je Kontrakt.")
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            .padding(20)
        }
    }
}

// MARK: - Returns

extension MonthDetailSheet {
    /// The two percentages side by side, each with what it is measured against.
    private func returns(_ detail: MonthDetail) -> some View {
        let account = store.accountReturn(for: month)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 2) {
                MetricTile(title: "Rendite auf Prämien", value: detail.percent.map(MonthlyPnLView.percent) ?? "–",
                           note: "Ergebnis geteilt durch die bezahlten Prämien",
                           color: detail.percent.map(MonthlyPnLView.color) ?? NexoColor.onSurfaceVariant)
                MetricTile(title: "Rendite aufs Konto", value: account.map { MonthlyPnLView.percent($0.percent) } ?? "–",
                           note: account.map { "Ergebnis geteilt durch \($0.isEstimated ? "rund " : "")\(MonthlyPnLView.wholeEuro($0.capital)) Kapital" }
                               ?? "Kontowert noch nicht importiert",
                           color: account.map { MonthlyPnLView.color($0.percent) } ?? NexoColor.onSurfaceVariant)
            }
            .fixedSize(horizontal: false, vertical: true)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            Text(explanation(account))
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func explanation(_ account: AccountReturn?) -> String {
        guard let account else {
            return "Für die Rendite aufs Konto fehlt der Kontowert dieses Monats. Importiere den IBKR-Auszug dafür noch einmal."
        }
        let text = "Rendite aufs Konto in Euro. Ein- und Auszahlungen zählen anteilig für die Tage, an denen das Geld da war."
        return account.isEstimated
            ? text + " Den Kontowert zum Monatsanfang nennt der Auszug nicht. Er ist aus den bekannten Kontowerten, Einzahlungen und realisierten Ergebnissen berechnet, ohne offene Positionen."
            : text
    }
}

// MARK: - Contract

private struct ContractCard: View {
    let contract: MonthDetail.Contract
    let currency: PnLCurrency

    private var option: OptionContract? { OptionContract(symbol: contract.symbol) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                LogoView(url: nil, fallback: option?.ticker ?? contract.symbol,
                         tone: contract.amount >= 0 ? .up : .down, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(option?.ticker ?? contract.symbol)
                            .font(NexoFont.space(16, weight: .black))
                            .tracking(-0.02 * 16)
                            .foregroundStyle(.white)
                        if let option {
                            PillText(text: option.right.label, tone: option.right == .call ? .up : .down, outline: true)
                        }
                    }
                    Text(subtitle)
                        .font(NexoFont.manrope(11))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                        .minimumScaleFactor(0.8)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(MonthlyPnLView.money(contract.amount, currency))
                        .font(NexoFont.mono(16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(MonthlyPnLView.color(contract.amount))
                    if let percent = contract.percent { DeltaChip(value: percent) }
                }
                .fixedSize()
            }

            VStack(spacing: 8) {
                if contract.isOpeningMissing {
                    Text("Öffnung nicht in den importierten Daten")
                        .font(NexoFont.manrope(11))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(contract.legs.enumerated()), id: \.offset) { _, leg in
                    LegRow(leg: leg)
                }
            }
            .padding(.top, 12)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }
        }
        .padding(16)
        .background(NexoColor.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var subtitle: String {
        let count = "\(LegRow.count(contract.quantity)) Kontrakt\(contract.quantity == 1 ? "" : "e")"
        return option.map { "\($0.label) · \(count)" } ?? count
    }
}

private struct LegRow: View {
    let leg: MonthDetail.Leg

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.isOpening ? "Geöffnet" : "Geschlossen")
                    .font(NexoFont.manrope(12, weight: .bold))
                    .foregroundStyle(.white)
                Text(dateLabel)
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(leg.price.map { "\(Self.count(leg.quantity)) × \(Formatter.usd($0))" } ?? "\(Self.count(leg.quantity)) ×")
                    .font(NexoFont.manrope(12, weight: .bold))
                    .foregroundStyle(.white)
                if let amount = leg.amountUSD {
                    Text(MonthlyPnLView.money(amount, .usd))
                        .font(NexoFont.manrope(11))
                        .foregroundStyle(MonthlyPnLView.color(amount))
                }
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// "2026-04-07", "10:12:33" → "07.04.2026, 10:12"
    private var dateLabel: String {
        let day = leg.day.split(separator: "-").reversed().joined(separator: ".")
        return leg.time.isEmpty ? day : "\(day), \(leg.time.prefix(5))"
    }

    static func count(_ quantity: Double) -> String {
        quantity == quantity.rounded() ? "\(Int(quantity))" : "\(quantity)"
    }
}
