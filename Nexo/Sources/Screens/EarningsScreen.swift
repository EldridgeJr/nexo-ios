import SwiftUI

/// Earnings tab (design "K4"): month calendar shaded by number of earnings per day,
/// a detail card per watchlist company on the selected day, and the other big names.
struct EarningsScreen: View {
    @EnvironmentObject private var earnings: EarningsStore
    @EnvironmentObject private var watchlist: WatchlistStore
    @EnvironmentObject private var alerts: AlertsStore
    @EnvironmentObject private var companyProfiles: CompanyProfileStore

    @AppStorage("nexo_earnings_filter") private var filterRaw: String = Filter.all.rawValue
    @State private var visibleMonth: Date = Calendar.current.startOfDay(for: Date())
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var didAutoSelect = false
    @State private var showOthers = false
    @State private var pendingAlertSymbols: Set<String> = []

    enum Filter: String { case watchlist, all }

    private var filter: Filter { Filter(rawValue: filterRaw) ?? .all }
    private var watchlistSet: Set<String> { Set(watchlist.symbols) }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "de_DE")
        c.firstWeekday = 2
        return c
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            monthHeader
            filterControl.padding(.top, 14)
            if earnings.events.isEmpty && (earnings.isLoading || !didAutoSelect && !earnings.loadFailed) {
                loadingPanel.padding(.top, 12)
            } else if earnings.events.isEmpty && earnings.loadFailed {
                failedPanel.padding(.top, 12)
            } else {
                calendarPanel.padding(.top, 12)
                dayHeader.padding(.top, 24)
                dayContent
            }
            Text("Daten: Finnhub. Keine Anlageberatung.")
                .font(NexoFont.manrope(11))
                .foregroundStyle(Earn.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .background(alignment: .top) { EarningsBackdrop() }
        .task(id: watchlist.symbols) {
            await earnings.refresh(watchlist: watchlist.symbols)
            autoSelectIfNeeded()
        }
        .task {
            if alerts.lastSync == nil { await alerts.sync() }
        }
        .task(id: visibleMonth) { await prefetchProfiles() }
        .task(id: selectedDate) {
            // Company names for the "Große Werte" list of the selected day.
            let symbols = earnings.events(on: selectedDate).map(\.symbol).filter { profile(for: $0) == nil }
            await companyProfiles.ensure(symbols: symbols)
        }
        .onChange(of: selectedDate) { _, _ in showOthers = false }
    }

    // MARK: - Month header

    private var monthHeader: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                NexoLabel(text: "Kalender")
                (Text(monthName(visibleMonth) + " ")
                    .foregroundColor(.white)
                 + Text(yearString(visibleMonth))
                    .foregroundColor(NexoColor.onSurfaceVariant)
                    .fontWeight(.medium))
                    .font(NexoFont.space(28, weight: .bold))
                    .tracking(-0.03 * 28)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            HStack(spacing: 8) {
                monthButton(icon: "chevron.left", label: "Vorheriger Monat", delta: -1)
                monthButton(icon: "chevron.right", label: "Nächster Monat", delta: 1)
            }
        }
    }

    private func monthButton(icon: String, label: String, delta: Int) -> some View {
        let target = calendar.date(byAdding: .month, value: delta, to: visibleMonth) ?? visibleMonth
        let enabled = isMonthLoaded(target)
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { visibleMonth = target }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: - Filter

    private var filterControl: some View {
        HStack(spacing: 4) {
            filterButton("Watchlist", .watchlist)
            filterButton("Alle Werte", .all)
        }
        .padding(4)
        .glassPanel(radius: 4)
    }

    private func filterButton(_ title: String, _ value: Filter) -> some View {
        let active = filter == value
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { filterRaw = value.rawValue }
        } label: {
            Text(title.uppercased())
                .font(NexoFont.space(10, weight: .bold))
                .tracking(0.2 * 10)
                .foregroundStyle(active ? .white : Earn.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(active ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Calendar grid

    private var calendarPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { day in
                    Text(day.uppercased())
                        .font(NexoFont.space(10, weight: .bold))
                        .tracking(0.12 * 10)
                        .foregroundStyle(Earn.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(gridDays(), id: \.self) { day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 46).accessibilityHidden(true)
                    }
                }
            }

            legend.padding(.top, 4)
        }
        .padding(14)
        .glassPanel()
    }

    private func dayCell(_ day: Date) -> some View {
        let dayEvents = visibleEvents(on: day)
        let count = dayEvents.count
        let hasWatchlist = dayEvents.contains { watchlistSet.contains($0.symbol) }
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(day)
        let isPast = day < calendar.startOfDay(for: Date())
        let level = heatLevel(count)
        let onAccent = isSelected || level == 4

        let numberColor: Color = {
            if onAccent { return NexoColor.onPrimaryFixed }
            if isToday { return NexoColor.primaryFixed }
            return count == 0 ? Color.white.opacity(0.6) : .white
        }()

        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selectedDate = day }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(calendar.component(.day, from: day))")
                    .font(NexoFont.space(13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                Spacer(minLength: 0)
                if count > 0 {
                    Text("\(count)")
                        .font(NexoFont.space(10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(onAccent ? NexoColor.onPrimaryFixed : (level >= 2 ? .white : Earn.textSecondary))
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .topLeading)
            .background(isSelected ? NexoColor.primaryFixed : heatColor(level), in: RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .topTrailing) {
                if hasWatchlist {
                    Rectangle()
                        .fill(onAccent ? NexoColor.onPrimaryFixed : .white)
                        .frame(width: 5, height: 5)
                        .padding(5)
                }
            }
            .overlay {
                if isToday && !isSelected {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(NexoColor.primaryFixed, lineWidth: 1)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(.white, lineWidth: 1)
                        .padding(-3)
                }
            }
            .opacity(isPast && count > 0 && !isSelected ? 0.75 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayAccessibilityLabel(day, count: count, events: dayEvents))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var legend: some View {
        HStack {
            Text(filter == .all ? "TERMINE" : "WATCHLIST")
                .font(NexoFont.space(9, weight: .bold))
                .tracking(0.14 * 9)
                .foregroundStyle(Earn.textSecondary)
            Spacer()
            HStack(spacing: 8) {
                if filter == .all {
                    legendSwatch(level: 1, label: "<10")
                    legendSwatch(level: 2, label: "–24")
                    legendSwatch(level: 3, label: "–49")
                    legendSwatch(level: 4, label: "50+")
                }
                HStack(spacing: 4) {
                    Rectangle().fill(.white).frame(width: 5, height: 5)
                    Text("WL")
                        .font(NexoFont.space(9, weight: .bold))
                        .foregroundStyle(Earn.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(filter == .all
            ? "Farbe zeigt die Anzahl der Termine pro Tag. Ein Quadrat markiert Termine aus deiner Watchlist."
            : "Ein Quadrat markiert Termine aus deiner Watchlist.")
    }

    private func legendSwatch(level: Int, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(heatColor(level)).frame(width: 14, height: 8)
            Text(label)
                .font(NexoFont.space(9, weight: .bold))
                .foregroundStyle(Earn.textSecondary)
        }
    }

    // MARK: - Selected day

    private var dayHeader: some View {
        let count = visibleEvents(on: selectedDate).count
        return HStack(alignment: .firstTextBaseline) {
            Text(dayTitle(selectedDate))
                .font(NexoFont.space(17, weight: .bold))
                .tracking(-0.02 * 17)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            NexoLabel(text: count == 1 ? "1 Termin" : "\(count) Termine", color: Earn.textSecondary)
        }
    }

    @ViewBuilder
    private var dayContent: some View {
        let dayEvents = visibleEvents(on: selectedDate)
        let mine = dayEvents.filter { watchlistSet.contains($0.symbol) }
        let others = dayEvents.filter { !watchlistSet.contains($0.symbol) }

        if dayEvents.isEmpty {
            Text(filter == .watchlist
                 ? "An diesem Tag meldet kein Wert aus deiner Watchlist."
                 : "Keine Termine an diesem Tag.")
                .font(NexoFont.manrope(13))
                .foregroundStyle(Earn.textSecondary)
                .padding(.top, 10)
        }

        ForEach(mine) { event in
            detailCard(event).padding(.top, 10)
        }

        if !others.isEmpty {
            othersPanel(others).padding(.top, 12)
        }
    }

    // MARK: Detail card (watchlist)

    private func detailCard(_ event: EarningsCalendarEvent) -> some View {
        let profile = profile(for: event.symbol)
        let name = profile?.name ?? event.symbol
        let history = earnings.surprises[event.symbol] ?? []

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                LogoView(url: profile?.logoURL.flatMap(URL.init(string:)), fallback: event.symbol, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(NexoFont.space(15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    (Text(relativeDay(event.date).map(Earn.capitalizedFirst) ?? "")
                        .foregroundColor(isUpcoming(event.date) ? NexoColor.primaryFixed : Earn.textSecondary)
                        .fontWeight(.semibold)
                     + Text(event.sessionLabel.map { " · \($0)" } ?? "")
                        .foregroundColor(Earn.textSecondary))
                        .font(NexoFont.manrope(12))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                alarmButton(symbol: event.symbol, prominent: true)
            }

            HStack(spacing: 8) {
                metricBox(
                    label: event.epsActual != nil ? "Gewinn je Aktie" : "Erw. Gewinn je Aktie",
                    value: Earn.usd(event.epsActual ?? event.epsEstimate)
                )
                metricBox(
                    label: event.revenueActual != nil ? "Umsatz" : "Erw. Umsatz",
                    value: Earn.revenue(event.revenueActual ?? event.revenueEstimate)
                )
            }

            if !history.isEmpty {
                surpriseChart(history)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .glassPanel()
        .accessibilityElement(children: .contain)
    }

    private func metricBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(NexoFont.space(9, weight: .bold))
                .tracking(0.10 * 9)
                .foregroundStyle(Earn.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(NexoFont.space(20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .combine)
    }

    /// Past quarters: did the company earn more or less per share than analysts expected?
    private func surpriseChart(_ history: [EarningsSurprise]) -> some View {
        let values = history.map { $0.surprisePercent ?? 0 }
        let maxAbs = max(values.map(abs).max() ?? 0, 1)
        let beats = values.filter { $0 > 0 }.count
        let hasPositive = values.contains { $0 >= 0 }
        let hasNegative = values.contains { $0 < 0 }
        // Only reserve room below the line when a quarter actually missed (and vice versa).
        let upHeight: CGFloat = hasPositive ? (hasNegative ? 22 : 34) : 0
        let downHeight: CGFloat = hasNegative ? (hasPositive ? 22 : 34) : 0

        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("LETZTE \(history.count) QUARTALSZAHLEN")
                    .font(NexoFont.space(9, weight: .bold))
                    .tracking(0.14 * 9)
                    .foregroundStyle(Earn.textSecondary)
                Text("\(beats) von \(history.count) Mal Gewinn über der Erwartung")
                    .font(NexoFont.manrope(13, weight: .semibold))
                    .foregroundStyle(.white)
            }

            HStack(alignment: .top, spacing: 6) {
                ForEach(history) { item in
                    let value = item.surprisePercent ?? 0
                    let full = value >= 0 ? upHeight : downHeight
                    let height = max(2, CGFloat(abs(value) / maxAbs) * full)
                    VStack(spacing: 1) {
                        if upHeight > 0 {
                            ZStack(alignment: .bottom) {
                                Color.clear
                                if value >= 0 {
                                    RoundedRectangle(cornerRadius: 1).fill(NexoColor.primaryFixed).frame(height: height)
                                }
                            }
                            .frame(height: upHeight)
                        }
                        Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1)
                        if downHeight > 0 {
                            ZStack(alignment: .top) {
                                Color.clear
                                if value < 0 {
                                    RoundedRectangle(cornerRadius: 1).fill(NexoColor.negative).frame(height: height)
                                }
                            }
                            .frame(height: downHeight)
                        }
                        Text(Earn.signedPercent(item.surprisePercent))
                            .font(NexoFont.space(12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(value >= 0 ? NexoColor.primaryFixed : NexoColor.negative)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.top, 6)
                        Text(item.quarterLabel)
                            .font(NexoFont.space(10, weight: .bold))
                            .foregroundStyle(Earn.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Gewinn je Aktie im Vergleich zur Erwartung, letzte \(history.count) Quartale: "
                + history.map { "\($0.quarterLabel) \(Earn.signedPercent($0.surprisePercent))" }.joined(separator: ", "))

            HStack(spacing: 14) {
                legendItem(color: NexoColor.primaryFixed, text: "über Erwartung")
                legendItem(color: NexoColor.negative, text: "unter Erwartung")
            }
            .accessibilityHidden(true)
        }
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 10, height: 10)
            Text(text)
                .font(NexoFont.manrope(11))
                .foregroundStyle(Earn.textSecondary)
        }
    }

    // MARK: Other companies

    private func othersPanel(_ others: [EarningsCalendarEvent]) -> some View {
        let big = others.filter { ($0.revenueEstimate ?? 0) >= EarningsStore.bigRevenueThreshold }
        let rest = others.filter { ($0.revenueEstimate ?? 0) < EarningsStore.bigRevenueThreshold }
        // Without big names, show a few of the rest right away instead of an empty section.
        let headline = big.isEmpty ? "Weitere Werte" : "Große Werte"
        let shown = big.isEmpty ? Array(rest.prefix(5)) : big
        let hidden = big.isEmpty ? Array(rest.dropFirst(5)) : rest
        let visible = shown + (showOthers ? hidden : [])

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                NexoLabel(text: headline, color: Earn.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NexoLabel(text: "Erw. Umsatz", size: 9, color: Earn.textSecondary)
                    .padding(.trailing, 40)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                ForEach(visible) { event in
                    otherRow(event)
                }
            }
            if !hidden.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showOthers.toggle() }
                } label: {
                    Text(showOthers ? "Weniger anzeigen" : "+ \(hidden.count) weitere Werte")
                        .font(NexoFont.space(10, weight: .bold))
                        .tracking(0.2 * 10)
                        .textCase(.uppercase)
                        .foregroundStyle(Earn.textSecondary)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Ticker + company name on the left, expected quarterly revenue and timing on the right.
    private func otherRow(_ event: EarningsCalendarEvent) -> some View {
        let name = profile(for: event.symbol)?.name

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.symbol)
                    .font(NexoFont.space(14, weight: .bold))
                    .foregroundStyle(.white)
                Text(name ?? " ")
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(Earn.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                Text(Earn.revenue(event.revenueEstimate))
                    .font(NexoFont.space(13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(Earn.shortSession(event.hour))
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(Earn.textSecondary)
                    .lineLimit(1)
            }

            alarmButton(symbol: event.symbol, prominent: false)
                .padding(.trailing, -8)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
    }

    // MARK: Alarm

    private func activeEarningsAlert(for symbol: String) -> Alert? {
        alerts.alerts.first { $0.type == .earnings && $0.symbol == symbol && $0.status == .active }
    }

    private func alarmButton(symbol: String, prominent: Bool) -> some View {
        let existing = activeEarningsAlert(for: symbol)
        let pending = pendingAlertSymbols.contains(symbol)

        return Button {
            Task { await toggleAlarm(symbol: symbol, existing: existing) }
        } label: {
            ZStack {
                if pending {
                    ProgressView().tint(prominent && existing == nil ? NexoColor.onPrimaryFixed : .white)
                } else {
                    Image(systemName: existing != nil ? "bell.fill" : "bell")
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .foregroundStyle(alarmForeground(prominent: prominent, active: existing != nil))
            .frame(width: 44, height: 44)
            .background(alarmBackground(prominent: prominent, active: existing != nil), in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pending)
        .accessibilityLabel(existing != nil ? "Earnings-Alarm für \(symbol) entfernen" : "Earnings-Alarm für \(symbol) setzen")
        .accessibilityHint(existing != nil ? "" : "Benachrichtigt dich einen Tag vor den Zahlen.")
    }

    private func alarmForeground(prominent: Bool, active: Bool) -> Color {
        if active { return NexoColor.primaryFixed }
        return prominent ? NexoColor.onPrimaryFixed : Earn.textSecondary
    }

    private func alarmBackground(prominent: Bool, active: Bool) -> Color {
        if !prominent { return .clear }
        return active ? Color.white.opacity(0.08) : NexoColor.primaryFixed
    }

    private func toggleAlarm(symbol: String, existing: Alert?) async {
        pendingAlertSymbols.insert(symbol)
        defer { pendingAlertSymbols.remove(symbol) }
        if let existing {
            await alerts.delete(id: existing.id)
        } else {
            await alerts.create(AlertCreateRequest(
                type: .earnings,
                symbol: symbol,
                direction: nil,
                threshold: nil,
                daysBefore: 1,
                note: nil
            ))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Loading / error

    private var loadingPanel: some View {
        VStack(spacing: 8) {
            ForEach(0..<5, id: \.self) { _ in
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.06))
                            .frame(height: 46)
                    }
                }
            }
        }
        .padding(14)
        .glassPanel()
        .modifier(Pulse())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Termine werden geladen")
    }

    private var failedPanel: some View {
        Text("Termine konnten nicht geladen werden. Zum Aktualisieren nach unten ziehen.")
            .font(NexoFont.manrope(13))
            .foregroundStyle(Earn.textSecondary)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
    }

    // MARK: - Data helpers

    private func visibleEvents(on day: Date) -> [EarningsCalendarEvent] {
        let all = earnings.events(on: day)
        return filter == .watchlist ? all.filter { watchlistSet.contains($0.symbol) } : all
    }

    private func heatLevel(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        if filter == .watchlist { return 3 }
        switch count {
        case ..<10: return 1
        case ..<25: return 2
        case ..<50: return 3
        default:    return 4
        }
    }

    private func heatColor(_ level: Int) -> Color {
        switch level {
        case 1:  return NexoColor.primaryFixed.opacity(0.14)
        case 2:  return NexoColor.primaryFixed.opacity(0.30)
        case 3:  return NexoColor.primaryFixed.opacity(0.52)
        case 4:  return NexoColor.primaryFixed
        default: return .clear
        }
    }

    /// Leading blanks (nil) so the 1st lands on its weekday, then every day of the month.
    private func gridDays() -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: visibleMonth) else { return [] }
        let first = interval.start
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let days: [Date?] = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first) }
        return Array(repeating: nil, count: leading) + days
    }

    private func isMonthLoaded(_ month: Date) -> Bool {
        guard let start = earnings.windowStart, let end = earnings.windowEnd,
              let interval = calendar.dateInterval(of: .month, for: month) else { return false }
        return interval.end > start && interval.start <= end
    }

    /// On first load, jump to the next day a watchlist company reports.
    private func autoSelectIfNeeded() {
        guard !didAutoSelect, !earnings.events.isEmpty else { return }
        didAutoSelect = true
        let today = calendar.startOfDay(for: Date())
        let next = earnings.events
            .filter { watchlistSet.contains($0.symbol) }
            .compactMap { EarningsStore.dayKeyFormatter.date(from: $0.date) }
            .filter { $0 >= today }
            .min()
        let target = next ?? today
        selectedDate = target
        visibleMonth = target
    }

    private func prefetchProfiles() async {
        guard let interval = calendar.dateInterval(of: .month, for: visibleMonth) else { return }
        let symbols = earnings.events
            .filter { watchlistSet.contains($0.symbol) }
            .filter { event in
                guard let date = EarningsStore.dayKeyFormatter.date(from: event.date) else { return false }
                return interval.contains(date)
            }
            .map(\.symbol)
            .filter { watchlist.data[$0]?.profile == nil }
        await companyProfiles.ensure(symbols: Array(Set(symbols)))
    }

    private func profile(for symbol: String) -> CompanyProfile? {
        watchlist.data[symbol]?.profile ?? companyProfiles.profile(for: symbol)
    }

    // MARK: - Text helpers

    private func monthName(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "LLLL"
        return f.string(from: date)
    }

    private func yearString(_ date: Date) -> String {
        String(calendar.component(.year, from: date))
    }

    private func dayTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM"
        return f.string(from: date)
    }

    private func isUpcoming(_ dayKey: String) -> Bool {
        guard let date = EarningsStore.dayKeyFormatter.date(from: dayKey) else { return false }
        return date >= calendar.startOfDay(for: Date())
    }

    /// "heute", "morgen", "in 3 Tagen", "vor 2 Tagen".
    private func relativeDay(_ dayKey: String) -> String? {
        guard let date = EarningsStore.dayKeyFormatter.date(from: dayKey),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: date).day
        else { return nil }
        switch days {
        case 0:        return "heute"
        case 1:        return "morgen"
        case -1:       return "gestern"
        case 2...:     return "in \(days) Tagen"
        default:       return "vor \(-days) Tagen"
        }
    }

    private func dayAccessibilityLabel(_ day: Date, count: Int, events: [EarningsCalendarEvent]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMMM"
        var parts = [f.string(from: day)]
        if calendar.isDateInToday(day) { parts.append("heute") }
        parts.append(count == 0 ? "keine Termine" : (count == 1 ? "1 Termin" : "\(count) Termine"))
        let mine = events.filter { watchlistSet.contains($0.symbol) }.map(\.symbol)
        if !mine.isEmpty { parts.append(mine.joined(separator: ", ") + " aus deiner Watchlist") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Styling

private enum Earn {
    /// Secondary text on the glass panels (white at 74 %, as in the design).
    static let textSecondary = Color.white.opacity(0.74)

    private static let decimal: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    private static let oneDecimal: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f
    }()

    static func usd(_ value: Double?) -> String {
        guard let value, let text = decimal.string(from: NSNumber(value: value)) else { return "—" }
        return "\(text) $"
    }

    /// "54,6 Mrd. $" / "850 Mio. $"
    static func revenue(_ value: Double?) -> String {
        guard let value, value > 0 else { return "—" }
        return revenueShort(value) + " $"
    }

    /// "54,6 Mrd." / "850 Mio."
    static func revenueShort(_ value: Double?) -> String {
        guard let value, value > 0 else { return "—" }
        if value >= 1_000_000_000 {
            return (oneDecimal.string(from: NSNumber(value: value / 1_000_000_000)) ?? "") + " Mrd."
        }
        return "\(Int((value / 1_000_000).rounded())) Mio."
    }

    static func signedPercent(_ value: Double?) -> String {
        guard let value, let text = oneDecimal.string(from: NSNumber(value: abs(value))) else { return "—" }
        return (value < 0 ? "−" : "+") + text + " %"
    }

    static func capitalizedFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    static func shortSession(_ hour: String?) -> String {
        switch hour {
        case "bmo": return "Vor Eröffnung"
        case "amc": return "Nach Schluss"
        case "dmh": return "Während Handel"
        default:    return "Zeit offen"
        }
    }
}

private struct GlassPanel: ViewModifier {
    var radius: CGFloat

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: radius).fill(Color(white: 0.04).opacity(0.58))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }
}

private extension View {
    func glassPanel(radius: CGFloat = 8) -> some View {
        modifier(GlassPanel(radius: radius))
    }
}

private struct Pulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

// MARK: - Backdrop

/// Soft color fields, a dot grid and contour lines behind the glass panels (design K4).
/// Static and decorative; scrolls with the content.
private struct EarningsBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                blob(Color(hex: 0xFF7351), size: 310, opacity: 0.5, blur: 70, x: w - 200, y: 60)
                blob(Color(hex: 0xFFE086), size: 240, opacity: 0.28, blur: 70, x: -70, y: 280)
                blob(NexoColor.primaryFixed, size: 340, opacity: 0.45, blur: 65, x: -90, y: 550)
                blob(Color(hex: 0x5B6400), size: 220, opacity: 0.6, blur: 50, x: 70, y: 650)
                blob(Color(hex: 0xFF7351), size: 240, opacity: 0.35, blur: 70, x: w - 160, y: 830)

                Canvas { context, size in
                    // Dot grid, 10 pt pitch.
                    let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 2, height: 2))
                    var y: CGFloat = 0
                    while y < size.height {
                        var x: CGFloat = 0
                        while x < size.width {
                            context.fill(dot.offsetBy(dx: x, dy: y), with: .color(.white.opacity(0.16)))
                            x += 10
                        }
                        y += 10
                    }
                }
                .mask(LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.04),
                        .init(color: .black, location: 0.18),
                        .init(color: .black, location: 0.85),
                        .init(color: .clear, location: 0.98),
                    ],
                    startPoint: .top, endPoint: .bottom
                ))

                ContourLines(count: 20, spacing: 13, phase: 0)
                    .stroke(Color.white.opacity(0.26), lineWidth: 0.8)
                    .frame(width: w, height: 340)
                    .offset(y: 200)
                ContourLines(count: 16, spacing: 12, phase: 1.7)
                    .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                    .frame(width: w, height: 290)
                    .offset(y: 700)
            }
            .frame(width: w, height: geo.size.height, alignment: .topLeading)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat, opacity: Double, blur: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(opacity)
            .blur(radius: blur)
            .offset(x: x, y: y)
    }
}

/// Stacked wavy lines like a topographic map.
private struct ContourLines: Shape {
    let count: Int
    let spacing: CGFloat
    let phase: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0..<count {
            let base = 40 + CGFloat(i) * spacing
            let shift = CGFloat(i) * 0.12
            var first = true
            var x: CGFloat = -10
            while x <= rect.width + 10 {
                let y = base
                    + 14 * sin(x / 70 + phase + shift)
                    + 18 * sin(x / 125 - phase * 0.6 - shift * 1.4)
                let point = CGPoint(x: x, y: y)
                if first { path.move(to: point); first = false } else { path.addLine(to: point) }
                x += 6
            }
        }
        return path
    }
}
