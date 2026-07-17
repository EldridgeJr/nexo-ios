import SwiftUI

struct AlertsScreen: View {
    @EnvironmentObject private var alerts: AlertsStore
    @State private var showAddSheet = false
    @State private var editingAlert: Alert?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 32)

            if alerts.alerts.isEmpty {
                if alerts.isLoading {
                    loadingState
                } else {
                    emptyState
                }
            } else {
                VStack(spacing: 14) {
                    ForEach(alerts.alerts) { alert in
                        alertCard(alert)
                    }
                }
            }

            addCTA.padding(.top, 24)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .task {
            await alerts.requestNotificationPermission()
            await alerts.sync()
        }
        .sheet(isPresented: $showAddSheet) {
            AddAlertSheet()
                .environmentObject(alerts)
        }
        .sheet(item: $editingAlert) { alert in
            EditAlertSheet(alert: alert)
                .environmentObject(alerts)
        }
        .onReceive(NotificationCenter.default.publisher(for: .nexoAlertTapped)) { notification in
            guard let id = notification.userInfo?["alertId"] as? Int else { return }
            // Sync first in case the tap-launched the app and we haven't fetched yet.
            Task {
                if alerts.alerts.first(where: { $0.id == id }) == nil {
                    await alerts.sync()
                }
                if let match = alerts.alerts.first(where: { $0.id == id }) {
                    editingAlert = match
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ALARM")
                .font(NexoFont.space(36, weight: .black))
                .tracking(-0.03 * 36)
                .foregroundStyle(.white)
            Text("Marktauslöser und Benachrichtigungen — vom Backend in Echtzeit ausgewertet.")
                .font(NexoFont.manrope(14))
                .foregroundStyle(NexoColor.onSurfaceVariant)
        }
    }

    // MARK: - Empty / loading

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView().tint(NexoColor.primaryFixed)
            Text("Alarme werden geladen …")
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(48)
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(NexoColor.outlineVariant.opacity(0.3))
        )
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bell.badge")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(NexoColor.outlineVariant)
            Text(alerts.lastError ?? "Noch keine Alarme. Tippe unten, um den ersten zu erstellen.")
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(NexoColor.outlineVariant.opacity(0.3))
        )
    }

    // MARK: - Add CTA

    private var addCTA: some View {
        Button { showAddSheet = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16, weight: .bold))
                Text("ALARM HINZUFÜGEN")
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.2 * 11)
            }
            .foregroundStyle(NexoColor.onPrimaryFixed)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(NexoColor.primaryFixed)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Alert card

    private func alertCard(_ alert: Alert) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                LogoView(
                    url: alerts.profiles[alert.symbol]?.logoURL.flatMap { URL(string: $0) },
                    fallback: alert.symbol,
                    tone: tone(for: alert),
                    size: 46
                )
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(alert.symbol)
                            .font(NexoFont.space(16, weight: .bold))
                            .foregroundStyle(.white)
                        PillText(text: alert.status.label, tone: statusTone(alert.status))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: alert.type.icon)
                            .font(.system(size: 10, weight: .bold))
                        Text(conditionLabel(alert).uppercased())
                            .font(NexoFont.space(10, weight: .bold))
                            .tracking(0.15 * 10)
                    }
                    .foregroundStyle(NexoColor.onSurfaceVariant)
                }
                Spacer()
                trailingAction(alert)
            }
            .padding(.bottom, alert.status == .triggered ? 14 : 0)

            triggeredBlock(alert)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            HStack(spacing: 0) {
                Rectangle().fill(toneBar(alert)).frame(width: 4)
                NexoColor.surfaceLow
            }
        )
        .opacity(alert.status == .disabled ? 0.55 : 1)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { editingAlert = alert }
        .contextMenu {
            if alert.status != .active {
                Button {
                    Task { await alerts.reactivate(id: alert.id) }
                } label: { Label("Reaktivieren", systemImage: "play.fill") }
            }
            if alert.status == .active {
                Button {
                    Task { await alerts.disable(id: alert.id) }
                } label: { Label("Deaktivieren", systemImage: "pause.fill") }
            }
            Button(role: .destructive) {
                Task { await alerts.delete(id: alert.id) }
            } label: { Label("Löschen", systemImage: "trash") }
        }
    }

    // MARK: - Card helpers

    private func conditionLabel(_ alert: Alert) -> String {
        switch alert.type {
        case .price:
            let dir = alert.direction == .above ? "über" : "unter"
            let t = alert.threshold.map { Formatter.usd($0) } ?? "?"
            return "Kurs \(dir) \(t)"
        case .uoa:
            return "Ungewöhnliche Optionsaktivität"
        case .earnings:
            let days = alert.daysBefore ?? 3
            return "Erinnerung \(days) Tage vor Earnings"
        case .score:
            let dir = alert.direction == .above ? "über" : "unter"
            let t = alert.threshold.map { String(Int($0)) } ?? "?"
            return "Chancen-Score \(dir) \(t)"
        }
    }

    private func tone(for alert: Alert) -> PillTone {
        switch alert.status {
        case .active:    return alert.direction == .below ? .down : .active
        case .triggered: return .triggered
        case .disabled:  return .disabled
        }
    }

    private func statusTone(_ status: AlertStatus) -> PillTone {
        switch status {
        case .active:    return .active
        case .triggered: return .triggered
        case .disabled:  return .disabled
        }
    }

    private func toneBar(_ alert: Alert) -> Color {
        switch alert.status {
        case .active:    return alert.direction == .below ? NexoColor.negative : NexoColor.positive
        case .triggered: return NexoColor.neutral
        case .disabled:  return NexoColor.onSurfaceMuted
        }
    }

    @ViewBuilder
    private func trailingAction(_ alert: Alert) -> some View {
        if alert.status == .disabled {
            Button {
                Task { await alerts.reactivate(id: alert.id) }
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(NexoColor.surfaceHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func triggeredBlock(_ alert: Alert) -> some View {
        if alert.status == .triggered, let at = alert.triggeredAt {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 13))
                        .foregroundStyle(NexoColor.neutral)
                    Text("Ausgelöst \(relativeTimeString(at))" + triggeredValueSuffix(alert))
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.onSurfaceVariant)
                }
                Spacer()
                Button {
                    Task { await alerts.reactivate(id: alert.id) }
                } label: {
                    Text("REAKTIVIEREN")
                        .font(NexoFont.space(10, weight: .bold))
                        .tracking(0.15 * 10)
                        .foregroundStyle(NexoColor.primaryFixed)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Color.black.opacity(0.3))
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        }
    }

    private func triggeredValueSuffix(_ alert: Alert) -> String {
        guard let value = alert.triggeredValue else { return "" }
        switch alert.type {
        case .price:    return " bei \(Formatter.usd(value))"
        case .uoa:      return " (\(Int(value))× OI)"
        case .earnings: return " (\(Int(value)) Tage)"
        case .score:    return " (Score \(Int(value)))"
        }
    }

    private func relativeTimeString(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date())
    }
}
