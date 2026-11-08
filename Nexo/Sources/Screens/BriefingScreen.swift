import SwiftUI

struct BriefingScreen: View {
    @EnvironmentObject private var store: WatchlistStore
    @EnvironmentObject private var briefing: BriefingStore
    @EnvironmentObject private var companyProfiles: CompanyProfileStore
    @AppStorage("nexo_user_name") private var userName: String = ""
    @State private var showCalendar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            greeting.padding(.bottom, 40)
            VStack(spacing: 16) {
                if store.symbols.isEmpty {
                    emptyState
                } else {
                    analysisBar
                    ForEach(store.symbols, id: \.self) { symbol in
                        if let entry = store.data[symbol] {
                            briefingCard(
                                entry: entry,
                                rating: briefing.ratings[symbol],
                                summary: briefing.stockSummaries[symbol]
                            )
                        }
                    }
                }
                heuteImBlick
                marktkontext
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 32)
        .task(id: store.symbols) { await briefing.refresh(symbols: store.symbols) }
        .sheet(isPresented: $showCalendar) {
            EarningsCalendarSheet()
                .environmentObject(briefing)
                .environmentObject(store)
                .environmentObject(companyProfiles)
        }
    }

    // MARK: - Analysis status

    /// When the AI analysis was made, plus the only way to force a new one.
    private var analysisBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(analysisStatus)
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                Spacer()
                Button {
                    Task { await briefing.reanalyze(symbols: store.symbols) }
                } label: {
                    HStack(spacing: 6) {
                        if briefing.isReanalyzing {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(NexoColor.primaryFixed)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text("NEU ANALYSIEREN")
                            .font(NexoFont.space(10, weight: .bold))
                            .tracking(0.18 * 10)
                    }
                    .foregroundStyle(NexoColor.primaryFixed)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(NexoColor.primaryFixed.opacity(0.4), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(briefing.isReanalyzing)
                .accessibilityHint("Erstellt die KI-Analyse neu. Zählt zum Tageslimit.")
            }
            if let notice = briefing.aiNotice {
                Text(notice)
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.neutral)
            }
        }
    }

    private var analysisStatus: String {
        if briefing.isReanalyzing { return "Analyse wird erstellt …" }
        guard let date = briefing.lastDailyRefresh else { return "Noch keine Analyse für heute" }
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) ? "KI-Analyse von heute, \(time)" : "KI-Analyse vom \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    // MARK: - Greeting

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(greetingTitle)
                .font(NexoFont.space(36, weight: .black))
                .tracking(-0.03 * 36)
                .lineSpacing(-4)
                .foregroundStyle(.white)
            (Text("Ihr Marktpuls ist aktuell ")
                .foregroundStyle(NexoColor.onSurfaceVariant)
             + Text(pulseText)
                .foregroundStyle(pulseColor)
             + Text(".").foregroundStyle(NexoColor.onSurfaceVariant))
                .font(NexoFont.manrope(15))
        }
    }

    private var greetingTitle: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let greet: String
        switch hour {
        case 4..<11:  greet = "Guten Morgen"
        case 11..<18: greet = "Guten Tag"
        default:      greet = "Guten Abend"
        }
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? greet : "\(greet),\n\(name)"
    }

    private var pulseDelta: Double {
        let deltas = store.symbols.compactMap { store.data[$0]?.quote?.percentChange }
        guard !deltas.isEmpty else { return 0 }
        return deltas.reduce(0, +) / Double(deltas.count)
    }
    private var pulseText: String {
        switch pulseDelta {
        case 0.5...:    return "Bullisch"
        case ..<(-0.5): return "Bearisch"
        default:        return "Neutral"
        }
    }
    private var pulseColor: Color {
        switch pulseDelta {
        case 0.5...:    return NexoColor.primaryFixed
        case ..<(-0.5): return NexoColor.negative
        default:        return NexoColor.neutral
        }
    }

    // MARK: - Briefing card

    private func briefingCard(entry: StockData, rating: AnalystRating?, summary: String?) -> some View {
        let delta = entry.quote?.percentChange ?? 0
        let tone: PillTone = delta >= 1 ? .up : delta <= -1 ? .down : .warn
        let tint: Color = tone == .up ? NexoColor.positive
                        : tone == .warn ? NexoColor.neutral
                        : NexoColor.negative

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        NexoLabel(text: "\(entry.profile?.exchange ?? "NASDAQ"): \(entry.symbol)")
                        Text(entry.displayName)
                            .font(NexoFont.space(20, weight: .bold))
                            .tracking(-0.02 * 20)
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    if let rating {
                        PillText(text: rating.rawValue, tone: toneForRating(rating))
                    } else if !briefing.noRatingSymbols.contains(entry.symbol) {
                        PillText(text: "Analysiere …", tone: .neutral)
                    }
                }
                .padding(.bottom, 24)

                HStack(alignment: .center, spacing: 14) {
                    LogoView(url: entry.logoURL, fallback: entry.symbol, tone: tone, size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        if let q = entry.quote, q.isValid {
                            Text(Formatter.usd(q.currentPrice))
                                .font(NexoFont.mono(32, weight: .bold))
                                .foregroundStyle(.white)
                            HStack(spacing: 4) {
                                Image(systemName: delta > 0 ? "arrow.up.right" : delta < 0 ? "arrow.down.right" : "minus")
                                    .font(.system(size: 12, weight: .bold))
                                Text(Formatter.percent(delta))
                                    .font(NexoFont.mono(12, weight: .bold))
                            }
                            .foregroundStyle(tint)
                        } else {
                            Text("—")
                                .font(NexoFont.mono(32, weight: .bold))
                                .foregroundStyle(NexoColor.onSurfaceVariant)
                        }
                    }
                    Spacer()
                    extendedHoursColumn(entry.extendedQuote)
                }

                optionsPills(for: entry.symbol)

                VStack(alignment: .leading, spacing: 8) {
                    NexoLabel(text: "Analyse", color: NexoColor.primaryFixed)
                    if let summary, !summary.isEmpty {
                        Text(summary)
                            .font(NexoFont.manrope(13))
                            .foregroundStyle(.white)
                            .lineSpacing(3)
                            .multilineTextAlignment(.leading)
                    } else if briefing.loadingSymbols.contains(entry.symbol) {
                        Text("Analyse wird erstellt …")
                            .font(NexoFont.manrope(12))
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                    } else {
                        Text("Keine Analyse verfügbar.")
                            .font(NexoFont.manrope(12))
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                    }
                }
                .padding(.top, 18)
            }
            .padding(24)
        }
        .background(
            HStack(spacing: 0) {
                Rectangle().fill(tint).frame(width: 4)
                NexoColor.surfaceLow
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Options pills

    @ViewBuilder
    private func optionsPills(for symbol: String) -> some View {
        let signal = briefing.optionsSignals[symbol]
        let earningsDays = daysToNextEarnings(symbol: symbol)
        let ivPillText = signal?.atmIV.map { ivPillLabel(iv: $0) }
        let unusual = signal?.unusualStrikes ?? []

        if earningsDays != nil || ivPillText != nil || !unusual.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if earningsDays != nil || ivPillText != nil {
                    HStack(spacing: 8) {
                        if let days = earningsDays {
                            PillText(
                                text: "Earnings \(days)T",
                                tone: days <= 21 ? .warn : .neutral
                            )
                        }
                        if let text = ivPillText {
                            PillText(text: text, tone: .neutral)
                        }
                        Spacer()
                    }
                }
                if !unusual.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(unusual, id: \.self) { strike in
                            PillText(
                                text: "\(strike.shortLabel) \(formatRatio(strike.ratio))× OI",
                                tone: .solid
                            )
                        }
                        Spacer()
                    }
                }
            }
            .padding(.top, 14)
        }
    }

    /// Days from now to the earliest upcoming earnings event for `symbol`, or nil.
    private func daysToNextEarnings(symbol: String) -> Int? {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        let now = Calendar.current.startOfDay(for: Date())

        let future = briefing.earnings
            .filter { $0.symbol == symbol }
            .compactMap { parser.date(from: $0.date) }
            .filter { $0 >= now }
            .sorted()

        guard let next = future.first,
              let days = Calendar.current.dateComponents([.day], from: now, to: next).day else {
            return nil
        }
        return days
    }

    /// Maps absolute IV to a German regime label, e.g. "IV 42% erhöht".
    private func ivPillLabel(iv: Double) -> String {
        let pct = Int((iv * 100).rounded())
        let regime: String
        switch iv {
        case ..<0.25:  regime = "niedrig"
        case 0.25..<0.45: regime = "normal"
        default:       regime = "erhöht"
        }
        return "IV \(pct)% \(regime)"
    }

    /// Formats a UOA ratio: shows integers as "8", decimals as "3,5" (German separator).
    private func formatRatio(_ ratio: Double) -> String {
        if ratio >= 10 { return String(Int(ratio.rounded())) }
        let oneDecimal = (ratio * 10).rounded() / 10
        if oneDecimal == floor(oneDecimal) { return String(Int(oneDecimal)) }
        return String(format: "%.1f", oneDecimal).replacingOccurrences(of: ".", with: ",")
    }

    @ViewBuilder
    private func extendedHoursColumn(_ extended: ExtendedQuote?) -> some View {
        if let extended,
           let label = extended.marketState.label,
           let priced = extended.extendedPrice {
            VStack(alignment: .trailing, spacing: 4) {
                NexoLabel(text: label, size: 9, tracking: 0.18)
                Text(Formatter.usd(priced.price))
                    .font(NexoFont.mono(16, weight: .bold))
                    .foregroundStyle(.white)
                Text(Formatter.percent(priced.changePercent))
                    .font(NexoFont.mono(10, weight: .bold))
                    .foregroundStyle(priced.changePercent >= 0 ? NexoColor.positive : NexoColor.negative)
            }
        }
    }

    private func toneForRating(_ r: AnalystRating) -> PillTone {
        switch r {
        case .strongBuy:   return .up
        case .neutral:     return .warn
        case .underweight: return .down
        }
    }

    // MARK: - Empty / callout

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "newspaper")
                .font(.system(size: 28))
                .foregroundStyle(NexoColor.outlineVariant)
            Text("Keine Werte in der Watchlist. Füge eine Aktie hinzu, um hier eine Analyse zu erhalten.")
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(NexoColor.outlineVariant.opacity(0.3))
        )
    }

    // MARK: - Heute im Blick

    @ViewBuilder
    private var heuteImBlick: some View {
        let watchlist = Set(store.symbols)
        let earnings = briefing.earnings.filter { watchlist.contains($0.symbol) }

        VStack(alignment: .leading, spacing: 20) {
            HStack {
                NexoLabel(text: "Bevorstehende Earnings", color: NexoColor.primaryFixed)
                Spacer()
                Button { showCalendar = true } label: {
                    HStack(spacing: 4) {
                        Text("KALENDER")
                            .font(NexoFont.space(10, weight: .bold))
                            .tracking(0.18 * 10)
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(NexoColor.primaryFixed)
                }
                .buttonStyle(.plain)
            }
            if earnings.isEmpty {
                Text("Keine bevorstehenden Earnings in deiner Watchlist.")
                    .font(NexoFont.manrope(13))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            } else {
                VStack(spacing: 10) {
                    ForEach(earnings.prefix(6)) { event in
                        earningsRow(event: event)
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.primaryFixed.opacity(0.04))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(NexoColor.primaryFixed.opacity(0.10), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Marktkontext

    @ViewBuilder
    private var marktkontext: some View {
        if let mb = briefing.macroBriefing {
            VStack(alignment: .leading, spacing: 16) {
                NexoLabel(text: "Marktkontext", color: NexoColor.primaryFixed)
                Text(mb.summary)
                    .font(NexoFont.manrope(14))
                    .foregroundStyle(.white)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NexoColor.primaryFixed.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(NexoColor.primaryFixed.opacity(0.10), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private func earningsRow(event: EarningsCalendarEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(formatEarningsDate(event.date))
                .font(NexoFont.space(13, weight: .bold))
                .tracking(-0.02 * 13)
                .foregroundStyle(NexoColor.primaryFixed)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.symbol)
                    .font(NexoFont.space(14, weight: .bold))
                    .tracking(-0.02 * 14)
                    .foregroundStyle(.white)
                if let session = event.sessionLabel {
                    Text(session)
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                }
            }
            Spacer()
        }
    }

    /// Formats Finnhub's ISO date ("2026-04-23") as "Heute", "Morgen", or "Mi. 23.04."
    private func formatEarningsDate(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        guard let date = parser.date(from: iso) else { return iso }

        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Heute" }
        if cal.isDateInTomorrow(date) { return "Morgen" }

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "EE dd.MM."
        return fmt.string(from: date)
    }
}
