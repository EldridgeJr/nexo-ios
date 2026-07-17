import SwiftUI

/// Form to log a closed option trade. In create mode "Karte erstellen" saves the
/// trade and pushes the generated P&L card. In edit mode (an existing trade passed
/// in) it pre-fills every field, saves via `update`, and calls `onSaved` then dismisses.
struct AddTradeSheet: View {
    @EnvironmentObject private var store: TradesStore
    @Environment(\.dismiss) private var dismiss

    /// When set, the form edits this trade instead of creating a new one.
    private let editingTrade: Trade?
    /// Called after a successful edit-save (not used in create mode).
    private let onSaved: ((Trade) -> Void)?

    @State private var symbol: String
    @State private var companyName: String?
    @State private var logoString: String?
    @State private var lookupTask: Task<Void, Never>?

    @State private var right: OptionRight
    @State private var strikeText: String
    @State private var expiration: Date

    @State private var entryText: String
    @State private var exitText: String
    @State private var entryCommissionText: String // optional broker commission (buy)
    @State private var exitCommissionText: String  // optional broker commission (sell)
    @State private var entryCostText: String   // optional exact paid amount (total)
    @State private var exitProceedsText: String // optional exact received amount (total)
    @State private var contracts: Int
    @State private var openDate: Date
    @State private var closeDate: Date

    @State private var createdTrade: Trade?

    init(editingTrade: Trade? = nil, onSaved: ((Trade) -> Void)? = nil) {
        self.editingTrade = editingTrade
        self.onSaved = onSaved

        let t = editingTrade
        _symbol = State(initialValue: t?.symbol ?? "")
        _companyName = State(initialValue: t?.companyName)
        _logoString = State(initialValue: t?.logoURLString)
        _right = State(initialValue: t?.right ?? .call)
        _strikeText = State(initialValue: t.map { Self.numString($0.strike) } ?? "")
        _expiration = State(initialValue: t?.expiration ?? (Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()))
        _entryText = State(initialValue: t.map { Self.numString($0.entryPremium) } ?? "")
        _exitText = State(initialValue: t.map { Self.numString($0.exitPremium) } ?? "")
        _entryCommissionText = State(initialValue: t?.entryCommission.map { Self.numString($0) } ?? "")
        _exitCommissionText = State(initialValue: t?.exitCommission.map { Self.numString($0) } ?? "")
        _entryCostText = State(initialValue: t?.entryCostOverride.map { Self.numString($0) } ?? "")
        _exitProceedsText = State(initialValue: t?.exitProceedsOverride.map { Self.numString($0) } ?? "")
        _contracts = State(initialValue: t?.contracts ?? 1)
        _openDate = State(initialValue: t?.openDate ?? (Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()))
        _closeDate = State(initialValue: t?.closeDate ?? Date())
    }

    private var isEditing: Bool { editingTrade != nil }

    /// Round-trippable string for a numeric text field (German comma).
    private static func numString(_ v: Double) -> String {
        if v == v.rounded() { return String(Int(v)) }
        return String(v).replacingOccurrences(of: ".", with: ",")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    symbolSection
                    typeSection
                    strikeExpirySection
                    premiumsSection
                    contractsSection
                    datesSection
                    previewSection
                }
                .padding(20)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle(isEditing ? "Trade bearbeiten" : "Options-Trade erfassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                        .foregroundStyle(NexoColor.primaryFixed)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Speichern" : "Karte erstellen") { confirm() }
                        .foregroundStyle(canCreate ? NexoColor.primaryFixed : NexoColor.onSurfaceMuted)
                        .disabled(!canCreate)
                }
            }
            .navigationDestination(item: $createdTrade) { trade in
                PnLCardContent(trade: trade)
                    .navigationTitle("Deine Karte")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { dismiss() }
                                .foregroundStyle(NexoColor.primaryFixed)
                        }
                    }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    // MARK: - Symbol

    private var symbolSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Basiswert")
            TextField("", text: $symbol, prompt: Text("Ticker, z.B. NVDA").foregroundStyle(NexoColor.onSurfaceMuted))
                .font(NexoFont.space(16, weight: .bold))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled(true)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .onChange(of: symbol) { _, newValue in scheduleLookup(newValue) }
            if let companyName {
                Text(companyName)
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
        }
    }

    // MARK: - Call / Put

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Typ")
            HStack(spacing: 8) {
                ForEach(OptionRight.allCases) { r in
                    Button { right = r } label: {
                        Text(r.label)
                            .font(NexoFont.space(13, weight: .bold))
                            .foregroundStyle(right == r ? NexoColor.onPrimaryFixed : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(right == r ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Strike + Verfall

    private var strikeExpirySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Strike")
                decimalField($strikeText, placeholder: "z.B. 120")
            }
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Verfall")
                datePicker($expiration)
            }
        }
    }

    // MARK: - Premiums

    private var premiumsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Kaufpreis (Prämie pro Aktie)")
                decimalField($entryText, placeholder: "z.B. 2,50")
            }
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Verkaufspreis (Prämie pro Aktie)")
                decimalField($exitText, placeholder: "z.B. 3,80")
            }

            // Optional broker commissions — added to cost / subtracted from proceeds.
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    NexoLabel(text: "Kommission Kauf")
                    decimalField($entryCommissionText, placeholder: "z.B. 4,78")
                }
                VStack(alignment: .leading, spacing: 8) {
                    NexoLabel(text: "Kommission Verkauf")
                    decimalField($exitCommissionText, placeholder: "z.B. 8,46")
                }
            }
            Text("Optional: Broker-Kommissionen (z.B. aus IBKR Trade Details) — werden automatisch eingerechnet.")
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .fixedSize(horizontal: false, vertical: true)

            // Optional exact totals — override the premium math (e.g. incl. fees).
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Genauer Kaufbetrag (optional)")
                decimalField($entryCostText, placeholder: placeholderEntryCost)
            }
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Genauer Verkaufsbetrag (optional)")
                decimalField($exitProceedsText, placeholder: placeholderExitProceeds)
            }
            Text("Leer lassen = aus Prämie × 100 × Kontrakte + Kommission berechnet. Eingetragen = genauer Betrag (überschreibt alles).")
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Show the auto-computed total (incl. commission) as the placeholder so the
    /// user sees the default.
    private var placeholderEntryCost: String {
        guard let p = parse(entryText) else { return "z.B. 250" }
        return "Standard: " + totalString(p * 100 * Double(contracts) + (parse(entryCommissionText) ?? 0))
    }
    private var placeholderExitProceeds: String {
        guard let p = parse(exitText) else { return "z.B. 380" }
        return "Standard: " + totalString(p * 100 * Double(contracts) - (parse(exitCommissionText) ?? 0))
    }
    private func totalString(_ v: Double) -> String {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "de_DE")
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 2
        return (nf.string(from: NSNumber(value: v)) ?? "\(v)") + " $"
    }

    // MARK: - Contracts

    private var contractsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Kontrakte")
            HStack {
                Stepper(value: $contracts, in: 1...99999) {
                    Text("\(contracts)")
                        .font(NexoFont.space(16, weight: .bold))
                        .foregroundStyle(.white)
                }
                .tint(NexoColor.primaryFixed)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    // MARK: - Dates

    private var datesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Gekauft am")
                datePicker($openDate)
            }
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Verkauft am")
                datePicker($closeDate)
            }
        }
    }

    // MARK: - Preview

    @ViewBuilder
    private var previewSection: some View {
        if let trade = buildTrade() {
            let color = trade.isWin ? NexoColor.positive : NexoColor.negative
            VStack(alignment: .leading, spacing: 10) {
                NexoLabel(text: "Vorschau")
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Formatter.percent(trade.pnlPercent))
                        .font(NexoFont.space(28, weight: .black))
                        .foregroundStyle(color)
                    Text(signedMoney(trade.pnlAbsolute))
                        .font(NexoFont.mono(15, weight: .bold))
                        .foregroundStyle(color)
                    Spacer()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NexoColor.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    // MARK: - Reusable field builders

    private func decimalField(_ text: Binding<String>, placeholder: String) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(NexoColor.onSurfaceMuted))
            .font(NexoFont.space(16, weight: .bold))
            .foregroundStyle(.white)
            .keyboardType(.decimalPad)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func datePicker(_ date: Binding<Date>) -> some View {
        DatePicker("", selection: date, displayedComponents: .date)
            .labelsHidden()
            .datePickerStyle(.compact)
            .environment(\.locale, Locale(identifier: "de_DE"))
            .tint(NexoColor.primaryFixed)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Derived

    private var cleanSymbol: String { symbol.trimmingCharacters(in: .whitespaces).uppercased() }

    private func parse(_ s: String) -> Double? {
        let v = Double(s.replacingOccurrences(of: ",", with: "."))
        return (v ?? 0) > 0 ? v : nil
    }

    private var canCreate: Bool {
        !cleanSymbol.isEmpty && parse(strikeText) != nil && parse(entryText) != nil
            && parse(exitText) != nil && contracts >= 1
    }

    private func buildTrade() -> Trade? {
        guard !cleanSymbol.isEmpty,
              let strike = parse(strikeText),
              let entry = parse(entryText),
              let exit = parse(exitText) else { return nil }
        // Preserve the existing id + custom background when editing.
        return Trade(
            id: editingTrade?.id ?? UUID().uuidString,
            symbol: cleanSymbol,
            companyName: companyName,
            logoURLString: logoString,
            right: right,
            strike: strike,
            expiration: expiration,
            entryPremium: entry,
            exitPremium: exit,
            contracts: contracts,
            entryCostOverride: parse(entryCostText),
            exitProceedsOverride: parse(exitProceedsText),
            entryCommission: parse(entryCommissionText),
            exitCommission: parse(exitCommissionText),
            openDate: openDate,
            closeDate: closeDate,
            backgroundImageName: editingTrade?.backgroundImageName,
            backgroundInColor: editingTrade?.backgroundInColor,
            backgroundGrain: editingTrade?.backgroundGrain
        )
    }

    private func signedMoney(_ v: Double) -> String {
        (v >= 0 ? "+" : "−") + Formatter.usd(abs(v))
    }

    // MARK: - Actions

    private func scheduleLookup(_ raw: String) {
        lookupTask?.cancel()
        companyName = nil
        logoString = nil
        let sym = raw.trimmingCharacters(in: .whitespaces).uppercased()
        guard sym.count >= 1 else { return }
        lookupTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if Task.isCancelled { return }
            if let result = await store.lookupProfile(symbol: sym), !Task.isCancelled {
                companyName = result.name
                logoString = result.logo
            }
        }
    }

    private func confirm() {
        guard let trade = buildTrade() else { return }
        if isEditing {
            store.update(trade)
            onSaved?(trade)
            dismiss()
        } else {
            store.add(trade)
            createdTrade = trade
        }
    }
}
