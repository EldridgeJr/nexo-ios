import SwiftUI

struct AddAlertSheet: View {
    @EnvironmentObject private var alerts: AlertsStore
    @Environment(\.dismiss) private var dismiss

    // Search state
    @State private var query: String = ""
    @State private var searchResults: [SymbolSearchResult] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    // Selection
    @State private var selected: SymbolSearchResult?

    // Form fields
    @State private var type: AlertType = .price
    @State private var direction: AlertDirection = .above
    @State private var thresholdText: String = ""
    @State private var daysBefore: Int = 3
    @State private var note: String = ""
    @State private var submitting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if selected == nil {
                        searchSection
                    } else {
                        selectedHeader
                        formFields
                    }
                }
                .padding(20)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Neuer Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                if selected != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Erstellen") { Task { await create() } }
                            .disabled(!isValid || submitting)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Search

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Ticker suchen")
            searchField

            if isSearching {
                ProgressView()
                    .tint(NexoColor.primaryFixed)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
            } else if !filteredResults.isEmpty {
                LazyVStack(spacing: 8) {
                    ForEach(filteredResults) { result in
                        resultRow(result)
                    }
                }
            } else if !query.isEmpty {
                Text("Keine Treffer für „\(query.trimmingCharacters(in: .whitespaces))“.")
                    .font(NexoFont.manrope(13))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                    .padding(.top, 12)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tippe einen Ticker oder Firmennamen ein.")
                        .font(NexoFont.manrope(13))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                    Text("Beispiele: NVDA, TSLA, Microsoft")
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceMuted)
                }
                .padding(.top, 8)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(NexoColor.onSurfaceMuted)
            TextField("", text: $query, prompt: Text("Ticker oder Firmenname").foregroundStyle(NexoColor.onSurfaceMuted))
                .font(NexoFont.manrope(14))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onChange(of: query) { _, newValue in scheduleSearch(newValue) }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NexoColor.onSurfaceMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    /// Accept common stocks, ADRs, and ETPs (ETFs/ETNs like XLE, GLD, USO, BNO).
    private let allowedTypes: Set<String> = [
        "common stock", "etp", "ads", "adrc",
    ]

    private var filteredResults: [SymbolSearchResult] {
        searchResults
            .filter { !$0.symbol.contains(".") }
            .filter { allowedTypes.contains($0.type.lowercased()) || $0.type.isEmpty }
    }

    private func resultRow(_ r: SymbolSearchResult) -> some View {
        Button {
            selected = r
            query = ""
            searchResults = []
        } label: {
            HStack(spacing: 14) {
                TickerTile(ticker: r.symbol, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.symbol)
                        .font(NexoFont.space(16, weight: .black))
                        .tracking(-0.02 * 16)
                        .foregroundStyle(.white)
                    Text(r.description)
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(NexoColor.onSurfaceMuted)
            }
            .padding(12)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Selected header (with live quote + change ticker)

    @ViewBuilder
    private var selectedHeader: some View {
        if let s = selected {
            VStack(alignment: .leading, spacing: 12) {
                LiveQuoteRow(symbol: s.symbol, name: s.description, logoURL: nil)
                Button {
                    selected = nil
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .bold))
                        Text("Ticker ändern")
                            .font(NexoFont.space(11, weight: .bold))
                            .tracking(0.18 * 11)
                    }
                    .foregroundStyle(NexoColor.primaryFixed)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Form fields

    private var formFields: some View {
        VStack(alignment: .leading, spacing: 24) {
            typePicker
            if type.requiresThreshold { thresholdField }
            if type.requiresDirection { directionField }
            if type.requiresDaysBefore { daysBeforeField }
            noteField
        }
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Typ")
            HStack(spacing: 8) {
                ForEach(AlertType.allCases) { t in
                    Button { type = t } label: {
                        VStack(spacing: 6) {
                            Image(systemName: t.icon)
                                .font(.system(size: 16, weight: .bold))
                            Text(t.label.uppercased())
                                .font(NexoFont.space(10, weight: .bold))
                                .tracking(0.15 * 10)
                        }
                        .foregroundStyle(type == t ? NexoColor.onPrimaryFixed : NexoColor.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(type == t ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var thresholdField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: type == .score ? "Score-Schwelle" : "Kursschwelle (USD)")
            TextField(type == .score ? "0–100" : "z. B. 145.50", text: $thresholdText)
                .keyboardType(.decimalPad)
                .font(NexoFont.space(20, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var directionField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Richtung")
            HStack(spacing: 8) {
                ForEach(AlertDirection.allCases) { d in
                    Button { direction = d } label: {
                        Text(d.label.uppercased())
                            .font(NexoFont.space(11, weight: .bold))
                            .tracking(0.18 * 11)
                            .foregroundStyle(direction == d ? NexoColor.onPrimaryFixed : NexoColor.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(direction == d ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var daysBeforeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Erinnerung (Tage vor Earnings)")
            Stepper(value: $daysBefore, in: 1...14) {
                Text("\(daysBefore) Tag\(daysBefore == 1 ? "" : "e")")
                    .font(NexoFont.space(16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Notiz (optional)")
            TextField("z. B. Watchlist-Idee, Position", text: $note)
                .font(NexoFont.manrope(14))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    // MARK: - Search runner

    private func scheduleSearch(_ q: String) {
        searchTask?.cancel()
        let trimmed = q.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            searchResults = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            await runSearch(trimmed)
        }
    }

    private func runSearch(_ q: String) async {
        isSearching = true
        defer { isSearching = false }
        do {
            let resp = try await FinnhubClient.shared.search(query: q)
            if !Task.isCancelled { searchResults = resp.result }
        } catch {
            searchResults = []
        }
    }

    // MARK: - Validation + submission

    private var isValid: Bool {
        guard selected != nil else { return false }
        if type.requiresThreshold {
            return Double(thresholdText.replacingOccurrences(of: ",", with: ".")) != nil
        }
        return true
    }

    private func create() async {
        guard let selected else { return }
        submitting = true
        defer { submitting = false }
        let threshold = Double(thresholdText.replacingOccurrences(of: ",", with: "."))
        let body = AlertCreateRequest(
            type: type,
            symbol: selected.symbol.uppercased(),
            direction: type.requiresDirection ? direction : nil,
            threshold: type.requiresThreshold ? threshold : nil,
            daysBefore: type.requiresDaysBefore ? daysBefore : nil,
            note: note.isEmpty ? nil : note
        )
        await alerts.create(body)
        dismiss()
    }
}
