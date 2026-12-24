import SwiftUI

struct TradesScreen: View {
    @EnvironmentObject private var store: TradesStore

    @AppStorage("nexo_trades_section") private var section: Section = .cards
    @State private var showAdd = false
    @State private var cardTrade: Trade?
    @State private var editTrade: Trade?

    private enum Section: String {
        case cards, months
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 8)
            subtitle.padding(.bottom, 20)
            SegmentedControl(options: [(Section.cards, "Karten"), (.months, "Monate")], selection: $section)
                .padding(.bottom, 20)

            switch section {
            case .months:
                MonthlyPnLView()
            case .cards:
                if store.trades.isEmpty {
                    emptyState
                } else {
                    tradeList.padding(.bottom, 24)
                    addCTA
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .sheet(isPresented: $showAdd) {
            AddTradeSheet().environmentObject(store)
        }
        .sheet(item: $editTrade) { trade in
            AddTradeSheet(editingTrade: trade).environmentObject(store)
        }
        .fullScreenCover(item: $cardTrade) { trade in
            PnLCardSheet(trade: trade)
                .environmentObject(store)
        }
    }

    private var header: some View {
        Text("TRADES")
            .font(NexoFont.space(28, weight: .black))
            .tracking(-0.03 * 28)
            .foregroundStyle(.white)
    }

    private var subtitle: some View {
        Text(section == .cards
             ? "Erfasse abgeschlossene Options-Trades und erzeuge teilbare PnL-Karten."
             : "Deine realisierten Gewinne und Verluste pro Monat aus IBKR-Auszügen.")
            .font(NexoFont.manrope(13))
            .foregroundStyle(NexoColor.onSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var tradeList: some View {
        VStack(spacing: 10) {
            ForEach(store.ordered) { trade in
                Button { cardTrade = trade } label: {
                    TradeRow(trade: trade)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button { cardTrade = trade } label: {
                        Label("Karte ansehen", systemImage: "rectangle.portrait")
                    }
                    Button { editTrade = trade } label: {
                        Label("Bearbeiten", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        withAnimation { store.remove(trade) }
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var addCTA: some View {
        Button { showAdd = true } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle").font(.system(size: 28, weight: .regular))
                Text("TRADE ERFASSEN")
                    .font(NexoFont.space(10, weight: .bold))
                    .tracking(0.2 * 10)
            }
            .foregroundStyle(NexoColor.onSurfaceVariant)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .foregroundStyle(NexoColor.surfaceTop)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait.angled")
                .font(.system(size: 32))
                .foregroundStyle(NexoColor.outlineVariant)
            Text("Noch keine Trades erfasst.")
                .font(NexoFont.manrope(14))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            Text("Trag einen abgeschlossenen Options-Trade ein und du bekommst direkt eine teilbare PnL-Karte.")
                .font(NexoFont.manrope(12))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .multilineTextAlignment(.center)
            addCTA.padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }
}

// MARK: - Row

private struct TradeRow: View {
    let trade: Trade

    var body: some View {
        HStack(spacing: 14) {
            LogoView(url: trade.logoURL, fallback: trade.symbol,
                     tone: trade.isWin ? .up : .down, size: 44)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(trade.symbol)
                        .font(NexoFont.space(16, weight: .black))
                        .tracking(-0.02 * 16)
                        .foregroundStyle(.white)
                    PillText(text: trade.right.label, tone: trade.right == .call ? .up : .down, outline: true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(trade.contractLabel) · \(closeDateString)")
                    Text("\(trade.contracts) Kontrakt\(trade.contracts == 1 ? "" : "e")")
                }
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(signedMoney(trade.pnlAbsolute))
                    .font(NexoFont.mono(16, weight: .bold))
                    .foregroundStyle(trade.isWin ? NexoColor.positive : NexoColor.negative)
                DeltaChip(value: trade.pnlPercent)
            }
        }
        .padding(16)
        .background(NexoColor.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var closeDateString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMM"
        return f.string(from: trade.closeDate)
    }

    private func signedMoney(_ v: Double) -> String {
        (v >= 0 ? "+" : "−") + Formatter.usd(abs(v))
    }
}
