import SwiftUI

struct StockDetailScreen: View {
    let symbol: String
    @EnvironmentObject private var store: WatchlistStore
    @Environment(\.dismiss) private var dismiss

    @State private var metrics: CompanyMetrics.Values?
    @State private var loadError: String?

    private var entry: StockData? { store.data[symbol] }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 24) {
                priceHeader
                todayCard
                fiftyTwoWeekCard
                extraStats
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 40)
        }
        .background(NexoColor.background.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            detailHeader
        }
        .task(id: symbol) { await loadMetrics() }
        .preferredColorScheme(.dark)
    }

    // MARK: - Header

    private var detailHeader: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text("ZURÜCK")
                        .font(NexoFont.space(10, weight: .bold))
                        .tracking(0.2 * 10)
                }
                .foregroundStyle(NexoColor.primaryFixed)
                .padding(.vertical, 8)
                .padding(.trailing, 12)
            }
            .buttonStyle(.plain)
            Spacer()
            Text("NEXO")
                .font(NexoFont.space(16, weight: .black))
                .tracking(-0.04 * 16)
                .foregroundStyle(NexoColor.primaryFixed)
            Spacer()
            Color.clear.frame(width: 64, height: 1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(NexoColor.background.ignoresSafeArea(edges: .top))
    }

    // MARK: - Price header

    private var priceHeader: some View {
        let delta = entry?.quote?.percentChange ?? 0
        let change = entry?.quote?.change ?? 0
        let isUp = delta >= 0
        let tint: Color = isUp ? NexoColor.positive : NexoColor.negative

        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                LogoView(url: entry?.logoURL, fallback: symbol, tone: isUp ? .up : .down, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(symbol)
                        .font(NexoFont.space(22, weight: .black))
                        .tracking(-0.02 * 22)
                        .foregroundStyle(.white)
                    NexoLabel(text: "\(entry?.profile?.exchange ?? "NASDAQ") · \(entry?.displayName ?? symbol)")
                        .lineLimit(1)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(entry?.quote.map { Formatter.usd($0.currentPrice) } ?? "—")
                    .font(NexoFont.space(48, weight: .black))
                    .tracking(-0.03 * 48)
                    .foregroundStyle(.white)
                    .monospacedDigit()

                HStack(spacing: 6) {
                    Image(systemName: isUp ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 14, weight: .bold))
                    Text(signed(change) + " (" + Formatter.percent(delta) + ")")
                        .font(NexoFont.space(15, weight: .bold))
                        .monospacedDigit()
                }
                .foregroundStyle(tint)
            }
        }
    }

    // MARK: - Daily range

    private var todayCard: some View {
        guard let quote = entry?.quote, quote.isValid else {
            return AnyView(skeleton(title: sessionDateLabel(for: nil)))
        }
        return AnyView(
            rangeCard(
                title: sessionDateLabel(for: quote),
                low: quote.dayLow,
                high: quote.dayHigh,
                current: quote.currentPrice,
                lowLabel: "TIEF",
                highLabel: "HOCH",
                extras: [
                    ("ERÖFFNUNG", Formatter.usd(quote.dayOpen)),
                    ("VORTAG",    Formatter.usd(quote.previousClose)),
                ]
            )
        )
    }

    /// Date of the trading session the quote actually covers. On weekends or
    /// holidays this will be the last open session (e.g. Friday), not today.
    private func sessionDateLabel(for quote: FinnhubQuote?) -> String {
        let date: Date
        if let quote, quote.timestamp > 0 {
            date = Date(timeIntervalSince1970: quote.timestamp)
        } else {
            date = Date()
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "d. MMM yyyy"
        return fmt.string(from: date)
    }

    // MARK: - 52 week range

    private var fiftyTwoWeekCard: some View {
        guard let high = metrics?.weekHigh52,
              let low  = metrics?.weekLow52,
              let current = entry?.quote?.currentPrice else {
            if loadError != nil {
                return AnyView(errorBox(text: loadError ?? ""))
            }
            return AnyView(skeleton(title: "52 WOCHEN"))
        }

        return AnyView(
            rangeCard(
                title: "52 WOCHEN",
                low: low,
                high: high,
                current: current,
                lowLabel: metrics?.weekLowDate52.map { "TIEF · \(formatDate($0))" } ?? "TIEF",
                highLabel: metrics?.weekHighDate52.map { "HOCH · \(formatDate($0))" } ?? "HOCH",
                extras: []
            )
        )
    }

    // MARK: - Extras

    @ViewBuilder
    private var extraStats: some View {
        if let m = metrics {
            HStack(spacing: 10) {
                statBlock(label: "KGV (TTM)",
                          value: m.peBasicExclExtraTTM.map { String(format: "%.2f", $0) } ?? "—",
                          tint: .white,
                          style: .standalone)
                statBlock(label: "BETA",
                          value: m.beta.map { String(format: "%.2f", $0) } ?? "—",
                          tint: .white,
                          style: .standalone)
            }
        }
    }

    // MARK: - Reusable

    private func rangeCard(
        title: String,
        low: Double,
        high: Double,
        current: Double,
        lowLabel: String,
        highLabel: String,
        extras: [(String, String)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            NexoLabel(text: title)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(NexoColor.surfaceTop)
                    Capsule()
                        .fill(NexoColor.primaryFixed.opacity(0.8))
                        .frame(width: fillWidth(low: low, high: high, current: current, total: geo.size.width))
                    // Current-position indicator
                    Circle()
                        .fill(NexoColor.primaryFixed)
                        .frame(width: 10, height: 10)
                        .shadow(color: NexoColor.primaryFixed.opacity(0.8), radius: 4)
                        .offset(x: indicatorX(low: low, high: high, current: current, total: geo.size.width) - 5)
                }
            }
            .frame(height: 6)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lowLabel.uppercased())
                        .font(NexoFont.space(9, weight: .bold))
                        .tracking(0.15 * 9)
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                    Text(Formatter.usd(low))
                        .font(NexoFont.space(15, weight: .bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(highLabel.uppercased())
                        .font(NexoFont.space(9, weight: .bold))
                        .tracking(0.15 * 9)
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                    Text(Formatter.usd(high))
                        .font(NexoFont.space(15, weight: .bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
            }

            if !extras.isEmpty {
                HStack(spacing: 10) {
                    ForEach(extras, id: \.0) { extra in
                        statBlock(label: extra.0, value: extra.1, tint: .white)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private enum StatBlockStyle { case nested, standalone }

    private func statBlock(
        label: String,
        value: String,
        tint: Color,
        style: StatBlockStyle = .nested
    ) -> some View {
        VStack(alignment: .center, spacing: 4) {
            NexoLabel(text: label, size: 9, tracking: 0.2)
            Text(value)
                .font(NexoFont.space(15, weight: .bold))
                .foregroundStyle(tint)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .background(
            style == .nested
                ? NexoColor.background.opacity(0.5)
                : NexoColor.surfaceLow
        )
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func skeleton(title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NexoLabel(text: title)
            HStack {
                ProgressView().tint(NexoColor.primaryFixed)
                Text("Lade Daten …")
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func errorBox(text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Fehler", color: NexoColor.negative)
            Text(text)
                .font(NexoFont.manrope(12))
                .foregroundStyle(NexoColor.onSurfaceVariant)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Helpers

    private func fillWidth(low: Double, high: Double, current: Double, total: CGFloat) -> CGFloat {
        guard high > low else { return 0 }
        let ratio = min(max((current - low) / (high - low), 0), 1)
        return total * CGFloat(ratio)
    }

    private func indicatorX(low: Double, high: Double, current: Double, total: CGFloat) -> CGFloat {
        fillWidth(low: low, high: high, current: current, total: total)
    }

    private func signed(_ value: Double) -> String {
        let sign = value > 0 ? "+" : value < 0 ? "" : ""
        let absStr = String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
        return "\(sign)\(absStr)"
    }

    private func formatDate(_ iso: String) -> String {
        // Finnhub returns "YYYY-MM-DD"
        let inFmt = DateFormatter()
        inFmt.dateFormat = "yyyy-MM-dd"
        inFmt.locale = Locale(identifier: "en_US_POSIX")
        guard let d = inFmt.date(from: iso) else { return iso }
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "de_DE")
        outFmt.dateFormat = "d. MMM yyyy"
        return outFmt.string(from: d)
    }

    private func loadMetrics() async {
        loadError = nil
        do {
            let m = try await FinnhubClient.shared.metrics(symbol: symbol)
            metrics = m.metric
        } catch {
            loadError = error.localizedDescription
        }
    }
}
