import SwiftUI

enum Route: String, CaseIterable, Identifiable {
    case watchlist, briefing, trades, alerts
    var id: String { rawValue }
}

struct ContentView: View {
    @AppStorage("nexo_route") private var storedRoute: String = Route.watchlist.rawValue
    @EnvironmentObject private var watchlist: WatchlistStore
    @EnvironmentObject private var briefing: BriefingStore
    @EnvironmentObject private var alerts: AlertsStore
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
            .refreshable { await pullToRefresh(route.wrappedValue) }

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

    /// Pull-to-refresh reloads data for the visible tab only. It never forces a new AI
    /// analysis (that costs requests from the daily limit; see "Neu analysieren").
    private func pullToRefresh(_ route: Route) async {
        switch route {
        case .watchlist, .trades:
            await watchlist.refresh()
        case .briefing:
            async let w: () = watchlist.refresh()
            async let b: () = briefing.refresh(symbols: watchlist.symbols)
            _ = await (w, b)
        case .alerts:
            await alerts.sync()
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
