import SwiftUI

/// Brand-reveal splash. Mirrors the HTML reference:
/// - Radial chartreuse glow pulses outward
/// - Subtle 32px grid fades in, masked to a soft circular vignette
/// - Logo glyph rotates + scales in (−20° → 0°, 0.6 → 1.0)
/// - "NEXO" letters slide up one-by-one (110% → 0)
/// - "LET'S GET THIS MONEY" tagline fades in between two chartreuse rules
/// - Exit zoom-fade just before handing off to ContentView
struct SplashScreen: View {
    var onFinished: () -> Void = {}

    // Animation states
    @State private var logoScale: CGFloat = 0.6
    @State private var logoRotation: Double = -20
    @State private var logoOpacity: Double = 0

    @State private var gridOpacity: Double = 0

    @State private var glowScale: CGFloat = 0
    @State private var glowOpacity: Double = 0

    @State private var bracketsOpacity: Double = 0

    @State private var letterOffsets: [CGFloat] = [56, 56, 56, 56]
    @State private var letterOpacity: [Double] = [0, 0, 0, 0]

    @State private var taglineOpacity: Double = 0
    @State private var taglineOffset: CGFloat = 8

    private let backgroundColor = Color(red: 0.04, green: 0.04, blue: 0.04)
    private let chartreuse = NexoColor.primaryFixed
    private let letters: [Character] = ["N", "E", "X", "O"]

    var body: some View {
        ZStack {
            backgroundColor.ignoresSafeArea()

            GridBackground(color: chartreuse)
                .opacity(gridOpacity * 0.04 / 0.04)
                .opacity(gridOpacity)

            glow

            CornerBrackets(color: chartreuse)
                .opacity(bracketsOpacity)
                .padding(24)

            VStack(spacing: 12) {
                Image("NexoLogo")
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 140, height: 140)
                    .scaleEffect(logoScale)
                    .rotationEffect(.degrees(logoRotation))
                    .opacity(logoOpacity)
                    .shadow(color: chartreuse.opacity(0.35), radius: 16)

                wordmark
                tagline
            }
            .offset(y: -24)
        }
        .onAppear { runAnimation() }
    }

    // MARK: - Pieces

    private var glow: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [
                        chartreuse.opacity(0.18),
                        chartreuse.opacity(0.05),
                        .clear,
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: 400
                )
            )
            .frame(width: 800, height: 800)
            .scaleEffect(glowScale)
            .opacity(glowOpacity)
            .allowsHitTesting(false)
    }

    private var wordmark: some View {
        HStack(spacing: 1) {
            ForEach(0..<letters.count, id: \.self) { i in
                Text(String(letters[i]))
                    .font(NexoFont.space(56, weight: .black))
                    .tracking(-0.05 * 56)
                    .foregroundStyle(.white)
                    .offset(y: letterOffsets[i])
                    .opacity(letterOpacity[i])
            }
        }
        .clipped()
    }

    private var tagline: some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(chartreuse.opacity(0.4))
                .frame(width: 28, height: 1)
            Text("LET'S GET THIS MONEY")
                .font(NexoFont.space(11, weight: .bold))
                .tracking(0.32 * 11)
                .foregroundStyle(chartreuse)
            Rectangle()
                .fill(chartreuse.opacity(0.4))
                .frame(width: 28, height: 1)
        }
        .opacity(taglineOpacity)
        .offset(y: taglineOffset)
        .padding(.top, 4)
    }

    // MARK: - Timeline

    private func runAnimation() {
        // Glow — two-stage so it peaks then fades while still expanding.
        withAnimation(.easeOut(duration: 0.84)) {
            glowScale = 0.6
            glowOpacity = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.84) {
            withAnimation(.easeOut(duration: 1.56)) {
                glowScale = 1.4
                glowOpacity = 0.55
            }
        }

        // Grid fade in
        withAnimation(.easeOut(duration: 1.2).delay(0.2)) {
            gridOpacity = 1
        }

        // Logo glyph
        withAnimation(.easeOut(duration: 0.9).delay(0.1)) {
            logoScale = 1
            logoRotation = 0
            logoOpacity = 1
        }

        // Brackets
        withAnimation(.easeOut(duration: 0.6).delay(0.4)) {
            bracketsOpacity = 1
        }

        // Letters: each slides up + fades, staggered 70ms apart
        for i in 0..<letters.count {
            let delay = 0.35 + Double(i) * 0.07
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.easeOut(duration: 0.7)) {
                    letterOffsets[i] = 0
                    letterOpacity[i] = 1
                }
            }
        }

        // Tagline
        withAnimation(.easeOut(duration: 0.6).delay(0.85)) {
            taglineOpacity = 1
            taglineOffset = 0
        }

        // Hand off — NexoApp's `.transition(.opacity)` does the smooth crossfade
        // out to ContentView. No inner exit animation needed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            onFinished()
        }
    }
}

// MARK: - Grid background

private struct GridBackground: View {
    let color: Color
    private let spacing: CGFloat = 32

    var body: some View {
        Canvas { ctx, size in
            for y in stride(from: 0.0, through: size.height, by: spacing) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(path, with: .color(color.opacity(0.04)), lineWidth: 1)
            }
            for x in stride(from: 0.0, through: size.width, by: spacing) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(path, with: .color(color.opacity(0.04)), lineWidth: 1)
            }
        }
        .mask(
            RadialGradient(
                colors: [.black, .clear],
                center: .center,
                startRadius: 0,
                endRadius: 400
            )
        )
        .ignoresSafeArea()
    }
}

// MARK: - Corner brackets

private struct CornerBrackets: View {
    let color: Color
    private let size: CGFloat = 14

    var body: some View {
        ZStack {
            VStack {
                HStack {
                    bracket(.topLeading)
                    Spacer()
                    bracket(.topTrailing)
                }
                Spacer()
                HStack {
                    bracket(.bottomLeading)
                    Spacer()
                    bracket(.bottomTrailing)
                }
            }
        }
    }

    private func bracket(_ corner: UnitPoint) -> some View {
        Path { p in
            switch corner {
            case .topLeading:
                p.move(to: CGPoint(x: 0, y: size))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: size, y: 0))
            case .topTrailing:
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: size, y: 0))
                p.addLine(to: CGPoint(x: size, y: size))
            case .bottomLeading:
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 0, y: size))
                p.addLine(to: CGPoint(x: size, y: size))
            case .bottomTrailing:
                p.move(to: CGPoint(x: size, y: 0))
                p.addLine(to: CGPoint(x: size, y: size))
                p.addLine(to: CGPoint(x: 0, y: size))
            default:
                break
            }
        }
        .stroke(color.opacity(0.5), lineWidth: 1)
        .frame(width: size, height: size)
    }
}
