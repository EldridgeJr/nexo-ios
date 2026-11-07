import Foundation

/// Non-secret app configuration. API keys no longer live in the app: Claude and
/// Finnhub are called through the Nexo backend, which holds the keys.
enum AppConfig {
    /// Cloudflare Worker URL printed by `wrangler deploy`.
    static let backendURL = URL(string: "https://nexo.nexofinance.workers.dev")!

    /// Which APNs gateway this build's device tokens belong to. Xcode debug builds get
    /// sandbox tokens; TestFlight and App Store builds get production tokens.
    static var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }
}
