import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

/// Everything the card prints, already formatted. Built from a single trade, a month or a year.
struct PnLCardData: Equatable {
    struct Stat: Equatable, Identifiable {
        let label: String
        let value: String
        let accent: Bool
        var id: String { label }
    }
    struct ChipPart: Equatable {
        let text: String
        let bright: Bool
    }
    struct Bar: Equatable {
        let label: String
        /// Relative to the largest bar, -1...1. Never the amount itself.
        let value: Double
    }

    let pill: String
    let pillIsUp: Bool
    let chipParts: [ChipPart]
    let period: String
    let isProfit: Bool
    let percent: String
    /// Nil on cards shared without amounts.
    let amount: String?
    let stats: [Stat]
    let date: String
    /// Monthly results, on the year card only.
    var bars: [Bar] = []
}

extension PnLCardData {
    /// Setting shared by all cards. Without amounts, a card also leaves out the number of
    /// contracts, since premium × contracts would give the amount away.
    static let hidesAmountsKey = "nexo_card_hide_amounts"

    init(trade: Trade, hidesAmounts: Bool = false) {
        let strike = trade.strike == floor(trade.strike)
            ? "$\(Int(trade.strike))" : "$" + String(format: "%.1f", trade.strike)
        let percent = Self.percent(trade.pnlPercent)
        self.init(
            pill: trade.right.label.uppercased(),
            pillIsUp: trade.right == .call,
            chipParts: [
                .init(text: trade.symbol, bright: true),
                .init(text: "\(strike) Strike", bright: true),
                .init(text: "Exp. \(Self.date("MMM d, yyyy", trade.expiration))", bright: false),
            ] + (hidesAmounts ? [] : [.init(text: "\(trade.contracts)× Contracts", bright: false)]),
            period: Self.date("MMMM yyyy", trade.closeDate),
            isProfit: trade.pnlAbsolute >= 0,
            percent: percent,
            amount: hidesAmounts ? nil : Self.signedMoney(trade.pnlAbsolute, .usd),
            stats: hidesAmounts ? [
                .init(label: "P&L %", value: percent, accent: true),
                .init(label: "Entry Price", value: Self.price(trade.entryPremium), accent: false),
                .init(label: "Exit Price", value: Self.price(trade.exitPremium), accent: true),
            ] : [
                .init(label: "P&L %", value: percent, accent: true),
                .init(label: "Premium (Cost)", value: Self.money(trade.costBasis, .usd), accent: false),
                .init(label: "Current Value", value: Self.money(trade.proceeds, .usd), accent: true),
            ],
            date: Self.date("MMM d, yyyy", trade.closeDate)
        )
    }

    init(month: MonthDetail, hidesAmounts: Bool = false) {
        let percent = month.percent.map(Self.percent) ?? "–"
        self.init(
            pill: "MONTH",
            pillIsUp: month.amount >= 0,
            chipParts: [
                .init(text: "Options", bright: true),
                .init(text: month.closingCount == 1 ? "1 Trade" : "\(month.closingCount) Trades", bright: true),
            ] + (hidesAmounts ? [] : [.init(text: "\(Int(month.quantity.rounded()))× Contracts", bright: false)]),
            period: Self.date("MMMM yyyy", Self.day(month.firstDay)),
            isProfit: month.amount >= 0,
            percent: percent,
            amount: hidesAmounts ? nil : Self.signedMoney(month.amount, month.currency),
            stats: Self.stats(percent: percent, trades: month.closingCount, winRate: month.winRate),
            date: Self.span(month.firstDay, month.lastDay)
        )
    }

    init(year: YearSummary, hidesAmounts: Bool = false) {
        let percent = year.percent.map(Self.percent) ?? "–"
        let largest = year.monthAmounts.map(abs).max() ?? 0
        self.init(
            pill: "YEAR",
            pillIsUp: year.amount >= 0,
            chipParts: [
                .init(text: "Options", bright: true),
                .init(text: year.closingCount == 1 ? "1 Trade" : "\(year.closingCount) Trades", bright: true),
            ] + (hidesAmounts ? [] : [.init(text: "\(Int(year.quantity.rounded()))× Contracts", bright: false)]),
            period: "\(year.year)",
            isProfit: year.amount >= 0,
            percent: percent,
            amount: hidesAmounts ? nil : Self.signedMoney(year.amount, year.currency),
            stats: Self.stats(percent: percent, trades: year.closingCount, winRate: year.winRate),
            date: Self.span(year.firstDay, year.lastDay),
            bars: zip(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], year.monthAmounts)
                .map { Bar(label: $0, value: largest == 0 ? 0 : $1 / largest) }
        )
    }

    private static func stats(percent: String, trades: Int, winRate: Double) -> [Stat] {
        [
            .init(label: "P&L %", value: percent, accent: true),
            .init(label: "Trades", value: "\(trades)", accent: false),
            .init(label: "Win Rate", value: "\(Int((winRate * 100).rounded()))%", accent: true),
        ]
    }

    // MARK: Formatting

    /// "Apr 2 – Apr 9, 2026"
    private static func span(_ first: String, _ last: String) -> String {
        first == last
            ? date("MMM d, yyyy", day(first))
            : "\(date("MMM d", day(first))) – \(date("MMM d, yyyy", day(last)))"
    }

    private static func date(_ format: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = format
        return f.string(from: date)
    }

    /// "2026-04-07" → local date, for formatting only.
    private static func day(_ text: String) -> Date {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return .distantPast }
        return Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .distantPast
    }

    // U+2212 minus for negatives, tabular-friendly. Exact amounts with grouping
    // ("$1,860") — K-abbreviation only from 100K up, where rounding is negligible.
    private static func money(_ n: Double, _ currency: PnLCurrency) -> String {
        let neg = n < 0
        let abs = Swift.abs(n)
        let symbol = currency == .eur ? "€" : "$"
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "en_US")
        nf.numberStyle = .decimal
        let body: String
        if abs >= 100_000 {
            let r = (abs / 100).rounded() / 10
            nf.maximumFractionDigits = 1
            body = symbol + (nf.string(from: NSNumber(value: r)) ?? "\(r)") + "K"
        } else {
            nf.maximumFractionDigits = 0
            body = symbol + (nf.string(from: NSNumber(value: abs.rounded())) ?? "\(Int(abs))")
        }
        return (neg ? "\u{2212}" : "") + body
    }

    private static func signedMoney(_ n: Double, _ currency: PnLCurrency) -> String {
        (n >= 0 ? "+" : "\u{2212}") + money(Swift.abs(n), currency)
    }

    /// Option price per share.
    private static func price(_ p: Double) -> String { "$" + String(format: "%.2f", p) }

    private static func percent(_ p: Double) -> String {
        (p >= 0 ? "+" : "\u{2212}") + String(format: "%.2f", Swift.abs(p)) + "%"
    }
}

/// The shareable profit/loss card for a closed option trade, a month or a year — "Kinetic Architect"
/// design (Nexo "Financial Futurism"). Rendered at native 1080×1920 (9:16) so
/// `ImageRenderer` produces a crisp social-share PNG; the preview scales it down.
///
/// Sentiment is derived from the numbers: profit → chartreuse, loss → coral.
/// Ported pixel-faithfully from design_handoff_pnl_share_card/pnl-card.jsx.
struct PnLCard: View {
    let data: PnLCardData
    var nickname: String = "Nexo Trader"
    var glow: CGFloat = 1.15
    /// Optional custom background photo. When set, the card shows a full-bleed,
    /// desaturated + darkened version with legibility scrims, and the abstract
    /// geometry is hidden (per the design handoff's `bgImage` mode).
    var backgroundImage: UIImage? = nil
    /// Keep the custom background photo in full color instead of desaturating it.
    var backgroundInColor: Bool = false
    /// Overlay a subtle film-grain texture on top of the custom background photo.
    var backgroundGrain: Bool = false
    /// Preloaded logo is unused in this design (card identifies via palette/type/geometry),
    /// kept for call-site compatibility.
    var logoImage: UIImage? = nil

    /// Native render size (9:16).
    static let size = CGSize(width: 1080, height: 1920)
    /// Corner radius at native scale (≈24pt once the card is shown ~0.3× on screen).
    static let cornerRadius: CGFloat = 80

    // MARK: - Palette
    private static let accentPos = Color(hex: 0xE3F70C)   // chartreuse "Ignition"
    private static let accentNeg = Color(hex: 0xFF7351)   // coral
    private var accent: Color { positive ? Self.accentPos : Self.accentNeg }
    private var accentSoftRGB: (Double, Double, Double) {
        positive ? (227, 247, 12) : (255, 115, 81)
    }

    private var positive: Bool { data.isProfit }

    var body: some View {
        ZStack {
            background
            if backgroundImage == nil {
                HexMeshGeometry(accent: accent)
            }
            // Film grain sits above the photo + legibility scrims (so it isn't washed
            // out by them) but below the text, keeping the copy crisp.
            if backgroundImage != nil && backgroundGrain {
                GrainOverlay()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipped()
            }
            content
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(hex: 0x0E0E0E))
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
    }

    // MARK: - Content column

    private var content: some View {
        VStack(spacing: 0) {
            ContractChip(pill: data.pill, pillIsUp: data.pillIsUp, parts: data.chipParts)

            // Hero block — optical center, nudged up by 20.
            VStack(alignment: .leading, spacing: 0) {
                micro(data.period, size: 26, tracking: 0.28, color: Color(hex: 0x9A9A98))
                    .padding(.bottom, 36)

                if !data.bars.isEmpty {
                    MonthBars(bars: data.bars)
                        .frame(height: 380)
                        .padding(.top, 12)
                }

                // PROFIT / LOSS row, seated low above the stat panel.
                HStack(spacing: 28) {
                    TrendArrow(positive: positive)
                        .fill(accent)
                        .frame(width: 84, height: 84)
                    micro(positive ? "PROFIT" : "LOSS", size: 34, tracking: 0.2, color: accent)
                }
                .padding(.top, data.bars.isEmpty ? 230 : 72)

                // Hero % + signed $ (amount centered under the %).
                VStack(alignment: .center, spacing: 0) {
                    Text(data.percent)
                        .font(sg(heroFontSize, .black))
                        .tracking(-0.03 * heroFontSize)
                        .foregroundStyle(accent)
                        .monospacedDigit()
                        .lineLimit(1)
                        // `Text` clips glyphs to its own line box, and the % in Space
                        // Grotesk Black overshoots it (lower-right circle) — so outer
                        // padding can't fix the cut. Give Text a taller line box via a
                        // fixed height (width still hugs the content) so the whole glyph
                        // fits before rasterizing.
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(height: heroFontSize * 1.3)
                        .shadow(color: accent.opacity(0.45 * glow), radius: 40 * glow)

                    if let amount = data.amount {
                        Text(amount)
                            .font(sg(72, .bold))
                            .tracking(-0.03 * 72)
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.top, 6)
                    }
                }
                .fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.top, -20)

            // Frosted stat panel.
            StatPanel(rows: data.stats, accent: accent)

            // Footer.
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(nickname)
                        .font(sg(30, .bold))
                        .tracking(-0.01 * 30)
                        .foregroundStyle(.white)
                    micro(data.date, size: 22, tracking: 0.2, color: Color(hex: 0x767575))
                }
                Spacer()
            }
            .padding(.top, 56)
        }
        .padding(80)
    }

    // MARK: - Background (base gradient + sentiment glow)

    private var background: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x121210), location: 0),
                    .init(color: Color(hex: 0x0E0E0E), location: 0.48),
                    .init(color: .black, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )

            // Custom photo: full-bleed, darkened (grayscale unless kept in color),
            // optional film grain, then two legibility scrims.
            if let bg = backgroundImage {
                Image(uiImage: bg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .grayscale(backgroundInColor ? 0 : 1)
                    .contrast(1.05)
                    .brightness(-0.18)          // ≈ brightness(0.42) on a normalized image
                    .clipped()

                LinearGradient(
                    stops: [
                        .init(color: Color(.sRGB, red: 8/255, green: 8/255, blue: 8/255, opacity: 0.55), location: 0),
                        .init(color: Color(.sRGB, red: 8/255, green: 8/255, blue: 8/255, opacity: 0.30), location: 0.30),
                        .init(color: Color(.sRGB, red: 8/255, green: 8/255, blue: 8/255, opacity: 0.78), location: 0.78),
                        .init(color: Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 0.94), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )

                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.30),
                        .init(color: Color.black.opacity(0.65), location: 1),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.40),
                    startRadius: 0,
                    endRadius: Self.size.width * 1.2
                )
            }

            // Sentiment glow — radial, anchored at 50% / 32%, flattened to an ellipse.
            let (r, g, b) = accentSoftRGB
            RadialGradient(
                stops: [
                    .init(color: Color(.sRGB, red: r/255, green: g/255, blue: b/255, opacity: 0.16 * glow), location: 0),
                    .init(color: Color(.sRGB, red: r/255, green: g/255, blue: b/255, opacity: 0.05 * glow), location: 0.35),
                    .init(color: .clear, location: 0.68),
                ],
                center: UnitPoint(x: 0.5, y: 0.32),
                startRadius: 0,
                endRadius: Self.size.width * 0.9
            )
            .scaleEffect(x: 1, y: 0.62, anchor: UnitPoint(x: 0.5, y: 0.32))
        }
    }

    // MARK: - Type

    /// Auto-fit hero font so the % string never overruns the 920pt content width.
    private var heroFontSize: CGFloat {
        let fit = 920 / (CGFloat(data.percent.count) * 0.60)
        return min(240, fit)
    }

    private func sg(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        Font.custom("Space Grotesk", fixedSize: size).weight(weight)
    }

    private func micro(_ text: String, size: CGFloat, tracking: CGFloat, color: Color, weight: Font.Weight = .bold) -> some View {
        Text(text.uppercased())
            .font(sg(size, weight))
            .tracking(tracking * size)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

// MARK: - Contract chip

private struct ContractChip: View {
    let pill: String
    let pillIsUp: Bool
    let parts: [PnLCardData.ChipPart]

    private let fs: CGFloat = 18
    private func sg(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        Font.custom("Space Grotesk", fixedSize: size).weight(weight)
    }
    private var dot: some View {
        Circle().fill(Color(.sRGB, red: 227/255, green: 247/255, blue: 12/255, opacity: 0.55))
            .frame(width: 5, height: 5)
    }
    private func part(_ text: String, _ color: Color) -> some View {
        Text(text.uppercased())
            .font(sg(fs, .bold))
            .tracking(0.14 * fs)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    var body: some View {
        HStack(spacing: 12) {
            // Call/Put (or month) pill.
            HStack(spacing: 8) {
                TrendArrow(positive: pillIsUp)
                    .fill(pillIsUp ? Color(hex: 0xE3F70C) : Color(hex: 0xFF7351))
                    .frame(width: fs * 0.82, height: fs * 0.82)
                Text(pill)
                    .font(sg(fs, .bold))
                    .tracking(0.16 * fs)
                    .foregroundStyle(.white)
            }
            .padding(.vertical, fs * 0.34)
            .padding(.horizontal, fs * 0.62)
            .background(Color(hex: 0x262626))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            ForEach(Array(parts.enumerated()), id: \.offset) { index, item in
                if index > 0 { dot }
                part(item.text, Color(hex: item.bright ? 0xC9C8C6 : 0x9A9A98))
            }
        }
        .frame(maxWidth: .infinity)
        .minimumScaleFactor(0.6)
    }
}

// MARK: - Month bars

/// Bar heights only show how the months compare. Without an axis or values, no amount can be read off.
private struct MonthBars: View {
    let bars: [PnLCardData.Bar]

    var body: some View {
        let top = max(0, bars.map(\.value).max() ?? 0)
        let bottom = max(0, -(bars.map(\.value).min() ?? 0))
        VStack(spacing: 20) {
            GeometryReader { geo in
                let unit = geo.size.height / max(top + bottom, 0.01)
                let zero = top * unit
                let column = geo.size.width / CGFloat(max(bars.count, 1))
                ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
                    if bar.value != 0 {
                        let height = max(6, abs(bar.value) * unit)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(hex: bar.value > 0 ? 0xE3F70C : 0xFF7351))
                            .frame(width: column * 0.62, height: height)
                            .position(x: column * (CGFloat(index) + 0.5),
                                      y: bar.value > 0 ? zero - height / 2 : zero + height / 2)
                    }
                }
                Rectangle().fill(Color.white.opacity(0.28))
                    .frame(width: geo.size.width, height: 2)
                    .position(x: geo.size.width / 2, y: zero)
            }
            HStack(spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    Text(bar.label.uppercased())
                        .font(Font.custom("Space Grotesk", fixedSize: 22).weight(.bold))
                        .tracking(0.06 * 22)
                        .foregroundStyle(Color(hex: bar.value == 0 ? 0x9A9A98 : 0xE8E7E5))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Stat panel

private struct StatPanel: View {
    let rows: [PnLCardData.Stat]
    let accent: Color

    private func sg(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        Font.custom("Space Grotesk", fixedSize: size).weight(weight)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, r in
                HStack {
                    Text(r.label.uppercased())
                        .font(sg(24, .bold))
                        .tracking(0.2 * 24)
                        .foregroundStyle(Color(hex: 0x9A9A98))
                        .lineLimit(1)
                    Spacer()
                    Text(r.value)
                        .font(sg(46, .bold))
                        .tracking(-0.02 * 46)
                        .foregroundStyle(r.accent ? accent : .white)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.vertical, 34)
                .padding(.horizontal, 38)
                .overlay(alignment: .top) {
                    if idx > 0 {
                        Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1)
                    }
                }
            }
        }
        .background(Color(.sRGB, red: 19/255, green: 19/255, blue: 19/255, opacity: 0.55))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}

// MARK: - Trend arrow (Material trending_down path; mirrored vertically for profit)

private struct TrendArrow: Shape {
    let positive: Bool

    // SVG viewBox 0 0 24 24, path:
    // M16 18 l2.29 -2.29 -4.88 -4.88 -4 4 L2 7.41 3.41 6 l6 6 4 -4 6.3 6.29 L22 12 v6 z
    private static let points: [CGPoint] = [
        CGPoint(x: 16, y: 18),
        CGPoint(x: 18.29, y: 15.71),
        CGPoint(x: 13.41, y: 10.83),
        CGPoint(x: 9.41, y: 14.83),
        CGPoint(x: 2, y: 7.41),
        CGPoint(x: 3.41, y: 6),
        CGPoint(x: 9.41, y: 12),
        CGPoint(x: 13.41, y: 8),
        CGPoint(x: 19.71, y: 14.29),
        CGPoint(x: 22, y: 12),
        CGPoint(x: 22, y: 18),
    ]

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24
        let sy = rect.height / 24
        func map(_ p: CGPoint) -> CGPoint {
            // For the profit state, mirror vertically about center (y → 24 − y).
            let y = positive ? (24 - p.y) : p.y
            return CGPoint(x: rect.minX + p.x * sx, y: rect.minY + y * sy)
        }
        var path = Path()
        let pts = Self.points
        path.move(to: map(pts[0]))
        for p in pts.dropFirst() { path.addLine(to: map(p)) }
        path.closeSubpath()
        return path
    }
}

// MARK: - Abstract geometry (diagonal brand strokes + hexagon mesh)

private struct HexMeshGeometry: View {
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            // Coordinates match the design's 1080×1920 viewBox; scale to actual size.
            let sx = size.width / 1080
            let sy = size.height / 1920
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }

            // Group opacity 0.5 applied to all of the below (folded into per-line opacity).
            // Diagonal kinetic strokes, 120px wide.
            for (a, b, op) in [
                (CGPoint(x: -100, y: 1500), CGPoint(x: 700, y: -100), 0.10),
                (CGPoint(x: 120, y: 1700), CGPoint(x: 920, y: 100), 0.06),
            ] {
                var line = Path()
                line.move(to: P(a.x, a.y))
                line.addLine(to: P(b.x, b.y))
                ctx.stroke(
                    line,
                    with: .color(accent.opacity(op * 0.5)),
                    style: StrokeStyle(lineWidth: 120 * sx)
                )
            }

            // Hexagon mesh, anchored at (820, 1480).
            let cx: CGFloat = 820, cy: CGFloat = 1480
            for (radius, op) in [(360.0, 0.16), (250.0, 0.12), (150.0, 0.10)] {
                var hex = Path()
                for i in 0..<6 {
                    let ang = CGFloat.pi / 180 * (60 * CGFloat(i) - 90)
                    let pt = P(cx + CGFloat(radius) * cos(ang), cy + CGFloat(radius) * sin(ang))
                    if i == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
                }
                hex.closeSubpath()
                ctx.stroke(hex, with: .color(accent.opacity(op * 0.5)), style: StrokeStyle(lineWidth: 2 * sx))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Film grain

/// A monochrome noise texture blended over the background photo for an analog,
/// "shot on film" feel. The texture is generated once via Core Image and cached
/// (the pattern needn't differ per card), so repeated renders are cheap.
private struct GrainOverlay: View {
    /// Strength of the grain. Heavy by design — an analog, "shot on film" stipple.
    /// Overlay blend means mid-grey is a no-op, so this only pushes pixels toward
    /// black/white around the photo's existing tones; text sits above it untouched.
    var opacity: Double = 0.85

    var body: some View {
        if let img = Self.texture {
            Image(uiImage: img)
                .resizable()
                .interpolation(.none)          // keep specks crisp, no smoothing
                .blendMode(.overlay)           // brighten/darken pixels around mid-grey
                .opacity(opacity)
                .allowsHitTesting(false)
        }
    }

    /// Lazily built, thread-safe, computed exactly once.
    static let texture: UIImage? = makeTexture(size: PnLCard.size)

    private static func makeTexture(size: CGSize) -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        // CIRandomGenerator yields infinite-extent colored noise; desaturate to grey
        // so the grain only shifts luminance (overlay blend), not hue.
        let noise = CIFilter.randomGenerator().outputImage ?? CIImage.empty()
        let mono = noise.applyingFilter("CIColorMonochrome", parameters: [
            kCIInputColorKey: CIColor(red: 1, green: 1, blue: 1),
            kCIInputIntensityKey: 1.0,
        ])
        // Crush the noise to high-contrast black/white specks so the grain reads as a
        // punchy stipple rather than soft TV static. Contrast 3.0 pushes most mid-greys
        // to the extremes; the slight brightness lift keeps shadow specks visible.
        let punchy = mono.applyingFilter("CIColorControls", parameters: [
            kCIInputContrastKey: 3.0,
            kCIInputBrightnessKey: 0.0,
            kCIInputSaturationKey: 0.0,
        ])
        let rect = CGRect(origin: .zero, size: size)
        let cropped = punchy.cropped(to: rect)
        guard let cg = context.createCGImage(cropped, from: rect) else { return nil }
        return UIImage(cgImage: cg)
    }
}
