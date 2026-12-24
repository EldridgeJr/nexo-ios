import Foundation

/// Option trades and account value of one IBKR activity statement.
struct IBKRStatement: Equatable {
    /// First and last day of the statement ("yyyy-MM-dd").
    let startDay: String
    let endDay: String
    let trades: [RealizedTrade]
    let openings: [OptionOpening]
    /// Closing option rows left out because they are not in USD.
    let skippedNonUSD: Int
    /// Nil when the account value or the deposits are missing or do not add up. The trades still import.
    let account: Account?

    struct Account: Equatable {
        let period: AccountPeriod
        let flows: [CashFlow]
    }
}

enum IBKRStatementError: LocalizedError, Equatable {
    case unreadable
    case notAnActivityStatement
    case missingPeriod
    case baseCurrencyNotEUR(String)
    case missingTrades
    case missingSummary
    case missingColumn(String)
    case invalidRow(line: Int)
    case missingEuroAmount([String])

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Die Datei konnte nicht gelesen werden."
        case .notAnActivityStatement:
            return "Das ist kein IBKR Activity Statement. Exportiere den Auszug als CSV in englischer Sprache."
        case .missingPeriod:
            return "Im Auszug fehlt der Zeitraum."
        case .baseCurrencyNotEUR(let currency):
            return "Die Basiswährung des Auszugs ist \(currency). Nexo braucht einen Auszug mit Basiswährung EUR."
        case .missingTrades:
            return "Im Auszug fehlt der Abschnitt „Trades“."
        case .missingSummary:
            return "Im Auszug fehlt der Abschnitt „Realized & Unrealized Performance Summary“."
        case .missingColumn(let column):
            return "Im Auszug fehlt die Spalte „\(column)“."
        case .invalidRow(let line):
            return "Zeile \(line) im Auszug ist unvollständig oder ungültig."
        case .missingEuroAmount(let symbols):
            let shown = symbols.prefix(3).joined(separator: ", ")
            let more = symbols.count > 3 ? " und \(symbols.count - 3) weitere" : ""
            return "Für diese Kontrakte fehlt der Euro-Betrag: \(shown)\(more)."
        }
    }
}

/// Reads the CSV export of an IBKR activity statement.
///
/// Each line is `Section,Header|Data|SubTotal|Total,…`. A section can repeat its header
/// with other columns (e.g. stocks vs. forex), so columns are always resolved by name
/// against the latest header.
enum IBKRStatementParser {
    private static let tradesSection = "Trades"
    private static let summarySection = "Realized & Unrealized Performance Summary"
    private static let depositsSection = "Deposits & Withdrawals"

    private struct Closing {
        let symbol: String
        let day: String
        let time: String
        let quantity: Double
        let amountUSD: Double
        let price: Double?
        let costUSD: Double?
    }

    private struct Opening {
        let symbol: String
        let day: String
        let time: String
        let quantity: Double
        let price: Double
    }

    /// Collects "Change in NAV" and "Deposits & Withdrawals".
    private struct AccountReader {
        /// "Change in NAV" by field name.
        var values: [String: Double] = [:]
        private var flows: [CashFlow] = []
        /// Rows of a foreign currency, waiting for their "Total in EUR" row.
        private var foreign: [CashFlow] = []
        private var isInvalid = false

        /// The first column is a currency, or the label of a total.
        mutating func readDeposit(currency: String?, day: String?, amount: Double?) {
            guard let currency, let amount else { return isInvalid = true }
            if currency == "Total in EUR" {
                let total = foreign.reduce(0) { $0 + $1.amountEUR }
                if total != 0 {
                    flows += foreign.map { CashFlow(day: $0.day, amountEUR: $0.amountEUR / total * amount) }
                } else if !foreign.isEmpty {
                    isInvalid = true
                }
                foreign = []
            } else if !currency.hasPrefix("Total") {
                guard let day else { return isInvalid = true }
                let flow = CashFlow(day: day, amountEUR: amount)
                if currency == "EUR" { flows.append(flow) } else { foreign.append(flow) }
            }
        }

        func account(in period: (start: String, end: String)) -> IBKRStatement.Account? {
            guard !isInvalid, foreign.isEmpty,
                  let start = values["Starting Value"], let end = values["Ending Value"] else { return nil }
            // The summary states the same sum. A difference means that a deposit was missed or misread.
            let sum = flows.reduce(0) { $0 + $1.amountEUR }
            let gross = flows.reduce(0) { $0 + abs($1.amountEUR) }
            guard abs(sum - (values[depositsSection] ?? 0)) <= max(1, gross * 0.01) else { return nil }
            return IBKRStatement.Account(
                period: AccountPeriod(startDay: period.start, endDay: period.end, startValue: start, endValue: end),
                flows: flows.map { CashFlow(day: reportDay($0.day, in: period), amountEUR: $0.amountEUR) }
            )
        }
    }

    static func parse(_ data: Data) throws -> IBKRStatement {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
            throw IBKRStatementError.unreadable
        }
        return try parse(text)
    }

    static func parse(_ text: String) throws -> IBKRStatement {
        var headers: [String: [String: Int]] = [:]
        var isStatement = false
        var period: (start: String, end: String)?
        var closings: [Closing] = []
        var openings: [Opening] = []
        var euroBySymbol: [String: Double] = [:]
        var skippedNonUSD = 0
        var account = AccountReader()

        for row in CSVReader.rows(in: text) {
            let fields = row.fields
            guard fields.count > 2 else { continue }
            let section = fields[0]

            if fields[1] == "Header" {
                if section == "Statement" { isStatement = true }
                headers[section] = Dictionary(
                    fields.enumerated().dropFirst(2).map { ($1, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                continue
            }
            guard fields[1] == "Data" else { continue }

            func value(_ column: String) throws -> String {
                guard let index = headers[section]?[column] else {
                    throw IBKRStatementError.missingColumn(column)
                }
                guard index < fields.count else { throw IBKRStatementError.invalidRow(line: row.line) }
                return fields[index]
            }
            func number(_ column: String) throws -> Double {
                guard let number = Self.number(try value(column)) else {
                    throw IBKRStatementError.invalidRow(line: row.line)
                }
                return number
            }

            switch section {
            case "Statement" where fields[2] == "Period" && fields.count > 3:
                period = Self.period(fields[3])

            case "Account Information" where fields[2] == "Base Currency" && fields.count > 3:
                guard fields[3] == "EUR" else { throw IBKRStatementError.baseCurrencyNotEUR(fields[3]) }

            case tradesSection:
                // "Order" rows only: "Trade" and "ClosedLot" rows repeat the same amounts in detail.
                guard try value("DataDiscriminator") == "Order",
                      isOption(try value("Asset Category")) else { continue }
                let codes = Self.codes(try value("Code"))
                let isClosing = codes.contains("C")
                guard isClosing || codes.contains("O") else { continue }
                guard try value("Currency") == "USD" else {
                    if isClosing { skippedNonUSD += 1 }
                    continue
                }
                let dateTime = try value("Date/Time")
                guard let day = Self.day(dateTime) else {
                    throw IBKRStatementError.invalidRow(line: row.line)
                }
                let time = Self.time(dateTime)
                let quantity = abs(try number("Quantity"))
                guard quantity > 0 else { throw IBKRStatementError.invalidRow(line: row.line) }
                let symbol = normalized(try value("Symbol"))
                // Prices and cost are extra detail; without them the amounts still import.
                let price = try? number("T. Price")
                if isClosing {
                    closings.append(Closing(
                        symbol: symbol,
                        day: day,
                        time: time,
                        quantity: quantity,
                        amountUSD: try number("Realized P/L"),
                        price: price,
                        costUSD: (try? number("Basis")).map(abs)
                    ))
                } else if let price {
                    openings.append(Opening(symbol: symbol, day: day, time: time, quantity: quantity, price: price))
                }

            case summarySection:
                guard isOption(try value("Asset Category")) else { continue }
                let symbol = normalized(try value("Symbol"))
                guard !symbol.isEmpty else { continue }
                euroBySymbol[symbol, default: 0] += try number("Realized Total")

            case "Change in NAV":
                if let name = try? value("Field Name"), let amount = try? number("Field Value") {
                    account.values[name] = amount
                }

            case depositsSection:
                account.readDeposit(currency: try? value("Currency"),
                                    day: (try? value("Settle Date")).flatMap(Self.day),
                                    amount: try? number("Amount"))

            default:
                continue
            }
        }

        guard isStatement else { throw IBKRStatementError.notAnActivityStatement }
        guard let period else { throw IBKRStatementError.missingPeriod }
        guard headers[tradesSection] != nil else { throw IBKRStatementError.missingTrades }
        guard closings.isEmpty || headers[summarySection] != nil else { throw IBKRStatementError.missingSummary }

        return IBKRStatement(
            startDay: period.start,
            endDay: period.end,
            trades: try allocateEuro(closings, euroBySymbol: euroBySymbol, period: period),
            openings: openings.map {
                OptionOpening(symbol: $0.symbol, day: $0.day, time: $0.time,
                              reportDay: reportDay($0.day, in: period), quantity: $0.quantity, price: $0.price)
            },
            skippedNonUSD: skippedNonUSD,
            account: account.account(in: period)
        )
    }

    /// Splits each contract's euro total across its closings by their USD results.
    ///
    /// Each closing is converted at the statement's overall rate. What is then missing to the
    /// contract's exact total is spread by the size of the results, so a gain stays a gain
    /// even when the same contract was also closed at a loss.
    private static func allocateEuro(
        _ closings: [Closing],
        euroBySymbol: [String: Double],
        period: (start: String, end: String)
    ) throws -> [RealizedTrade] {
        // Never import a contract silently without its euro amount.
        let missing = Set(closings.filter { $0.amountUSD != 0 && euroBySymbol[$0.symbol] == nil }.map(\.symbol))
        guard missing.isEmpty else { throw IBKRStatementError.missingEuroAmount(missing.sorted()) }

        let bySymbol = Dictionary(grouping: closings, by: \.symbol).mapValues { closings in
            (net: closings.reduce(0) { $0 + $1.amountUSD },
             gross: closings.reduce(0) { $0 + abs($1.amountUSD) },
             quantity: closings.reduce(0) { $0 + $1.quantity })
        }
        // Least squares over the contracts: large results decide, results near zero hardly count.
        let squares = bySymbol.values.reduce(0) { $0 + $1.net * $1.net }
        let products = bySymbol.reduce(0) { $0 + $1.value.net * (euroBySymbol[$1.key] ?? 0) }
        let rate = squares > 0 ? max(0, products / squares) : 0

        func amountEUR(_ closing: Closing) -> Double {
            guard let sums = bySymbol[closing.symbol] else { return 0 }
            let total = euroBySymbol[closing.symbol] ?? 0
            guard sums.gross > 0 else { return total * closing.quantity / sums.quantity }
            return closing.amountUSD * rate + (total - sums.net * rate) * abs(closing.amountUSD) / sums.gross
        }

        return closings.map { closing in
            return RealizedTrade(
                symbol: closing.symbol,
                closeDay: closing.day,
                reportDay: reportDay(closing.day, in: period),
                quantity: closing.quantity,
                amountUSD: closing.amountUSD,
                amountEUR: amountEUR(closing),
                closeTime: closing.time,
                price: closing.price,
                costUSD: closing.costUSD
            )
        }
    }

    private static func reportDay(_ day: String, in period: (start: String, end: String)) -> String {
        min(max(day, period.start), period.end)
    }

    // MARK: - Field parsing

    /// "Equity and Index Options", "Options On Futures", …
    private static func isOption(_ category: String) -> Bool {
        category.localizedCaseInsensitiveContains("option")
    }

    /// Codes are separated by semicolons ("C;P"). Compared as a whole, because "Ca" and "Co" mean other things.
    private static func codes(_ text: String) -> Set<String> {
        Set(text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) })
    }

    private static func normalized(_ symbol: String) -> String {
        symbol.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Statement numbers use US notation: "-1,234.56".
    private static func number(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: "")), value.isFinite else { return nil }
        return value
    }

    /// "2026-03-05, 10:12:33" → "2026-03-05"
    private static func day(_ text: String) -> String? {
        let day = String(text.prefix(10))
        guard let date = dayFormatter.date(from: day), dayFormatter.string(from: date) == day else { return nil }
        return day
    }

    /// "2026-03-05, 10:12:33" → "10:12:33"
    private static func time(_ text: String) -> String {
        text.split(separator: ",").dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }

    /// "March 1, 2026 - August 31, 2026", or a single date for daily statements.
    private static func period(_ text: String) -> (start: String, end: String)? {
        let days = text.components(separatedBy: " - ").map { part in
            periodFormatter.date(from: part.trimmingCharacters(in: .whitespaces)).map(dayFormatter.string(from:))
        }
        guard (1...2).contains(days.count), let start = days.first ?? nil, let end = days.last ?? nil,
              start <= end else { return nil }
        return (start, end)
    }

    private static let dayFormatter = formatter("yyyy-MM-dd")
    private static let periodFormatter = formatter("MMMM d, yyyy")

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }
}

/// Minimal RFC 4180 reader: quoted fields, doubled quotes, LF and CRLF.
enum CSVReader {
    struct Row: Equatable {
        /// 1-based line the row starts on.
        let line: Int
        let fields: [String]
    }

    static func rows(in text: String) -> [Row] {
        var rows: [Row] = []
        var fields: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var line = 1
        var rowLine = 1

        func endField() {
            fields.append(String(field).trimmingCharacters(in: .whitespaces))
            field = String.UnicodeScalarView()
        }
        func endRow() {
            endField()
            if fields != [""] { rows.append(Row(line: rowLine, fields: fields)) }
            fields = []
        }

        // Scalars, not Characters: Swift treats "\r\n" as one Character.
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }

        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "\n" { line += 1 }

            if inQuotes {
                if c != "\"" {
                    field.append(c)
                } else if i + 1 < scalars.count, scalars[i + 1] == "\"" {
                    field.append(c)
                    i += 1
                } else {
                    inQuotes = false
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",":  endField()
                case "\r": break
                case "\n":
                    endRow()
                    rowLine = line
                default:   field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !fields.isEmpty { endRow() }
        return rows
    }
}
