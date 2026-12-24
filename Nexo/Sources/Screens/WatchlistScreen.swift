import SwiftUI

struct WatchlistScreen: View {
    @EnvironmentObject private var store: WatchlistStore
    var onAdd: () -> Void = {}

    @State private var indices: [IndexItem] = [
        .init(symbol: "SPY", name: "S&P 500"),
        .init(symbol: "QQQ", name: "NASDAQ 100"),
    ]

    @State private var isEditing = false
    @State private var selection: Set<String> = []
    @State private var detailSymbol: DetailTarget?

    private struct DetailTarget: Identifiable, Equatable {
        let symbol: String
        var id: String { symbol }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            statusAndSearch.padding(.bottom, 32)
            indexBento.padding(.bottom, 40)
            watchlistHeader.padding(.bottom, 24)
            stockList.padding(.bottom, 24)
            addAssetCTA
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .task { await loadIndices() }
        .sheet(item: $detailSymbol) { target in
            StockDetailScreen(symbol: target.symbol)
                .environmentObject(store)
        }
    }

    // MARK: - Status & search

    private var statusAndSearch: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                HStack(spacing: 8) {
                    let dot = isMarketOpen ? NexoColor.primaryFixed : NexoColor.negative
                    Circle()
                        .fill(dot)
                        .frame(width: 8, height: 8)
                        .shadow(color: dot, radius: 4)
                    NexoLabel(text: marketStatusLabel)
                }
                Spacer()
                NexoLabel(text: todayLabel)
            }

            Button(action: onAdd) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(NexoColor.onSurfaceMuted)
                    Text("Aktie suchen...")
                        .font(NexoFont.manrope(14))
                        .foregroundStyle(NexoColor.onSurfaceMuted)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var isMarketOpen: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let now = Date()
        let components = cal.dateComponents([.weekday, .hour, .minute], from: now)
        let isWeekend = components.weekday == 1 || components.weekday == 7
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let open  = 9 * 60 + 30
        let close = 16 * 60
        return !isWeekend && minutes >= open && minutes < close
    }

    private var marketStatusLabel: String {
        "Börse: \(isMarketOpen ? "Regulär" : "Geschlossen")"
    }

    private var todayLabel: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "d. MMM yyyy"
        return fmt.string(from: Date())
    }

    // MARK: - Index bento

    struct IndexItem: Identifiable, Equatable {
        let symbol: String
        let name: String
        var quote: FinnhubQuote?
        var id: String { symbol }
    }

    private var indexBento: some View {
        HStack(spacing: 12) {
            ForEach(indices) { item in
                indexCard(item)
            }
        }
    }

    private func indexCard(_ item: IndexItem) -> some View {
        let isUp = (item.quote?.percentChange ?? 0) >= 0
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(isUp ? NexoColor.positive : NexoColor.negative)
                .frame(width: 2)
            VStack(alignment: .leading, spacing: 4) {
                NexoLabel(text: item.name, size: 9, tracking: 0.10)
                Text(item.quote.map { Formatter.usd($0.currentPrice) } ?? "—")
                    .font(NexoFont.mono(20, weight: .bold))
                    .foregroundStyle(.white)
                Text(item.quote.map { Formatter.percent($0.percentChange) } ?? "—")
                    .font(NexoFont.mono(12, weight: .bold))
                    .foregroundStyle(isUp ? NexoColor.positive : NexoColor.negative)
            }
            .padding(16)
            .padding(.leading, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func loadIndices() async {
        await withTaskGroup(of: (String, FinnhubQuote?).self) { group in
            for item in indices {
                group.addTask {
                    let q = try? await FinnhubClient.shared.quote(symbol: item.symbol)
                    return (item.symbol, q)
                }
            }
            for await (symbol, quote) in group {
                if let idx = indices.firstIndex(where: { $0.symbol == symbol }) {
                    indices[idx].quote = quote
                }
            }
        }
    }

    // MARK: - Watchlist header + list

    private var watchlistHeader: some View {
        HStack(alignment: .lastTextBaseline) {
            Text("WATCHLIST")
                .font(NexoFont.space(28, weight: .black))
                .tracking(-0.03 * 28)
                .foregroundStyle(.white)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                sortMenu
                editButton
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sortierung", selection: Binding(
                get: { store.sortMode },
                set: { store.sortMode = $0 }
            )) {
                ForEach(WatchlistSortMode.allCases.filter { $0 != .manual }) { mode in
                    Label(mode.label, systemImage: mode.icon)
                        .tag(mode)
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 4 }
        }
    }

    private var editButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                isEditing.toggle()
                if !isEditing { selection.removeAll() }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(isEditing ? "FERTIG" : "BEARBEITEN")
                    .font(NexoFont.space(10, weight: .bold))
                    .tracking(0.2 * 10)
                if !isEditing {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .bold))
                }
            }
            .foregroundStyle(NexoColor.primaryFixed)
        }
        .buttonStyle(.plain)
    }

    private var stockList: some View {
        VStack(spacing: 10) {
            ForEach(store.orderedSymbols, id: \.self) { symbol in
                if let entry = store.data[symbol] {
                    StockRow(
                        entry: entry,
                        editing: isEditing,
                        selected: selection.contains(symbol),
                        onToggleSelect: {
                            if selection.contains(symbol) {
                                selection.remove(symbol)
                            } else {
                                selection.insert(symbol)
                            }
                        },
                        onRemove: { withAnimation { store.remove(symbol) } },
                        onTap: { detailSymbol = DetailTarget(symbol: symbol) }
                    )
                }
            }

            if isEditing {
                bulkDeleteBar
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    private var bulkDeleteBar: some View {
        Button {
            guard !selection.isEmpty else { return }
            withAnimation {
                store.remove(symbols: selection)
                selection.removeAll()
                isEditing = false
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .bold))
                Text(selection.isEmpty
                     ? "AUSWAHL LÖSCHEN"
                     : "\(selection.count) LÖSCHEN")
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.2 * 11)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(selection.isEmpty ? NexoColor.surfaceTop : NexoColor.negative)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(selection.isEmpty)
        .padding(.top, 4)
    }

    private var addAssetCTA: some View {
        Button(action: onAdd) {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 28, weight: .regular))
                Text("ASSET HINZUFÜGEN")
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
}

// MARK: - Stock row

private struct StockRow: View {
    let entry: StockData
    var editing: Bool = false
    var selected: Bool = false
    var onToggleSelect: () -> Void = {}
    let onRemove: () -> Void
    var onTap: () -> Void = {}

    private var delta: Double { entry.quote?.percentChange ?? 0 }
    private var isUp: Bool { delta >= 0 }
    private var tone: PillTone { isUp ? .up : .down }

    var body: some View {
        if editing {
            editingRow
        } else {
            swipeRow
        }
    }

    private var editingRow: some View {
        Button(action: onToggleSelect) {
            HStack(spacing: 12) {
                checkbox
                rowContent
            }
        }
        .buttonStyle(.plain)
    }

    private var checkbox: some View {
        ZStack {
            Circle()
                .stroke(
                    selected ? NexoColor.primaryFixed : NexoColor.outlineVariant,
                    lineWidth: 1.5
                )
                .frame(width: 22, height: 22)
            if selected {
                Circle()
                    .fill(NexoColor.primaryFixed)
                    .frame(width: 14, height: 14)
            }
        }
    }

    private var swipeRow: some View {
        rowContent
            .contextMenu {
                Button(role: .destructive) {
                    withAnimation { onRemove() }
                } label: {
                    Label("Löschen", systemImage: "trash")
                }
                Button {
                    onTap()
                } label: {
                    Label("Details anzeigen", systemImage: "info.circle")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onTap() }
    }

    @ViewBuilder
    private func extendedHoursLabel(_ extended: ExtendedQuote?) -> some View {
        if let extended,
           let label = extended.marketState.label,
           let priced = extended.extendedPrice {
            HStack(spacing: 5) {
                Text(label.uppercased())
                    .font(NexoFont.space(9, weight: .bold))
                    .tracking(0.15 * 9)
                    .foregroundStyle(NexoColor.onSurfaceMuted)
                Text(Formatter.usd(priced.price))
                    .font(NexoFont.mono(10, weight: .bold))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                Text(Formatter.percent(priced.changePercent))
                    .font(NexoFont.mono(9, weight: .bold))
                    .foregroundStyle(priced.changePercent >= 0 ? NexoColor.positive : NexoColor.negative)
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 14) {
            LogoView(url: entry.logoURL, fallback: entry.symbol, tone: tone)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.symbol)
                    .font(NexoFont.space(17, weight: .black))
                    .tracking(-0.02 * 17)
                    .foregroundStyle(.white)
                NexoLabel(text: entry.displayName, size: 10, tracking: 0.15)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if let q = entry.quote, q.isValid {
                    Text(Formatter.usd(q.currentPrice))
                        .font(NexoFont.mono(17, weight: .bold))
                        .foregroundStyle(.white)
                    DeltaChip(value: q.percentChange)
                    extendedHoursLabel(entry.extendedQuote)
                } else {
                    Text("—")
                        .font(NexoFont.mono(17, weight: .bold))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                }
            }
        }
        .padding(16)
        .background(NexoColor.surfaceCard)
        .overlay(
            editing && selected
                ? RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(NexoColor.primaryFixed, lineWidth: 1)
                : nil
        )
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

// MARK: - Logo

struct LogoView: View {
    let url: URL?
    let fallback: String
    var tone: PillTone = .neutral
    var size: CGFloat = 44

    /// Finnhub returns empty profiles for ETFs and many ADRs. As a secondary source
    /// we fall through to financialmodelingprep's free logo URL, which serves
    /// 240×240 PNGs for ETFs (XLE, GLD, USO, BNO, OIH, …) and stocks alike.
    private var effectiveURL: URL? {
        if let url { return url }
        let upper = fallback.uppercased()
        return URL(string: "https://financialmodelingprep.com/image-stock/\(upper).png")
    }

    var body: some View {
        CachedRemoteImage(url: effectiveURL, pointSize: size) {
            placeholder
        }
        .frame(width: size, height: size)
        .background(NexoColor.surfaceTop)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }

    private var placeholder: some View {
        TickerTile(ticker: fallback, tone: tone, size: size)
    }
}

// MARK: - Formatter

enum Formatter {
    static func usd(_ value: Double) -> String { "$\(decimal(value))" }

    static func eur(_ value: Double) -> String { "\(decimal(value)) €" }

    private static func decimal(_ value: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func percent(_ value: Double) -> String {
        let sign = value > 0 ? "+" : ""
        let raw = String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
        return "\(sign)\(raw)%"
    }
}
