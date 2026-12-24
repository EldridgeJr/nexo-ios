import SwiftUI

// MARK: - Label (uppercase microtype)

struct NexoLabel: View {
    let text: String
    var size: CGFloat = 10
    var tracking: CGFloat = 0.20   // em
    var color: Color = NexoColor.onSurfaceVariant

    var body: some View {
        Text(text.uppercased())
            .font(NexoFont.space(size, weight: .bold))
            .tracking(tracking * size)
            .foregroundStyle(color)
            .textCase(.uppercase)
    }
}

// MARK: - Pill

enum PillTone {
    case up, down, warn, solid, neutral, active, triggered, disabled

    var background: Color {
        switch self {
        case .up:        return NexoColor.positive.opacity(0.1)
        case .down:      return NexoColor.negative.opacity(0.1)
        case .warn:      return NexoColor.neutral.opacity(0.1)
        case .solid:     return NexoColor.primaryFixed
        case .neutral:   return NexoColor.surfaceTop
        case .active:    return NexoColor.positive.opacity(0.2)
        case .triggered: return NexoColor.tertiaryContainer.opacity(0.2)
        case .disabled:  return NexoColor.surfaceTop
        }
    }

    var foreground: Color {
        switch self {
        case .up:        return NexoColor.positive
        case .down:      return NexoColor.negative
        case .warn:      return NexoColor.neutral
        case .solid:     return NexoColor.onPrimaryFixed
        case .neutral:   return NexoColor.onSurfaceVariant
        case .active:    return NexoColor.positive
        case .triggered: return NexoColor.neutral
        case .disabled:  return NexoColor.onSurfaceVariant
        }
    }
}

struct Pill<Content: View>: View {
    let tone: PillTone
    var outline: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 4) {
            content
        }
        .font(NexoFont.space(10, weight: .bold))
        .tracking(0.12 * 10)
        .textCase(.uppercase)
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(tone.background)
        )
        .overlay(
            outline
                ? RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(tone.foreground.opacity(0.19), lineWidth: 1)
                : nil
        )
    }
}

struct PillText: View {
    let text: String
    let tone: PillTone
    var outline: Bool = false

    var body: some View {
        Pill(tone: tone, outline: outline) {
            Text(text.uppercased())
        }
    }
}

// MARK: - Delta chip

struct DeltaChip: View {
    let value: Double

    private var isUp: Bool { value >= 0 }
    private var formatted: String {
        let raw = String(format: "%.2f", value)
        let swapped = raw.replacingOccurrences(of: ".", with: ",")
        return (value > 0 ? "+" : "") + swapped + "%"
    }

    var body: some View {
        Pill(tone: isUp ? .up : .down) {
            Image(systemName: isUp ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 10, weight: .bold))
            Text(formatted)
                .font(NexoFont.mono(11, weight: .bold))
        }
    }
}

// MARK: - Ticker tile

struct TickerTile: View {
    let ticker: String
    var tone: PillTone = .neutral
    var size: CGFloat = 44

    private var color: Color {
        switch tone {
        case .up, .active:        return NexoColor.positive
        case .down:               return NexoColor.negative
        case .warn, .triggered:   return NexoColor.neutral
        case .disabled:           return NexoColor.onSurfaceMuted
        default:                  return NexoColor.onSurfaceVariant
        }
    }

    var body: some View {
        Text(ticker)
            .font(NexoFont.space(max(10, size / 4), weight: .black))
            .tracking(-0.02 * (size / 4))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(NexoColor.surfaceTop)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

// MARK: - Live quote row (shared between Add/Edit alert)

/// Self-contained row that fetches the current Yahoo quote (regular + pre/post)
/// for a single symbol and displays it. Used inside the alert sheets so the user
/// sees real prices while picking a threshold.
struct LiveQuoteRow: View {
    let symbol: String
    let name: String
    let logoURL: URL?

    @State private var quote: ExtendedQuote?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                LogoView(url: logoURL, fallback: symbol, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(symbol)
                        .font(NexoFont.space(20, weight: .black))
                        .tracking(-0.02 * 20)
                        .foregroundStyle(.white)
                    Text(name)
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
            }

            if let q = quote, let price = q.regularPrice, let change = q.regularChangePercent {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        NexoLabel(text: "Aktuell", size: 9, tracking: 0.18)
                        Text("$\(String(format: "%.2f", price))")
                            .font(NexoFont.space(22, weight: .bold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text(formattedPercent(change))
                            .font(NexoFont.space(11, weight: .bold))
                            .foregroundStyle(change >= 0 ? NexoColor.positive : NexoColor.negative)
                    }
                    Spacer()
                    extendedColumn(quote: q)
                }
            } else if isLoading {
                Text("Kurs wird geladen …")
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)
            } else {
                Text("Kein Kurs verfügbar.")
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceMuted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NexoColor.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .task(id: symbol) { await fetchQuote() }
    }

    @ViewBuilder
    private func extendedColumn(quote: ExtendedQuote) -> some View {
        if let label = quote.marketState.label, let priced = quote.extendedPrice {
            VStack(alignment: .trailing, spacing: 2) {
                NexoLabel(text: label, size: 9, tracking: 0.18)
                Text("$\(String(format: "%.2f", priced.price))")
                    .font(NexoFont.space(16, weight: .bold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text(formattedPercent(priced.changePercent))
                    .font(NexoFont.space(10, weight: .bold))
                    .foregroundStyle(priced.changePercent >= 0 ? NexoColor.positive : NexoColor.negative)
            }
        }
    }

    private func formattedPercent(_ value: Double) -> String {
        let sign = value > 0 ? "+" : ""
        let raw = String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
        return "\(sign)\(raw)%"
    }

    private func fetchQuote() async {
        isLoading = true
        defer { isLoading = false }
        let result = try? await YahooOptionsClient.shared.quotes(symbols: [symbol])
        quote = result?.first
    }
}

// MARK: - Segmented control

struct SegmentedControl<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { option in
                let active = option.value == selection
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = option.value }
                } label: {
                    Text(option.title.uppercased())
                        .font(NexoFont.space(10, weight: .bold))
                        .tracking(0.2 * 10)
                        .foregroundStyle(active ? .white : NexoColor.onSurfaceVariant)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(active ? Color.white.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 2, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(NexoColor.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

// MARK: - Button

enum NexoButtonVariant { case primary, secondary, tertiary, destructive, dark }

struct NexoButton: View {
    let title: String
    var icon: String? = nil
    var variant: NexoButtonVariant = .primary
    var block: Bool = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .bold))
                }
                Text(title.uppercased())
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.2 * 11)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: block ? .infinity : nil)
            .foregroundStyle(foreground)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var background: Color {
        switch variant {
        case .primary:     return NexoColor.primaryFixed
        case .secondary:   return NexoColor.surfaceTop
        case .tertiary:    return .clear
        case .destructive: return .clear
        case .dark:        return NexoColor.surfaceTop
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary:     return NexoColor.onPrimaryFixed
        case .secondary:   return .white
        case .tertiary:    return NexoColor.primaryFixed
        case .destructive: return NexoColor.negative
        case .dark:        return .white
        }
    }
}
