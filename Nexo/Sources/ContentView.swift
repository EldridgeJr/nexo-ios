import SwiftUI

enum Route: String, CaseIterable, Identifiable {
    case watchlist, briefing, trades, alerts
    var id: String { rawValue }
}

struct ContentView: View {
    @AppStorage("nexo_route") private var storedRoute: String = Route.watchlist.rawValue
    @EnvironmentObject private var watchlist: WatchlistStore
    @EnvironmentObject private var briefing: BriefingStore
    @EnvironmentObject private var avatar: AvatarStore
    @State private var showAddSheet = false
    @State private var showSettingsSheet = false
    @State private var showCalculatorSheet = false
    @State private var showAvatarPreview = false

    private var route: Binding<Route> {
        Binding(
            get: { Route(rawValue: storedRoute) ?? .watchlist },
            set: { storedRoute = $0.rawValue }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            NexoHeader(
                route: route.wrappedValue,
                onAvatar: { if avatar.image != nil { showAvatarPreview = true } },
                onSettings: { showSettingsSheet = true },
                onCalculator: { showCalculatorSheet = true }
            )

            ScrollView(.vertical, showsIndicators: false) {
                screen(for: route.wrappedValue)
            }
            .scrollBounceBehavior(.always)
            .refreshable {
                async let w: () = watchlist.refresh()
                async let b: () = briefing.forceRefresh(symbols: watchlist.symbols)
                _ = await (w, b)
            }

            BottomNav(route: route)
                .padding(.top, 12)
        }
        .background(NexoColor.background.ignoresSafeArea())
        .sheet(isPresented: $showAddSheet) {
            AddStockSheet()
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsScreen()
                .environmentObject(watchlist)
        }
        .sheet(isPresented: $showCalculatorSheet) {
            PositionSizingSheet()
        }
        .fullScreenCover(isPresented: $showAvatarPreview) {
            AvatarPreviewSheet()
                .environmentObject(avatar)
        }
        .onReceive(NotificationCenter.default.publisher(for: .nexoAlertTapped)) { _ in
            storedRoute = Route.alerts.rawValue
        }
    }

    @ViewBuilder
    private func screen(for route: Route) -> some View {
        switch route {
        case .watchlist: WatchlistScreen(onAdd: { showAddSheet = true })
        case .briefing:  BriefingScreen()
        case .trades:    TradesScreen()
        case .alerts:    AlertsScreen()
        }
    }
}
