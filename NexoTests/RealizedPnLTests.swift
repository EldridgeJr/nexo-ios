import XCTest
@testable import Nexo

/// All symbols and amounts here are invented. Never add real statement data to this repo.
final class IBKRStatementParserTests: XCTestCase {
    func testImportsOnlyClosingOptionOrders() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [
                Fixture.order("ABC 17APR26 120 C", "2026-01-05", 2, 0, "O"),
                Fixture.order("ABC 17APR26 120 C", "2026-01-20", -2, 100.5, "C"),
                "Trades,Data,Trade,Equity and Index Options,USD,ABC 17APR26 120 C,\"2026-01-20, 10:00:00\",-2,1,1,1,-1,1,100.5,0,C",
                "Trades,Data,ClosedLot,Equity and Index Options,USD,ABC 17APR26 120 C,2026-01-05,2,1,,,,1,100.5,,ST",
                "Trades,SubTotal,,Equity and Index Options,USD,ABC 17APR26 120 C,,0,,,1,-1,1,100.5,0,",
                Fixture.order("XYZ 20FEB26 50 P", "2026-02-10", -1, -40, "C;P"),
                Fixture.order("XYZ 20FEB26 45 P", "2026-02-20", 1, 12, "C;Ep"),
                Fixture.order("ABC 17APR26 130 C", "2026-02-11", -1, 7, "Ca;P"),
                "Trades,Data,Order,Stocks,USD,ABC,\"2026-02-12, 10:00:00\",-10,1,1,1,-1,1,999,0,C",
            ],
            euro: [("ABC 17APR26 120 C", "90"), ("XYZ 20FEB26 50 P", "-36"), ("XYZ 20FEB26 45 P", "11")]
        ))

        XCTAssertEqual(statement.startDay, "2026-01-01")
        XCTAssertEqual(statement.endDay, "2026-03-31")
        XCTAssertEqual(statement.trades.map(\.amountUSD), [100.5, -40, 12])
        XCTAssertEqual(statement.trades.map(\.amountEUR), [90, -36, 11])
        XCTAssertEqual(statement.trades.map(\.closeDay), ["2026-01-20", "2026-02-10", "2026-02-20"])
    }

    func testSplitsEuroTotalByQuantity() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [
                Fixture.order("ABC 17APR26 120 C", "2026-01-20", -3, 300, "C"),
                Fixture.order("ABC 17APR26 120 C", "2026-02-20", -1, -50, "C;P"),
            ],
            euro: [("ABC 17APR26 120 C", "\"1,000.40\"")]
        ))
        XCTAssertEqual(statement.trades[0].amountEUR, 750.3, accuracy: 1e-9)
        XCTAssertEqual(statement.trades[1].amountEUR, 250.1, accuracy: 1e-9)
    }

    func testReadsThousandsSeparatorsCRLFAndBOM() throws {
        let text = Fixture.statement(
            trades: ["Trades,Data,Order,Equity and Index Options,USD,ABC 17APR26 120 C,\"2026-01-31, 23:59:59\",\"-1,200\",1,1,1,-1,1,\"-12,345.67\",0,C"],
            euro: [("ABC 17APR26 120 C", "\"-11,000.5\"")]
        )
        let statement = try IBKRStatementParser.parse(Data(("\u{FEFF}" + text.replacingOccurrences(of: "\n", with: "\r\n")).utf8))
        XCTAssertEqual(statement.trades.first?.quantity, 1200)
        XCTAssertEqual(statement.trades.first?.amountUSD, -12345.67)
        XCTAssertEqual(statement.trades.first?.amountEUR, -11000.5)
        XCTAssertEqual(statement.trades.first?.closeDay, "2026-01-31")
    }

    func testUsesLatestHeaderAndCountsNonUSDClosings() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [
                "Trades,Data,Order,Equity and Index Options,EUR,DEF 20MAR26 10 C,\"2026-01-20, 10:00:00\",-1,1,1,1,-1,1,5,0,C",
                "Trades,Header,DataDiscriminator,Asset Category,Currency,Symbol,Date/Time,Realized P/L,Quantity,Code",
                "Trades,Data,Order,Equity and Index Options,USD,ABC 17APR26 120 C,\"2026-01-21, 10:00:00\",33,-1,C",
            ],
            euro: [("ABC 17APR26 120 C", "30"), ("DEF 20MAR26 10 C", "5")]
        ))
        XCTAssertEqual(statement.trades.map(\.amountUSD), [33])
        XCTAssertEqual(statement.skippedNonUSD, 1)
    }

    func testRejectsUnusableFiles() {
        assertError(.notAnActivityStatement, "Datum,Betrag,Text\n1,2,3\n")
        let order = Fixture.order("ABC 17APR26 120 C", "2026-01-20", -1, 10, "C")
        assertError(.missingEuroAmount(["ABC 17APR26 120 C"]),
                    Fixture.statement(trades: [order], euro: [("OTHER 17APR26 1 C", "1")]))
        assertError(.baseCurrencyNotEUR("USD"),
                    Fixture.statement(trades: [order], euro: [("ABC 17APR26 120 C", "9")], base: "USD"))
        assertError(.missingPeriod,
                    Fixture.statement(trades: [order], euro: [("ABC 17APR26 120 C", "9")], period: "???"))
        assertError(.invalidRow(line: 6),
                    Fixture.statement(trades: [order.replacingOccurrences(of: "2026-01-20", with: "2026-13-20")],
                                      euro: [("ABC 17APR26 120 C", "9")]))
    }

    private func assertError(_ expected: IBKRStatementError, _ text: String, line: UInt = #line) {
        XCTAssertThrowsError(try IBKRStatementParser.parse(text), line: line) {
            XCTAssertEqual($0 as? IBKRStatementError, expected, line: line)
        }
    }
}

final class MonthlyPnLTests: XCTestCase {
    private let trades = [
        Fixture.trade("2025-11-28", usd: 11, eur: 10),
        Fixture.trade("2026-01-05", usd: 22, eur: 20),
        Fixture.trade("2026-01-31", usd: -55, eur: -50),
        Fixture.trade("2026-04-01", usd: 110, eur: 100),
    ]

    func testActivePeriodSpansFirstToLastMonth() {
        let pnl = MonthlyPnL(trades: trades, range: .active, currency: .eur)
        XCTAssertEqual(pnl.entries.map(\.id), ["2025-11", "2025-12", "2026-01", "2026-02", "2026-03", "2026-04"])
        XCTAssertEqual(pnl.entries.map(\.amount), [10, 0, -30, 0, 0, 100])
        XCTAssertEqual(pnl.entries.map(\.running), [10, 10, -20, -20, -20, 80])
        XCTAssertEqual(pnl.total, 80)
        XCTAssertEqual(pnl.tradeCount, 4)
        XCTAssertEqual(pnl.axisMonths, pnl.entries.map(\.month))
    }

    func testYearStartsAtZeroAndShowsTwelveMonths() {
        let pnl = MonthlyPnL(trades: trades, range: .year(2026), currency: .usd)
        XCTAssertEqual(pnl.entries.map(\.running), [-33, -33, -33, 77])
        XCTAssertEqual(pnl.axisMonths.count, 12)
        XCTAssertEqual(MonthlyPnL.years(in: trades), [2026, 2025])
    }

    func testTotalUsesUnroundedAmounts() {
        let trades = ["2026-01-05", "2026-02-05", "2026-03-05"].map { Fixture.trade($0, usd: 0, eur: 1.004) }
        let pnl = MonthlyPnL(trades: trades, range: .active, currency: .eur)
        XCTAssertEqual(MonthlyPnLView.money(pnl.entries[0].amount, .eur), "+1,00 €")
        XCTAssertEqual(MonthlyPnLView.money(pnl.total, .eur), "+3,01 €")
    }

    func testMoneyFormat() {
        XCTAssertEqual(MonthlyPnLView.money(-1234.5, .eur), "−1.234,50 €")
        XCTAssertEqual(MonthlyPnLView.money(1234.5, .usd), "+$1.234,50")
        XCTAssertEqual(MonthlyPnLView.money(-0.001, .eur), "0,00 €")
    }
}

@MainActor
final class RealizedPnLStoreTests: XCTestCase {
    private var directory: URL!
    private var file: URL { directory.appendingPathComponent("realized_pnl.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testReimportCreatesNoDuplicatesAndPersists() throws {
        let store = RealizedPnLStore(file: file)
        let text = Fixture.statement(
            // Two identical fills are two real trades and must both survive.
            trades: Array(repeating: Fixture.order("ABC 17APR26 120 C", "2026-01-20", -1, 10, "C"), count: 2),
            euro: [("ABC 17APR26 120 C", "18")]
        )
        try store.apply(IBKRStatementParser.parse(text))
        try store.apply(IBKRStatementParser.parse(text))
        XCTAssertEqual(store.trades.map(\.amountEUR), [9, 9])
        XCTAssertEqual(RealizedPnLStore(file: file).trades, store.trades)
    }

    func testReplacesOnlyTheStatementPeriod() throws {
        let store = RealizedPnLStore(file: file)
        try store.apply(Fixture.parsed("January 1, 2026 - February 28, 2026", days: ["2026-01-31", "2026-02-01", "2026-02-28"]))
        try store.apply(Fixture.parsed("February 1, 2026 - March 31, 2026", days: ["2026-02-15", "2026-03-31"]))
        XCTAssertEqual(store.trades.map(\.closeDay), ["2026-01-31", "2026-02-15", "2026-03-31"])
    }

    /// An evening session is dated the day before but reported in the next statement.
    func testTradeDatedJustOutsideThePeriodIsNotDuplicated() throws {
        let store = RealizedPnLStore(file: file)
        let january = try Fixture.parsed("January 1, 2026 - January 31, 2026", days: ["2026-01-10"])
        let february = try Fixture.parsed("February 1, 2026 - February 28, 2026", days: ["2026-01-31", "2026-02-10"])
        for statement in [january, february, february, january] { try store.apply(statement) }
        XCTAssertEqual(store.trades.map(\.closeDay), ["2026-01-10", "2026-01-31", "2026-02-10"])
    }

    func testReadsFirstFileVersionAndFillsDetailsOnReimport() throws {
        let old = """
        [{"id":"6F1C1C1E-0000-4000-8000-000000000001","symbol":"ABC 17APR26 120 C","closeDay":"2026-01-10",\
        "reportDay":"2026-01-10","quantity":1,"amountUSD":10,"amountEUR":9}]
        """
        try Data(old.utf8).write(to: file)
        let store = RealizedPnLStore(file: file)
        XCTAssertEqual(store.trades.map(\.amountEUR), [9])
        XCTAssertNil(store.trades[0].price)
        try store.apply(Fixture.parsed("January 1, 2026 - January 31, 2026", days: ["2026-01-10"]))
        XCTAssertEqual(store.trades.map(\.price), [1])
    }

    func testFailedImportKeepsExistingData() async throws {
        let store = RealizedPnLStore(file: file)
        try store.apply(Fixture.parsed("January 1, 2026 - January 31, 2026", days: ["2026-01-10"]))
        let before = store.trades
        let broken = directory.appendingPathComponent("broken.txt")
        try Data("kein,Auszug,hier".utf8).write(to: broken)
        do {
            _ = try await store.importStatement(from: broken)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? IBKRStatementError, .notAnActivityStatement)
        }
        XCTAssertEqual(store.trades, before)
        XCTAssertEqual(RealizedPnLStore(file: file).trades, before)
    }
}

final class MonthDetailTests: XCTestCase {
    private let april = YearMonth(year: 2026, month: 4)

    private func statement(_ trades: [String], euro: [(symbol: String, total: String)]) throws -> IBKRStatement {
        try IBKRStatementParser.parse(Fixture.statement(trades: trades, euro: euro, period: "January 1, 2026 - June 30, 2026"))
    }

    private func detail(_ statement: IBKRStatement, _ month: YearMonth, _ currency: PnLCurrency = .eur) -> MonthDetail? {
        MonthDetail(month: month, trades: statement.trades, openings: statement.openings, currency: currency)
    }

    func testGroupsByContractAndPairsOpeningsFirstInFirstOut() throws {
        let abc = "ABC 15MAY26 7.5 C"
        let imported = try statement([
            Fixture.leg(abc, "2026-03-30, 10:00:00", 2, price: 1, code: "O"),
            Fixture.leg(abc, "2026-04-02, 10:00:00", 3, price: 2, code: "O;P"),
            Fixture.leg(abc, "2026-04-02, 11:00:00", -3, price: 3, basis: -400, usd: 100, code: "C"),
            Fixture.leg(abc, "2026-05-04, 11:00:00", -2, price: 1.5, basis: -400, usd: -100, code: "C;P"),
            Fixture.leg("XYZ 17APR26 50 P", "2026-04-10, 09:30:00", 1, price: 4, code: "O"),
            Fixture.leg("XYZ 17APR26 50 P", "2026-04-10, 09:31:00", -1, price: 2, basis: -400, usd: -200, code: "C"),
        ], euro: [(abc, "10"), ("XYZ 17APR26 50 P", "-180")])

        let april = try XCTUnwrap(detail(imported, april))
        XCTAssertEqual(april.contracts.map(\.symbol), ["XYZ 17APR26 50 P", abc])
        XCTAssertEqual(april.amount, -174, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(april.percent), -12.5, accuracy: 1e-9)
        XCTAssertEqual(april.winRate, 0.5)
        XCTAssertTrue(april.hasDetails)
        // Two from March and one of the three from April.
        XCTAssertEqual(april.contracts[1].legs.map(\.quantity), [2, 1, 3])
        XCTAssertEqual(april.contracts[1].legs.map(\.isOpening), [true, true, false])
        XCTAssertFalse(april.contracts[1].isOpeningMissing)

        let may = try XCTUnwrap(detail(imported, YearMonth(year: 2026, month: 5)))
        XCTAssertEqual(may.contracts[0].legs.map(\.quantity), [2, 2])
        XCTAssertEqual(may.contracts[0].legs[0].price, 2)
        XCTAssertNil(detail(imported, YearMonth(year: 2026, month: 3)))
    }

    func testMarksMissingOpening() throws {
        let imported = try statement([Fixture.order("ABC 17APR26 120 C", "2026-04-02", -1, 10, "C")],
                                     euro: [("ABC 17APR26 120 C", "9")])
        XCTAssertEqual(detail(imported, april)?.contracts.first?.isOpeningMissing, true)
    }

    func testReadsContractLabel() {
        let contract = OptionContract(symbol: "BRK B 17APR26 7.5 P")
        XCTAssertEqual(contract?.ticker, "BRK B")
        XCTAssertEqual(contract?.label, "17APR $7.5P")
        XCTAssertNil(OptionContract(symbol: "ABC"))
    }

    func testMonthCard() throws {
        let imported = try statement([
            Fixture.leg("ABC 17APR26 120 C", "2026-04-02, 10:00:00", -2, price: 1, basis: -800, usd: 1000, code: "C"),
            Fixture.leg("ABC 17APR26 120 C", "2026-04-09, 10:00:00", -1, price: 1, basis: -200, usd: 500, code: "C"),
        ], euro: [("ABC 17APR26 120 C", "1234.4")])
        let card = PnLCardData(month: try XCTUnwrap(detail(imported, april)))
        XCTAssertEqual(card.period, "April 2026")
        XCTAssertEqual(card.percent, "+150.00%")
        XCTAssertEqual(card.amount, "+€1,234")
        XCTAssertEqual(card.date, "Apr 2 – Apr 9, 2026")
        XCTAssertEqual(card.stats.map(\.value), ["+150.00%", "2", "100%"])
    }

    func testTradeCardIsUnchanged() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 17, hour: 12))!
        let card = PnLCardData(trade: Trade(
            symbol: "ABC", right: .put, strike: 7.5, expiration: date, entryPremium: 10, exitPremium: 8,
            contracts: 2, openDate: date, closeDate: date
        ))
        XCTAssertEqual(card.chipParts.map(\.text), ["ABC", "$7.5 Strike", "Exp. Apr 17, 2026", "2× Contracts"])
        XCTAssertEqual(card.percent, "\u{2212}20.00%")
        XCTAssertEqual(card.amount, "\u{2212}$400")
        XCTAssertEqual(card.stats.map(\.value), ["\u{2212}20.00%", "$2,000", "$1,600"])
        XCTAssertFalse(card.isProfit)
    }
}

final class MonthCardStoreTests: XCTestCase {
    func testKeepsPhotoAndStylePerMonth() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MonthCardStore(directory: directory)
        let april = YearMonth(year: 2026, month: 4), may = april.next
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }

        XCTAssertNil(store.background(for: april).image)
        store.setPhoto(image, for: april)
        store.setStyle(inColor: true, grain: true, for: april)
        let saved = store.background(for: april)
        XCTAssertNotNil(saved.image)
        XCTAssertTrue(saved.inColor && saved.grain)
        XCTAssertNil(store.background(for: may).image)

        store.setPhoto(nil, for: april)
        store.setPhoto(image, for: april)
        XCTAssertFalse(store.background(for: april).inColor)
    }
}

// MARK: - Invented data

private enum Fixture {
    static func statement(
        trades: [String],
        euro: [(symbol: String, total: String)],
        period: String = "January 1, 2026 - March 31, 2026",
        base: String = "EUR"
    ) -> String {
        ([
            "Statement,Header,Field Name,Field Value",
            "Statement,Data,Period,\"\(period)\"",
            "Account Information,Header,Field Name,Field Value",
            "Account Information,Data,Base Currency,\(base)",
            "Trades,Header,DataDiscriminator,Asset Category,Currency,Symbol,Date/Time,Quantity,T. Price,C. Price,Proceeds,Comm/Fee,Basis,Realized P/L,MTM P/L,Code",
        ] + trades + [
            "Realized & Unrealized Performance Summary,Header,Asset Category,Symbol,Cost Adj.,Realized S/T Profit,Realized Total,Unrealized Total,Total,Code",
        ] + euro.map {
            "Realized & Unrealized Performance Summary,Data,Equity and Index Options,\($0.symbol),0,0,\($0.total),0,0,"
        } + [
            "Realized & Unrealized Performance Summary,Data,Total,,0,0,99999,0,0,",
        ]).joined(separator: "\n") + "\n"
    }

    static func order(_ symbol: String, _ day: String, _ quantity: Int, _ usd: Double, _ code: String) -> String {
        "Trades,Data,Order,Equity and Index Options,USD,\(symbol),\"\(day), 10:00:00\",\(quantity),1,1,1,-1,1,\(usd),0,\(code)"
    }

    static func leg(
        _ symbol: String, _ dateTime: String, _ quantity: Int, price: Double, basis: Double = 0, usd: Double = 0, code: String
    ) -> String {
        "Trades,Data,Order,Equity and Index Options,USD,\(symbol),\"\(dateTime)\",\(quantity),\(price),1,1,-1,\(basis),\(usd),0,\(code)"
    }

    static func parsed(_ period: String, days: [String]) throws -> IBKRStatement {
        try IBKRStatementParser.parse(statement(
            trades: days.map { order("ABC 17APR26 120 C", $0, -1, 10, "C") },
            euro: [("ABC 17APR26 120 C", "9")],
            period: period
        ))
    }

    static func trade(_ day: String, usd: Double, eur: Double) -> RealizedTrade {
        RealizedTrade(symbol: "ABC 17APR26 120 C", closeDay: day, reportDay: day, quantity: 1, amountUSD: usd, amountEUR: eur)
    }
}
