import SwiftUI

struct EditAlertSheet: View {
    @EnvironmentObject private var alerts: AlertsStore
    @Environment(\.dismiss) private var dismiss

    let alert: Alert

    @State private var direction: AlertDirection
    @State private var thresholdText: String
    @State private var daysBefore: Int
    @State private var note: String
    @State private var status: AlertStatus
    @State private var saving = false
    @State private var showDeleteConfirm = false

    init(alert: Alert) {
        self.alert = alert
        _direction = State(initialValue: alert.direction ?? .above)
        _thresholdText = State(initialValue: alert.threshold.map { String(format: "%.2f", $0) } ?? "")
        _daysBefore = State(initialValue: alert.daysBefore ?? 3)
        _note = State(initialValue: alert.note ?? "")
        _status = State(initialValue: alert.status)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LiveQuoteRow(
                        symbol: alert.symbol,
                        name: alerts.profiles[alert.symbol]?.name ?? alert.symbol,
                        logoURL: alerts.profiles[alert.symbol]?.logoURL.flatMap { URL(string: $0) }
                    )

                    typeBadge

                    if alert.type.requiresThreshold { thresholdField }
                    if alert.type.requiresDirection { directionField }
                    if alert.type.requiresDaysBefore { daysBeforeField }
                    statusField
                    noteField

                    deleteButton.padding(.top, 8)
                }
                .padding(20)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Alarm bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { Task { await save() } }
                        .disabled(!isValid || saving)
                }
            }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(
            "Alarm wirklich löschen?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive) {
                Task {
                    await alerts.delete(id: alert.id)
                    dismiss()
                }
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    // MARK: - Sections

    private var typeBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: alert.type.icon)
                .font(.system(size: 12, weight: .bold))
            Text(alert.type.label.uppercased())
                .font(NexoFont.space(11, weight: .bold))
                .tracking(0.18 * 11)
        }
        .foregroundStyle(NexoColor.primaryFixed)
    }

    private var thresholdField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: alert.type == .score ? "Score-Schwelle" : "Kursschwelle (USD)")
            TextField(alert.type == .score ? "0–100" : "z. B. 145.50", text: $thresholdText)
                .keyboardType(.decimalPad)
                .font(NexoFont.space(20, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var directionField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Richtung")
            HStack(spacing: 8) {
                ForEach(AlertDirection.allCases) { d in
                    Button { direction = d } label: {
                        Text(d.label.uppercased())
                            .font(NexoFont.space(11, weight: .bold))
                            .tracking(0.18 * 11)
                            .foregroundStyle(direction == d ? NexoColor.onPrimaryFixed : NexoColor.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(direction == d ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var daysBeforeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Erinnerung (Tage vor Earnings)")
            Stepper(value: $daysBefore, in: 1...14) {
                Text("\(daysBefore) Tag\(daysBefore == 1 ? "" : "e")")
                    .font(NexoFont.space(16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var statusField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Status")
            HStack(spacing: 8) {
                statusButton(.active, label: "Aktiv")
                statusButton(.disabled, label: "Pausiert")
                if alert.status == .triggered {
                    statusButton(.triggered, label: "Ausgelöst")
                }
            }
        }
    }

    private func statusButton(_ s: AlertStatus, label: String) -> some View {
        Button { status = s } label: {
            Text(label.uppercased())
                .font(NexoFont.space(11, weight: .bold))
                .tracking(0.18 * 11)
                .foregroundStyle(status == s ? NexoColor.onPrimaryFixed : NexoColor.onSurfaceVariant)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(status == s ? NexoColor.primaryFixed : NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(s == .triggered)  // can't manually set "triggered" — only the backend does that
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            NexoLabel(text: "Notiz (optional)")
            TextField("z. B. Watchlist-Idee, Position", text: $note)
                .font(NexoFont.manrope(14))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .bold))
                Text("ALARM LÖSCHEN")
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.2 * 11)
            }
            .foregroundStyle(NexoColor.negative)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(NexoColor.negative.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Save

    private var isValid: Bool {
        if alert.type.requiresThreshold {
            return Double(thresholdText.replacingOccurrences(of: ",", with: ".")) != nil
        }
        return true
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var body = AlertUpdateRequest()
        if alert.type.requiresThreshold {
            body.threshold = Double(thresholdText.replacingOccurrences(of: ",", with: "."))
        }
        if alert.type.requiresDirection {
            body.direction = direction
        }
        if alert.type.requiresDaysBefore {
            body.daysBefore = daysBefore
        }
        body.status = status
        body.note = note.isEmpty ? nil : note
        await alerts.update(id: alert.id, body)
        dismiss()
    }
}
