import Foundation

enum YahooNewsError: LocalizedError {
    case badURL
    case badResponse(status: Int)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .badURL:                return "Invalid Yahoo RSS URL."
        case .badResponse(let s):    return "Yahoo RSS HTTP \(s)."
        case .transport(let err):    return "Network error: \(err.localizedDescription)"
        }
    }
}

/// Fetches fresh per-ticker news from Yahoo Finance's public RSS feed.
/// No API key, no rate limits, updated within minutes of any news breaking.
/// URL shape: https://feeds.finance.yahoo.com/rss/2.0/headline?s={SYMBOL}&region=US&lang=en-US
actor YahooNewsClient {
    static let shared = YahooNewsClient()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.urlCache = URLCache(memoryCapacity: 1 * 1024 * 1024, diskCapacity: 8 * 1024 * 1024)
        config.requestCachePolicy = .useProtocolCachePolicy
        self.session = URLSession(configuration: config)
    }

    func news(symbol: String) async throws -> [NewsArticle] {
        var comps = URLComponents(string: "https://feeds.finance.yahoo.com/rss/2.0/headline")
        comps?.queryItems = [
            URLQueryItem(name: "s", value: symbol),
            URLQueryItem(name: "region", value: "US"),
            URLQueryItem(name: "lang", value: "en-US"),
        ]
        guard let url = comps?.url else { throw YahooNewsError.badURL }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw YahooNewsError.transport(error)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw YahooNewsError.badResponse(status: http.statusCode)
        }

        let items = YahooRSSParser.parse(data: data)
        return items.compactMap { Self.toNewsArticle(item: $0, symbol: symbol) }
    }

    // MARK: - Conversion

    private static let pubDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return fmt
    }()

    private static func toNewsArticle(item: YahooRSSParser.Item, symbol: String) -> NewsArticle? {
        guard !item.title.isEmpty, !item.link.isEmpty else { return nil }

        let datetime = pubDateFormatter.date(from: item.pubDate)?.timeIntervalSince1970
            ?? Date().timeIntervalSince1970

        let summary = item.description
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return NewsArticle(
            id: abs(item.link.hashValue),
            category: "yahoo",
            datetime: datetime,
            headline: item.title,
            image: nil,
            related: symbol,
            source: "Yahoo Finance",
            summary: summary.isEmpty ? nil : summary,
            url: item.link
        )
    }
}

// MARK: - RSS parser

/// Minimal RSS 2.0 parser — extracts <item>{<title>, <link>, <pubDate>, <description>}.
private final class YahooRSSParser: NSObject, XMLParserDelegate {
    struct Item {
        var title = ""
        var link = ""
        var pubDate = ""
        var description = ""
    }

    private var items: [Item] = []
    private var current: Item?
    private var buffer = ""

    static func parse(data: Data) -> [Item] {
        let delegate = YahooRSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        if elementName == "item" { current = Item() }
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "title":       current?.title = text
        case "link":        current?.link = text
        case "pubDate":     current?.pubDate = text
        case "description": current?.description = text
        case "item":
            if let item = current { items.append(item) }
            current = nil
        default: break
        }
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) {
            buffer += s
        }
    }
}
