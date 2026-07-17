import SwiftUI

/// Full-month earnings calendar restricted to watchlist symbols. Sourced from
/// `BriefingStore.earnings`, which now caches a 30-day window.
struct EarningsCalendarSheet: View {
    @EnvironmentObject private var briefing: BriefingStore
    @EnvironmentObject private var watchlist: WatchlistStore
    @EnvironmentObject private var companyProfiles: CompanyProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var visibleMonth: Date = Calendar.current.startOfDay(for: Date())
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var eventsByDateKey: [String: [EarningsCalendarEvent]] = [:]

    /// Reusable formatter for date-string lookups in the events index.
    /// `DateFormatter` is expensive to construct, so we share a single instance.
    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// Quarterly revenue threshold for "most anticipated" tier — AAPL/MSFT/AMZN class.
    private static let anticipatedRevenueThreshold: Double = 10_000_000_000

    private let weekdaySymbols = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "de_DE")
        c.firstWeekday = 2 // Monday
        return c
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    monthHeader
                    weekdayHeader
                    monthGrid
                    Divider().background(NexoColor.outlineVariant.opacity(0.3))
                    selectedDayDetail
                }
                .padding(20)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Earnings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Heute") {
                        let today = Calendar.current.startOfDay(for: Date())
                        selectedDate = today
                        visibleMonth = today
                    }
                    .foregroundStyle(NexoColor.primaryFixed)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: visibleMonth) { await prefetchProfilesForVisibleMonth() }
        .task(id: briefing.earnings) { rebuildEventsIndex() }
    }

    /// Builds an O(1) date-string → events lookup. Called once when the sheet
    /// appears and again whenever briefing.earnings changes.
    private func rebuildEventsIndex() {
        var dict: [String: [EarningsCalendarEvent]] = [:]
        for event in briefing.earnings {
            dict[event.date, default: []].append(event)
        }
        eventsByDateKey = dict
    }

    /// Pre-fetches Finnhub profiles for every covered/watchlist symbol that has an event
    /// in the visible month. Delegates to the shared CompanyProfileStore which persists
    /// profiles to disk — once fetched, never re-fetched.
    private func prefetchProfilesForVisibleMonth() async {
        let watchlistSet = Set(watchlist.symbols)
        guard let interval = calendar.dateInterval(of: .month, for: visibleMonth) else { return }

        var symbolSet = Set<String>()
        var day = interval.start
        while day < interval.end {
            for event in events(on: day) where watchlistSet.contains(event.symbol) || event.isCovered {
                symbolSet.insert(event.symbol)
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
        }

        // Skip symbols already in the watchlist's quote stream — those have profiles.
        let needed = symbolSet.filter { watchlist.data[$0]?.profile == nil }
        await companyProfiles.ensure(symbols: Array(needed))
    }

    /// Resolves a profile from the shared cache or the watchlist's existing data.
    private func profile(for symbol: String) -> CompanyProfile? {
        companyProfiles.profile(for: symbol) ?? watchlist.data[symbol]?.profile
    }

    // MARK: - Month header

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(NexoColor.surfaceLow)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(.plain)

            Text(monthTitle)
                .font(NexoFont.space(22, weight: .black))
                .tracking(-0.02 * 22)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)

            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(NexoColor.surfaceLow)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var monthTitle: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "LLLL yyyy"
        return fmt.string(from: visibleMonth).capitalized
    }

    private func shiftMonth(by months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: visibleMonth) {
            visibleMonth = next
        }
    }

    // MARK: - Weekday header

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                NexoLabel(text: symbol, size: 9)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Month grid

    private var monthGrid: some View {
        let days = monthDays
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day)
                } else {
                    Color.clear.frame(height: 56)
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(day)
        let dayEvents = events(on: day)
        let watchlistSet = Set(watchlist.symbols)
        let hasWatchlist = dayEvents.contains { watchlistSet.contains($0.symbol) }
        let hasAnticipated = dayEvents.contains { ($0.revenueEstimate ?? 0) >= Self.anticipatedRevenueThreshold }
        let hasCovered = dayEvents.contains { $0.isCovered }

        return Button {
            selectedDate = day
        } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: day))")
                    .font(NexoFont.space(15, weight: isToday ? .black : .bold))
                    .foregroundStyle(isSelected ? NexoColor.onPrimaryFixed : .white)
                dayDot(
                    isSelected: isSelected,
                    bright: hasWatchlist || hasAnticipated,
                    dim: hasCovered
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isSelected ? NexoColor.primaryFixed : NexoColor.surfaceLow)
            )
            .overlay(
                isToday && !isSelected
                    ? RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(NexoColor.primaryFixed.opacity(0.4), lineWidth: 1)
                    : nil
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func dayDot(isSelected: Bool, bright: Bool, dim: Bool) -> some View {
        if bright {
            Circle()
                .fill(isSelected ? NexoColor.onPrimaryFixed : NexoColor.primaryFixed)
                .frame(width: 6, height: 6)
        } else if dim {
            Circle()
                .fill(isSelected ? NexoColor.onPrimaryFixed.opacity(0.6) : NexoColor.onSurfaceVariant)
                .frame(width: 4, height: 4)
        } else {
            Circle().fill(.clear).frame(width: 6, height: 6)
        }
    }

    /// Cells for the visible month, with leading nils to align the first day to the
    /// correct weekday column, and enough trailing slots to round out the final week.
    private var monthDays: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: visibleMonth),
              let firstDay = calendar.date(from: calendar.dateComponents([.year, .month], from: interval.start)) else {
            return []
        }
        let weekdayOfFirst = calendar.component(.weekday, from: firstDay)
        // Convert to Mon=0..Sun=6
        let leadingEmpty = (weekdayOfFirst - calendar.firstWeekday + 7) % 7
        let daysInMonth = calendar.range(of: .day, in: .month, for: firstDay)?.count ?? 30

        var cells: [Date?] = Array(repeating: nil, count: leadingEmpty)
        for i in 0..<daysInMonth {
            if let d = calendar.date(byAdding: .day, value: i, to: firstDay) {
                cells.append(d)
            }
        }
        // Pad to multiple of 7
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    // MARK: - Selected day detail

    private var selectedDayDetail: some View {
        let dayEvents = sortedEvents(on: selectedDate)
        let watchlistSet = Set(watchlist.symbols)
        let watchlistEvents = dayEvents.filter { watchlistSet.contains($0.symbol) }
        let nonWatchlistCovered = dayEvents.filter { !watchlistSet.contains($0.symbol) && $0.isCovered }
        let anticipatedEvents = nonWatchlistCovered.filter { ($0.revenueEstimate ?? 0) >= Self.anticipatedRevenueThreshold }
        let otherCovered      = nonWatchlistCovered.filter { ($0.revenueEstimate ?? 0) < Self.anticipatedRevenueThreshold }

        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                NexoLabel(text: dayLabel(selectedDate), color: NexoColor.primaryFixed)
                Spacer()
                Text(eventCountLabel(dayEvents.count))
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.18 * 11)
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }

            if dayEvents.isEmpty {
                Text("Keine wichtigen Earnings an diesem Tag.")
                    .font(NexoFont.manrope(13))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                    .padding(.vertical, 16)
            } else {
                if !watchlistEvents.isEmpty {
                    tierSection(
                        label: "Aus deiner Watchlist",
                        events: watchlistEvents,
                        tier: .watchlist
                    )
                }
                if !anticipatedEvents.isEmpty {
                    tierSection(
                        label: "Wichtigste Earnings",
                        events: anticipatedEvents,
                        tier: .anticipated
                    )
                }
                if !otherCovered.isEmpty {
                    tierSection(
                        label: "Weitere wichtige Earnings",
                        events: otherCovered,
                        tier: .covered
                    )
                }
            }
        }
    }

    private enum EventTier { case watchlist, anticipated, covered }

    private func tierSection(label: String, events: [EarningsCalendarEvent], tier: EventTier) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NexoLabel(text: label, size: 9)
            VStack(spacing: 8) {
                ForEach(events) { event in
                    eventRow(event, tier: tier)
                }
            }
        }
    }

    private func eventRow(_ event: EarningsCalendarEvent, tier: EventTier) -> some View {
        let p = profile(for: event.symbol)
        let logoURL = p?.logoURL.flatMap { URL(string: $0) }

        return HStack(spacing: 12) {
            if tier == .watchlist {
                Rectangle()
                    .fill(NexoColor.primaryFixed)
                    .frame(width: 3, height: 38)
            }
            LogoView(url: logoURL, fallback: event.symbol, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.symbol)
                        .font(NexoFont.space(16, weight: .bold))
                        .tracking(-0.02 * 16)
                        .foregroundStyle(.white)
                    if tier == .anticipated {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(NexoColor.primaryFixed)
                    }
                }
                Text(secondLine(for: event, profile: p))
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
            if let estLabel = estimateLabel(event) {
                Text(estLabel)
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.10 * 11)
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
        }
        .padding(.horizontal, tier == .watchlist ? 12 : 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground(for: tier))
        .overlay(rowOverlay(for: tier))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func rowBackground(for tier: EventTier) -> Color {
        switch tier {
        case .watchlist:   return NexoColor.surfaceLow
        case .anticipated: return NexoColor.primaryFixed.opacity(0.05)
        case .covered:     return NexoColor.surfaceLow
        }
    }

    @ViewBuilder
    private func rowOverlay(for tier: EventTier) -> some View {
        if tier == .anticipated {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(NexoColor.primaryFixed.opacity(0.15), lineWidth: 1)
        } else {
            EmptyView()
        }
    }

    /// "Apple Inc. · Nach Börsenschluss" when both name and session are known,
    /// "Apple Inc." or "Nach Börsenschluss" when only one is, "—" as fallback.
    private func secondLine(for event: EarningsCalendarEvent, profile: CompanyProfile?) -> String {
        let name = profile?.name
        let session = event.sessionLabel
        switch (name, session) {
        case let (n?, s?): return "\(n) · \(s)"
        case let (n?, nil): return n
        case let (nil, s?): return s
        default:            return "—"
        }
    }

    /// Compact "EPS 0.42" style suffix when an estimate is available.
    private func estimateLabel(_ event: EarningsCalendarEvent) -> String? {
        if let eps = event.epsEstimate {
            return "EPS \(String(format: "%.2f", eps))"
        }
        if let rev = event.revenueEstimate, rev > 0 {
            let billions = rev / 1_000_000_000
            if billions >= 1 { return "REV \(String(format: "%.1fB", billions))" }
            return "REV \(String(format: "%.0fM", rev / 1_000_000))"
        }
        return nil
    }

    private func sortedEvents(on date: Date) -> [EarningsCalendarEvent] {
        events(on: date).sorted { lhs, rhs in
            // Larger revenue estimate first within the same tier — proxy for "big company".
            let lr = lhs.revenueEstimate ?? 0
            let rr = rhs.revenueEstimate ?? 0
            return lr > rr
        }
    }

    private func eventCountLabel(_ count: Int) -> String {
        let suffix = count == 1 ? "Eintrag" : "Einträge"
        return "\(count) \(suffix)"
    }

    // MARK: - Helpers

    private func events(on date: Date) -> [EarningsCalendarEvent] {
        let key = Self.dayKeyFormatter.string(from: date)
        return eventsByDateKey[key] ?? []
    }

    private func dayLabel(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Heute" }
        if calendar.isDateInTomorrow(date) { return "Morgen" }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "EEEE, d. MMMM"
        return fmt.string(from: date)
    }
}
