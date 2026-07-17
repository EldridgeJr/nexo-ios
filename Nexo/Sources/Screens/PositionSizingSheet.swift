import SwiftUI

/// Breakeven calculator for long calls and long puts.
///
/// Math:
///   breakeven (call) = strike + premium
///   breakeven (put)  = strike − premium
///   move %           = (breakeven − current) / current × 100   (signed)
///   total cost       = premium × 100 × contracts               (= max loss for long options)
struct PositionSizingSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var optionType: OptionType = .call
    @State private var priceText: String = ""
    @State private var strikeText: String = ""
    @State private var premiumText: String = ""
    @State private var contractsText: String = "1"
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case price, strike, premium, contracts }

    private enum OptionType: String, CaseIterable, Identifiable {
        case call, put
        var id: String { rawValue }
        var label: String { self == .call ? "Long Call" : "Long Put" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    introNote
                    typePicker
                    inputSection
                    Divider().background(NexoColor.outlineVariant.opacity(0.3))
                    resultSection
                    formulaNote
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Breakeven")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
                if hasAnyInput {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Zurücksetzen") { reset() }
                            .foregroundStyle(NexoColor.primaryFixed)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { focusedField = nil }
                        .foregroundStyle(NexoColor.primaryFixed)
                        .font(NexoFont.space(13, weight: .bold))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Intro

    private var introNote: some View {
        Text("Berechne den Breakeven-Kurs einer Long-Call- oder Long-Put-Position und sieh, wie weit sich die Aktie bis zum Verfall bewegen muss.")
            .font(NexoFont.manrope(13))
            .foregroundStyle(NexoColor.onSurfaceVariant)
            .lineSpacing(2)
    }

    // MARK: - Type picker

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Optionstyp", size: 9)
            HStack(spacing: 8) {
                ForEach(OptionType.allCases) { type in
                    Button {
                        optionType = type
                    } label: {
                        Text(type.label)
                            .font(NexoFont.space(13, weight: .bold))
                            .foregroundStyle(optionType == type ? NexoColor.background : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(optionType == type ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Inputs

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            inputField(label: "Aktueller Kurs (USD)",
                       placeholder: "z. B. 261",
                       text: $priceText,
                       hint: "Wo die Aktie heute steht",
                       field: .price)
            inputField(label: "Strike-Preis (USD)",
                       placeholder: "z. B. 265",
                       text: $strikeText,
                       hint: "Strike der Option",
                       field: .strike)
            inputField(label: "Prämie pro Aktie (USD)",
                       placeholder: "z. B. 8,00",
                       text: $premiumText,
                       hint: "Mid-Preis der Option (nicht × 100)",
                       field: .premium)
            inputField(label: "Kontrakte",
                       placeholder: "z. B. 1",
                       text: $contractsText,
                       hint: "1 Kontrakt = 100 Aktien",
                       field: .contracts,
                       integer: true)
        }
    }

    private func inputField(label: String,
                            placeholder: String,
                            text: Binding<String>,
                            hint: String,
                            field: Field,
                            integer: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NexoLabel(text: label, size: 9)
            TextField(placeholder, text: text)
                .keyboardType(integer ? .numberPad : .decimalPad)
                .focused($focusedField, equals: field)
                .font(NexoFont.space(20, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(hint)
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceMuted)
        }
    }

    // MARK: - Results

    @ViewBuilder
    private var resultSection: some View {
        if let result = computed {
            VStack(alignment: .leading, spacing: 14) {
                NexoLabel(text: "Breakeven", color: NexoColor.primaryFixed)
                breakevenCard(result)
                statRow("Bewegung benötigt",
                        value: signedPercent(result.movePercent),
                        tint: result.movePercent >= 0 ? NexoColor.positive : NexoColor.negative)
                statRow("Richtung",
                        value: result.directionLabel)
                statRow("Gesamtkosten", value: usd(result.totalCost))
                statRow("Maximaler Verlust", value: usd(result.totalCost), tint: NexoColor.negative)
            }
        } else if let error = validationError {
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Hinweis", color: NexoColor.neutral)
                Text(error)
                    .font(NexoFont.manrope(13))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Breakeven", color: NexoColor.primaryFixed)
                Text("Fülle Kurs, Strike und Prämie aus, um den Breakeven zu sehen.")
                    .font(NexoFont.manrope(13))
                    .foregroundStyle(NexoColor.onSurfaceMuted)
            }
        }
    }

    private func breakevenCard(_ result: BreakevenResult) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(usd(result.breakeven))
                    .font(NexoFont.mono(44, weight: .bold))
                    .foregroundStyle(.white)
                NexoLabel(text: "Kurs bei Verfall", size: 9)
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            HStack(spacing: 0) {
                Rectangle().fill(NexoColor.primaryFixed).frame(width: 4)
                NexoColor.primaryFixed.opacity(0.05)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func statRow(_ label: String, value: String, tint: Color = .white) -> some View {
        HStack {
            Text(label)
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            Spacer()
            Text(value)
                .font(NexoFont.mono(14, weight: .bold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Footer

    private var formulaNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            NexoLabel(text: "Formel", size: 9)
            Text("""
            Long Call:  Strike + Prämie = Breakeven
            Long Put:   Strike − Prämie = Breakeven
            Gesamtkosten = Prämie × 100 × Kontrakte
            """)
                .font(NexoFont.space(11, weight: .bold))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .lineSpacing(3)
            Text("Bei einer Long-Position ist der maximale Verlust die gezahlte Prämie. Der Breakeven ist der Kurs, ab dem du bei Verfall in den Gewinnbereich kommst.")
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceMuted)
                .padding(.top, 4)
        }
    }

    // MARK: - Math

    private struct BreakevenResult {
        let breakeven: Double
        let movePercent: Double      // signed: + means stock must rise, − means fall
        let totalCost: Double
        let directionLabel: String
    }

    private var computed: BreakevenResult? {
        guard let price = parse(priceText), price > 0,
              let strike = parse(strikeText), strike > 0,
              let premium = parse(premiumText), premium > 0,
              let contracts = parseInt(contractsText), contracts > 0 else { return nil }

        let breakeven: Double
        let direction: String
        switch optionType {
        case .call:
            breakeven = strike + premium
            direction = "Aktie muss steigen"
        case .put:
            breakeven = strike - premium
            guard breakeven > 0 else { return nil }
            direction = "Aktie muss fallen"
        }
        let move = (breakeven - price) / price * 100
        return BreakevenResult(
            breakeven: breakeven,
            movePercent: move,
            totalCost: premium * 100 * Double(contracts),
            directionLabel: direction
        )
    }

    private var validationError: String? {
        let price = parse(priceText)
        let strike = parse(strikeText)
        let premium = parse(premiumText)
        guard price != nil, strike != nil, premium != nil else { return nil }
        if optionType == .put, let strike, let premium, strike - premium <= 0 {
            return "Die Prämie ist höher als der Strike — der Breakeven wäre negativ. Prüfe die Eingaben."
        }
        return nil
    }

    // MARK: - Helpers

    private var hasAnyInput: Bool {
        !priceText.isEmpty || !strikeText.isEmpty || !premiumText.isEmpty || contractsText != "1"
    }

    private func reset() {
        priceText = ""
        strikeText = ""
        premiumText = ""
        contractsText = "1"
        optionType = .call
    }

    private func parse(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func parseInt(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces))
    }

    private func usd(_ value: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return "$" + (f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
    }

    private func signedPercent(_ value: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        let sign = value >= 0 ? "+" : ""
        return sign + (f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)) + "%"
    }
}
