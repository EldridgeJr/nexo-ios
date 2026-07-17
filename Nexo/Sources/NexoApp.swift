import SwiftUI
import UIKit

@main
struct NexoApp: App {
    @UIApplicationDelegateAdaptor(NexoAppDelegate.self) private var appDelegate
    @StateObject private var watchlist = WatchlistStore()
    @StateObject private var briefing = BriefingStore()
    @StateObject private var trades = TradesStore()
    @StateObject private var alerts = AlertsStore()
    @StateObject private var avatar = AvatarStore()
    @StateObject private var companyProfiles = CompanyProfileStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true

    init() {
        UIScrollView.appearance().showsVerticalScrollIndicator = false
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(watchlist)
                    .environmentObject(briefing)
                    .environmentObject(trades)
                    .environmentObject(alerts)
                    .environmentObject(avatar)
                    .environmentObject(companyProfiles)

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
            .task { watchlist.start() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:     watchlist.start()
                case .background: watchlist.stop()
                default: break
                }
            }
        }
    }
}
