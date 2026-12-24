import Charts
import SwiftUI
import UniformTypeIdentifiers

/// "Monate" in the trades tab: realized option P&L per month, from imported IBKR statements only.
struct MonthlyPnLView: View {
    @EnvironmentObject private var store: RealizedPnLStore

    @AppStorage("nexo_pnl_currency") private var currency: PnLCurrency = .eur
    /// Selected year; 0 = active period.
    @AppStorage("nexo_pnl_year") private var storedYear = 0
    @State private var showImporter = false
    @State private var selectedMonth: YearMonth?
    @State private var cardYear: CardYear?
    @State private var importNotice: String?
    @State private var importError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.trades.isEmpty {
                emptyState
            } else {
                overview
            }
            if let importNotice {
                Text(importNotice)
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 24)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            handleImport(result)
        }
        .fullScreenCover(item: $selectedMonth) { month in
            MonthDetailSheet(month: month).environmentObject(store)
        }
        .fullScreenCover(item: $cardYear) { year in
            YearCardSheet(year: year.id).environmentObject(store)
        }
        .alert("Import fehlgeschlagen", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    // MARK: - Overview

    private var overview: some View {
        let years = MonthlyPnL.years(in: store.trades)
        // A stored year can disappear after a re-import.
        let range: PnLRange = years.contains(storedYear) ? .year(storedYear) : .active
        let pnl = MonthlyPnL(trades: store.trades, range: range, currency: currency)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                rangeMenu(years: years, range: range)
                Spacer(minLength: 0)
                SegmentedControl(
                    options: PnLCurrency.allCases.map { ($0, $0.label) },
                    selection: $currency
                )
                .frame(width: 128)
            }

            totalCard(pnl, range: range).padding(.top, 12)
            if let year = cardYear(for: range, years: years) {
                NexoButton(title: "Jahreskarte \(year)", icon: "rectangle.portrait", block: true) {
                    cardYear = CardYear(id: year)
                }
                .padding(.top, 12)
            }
            monthList(pnl).padding(.top, 24)
            if let analysis = TradeAnalysis(trades: store.trades, openings: store.openings,
                                            range: range, currency: currency) {
                TradeAnalysisView(analysis: analysis, currency: currency)
                    .id(range)
                    .padding(.top, 24)
            }

            NexoButton(title: store.isImporting ? "Wird importiert …" : "Auszug importieren",
                       icon: "square.and.arrow.down", variant: .secondary, block: true) { showImporter = true }
                .disabled(store.isImporting)
                .padding(.top, 24)
            Text("Nur importierte Optionen aus IBKR, Gebühren enthalten. Manuell erfasste Trades zählen hier nicht mit.")
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    private struct CardYear: Identifiable {
        let id: Int
    }

    /// The selected year, or the newest one while the active period is shown.
    private func cardYear(for range: PnLRange, years: [Int]) -> Int? {
        if case .year(let year) = range { return year }
        return years.first
    }

    private func rangeMenu(years: [Int], range: PnLRange) -> some View {
        Menu {
            Picker("Zeitraum", selection: Binding(
                get: { if case .year(let year) = range { return year } else { return 0 } },
                set: { storedYear = $0 }
            )) {
                Text("Aktiver Zeitraum").tag(0)
                ForEach(years, id: \.self) { year in
                    Text(verbatim: "\(year)").tag(year)
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(title(for: range).uppercased())
                    .font(NexoFont.space(10, weight: .bold))
                    .tracking(0.12 * 10)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(NexoColor.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .accessibilityLabel(Text(verbatim: "Zeitraum: \(title(for: range))"))
    }

    private func title(for range: PnLRange) -> String {
        switch range {
        case .active:         return "Aktiver Zeitraum"
        case .year(let year): return "Jahr \(year)"
        }
    }

    // MARK: - Total + chart

    private func totalCard(_ pnl: MonthlyPnL, range: PnLRange) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            NexoLabel(text: "Realisiert gesamt")
            Text(Self.money(pnl.total, currency))
                .font(NexoFont.space(32, weight: .black))
                .tracking(-0.03 * 32)
                .monospacedDigit()
                .foregroundStyle(Self.color(pnl.total))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(period(of: pnl)) · \(Self.closings(pnl.tradeCount))")
                .font(NexoFont.manrope(12))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            MonthlyPnLChart(pnl: pnl, currency: currency) { selectedMonth = $0 }
                .padding(.top, 20)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func period(of pnl: MonthlyPnL) -> String {
        guard let first = pnl.entries.first?.month, let last = pnl.entries.last?.month else { return "" }
        if first == last { return "\(first.name) \(first.year)" }
        return first.year == last.year
            ? "\(first.name) – \(last.name) \(last.year)"
            : "\(first.name) \(first.year) – \(last.name) \(last.year)"
    }

    // MARK: - Month list

    private func monthList(_ pnl: MonthlyPnL) -> some View {
        let returns = Dictionary(uniqueKeysWithValues: pnl.entries.map { ($0.month, store.accountReturn(for: $0.month)) })
        let isReturnMissing = pnl.entries.contains { $0.tradeCount > 0 && returns[$0.month] == .some(nil) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NexoLabel(text: "Monat")
                Spacer()
                NexoLabel(text: "Betrag / Stand")
            }
            VStack(spacing: 2) {
                ForEach(pnl.entries) { entry in
                    Button { selectedMonth = entry.month } label: {
                        MonthRow(entry: entry, accountReturn: returns[entry.month] ?? nil, currency: currency)
                    }
                    .buttonStyle(.plain)
                    .disabled(entry.tradeCount == 0)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            if isReturnMissing {
                Text("Für die Rendite aufs Konto fehlt bei einigen Monaten der Kontowert. Importiere den Auszug dafür noch einmal.")
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.neutral)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 32))
                .foregroundStyle(NexoColor.outlineVariant)
            Text("Noch kein Auszug importiert.")
                .font(NexoFont.manrope(14))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            Text("Exportiere bei IBKR ein Activity Statement als CSV (Englisch, Basiswährung EUR) und importiere es hier.")
                .font(NexoFont.manrope(12))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .multilineTextAlignment(.center)
            NexoButton(title: store.isImporting ? "Wird importiert …" : "Auszug importieren",
                       icon: "square.and.arrow.down", block: true) { showImporter = true }
                .disabled(store.isImporting)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    // MARK: - Import

    private func handleImport(_ result: Result<URL, Error>) {
        importNotice = nil
        Task {
            do {
                let statement = try await store.importStatement(from: result.get())
                importNotice = Self.notice(for: statement)
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private static func notice(for statement: IBKRStatement) -> String {
        var text = "\(closings(statement.trades.count)) importiert "
            + "(\(germanDay(statement.startDay)) – \(germanDay(statement.endDay)))."
        if statement.skippedNonUSD > 0 {
            text += " \(closings(statement.skippedNonUSD)) nicht in USD und deshalb ausgelassen."
        }
        if statement.account == nil {
            text += " Kontowert oder Einzahlungen fehlen im Auszug oder passen nicht zusammen, deshalb gibt es dafür keine Rendite aufs Konto."
        }
        return text
    }

    /// "2026-03-05" → "05.03.2026"
    private static func germanDay(_ day: String) -> String {
        day.split(separator: "-").reversed().joined(separator: ".")
    }

    // MARK: - Formatting

    static func closings(_ count: Int) -> String {
        count == 1 ? "1 Schließung" : "\(count) Schließungen"
    }

    static func money(_ value: Double, _ currency: PnLCurrency) -> String {
        let cents = (value * 100).rounded() / 100
        let sign = cents > 0 ? "+" : cents < 0 ? "−" : ""
        return sign + (currency == .eur ? Formatter.eur(abs(cents)) : Formatter.usd(abs(cents)))
    }

    /// "+12,3 %"
    static func percent(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        return (tenths > 0 ? "+" : tenths < 0 ? "−" : "") + number(abs(tenths), digits: 1) + " %"
    }

    static func wholeEuro(_ value: Double) -> String { number(value, digits: 0) + " €" }

    static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "de_DE")))
    }

    static func color(_ value: Double) -> Color {
        let cents = (value * 100).rounded()
        return cents > 0 ? NexoColor.positive : cents < 0 ? NexoColor.negative : NexoColor.onSurfaceVariant
    }
}

// MARK: - Chart

private struct MonthlyPnLChart: View {
    let pnl: MonthlyPnL
    let currency: PnLCurrency
    let onSelect: (YearMonth) -> Void

    var body: some View {
        Chart {
            ForEach(pnl.entries) { entry in
                BarMark(
                    x: .value("Monat", entry.id),
                    y: .value("Betrag", entry.amount),
                    width: .ratio(0.6)
                )
                .cornerRadius(2)
                .foregroundStyle(MonthlyPnLView.color(entry.amount))
                .accessibilityLabel(Text(verbatim: "\(entry.month.name) \(entry.month.year)"))
                .accessibilityValue(MonthlyPnLView.money(entry.amount, currency))
            }
            RuleMark(y: .value("Null", 0))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .foregroundStyle(NexoColor.outline)
                .accessibilityHidden(true)
        }
        .chartXScale(domain: pnl.axisMonths.map(\.id))
        .chartXAxis {
            AxisMarks(values: labeledMonths.map(\.id)) { value in
                AxisValueLabel {
                    if let id = value.as(String.self), let month = YearMonth(day: id) {
                        Text(label(for: month))
                            .font(NexoFont.space(9, weight: .bold))
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(NexoColor.outlineVariant)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .number.locale(Locale(identifier: "de_DE")))
                            .font(NexoFont.space(9, weight: .medium))
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plot = proxy.plotFrame,
                              let id: String = proxy.value(atX: location.x - geo[plot].minX),
                              let entry = pnl.entries.first(where: { $0.id == id }), entry.tradeCount > 0
                        else { return }
                        onSelect(entry.month)
                    }
            }
            .accessibilityHidden(true)
        }
        .frame(height: 200)
    }

    /// At most twelve labels, however long the active period is.
    private var labeledMonths: [YearMonth] {
        let step = max(1, Int((Double(pnl.axisMonths.count) / (spansYears ? 6 : 12)).rounded(.up)))
        return pnl.axisMonths.enumerated().filter { $0.offset % step == 0 }.map(\.element)
    }

    private var spansYears: Bool {
        pnl.axisMonths.first?.year != pnl.axisMonths.last?.year
    }

    private func label(for month: YearMonth) -> String {
        spansYears ? "\(month.shortName) \(String(format: "%02d", month.year % 100))" : month.shortName
    }
}

// MARK: - Row

private struct MonthRow: View {
    let entry: MonthlyPnL.Entry
    let accountReturn: AccountReturn?
    let currency: PnLCurrency

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "\(entry.month.name) \(entry.month.year)")
                    .font(NexoFont.space(14, weight: .bold))
                    .foregroundStyle(.white)
                Text(entry.tradeCount == 0 ? "Keine Schließungen" : MonthlyPnLView.closings(entry.tradeCount))
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                if let accountReturn {
                    Text("\(MonthlyPnLView.percent(accountReturn.percent)) aufs Konto")
                        .font(NexoFont.manrope(11))
                        .foregroundStyle(MonthlyPnLView.color(accountReturn.percent))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                Text(MonthlyPnLView.money(entry.amount, currency))
                    .font(NexoFont.mono(16, weight: .bold))
                    .foregroundStyle(MonthlyPnLView.color(entry.amount))
                Text("Stand \(MonthlyPnLView.money(entry.running, currency))")
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
            .monospacedDigit()
            .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .opacity(entry.tradeCount == 0 ? 0 : 1)
        }
        .padding(16)
        .background(NexoColor.surfaceCard)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
