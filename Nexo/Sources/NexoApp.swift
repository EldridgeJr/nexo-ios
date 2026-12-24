import SwiftUI
import UIKit

@main
struct NexoApp: App {
    @UIApplicationDelegateAdaptor(NexoAppDelegate.self) private var appDelegate
    @StateObject private var watchlist = WatchlistStore()
    @StateObject private var earnings = EarningsStore()
    @StateObject private var trades = TradesStore()
    @StateObject private var realizedPnL = RealizedPnLStore()
    @StateObject private var alerts = AlertsStore()
    @StateObject private var avatar = AvatarStore()
    @StateObject private var companyProfiles = CompanyProfileStore()
    @StateObject private var auth = AuthStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true

    init() {
        UIScrollView.appearance().showsVerticalScrollIndicator = false
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if auth.isSignedIn {
                    ContentView()
                        .environmentObject(watchlist)
                        .environmentObject(earnings)
                        .environmentObject(trades)
                        .environmentObject(realizedPnL)
                        .environmentObject(alerts)
                        .environmentObject(avatar)
                        .environmentObject(companyProfiles)
                        .environmentObject(auth)
                        .task { watchlist.start() }
                } else {
                    SignInScreen()
                        .environmentObject(auth)
                        .transition(.opacity)
                }

                if showSplash {
                    SplashScreen(onFinished: {
                        withAnimation(.easeInOut(duration: 0.6)) {
                            showSplash = false
                        }
                    })
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
            .preferredColorScheme(.dark)
            .animation(.easeInOut(duration: 0.3), value: auth.isSignedIn)
            .task { await auth.verifyAppleCredential() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:     if auth.isSignedIn { watchlist.start() }
                case .background: watchlist.stop()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .nexoDidSignOut)) { _ in
                watchlist.stop()
                alerts.reset()
            }
        }
    }
}
