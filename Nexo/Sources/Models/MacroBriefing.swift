import Foundation

/// LLM-generated 3-sentence German summary of what's moving the broader market today.
/// Regenerated once per day at the 09:00 Europe/Berlin boundary; persisted in briefing.json.
struct MacroBriefing: Codable, Equatable {
    let summary: String
    let generatedAt: Date
}
