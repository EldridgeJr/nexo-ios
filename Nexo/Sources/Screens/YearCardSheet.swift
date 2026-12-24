import SwiftUI

/// Shareable P&L card of a whole calendar year.
struct YearCardSheet: View {
    let year: Int

    @EnvironmentObject private var store: RealizedPnLStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("nexo_pnl_currency") private var currency: PnLCurrency = .eur
    @AppStorage(PnLCardData.hidesAmountsKey) private var hidesAmounts = false

    private let backgrounds = MonthCardStore()

    var body: some View {
        let id = "\(year)"
        NavigationStack {
            Group {
                if let summary = YearSummary(year: year, trades: store.trades, currency: currency) {
                    PnLCardEditor(
                        data: PnLCardData(year: summary, hidesAmounts: hidesAmounts),
                        background: backgrounds.background(for: id),
                        onPhoto: { backgrounds.setPhoto($0, for: id) },
                        onStyle: { backgrounds.setStyle(inColor: $0, grain: $1, for: id) }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle(Text(verbatim: "Jahr \(year)"))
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
}
