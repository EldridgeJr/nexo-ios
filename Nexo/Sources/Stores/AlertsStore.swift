import ActivityKit
import Foundation
import SwiftUI
import UIKit
import UserNotifications

private struct AlertsState: Codable {
    var alerts: [Alert]
    var profiles: [String: CompanyProfile]?
    var lastSync: Date?
}

/// Backs the Alerts screen. Source of truth is the backend; this store keeps
/// a local cache of the alerts list so the UI renders instantly on launch.
@MainActor
final class AlertsStore: ObservableObject {
    @Published private(set) var alerts: [Alert] = []
    @Published private(set) var profiles: [String: CompanyProfile] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastSync: Date?

    private let client = NexoBackendClient.shared
    private var alertsFile: URL { Self.defaultFile() }

    init() {
        if let state = Self.load(from: Self.defaultFile()) {
            self.alerts = state.alerts
            self.profiles = state.profiles ?? [:]
            self.lastSync = state.lastSync
        }
    }

    /// Drops everything user-specific (called on sign-out / account deletion).
    func reset() {
        alerts = []
        profiles = [:]
        lastSync = nil
        lastError = nil
        UserDefaults.standard.removeObject(forKey: Self.notifiedIdsKey)
        try? FileManager.default.removeItem(at: alertsFile)
    }

    // MARK: - Sync

    func sync() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await client.listAlerts()
            alerts = fetched.sorted(by: AlertsStore.sortKey)
            lastSync = Date()
            lastError = nil
            persist()
            await fetchProfilesIfNeeded()
            await fireLocalNotificationsForNewlyTriggered()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Fetches Finnhub profiles for any alert symbols we don't have cached.
    /// Drops cached profiles for symbols no longer in the alert list.
    private func fetchProfilesIfNeeded() async {
        let symbols = Set(alerts.map { $0.symbol })
        let needed = symbols.subtracting(profiles.keys)

        if !needed.isEmpty {
            await withTaskGroup(of: (String, CompanyProfile?).self) { group in
                for symbol in needed {
                    group.addTask {
                        let profile = try? await FinnhubClient.shared.profile(symbol: symbol)
                        return (symbol, profile)
                    }
                }
                for await (symbol, profile) in group {
                    if let profile { profiles[symbol] = profile }
                }
            }
        }

        // Garbage-collect profiles for deleted alerts.
        profiles = profiles.filter { symbols.contains($0.key) }
        persist()
    }

    // MARK: - Local notifications (interim until APNs is wired)

    /// Asks for notification permission. If granted, also registers for remote pushes
    /// so the AppDelegate receives the APNs device token and forwards it to the backend.
    func requestNotificationPermission() async {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted {
            await MainActor.run {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    private static let notifiedIdsKey = "nexo_alerts_notified_ids"

    /// IDs of alerts we've already shown a local notification for — prevents duplicates
    /// when the same triggered alert keeps appearing in subsequent syncs.
    private var notifiedTriggeredIds: Set<Int> {
        get {
            let raw = UserDefaults.standard.array(forKey: Self.notifiedIdsKey) as? [Int] ?? []
            return Set(raw)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: Self.notifiedIdsKey)
        }
    }

    private func fireLocalNotificationsForNewlyTriggered() async {
        var alreadyNotified = notifiedTriggeredIds
        let center = UNUserNotificationCenter.current()
        for alert in alerts where alert.status == .triggered && !alreadyNotified.contains(alert.id) {
            let content = UNMutableNotificationContent()
            content.title = notificationTitle(alert)
            content.body = notificationBody(alert)
            content.sound = .default
            content.userInfo = ["alertId": alert.id, "symbol": alert.symbol]
            let request = UNNotificationRequest(
                identifier: "nexo-alert-\(alert.id)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
            startLiveActivity(for: alert)
            alreadyNotified.insert(alert.id)
        }
        // Garbage-collect IDs for alerts that no longer exist.
        let livingIds = Set(alerts.map { $0.id })
        alreadyNotified = alreadyNotified.intersection(livingIds)
        notifiedTriggeredIds = alreadyNotified
    }

    /// Starts a Live Activity for a freshly-triggered alert. The activity stays on
    /// the lock screen / Dynamic Island for up to an hour, then auto-ends.
    private func startLiveActivity(for alert: Alert) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = AlertActivityAttributes(
            symbol: alert.symbol,
            alertTypeRaw: alert.type.rawValue,
            direction: alert.direction?.rawValue,
            threshold: alert.threshold,
            triggeredValue: alert.triggeredValue,
            note: alert.note
        )
        let state = AlertActivityAttributes.State(
            currentPrice: alert.triggeredValue,
            priceChangePercent: nil,
            triggeredAt: alert.triggeredAt ?? Date()
        )
        let content = ActivityContent(
            state: state,
            staleDate: Date().addingTimeInterval(60 * 60)
        )
        do {
            _ = try Activity<AlertActivityAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            print("Live Activity start failed: \(error.localizedDescription)")
        }
    }

    private func notificationTitle(_ alert: Alert) -> String {
        switch alert.type {
        case .price:
            let arrow = alert.direction == .above ? "↑" : "↓"
            let t = alert.threshold.map { String(format: "%.2f", $0) } ?? "?"
            return "\(alert.symbol) \(arrow) $\(t)"
        case .uoa:
            return "\(alert.symbol) — UOA aktiv"
        case .earnings:
            return "\(alert.symbol) — Earnings naht"
        case .score:
            return "\(alert.symbol) — Score-Schwelle erreicht"
        }
    }

    private func notificationBody(_ alert: Alert) -> String {
        guard let value = alert.triggeredValue else { return alert.note ?? "" }
        switch alert.type {
        case .price:    return "Aktueller Kurs $\(String(format: "%.2f", value))."
        case .uoa:      return "Ungewöhnliche Optionsaktivität — \(Int(value.rounded()))× OI."
        case .earnings: return "Bericht in \(Int(value.rounded())) Tagen."
        case .score:    return "Chancen-Score auf \(Int(value.rounded()))."
        }
    }

    // MARK: - Mutations (optimistic-ish: refresh from server after each op)

    func create(_ body: AlertCreateRequest) async {
        do {
            let created = try await client.createAlert(body)
            alerts.append(created)
            alerts.sort(by: AlertsStore.sortKey)
            persist()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func update(id: Int, _ body: AlertUpdateRequest) async {
        do {
            let updated = try await client.updateAlert(id: id, body)
            if let idx = alerts.firstIndex(where: { $0.id == id }) {
                alerts[idx] = updated
                alerts.sort(by: AlertsStore.sortKey)
                persist()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func delete(id: Int) async {
        do {
            try await client.deleteAlert(id: id)
            alerts.removeAll { $0.id == id }
            persist()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func reactivate(id: Int) async {
        await update(id: id, AlertUpdateRequest(status: .active))
    }

    func disable(id: Int) async {
        await update(id: id, AlertUpdateRequest(status: .disabled))
    }

    // MARK: - Sorting

    /// Active first, then triggered, then disabled. Within a group, newest first.
    nonisolated private static let sortKey: (Alert, Alert) -> Bool = { lhs, rhs in
        let order: (AlertStatus) -> Int = { s in
            switch s {
            case .active:    return 0
            case .triggered: return 1
            case .disabled:  return 2
            }
        }
        let lo = order(lhs.status), ro = order(rhs.status)
        if lo != ro { return lo < ro }
        return lhs.createdAt > rhs.createdAt
    }

    // MARK: - Persistence

    private static func defaultFile() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("alerts.json")
    }

    private static func load(from url: URL) -> AlertsState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AlertsState.self, from: data)
    }

    private func persist() {
        let state = AlertsState(alerts: alerts, profiles: profiles, lastSync: lastSync)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let encoded = try? encoder.encode(state) else { return }
        try? encoded.write(to: alertsFile, options: [.atomic])
    }
}
