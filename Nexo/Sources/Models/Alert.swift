import Foundation

/// What kind of condition the alert watches.
enum AlertType: String, Codable, CaseIterable, Identifiable {
    case price, uoa, earnings, score
    var id: String { rawValue }

    var label: String {
        switch self {
        case .price:    return "Kurs"
        case .uoa:      return "UOA"
        case .earnings: return "Earnings"
        case .score:    return "Chancen Score"
        }
    }

    var icon: String {
        switch self {
        case .price:    return "chart.line.uptrend.xyaxis"
        case .uoa:      return "bolt.fill"
        case .earnings: return "calendar"
        case .score:    return "star.fill"
        }
    }

    var requiresThreshold: Bool { self == .price || self == .score }
    var requiresDirection: Bool { self == .price || self == .score }
    var requiresDaysBefore: Bool { self == .earnings }
}

/// Above / below for price + score alerts.
enum AlertDirection: String, Codable, CaseIterable, Identifiable {
    case above, below
    var id: String { rawValue }
    var label: String { self == .above ? "Über" : "Unter" }
}

/// Lifecycle status mirrored from the backend.
enum AlertStatus: String, Codable {
    case active, triggered, disabled

    var label: String {
        switch self {
        case .active:     return "Aktiv"
        case .triggered:  return "Ausgelöst"
        case .disabled:   return "Deaktiviert"
        }
    }
}

/// Server-shaped alert record. Times are Unix epoch seconds.
struct Alert: Codable, Equatable, Identifiable {
    let id: Int
    let type: AlertType
    let symbol: String
    let direction: AlertDirection?
    let threshold: Double?
    let daysBefore: Int?
    var status: AlertStatus
    let createdAt: Date
    let triggeredAt: Date?
    let triggeredValue: Double?
    let lastChecked: Date?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case id, type, symbol, direction, threshold, status, note
        case daysBefore = "days_before"
        case createdAt = "created_at"
        case triggeredAt = "triggered_at"
        case triggeredValue = "triggered_value"
        case lastChecked = "last_checked"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        type = try c.decode(AlertType.self, forKey: .type)
        symbol = try c.decode(String.self, forKey: .symbol)
        direction = try c.decodeIfPresent(AlertDirection.self, forKey: .direction)
        threshold = try c.decodeIfPresent(Double.self, forKey: .threshold)
        daysBefore = try c.decodeIfPresent(Int.self, forKey: .daysBefore)
        status = try c.decode(AlertStatus.self, forKey: .status)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        createdAt = Date(timeIntervalSince1970: try c.decode(TimeInterval.self, forKey: .createdAt))
        triggeredAt = (try c.decodeIfPresent(TimeInterval.self, forKey: .triggeredAt))
            .map { Date(timeIntervalSince1970: $0) }
        triggeredValue = try c.decodeIfPresent(Double.self, forKey: .triggeredValue)
        lastChecked = (try c.decodeIfPresent(TimeInterval.self, forKey: .lastChecked))
            .map { Date(timeIntervalSince1970: $0) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(symbol, forKey: .symbol)
        try c.encodeIfPresent(direction, forKey: .direction)
        try c.encodeIfPresent(threshold, forKey: .threshold)
        try c.encodeIfPresent(daysBefore, forKey: .daysBefore)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encode(createdAt.timeIntervalSince1970, forKey: .createdAt)
        try c.encodeIfPresent(triggeredAt?.timeIntervalSince1970, forKey: .triggeredAt)
        try c.encodeIfPresent(triggeredValue, forKey: .triggeredValue)
        try c.encodeIfPresent(lastChecked?.timeIntervalSince1970, forKey: .lastChecked)
    }
}

/// Body shape for POST /alerts.
struct AlertCreateRequest: Encodable {
    let type: AlertType
    let symbol: String
    let direction: AlertDirection?
    let threshold: Double?
    let daysBefore: Int?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case type, symbol, direction, threshold, note
        case daysBefore = "days_before"
    }
}

/// Body shape for PATCH /alerts/:id (all fields optional).
struct AlertUpdateRequest: Encodable {
    var status: AlertStatus?
    var threshold: Double?
    var direction: AlertDirection?
    var daysBefore: Int?
    var note: String?

    enum CodingKeys: String, CodingKey {
        case status, threshold, direction, note
        case daysBefore = "days_before"
    }
}
