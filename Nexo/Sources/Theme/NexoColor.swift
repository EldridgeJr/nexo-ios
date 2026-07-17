import SwiftUI

/// Nexo design-system palette — chartreuse-on-abyss with tonal surface stepping.
enum NexoColor {
    // Primary / accent
    static let primary       = Color(hex: 0xF8FFB6)
    static let primaryFixed  = Color(hex: 0xE3F70C)   // Signature "Ignition" chartreuse
    static let primaryDim    = Color(hex: 0xD5E800)
    static let onPrimary     = Color(hex: 0x5B6400)
    static let onPrimaryFixed = Color(hex: 0x424900)

    // Surface tiers
    static let surfaceLowest = Color(hex: 0x000000)
    static let background    = Color(hex: 0x0E0E0E)
    static let surface       = Color(hex: 0x0E0E0E)
    static let surfaceLow    = Color(hex: 0x131313)
    static let surfaceMid    = Color(hex: 0x191A1A)
    static let surfaceHigh   = Color(hex: 0x1F2020)
    static let surfaceTop    = Color(hex: 0x262626)
    static let surfaceCard   = Color(hex: 0x1E1E1E)

    // On-surface
    static let onSurface        = Color.white
    static let onSurfaceVariant = Color(hex: 0xADABAA)
    static let onSurfaceMuted   = Color(hex: 0x767575)

    // Accents
    static let positive = Color(hex: 0xE3F70C)
    static let negative = Color(hex: 0xFF7351)
    static let neutral  = Color(hex: 0xFFE086)
    static let tertiaryContainer = Color(hex: 0xFCD037)

    // Outlines
    static let outline        = Color(hex: 0x767575)
    static let outlineVariant = Color(hex: 0x484848)
}

extension Color {
    /// Construct a Color from a 0xRRGGBB integer.
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
