import ActivityKit
import WidgetKit
import SwiftUI

/// Live Activity for triggered alerts. Renders on the lock screen and Dynamic Island
/// when an alert fires, so the user can see it without unlocking.
struct AlertLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlertActivityAttributes.self) { context in
            // Lock-screen / banner UI
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded UI (long-press / tap on island)
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.symbol)
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PriceBadge(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(headlineText(context: context))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("ausgelöst \(relativeTime(context.state.triggeredAt))")
                            .font(.system(size: 11))
                            .foregroundStyle(.gray)
                    }
                }
            } compactLeading: {
                Text(context.attributes.symbol)
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(.white)
            } compactTrailing: {
                if let price = context.state.currentPrice {
                    Text("$\(String(format: "%.2f", price))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.89, green: 0.97, blue: 0.05))
                } else {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(Color(red: 0.89, green: 0.97, blue: 0.05))
                }
            } minimal: {
                Image(systemName: "bell.fill")
                    .foregroundStyle(Color(red: 0.89, green: 0.97, blue: 0.05))
            }
        }
    }
}

// MARK: - Lock screen view

private struct LockScreenView: View {
    let context: ActivityViewContext<AlertActivityAttributes>

    private let chartreuse = Color(red: 0.89, green: 0.97, blue: 0.05)

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(chartreuse)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(context.attributes.symbol)
                        .font(.system(size: 24, weight: .black))
                        .foregroundStyle(.white)
                    Text("· \(alertTypeLabel(context.attributes.alertTypeRaw))")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.gray)
                        .textCase(.uppercase)
                    Spacer()
                    Text(relativeTime(context.state.triggeredAt))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.gray)
                        .textCase(.uppercase)
                }
                Text(headlineText(context: context))
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                if let price = context.state.currentPrice {
                    HStack(spacing: 6) {
                        Text("Aktuell")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.gray)
                            .textCase(.uppercase)
                        Text("$\(String(format: "%.2f", price))")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        if let change = context.state.priceChangePercent {
                            Text(formattedPercent(change))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(change >= 0 ? chartreuse : Color(red: 1, green: 0.45, blue: 0.32))
                        }
                    }
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black)
    }
}

// MARK: - Helpers

private struct PriceBadge: View {
    let state: AlertActivityAttributes.State
    private let chartreuse = Color(red: 0.89, green: 0.97, blue: 0.05)
    var body: some View {
        if let price = state.currentPrice {
            VStack(alignment: .trailing, spacing: 2) {
                Text("$\(String(format: "%.2f", price))")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                if let change = state.priceChangePercent {
                    Text(formattedPercent(change))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(change >= 0 ? chartreuse : Color(red: 1, green: 0.45, blue: 0.32))
                }
            }
        } else {
            Image(systemName: "bell.fill")
                .foregroundStyle(chartreuse)
        }
    }
}

private func headlineText(context: ActivityViewContext<AlertActivityAttributes>) -> String {
    let attrs = context.attributes
    switch attrs.alertTypeRaw {
    case "price":
        let arrow = attrs.direction == "above" ? "↑" : "↓"
        let t = attrs.threshold.map { String(format: "%.2f", $0) } ?? "?"
        return "\(arrow) Schwelle bei $\(t) erreicht"
    case "uoa":
        return "Ungewöhnliche Optionsaktivität"
    case "earnings":
        return "Earnings-Erinnerung"
    case "score":
        return "Chancen-Score-Schwelle"
    default:
        return "Alarm ausgelöst"
    }
}

private func alertTypeLabel(_ raw: String) -> String {
    switch raw {
    case "price":    return "Kurs"
    case "uoa":      return "UOA"
    case "earnings": return "Earnings"
    case "score":    return "Score"
    default:         return "Alarm"
    }
}

private func relativeTime(_ date: Date) -> String {
    let interval = -date.timeIntervalSinceNow
    if interval < 60 { return "jetzt" }
    if interval < 3600 { return "\(Int(interval / 60)) min" }
    return "\(Int(interval / 3600)) h"
}

private func formattedPercent(_ value: Double) -> String {
    let sign = value > 0 ? "+" : ""
    let raw = String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    return "\(sign)\(raw)%"
}
