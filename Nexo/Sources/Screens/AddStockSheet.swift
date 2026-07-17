import SwiftUI

struct AddStockSheet: View {
    @EnvironmentObject private var store: WatchlistStore
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var results: [SymbolSearchResult] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                searchField
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                if let errorMessage {
                    Text(errorMessage)
                        .font(NexoFont.manrope(13))
                        .foregroundStyle(NexoColor.negative)
                        .padding(.horizontal, 20)
                }

                if isSearching {
                    ProgressView()
                        .tint(NexoColor.primaryFixed)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 16)
                } else if !results.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredResults) { result in
                                resultRow(result)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                } else if !query.isEmpty {
                    emptyState
                } else {
                    hintState
                }

                Spacer(minLength: 0)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Aktie hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                        .foregroundStyle(NexoColor.primaryFixed)
                }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    // MARK: - Pieces

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(NexoColor.onSurfaceMuted)
            TextField("", text: $query, prompt: Text("Ticker oder Firmenname").foregroundStyle(NexoColor.onSurfaceMuted))
                .font(NexoFont.manrope(14))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled(true)
                .submitLabel(.search)
                .onChange(of: query) { _, newValue in
                    scheduleSearch(newValue)
                }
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
    /// Excludes warrants, rights, preferreds, and similar.
    private let allowedTypes: Set<String> = [
        "common stock", "etp", "ads", "adrc",
    ]

    private var filteredResults: [SymbolSearchResult] {
        // Free-tier Finnhub returns mixed exchanges — surface US common stocks first.
        results
            .filter { !$0.symbol.contains(".") }
            .filter { allowedTypes.contains($0.type.lowercased()) || $0.type.isEmpty }
    }

    private func resultRow(_ r: SymbolSearchResult) -> some View {
        let alreadyAdded = store.symbols.contains(r.symbol)
        return Button {
            store.add(r.symbol)
            dismiss()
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
                if alreadyAdded {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(NexoColor.primaryFixed)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(NexoColor.primaryFixed)
                }
            }
            .padding(12)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(alreadyAdded)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28))
                .foregroundStyle(NexoColor.outlineVariant)
            Text("Keine Treffer für „\(query)".trimmingCharacters(in: .whitespaces) + "“")
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
    }

    private var hintState: some View {
        VStack(spacing: 8) {
            Text("Nach Ticker oder Firmenname suchen.")
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            Text("Beispiele: NVDA, TSLA, Microsoft")
                .font(NexoFont.manrope(12))
                .foregroundStyle(NexoColor.onSurfaceMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    // MARK: - Search

    private func scheduleSearch(_ q: String) {
        searchTask?.cancel()
        let trimmed = q.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            results = []
            errorMessage = nil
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
        errorMessage = nil
        defer { isSearching = false }
        do {
            let resp = try await FinnhubClient.shared.search(query: q)
            if !Task.isCancelled {
                results = resp.result
            }
        } catch {
            errorMessage = error.localizedDescription
            results = []
        }
    }
}
