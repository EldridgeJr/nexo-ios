import ActivityKit
import Foundation

/// Shared between the main app and the NexoWidgets extension.
/// `attributes` are immutable (set when the activity starts).
/// `ContentState` is the part that changes over time (e.g. live price after trigger).
struct AlertActivityAttributes: ActivityAttributes {
    public typealias ContentState = State

    public struct State: Codable, Hashable {
        let currentPrice: Double?
        let priceChangePercent: Double?
        let triggeredAt: Date
    }

    let symbol: String
    let alertTypeRaw: String     // "price" | "uoa" | "earnings" | "score"
    let direction: String?       // "above" | "below" | nil
    let threshold: Double?
    let triggeredValue: Double?
    let note: String?
}
