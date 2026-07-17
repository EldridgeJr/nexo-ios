import SwiftUI

struct BottomNav: View {
    @Binding var route: Route

    private struct Item: Identifiable {
        let id: Route
        let icon: String
        let label: String
        let badge: Bool
    }

    private let items: [Item] = [
        .init(id: .watchlist, icon: "chart.bar.xaxis",           label: "Watchlist", badge: false),
        .init(id: .briefing,  icon: "newspaper",                 label: "Briefing",  badge: false),
        .init(id: .trades,    icon: "rectangle.stack",           label: "Trades",    badge: false),
        .init(id: .alerts,    icon: "bell",                      label: "Alarm",     badge: true),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let active = route == item.id
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { route = item.id }
                } label: {
                    VStack(spacing: 1) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: active ? iconFilled(item.icon) : item.icon)
                                .font(.system(size: 17, weight: active ? .semibold : .regular))
                                .frame(width: 22, height: 22)
                            if item.badge && !active {
                                Circle()
                                    .fill(NexoColor.negative)
                                    .frame(width: 6, height: 6)
                                    .overlay(
                                        Circle().stroke(NexoColor.surfaceHigh, lineWidth: 2)
                                    )
                                    .offset(x: 7, y: -1)
                            }
                        }
                        Text(item.label.uppercased())
                            .font(NexoFont.manrope(9, weight: .bold))
                            .tracking(0.15 * 9)
                    }
                    .foregroundStyle(active ? NexoColor.primaryFixed : Color.white.opacity(0.6))
                    .scaleEffect(active ? 1.1 : 1.0)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 28)
        .padding(.bottom, 4)
        .background(
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color(white: 0.12).opacity(0.8)
            }
            .ignoresSafeArea(edges: .bottom)
        )
        .shadow(color: NexoColor.primaryFixed.opacity(0.05), radius: 20, x: 0, y: -4)
    }

    /// Prefer a `.fill` variant when an SF Symbol has one.
    private func iconFilled(_ name: String) -> String {
        let candidate = name + ".fill"
        return UIImage(systemName: candidate) != nil ? candidate : name
    }
}

/// Rounded-corner helper for the top edge of the nav bar.
struct RoundedCorner: Shape {
    var radius: CGFloat
    var corners: UIRectCorner

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        ).cgPath)
    }
}
