import SwiftUI

/// Nexo typography — Inter (variable) for everything: display, data, body, labels.
///
/// `space()` and `manrope()` are kept as call sites and re-routed to Inter so the
/// rest of the codebase doesn't need to change. Both call sites resolve to the
/// same family but with the weight you pass in.
enum NexoFont {
    /// Family name inside Inter-Variable.ttf. Plain "Inter" is not found and silently
    /// falls back to a system font without weights.
    private static let family = "Inter Variable"

    /// Display / data / label slot. Slightly tighter than the body variant by default.
    static func space(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        Font.custom(family, size: size)
            .weight(weight)
    }

    /// Body slot. Default weight is regular so prose stays readable.
    static func manrope(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font.custom(family, size: size)
            .weight(weight)
    }

    /// Numeric slot. Currently routes to Inter so prices match the rest of the UI.
    /// Switch the family back to "JetBrainsMono-Regular" if you ever want
    /// monospaced digits again — every call site stays the same.
    static func mono(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        Font.custom(family, size: size)
            .weight(weight)
    }

    /// UPPERCASE + wide-tracked microtype label — the signature of the system.
    static let label     = space(10, weight: .bold)
    static let labelSm   = space(9,  weight: .bold)

    /// Prices, tickers, data readouts.
    static let price     = space(17, weight: .bold)
    static let priceLg   = space(20, weight: .bold)
    static let priceXl   = space(44, weight: .black)

    /// Display headlines.
    static let display   = space(36, weight: .black)
    static let h2        = space(28, weight: .black)
    static let h3        = space(20, weight: .bold)

    /// Body prose.
    static let body      = manrope(14, weight: .regular)
    static let bodyLg    = manrope(15, weight: .regular)
    static let bodySm    = manrope(13, weight: .regular)
    static let bodyBold  = manrope(14, weight: .bold)
}

/// Tracking (letter-spacing) helper. SwiftUI only exposes `.tracking(_:)` in points,
/// so we convert CSS-style em values at call time.
extension Text {
    func tracking(em: CGFloat, basedOn size: CGFloat) -> Text {
        self.tracking(em * size)
    }
}
