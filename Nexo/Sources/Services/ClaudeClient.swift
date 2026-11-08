import Foundation

enum ClaudeError: LocalizedError {
    case dailyLimitReached
    case backend(Error)
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .dailyLimitReached:
            return "KI-Tageslimit erreicht. Morgen geht es weiter."
        case .backend(let err):
            return err.localizedDescription
        case .badResponse(let status, let body):
            return "KI HTTP \(status): \(body.prefix(200))"
        case .decoding(let err):
            return "Decode error: \(err.localizedDescription)"
        case .transport(let err):
            return "Network error: \(err.localizedDescription)"
        case .emptyResponse:
            return "Claude returned no content."
        }
    }
}

/// Claude client for briefing texts. Requests go through the Nexo backend (`/ai/messages`),
/// which holds the Anthropic key, pins the model and enforces a per-user daily limit.
actor ClaudeClient {
    static let shared = ClaudeClient()

    private let decoder = JSONDecoder()

    private init() {}

    /// Sends one system + user prompt through the backend proxy and returns the joined text.
    private func complete(system: String, user: String, maxTokens: Int) async throws -> String {
        let body = Request(
            max_tokens: maxTokens,
            system: system,
            messages: [Request.Message(role: "user", content: user)]
        )

        let data: Data
        do {
            data = try await NexoBackendClient.shared.aiMessages(body)
        } catch NexoBackendError.rateLimited {
            throw ClaudeError.dailyLimitReached
        } catch NexoBackendError.badResponse(let status, let body) {
            throw ClaudeError.badResponse(status: status, body: body)
        } catch {
            throw ClaudeError.backend(error)
        }

        let decoded: Response
        do {
            decoded = try decoder.decode(Response.self, from: data)
        } catch {
            throw ClaudeError.decoding(error)
        }

        let text = decoded.content
            .compactMap { $0.type == "text" ? $0.text : nil }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ClaudeError.emptyResponse }
        return text
    }

    /// Generates a 3-sentence German macro briefing from the supplied news headlines.
    func macroBriefing(from headlines: [NewsArticle]) async throws -> String {
        try await complete(
            system: Self.systemPrompt,
            user: Self.buildUserMessage(headlines),
            maxTokens: 400
        )
    }

    /// Generates a 2-3 sentence German summary per stock, synthesizing recent headlines
    /// with price action, analyst consensus, options signals, and today's macro context.
    func stockSummaries(for inputs: [StockSummaryInput]) async throws -> [String: String] {
        guard !inputs.isEmpty else { return [:] }

        let text = try await complete(
            system: Self.summarySystemPrompt,
            user: Self.buildSummaryUserMessage(inputs),
            maxTokens: 2500
        )

        let jsonText = Self.extractJSON(from: text)
        guard let jsonData = jsonText.data(using: .utf8) else {
            throw ClaudeError.emptyResponse
        }
        do {
            return try decoder.decode([String: String].self, from: jsonData)
        } catch {
            throw ClaudeError.decoding(error)
        }
    }

    private static let summarySystemPrompt: String = """
    Du bist ein Finanz-Assistent für eine persönliche Options-Trading-App. Für jede Aktie erhältst du die letzten Nachrichten und Kontextdaten (Kurs, Analysteneinschätzung, IV, UOA, Earnings-Termin, heutige Makro-Lage).

    Schreibe 2-3 informative deutsche Sätze pro Aktie (zusammen ~220-320 Zeichen). Ziel: Der Leser soll nach dem Lesen verstehen, was heute passiert und warum — genug Kontext, aber ohne Füllwörter.

    Inhaltlich deckst du ab:
    1. Was bewegt die Aktie heute und warum (Ursache aus News, Kurs oder Makro — "weil …", "wegen …")
    2. Wie der Kontext (Analysten, IV, Earnings-Abstand, Sektor-Lage) das einordnet
    3. Was optionsrelevant ist, wenn es ins Bild passt (z. B. "IV vor Earnings aufgebläht", "UOA auf Calls signalisiert bullischen Flow")

    Regeln:
    - Nur Information aus den gelieferten Quellen. Keine Erfindungen.
    - Konkret, nicht generisch — vermeide leere Phrasen wie "Anleger sind vorsichtig" oder "der Markt bewegt sich". Nenne Zahlen, Namen, Ursachen.
    - Kein Markdown, keine Aufzählungen, reiner Fließtext.
    - Wenn keine News und Kurs stabil: einen Satz, der das klar sagt und auf den Makro-Kontext verweist.

    Antworte AUSSCHLIESSLICH mit gültigem JSON — keine Markdown-Fences, kein Kommentar:
    {"AAPL": "Zusammenfassung…", "NVDA": "Zusammenfassung…"}

    Jedes eingegebene Symbol muss im JSON vorkommen.
    """

    private static func buildSummaryUserMessage(_ inputs: [StockSummaryInput]) -> String {
        var sections: [String] = []
        for input in inputs {
            var header = "\(input.symbol) (\(input.name))"
            var ctx: [String] = []
            if let p = input.price { ctx.append("Kurs $\(String(format: "%.2f", p))") }
            if let d = input.dailyDelta { ctx.append("Delta \(String(format: "%+.2f", d))%") }
            if let r = input.analystRating { ctx.append("Analysten: \(r)") }
            if let iv = input.atmIV { ctx.append("IV \(Int((iv * 100).rounded()))%") }
            if let e = input.earningsDays { ctx.append("Earnings in \(e)T") }
            if !input.unusualStrikes.isEmpty {
                let uoa = input.unusualStrikes.map { "\($0.isCall ? "C" : "P") $\(Int($0.strike)) \(Int($0.ratio.rounded()))×OI" }.joined(separator: ", ")
                ctx.append("UOA: \(uoa)")
            }
            if !ctx.isEmpty { header += " — " + ctx.joined(separator: " · ") }

            var section = header
            if input.headlines.isEmpty {
                section += "\n  Keine aktuellen Meldungen."
            } else {
                for h in input.headlines.prefix(5) {
                    var line = "  - \(h.headline) (\(h.source), vor \(h.hoursAgo)h)"
                    if let s = h.summary, !s.isEmpty {
                        let trimmed = s.prefix(200)
                        line += "\n    \(trimmed)"
                    }
                    section += "\n" + line
                }
            }
            sections.append(section)
        }

        var message = "Aktien-Zusammenfassungen erstellen:\n\n" + sections.joined(separator: "\n\n")
        if let macro = inputs.first?.macroContext, !macro.isEmpty {
            message += "\n\nHeutige Makro-Lage:\n\(macro)"
        }
        return message
    }

    private static func extractJSON(from text: String) -> String {
        // Find the first `{` and the last `}` — robust against minor prose leakage.
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else { return text }
        return String(text[start...end])
    }

    // MARK: - Prompt

    private static let systemPrompt: String = """
    Du bist ein deutschsprachiger Markt-Briefing-Assistent für eine private Watchlist-App. \
    Du erhältst die aktuellen Top-Nachrichten vom Finanzmarkt und schreibst GENAU DREI deutsche Sätze, \
    die erklären, was die breiten Märkte heute bewegt und warum.

    Regeln:
    - Fokus auf Makro: Fed/Zinsen, Geopolitik (Krieg, Handel, Sanktionen), Ölpreis, zentrale Wirtschaftsindikatoren, sektorweite Verschiebungen.
    - Einzelne Unternehmensmeldungen ignorieren, außer sie haben marktweite Auswirkungen.
    - Keine Aufzählung, kein Markdown, keine Überschriften — nur Fließtext.
    - Nenne konkrete Ursachen (z. B. „weil …“), nicht nur Bewegungen.
    - Wenn keine klare Makro-Story erkennbar ist, antworte exakt: „Der Markt zeigt heute keinen klaren Richtungstrend.“
    """

    private static func buildUserMessage(_ headlines: [NewsArticle]) -> String {
        let top = headlines
            .sorted { $0.datetime > $1.datetime }
            .prefix(20)
        let lines = top.map { article -> String in
            var line = "- \(article.headline)"
            if let source = article.source, !source.isEmpty {
                line += " (\(source))"
            }
            if let summary = article.summary, !summary.isEmpty {
                let trimmed = summary.prefix(280)
                line += "\n  \(trimmed)"
            }
            return line
        }
        return "Aktuelle Top-Nachrichten:\n\n" + lines.joined(separator: "\n")
    }

    // MARK: - API shapes

    /// Body for the backend proxy; the model is chosen server-side.
    private struct Request: Encodable {
        let max_tokens: Int
        let system: String
        let messages: [Message]

        struct Message: Encodable {
            let role: String
            let content: String
        }
    }

    private struct Response: Decodable {
        let content: [Block]

        struct Block: Decodable {
            let type: String
            let text: String?
        }
    }
}
