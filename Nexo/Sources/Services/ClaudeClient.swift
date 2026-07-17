import Foundation

enum ClaudeError: LocalizedError {
    case missingKey
    case badResponse(status: Int, body: String)
    case decoding(Error)
    case transport(Error)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Anthropic API key not set. Open Secrets.swift and paste your key."
        case .badResponse(let status, let body):
            return "Anthropic HTTP \(status): \(body.prefix(200))"
        case .decoding(let err):
            return "Decode error: \(err.localizedDescription)"
        case .transport(let err):
            return "Network error: \(err.localizedDescription)"
        case .emptyResponse:
            return "Claude returned no content."
        }
    }
}

/// Minimal Anthropic Messages API client — used for the once-daily macro briefing summary.
actor ClaudeClient {
    static let shared = ClaudeClient()

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let model = "claude-sonnet-4-6"
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)
    }

    /// Generates a 3-sentence German macro briefing from the supplied news headlines.
    func macroBriefing(from headlines: [NewsArticle]) async throws -> String {
        let key = Secrets.anthropicAPIKey
        guard !key.isEmpty, key.hasPrefix("sk-ant-") else {
            throw ClaudeError.missingKey
        }

        let body = Request(
            model: model,
            max_tokens: 400,
            system: Self.systemPrompt,
            messages: [Request.Message(role: "user", content: Self.buildUserMessage(headlines))]
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try encoder.encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ClaudeError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ClaudeError.badResponse(status: -1, body: "no http response")
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw ClaudeError.badResponse(status: http.statusCode, body: bodyText)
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

    /// Generates a per-symbol options strategy + 1-2 sentence German rationale for a batch
    /// of opportunity inputs. Returns a dict keyed by symbol. Symbols omitted from the
    /// response are treated as "skip" by the caller.
    func strategies(for inputs: [OpportunityInput]) async throws -> [String: StrategyDecision] {
        guard !inputs.isEmpty else { return [:] }

        let key = Secrets.anthropicAPIKey
        guard !key.isEmpty, key.hasPrefix("sk-ant-") else {
            throw ClaudeError.missingKey
        }

        let body = Request(
            model: model,
            max_tokens: 2500,
            system: Self.strategySystemPrompt,
            messages: [Request.Message(role: "user", content: Self.buildStrategyUserMessage(inputs))]
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try encoder.encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ClaudeError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ClaudeError.badResponse(status: -1, body: "no http response")
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw ClaudeError.badResponse(status: http.statusCode, body: bodyText)
        }

        let decoded = try decoder.decode(Response.self, from: data)
        let text = decoded.content
            .compactMap { $0.type == "text" ? $0.text : nil }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Claude sometimes wraps JSON in a ```json fence — strip if present.
        let jsonText = Self.extractJSON(from: text)
        guard let jsonData = jsonText.data(using: .utf8) else {
            throw ClaudeError.emptyResponse
        }

        do {
            return try decoder.decode([String: StrategyDecision].self, from: jsonData)
        } catch {
            throw ClaudeError.decoding(error)
        }
    }

    /// Generates a 2-3 sentence German summary per stock, synthesizing recent headlines
    /// with price action, analyst consensus, options signals, and today's macro context.
    func stockSummaries(for inputs: [StockSummaryInput]) async throws -> [String: String] {
        guard !inputs.isEmpty else { return [:] }

        let key = Secrets.anthropicAPIKey
        guard !key.isEmpty, key.hasPrefix("sk-ant-") else {
            throw ClaudeError.missingKey
        }

        let body = Request(
            model: model,
            max_tokens: 2500,
            system: Self.summarySystemPrompt,
            messages: [Request.Message(role: "user", content: Self.buildSummaryUserMessage(inputs))]
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ClaudeError.badResponse(status: -1, body: "no http response")
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw ClaudeError.badResponse(status: http.statusCode, body: bodyText)
        }

        let decoded = try decoder.decode(Response.self, from: data)
        let text = decoded.content
            .compactMap { $0.type == "text" ? $0.text : nil }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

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

    private static let strategySystemPrompt: String = """
    Du bist ein Options-Trading-Strategist für eine private App. Für jede Aktie entscheidest du die passende Options-Strategie basierend auf den Signalen.

    Verfügbare Strategien:
    - "longCall": Bullish direktional (Kauf von Calls) — starke Aufwärtsbewegung oder bullische ungewöhnliche Optionsaktivität
    - "longPut": Bearish direktional (Kauf von Puts) — starke Abwärtsbewegung oder bärische ungewöhnliche Optionsaktivität
    - "sellPremium": Hohe IV vor Earnings — verkaufe Prämie (Short Straddle / Iron Condor) um die aufgeblähte Volatilität zu ernten
    - "buyPremium": Niedrige IV vor Katalysator — kaufe Straddle/Strangle um billige Volatilität vor einem bekannten Ereignis zu besitzen
    - "skip": Kein klares Setup — ignoriere diese Aktie

    Regeln:
    - Wähle nur dann "skip", wenn die Signale wirklich widersprüchlich oder leer sind (z. B. keine UOA, IV-neutral, kein Earnings-Termin, kein Trend). Bei schwachem aber konsistentem Signal wähle die naheliegendste Strategie und sag in der Rationale klar, dass das Setup leichtgewichtig ist.
    - Niedriger Score allein ist kein Grund für "skip" — er reflektiert die Signalstärke, nicht das Fehlen einer Richtung.

    Rationale auf Deutsch, 1-2 Sätze, konkret (nenne IV-Level, Earnings-Abstand, UOA-Strikes wenn relevant), keine generischen Phrasen. Bei schwachem Setup explizit kennzeichnen ("Schwaches Signal —", "Vorsichtig —").

    Antworte AUSSCHLIESSLICH mit gültigem JSON in dieser Form — keine Markdown-Fences, keinen Kommentar:
    {"SYMBOL": {"strategy": "longCall", "rationale": "Kurze Begründung."}, ...}

    Jedes eingegebene Symbol muss im JSON vorkommen.
    """

    private static func buildStrategyUserMessage(_ inputs: [OpportunityInput]) -> String {
        let lines = inputs.map { input -> String in
            var parts: [String] = []
            parts.append("Delta \(String(format: "%+.2f", input.dailyDelta))%")
            if let days = input.earningsDays { parts.append("Earnings in \(days)T") }
            if let iv = input.atmIV { parts.append("IV \(Int((iv * 100).rounded()))%") }
            if !input.unusualStrikes.isEmpty {
                let uoa = input.unusualStrikes.map { "\($0.isCall ? "C" : "P") $\(Int($0.strike)) \(Int($0.ratio.rounded()))×OI" }.joined(separator: ", ")
                parts.append("UOA: \(uoa)")
            }
            if let trend = input.analystTrend { parts.append("Analysten: \(trend)") }
            parts.append("Score \(input.score)")
            return "\(input.symbol) (\(input.name)) — \(parts.joined(separator: " · "))"
        }
        return "Aktien-Setups:\n\n" + lines.joined(separator: "\n")
    }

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

    private struct Request: Encodable {
        let model: String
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
