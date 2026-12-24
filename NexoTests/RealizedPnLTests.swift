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

    func testSplitsEuroTotalByResultAndKeepsTheSign() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [
                Fixture.order("ABC 17APR26 120 C", "2026-01-20", -1, 1000, "C"),
                Fixture.order("ABC 17APR26 120 C", "2026-02-20", -9, -900, "C;P"),
                Fixture.order("XYZ 20FEB26 50 P", "2026-02-10", -1, 5000, "C"),
            ],
            euro: [("ABC 17APR26 120 C", "\"109\""), ("XYZ 20FEB26 50 P", "\"4,500\"")]
        ))
        let abc = statement.trades.prefix(2).map(\.amountEUR)
        XCTAssertEqual(abc[0], 910, accuracy: 1)
        XCTAssertEqual(abc[1], -801, accuracy: 1)
        // The contract keeps the exact total from the statement.
        XCTAssertEqual(abc[0] + abc[1], 109, accuracy: 1e-9)
        XCTAssertEqual(statement.trades[2].amountEUR, 4500, accuracy: 1e-9)
    }

    func testSplitsEuroTotalByQuantityWithoutAnyResult() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [
                Fixture.order("ABC 17APR26 120 C", "2026-01-20", -3, 0, "C"),
                Fixture.order("ABC 17APR26 120 C", "2026-02-20", -1, 0, "C"),
            ],
            euro: [("ABC 17APR26 120 C", "-4")]
        ))
        XCTAssertEqual(statement.trades.map(\.amountEUR), [-3, -1])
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
        // Overall rate 0.9: +100 USD becomes 90 €, plus half of the missing 10 €.
        XCTAssertEqual(april.amount, 95 - 180, accuracy: 1e-9)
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
        XCTAssertEqual(may.amount, -85, accuracy: 1e-9)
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

        let hidden = PnLCardData(month: try XCTUnwrap(detail(imported, april)), hidesAmounts: true)
        XCTAssertNil(hidden.amount)
        XCTAssertEqual(hidden.chipParts.map(\.text), ["Options", "2 Trades"])
        XCTAssertEqual(hidden.percent, card.percent)
    }

    func testTradeCard() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 17, hour: 12))!
        let trade = Trade(
            symbol: "ABC", right: .put, strike: 7.5, expiration: date, entryPremium: 10, exitPremium: 8,
            contracts: 2, openDate: date, closeDate: date
        )
        let card = PnLCardData(trade: trade)
        XCTAssertEqual(card.chipParts.map(\.text), ["ABC", "$7.5 Strike", "Exp. Apr 17, 2026", "2× Contracts"])
        XCTAssertEqual(card.percent, "\u{2212}20.00%")
        XCTAssertEqual(card.amount, "\u{2212}$400")
        XCTAssertEqual(card.stats.map(\.value), ["\u{2212}20.00%", "$2,000", "$1,600"])
        XCTAssertFalse(card.isProfit)

        // Neither the amount nor anything it could be calculated from.
        let hidden = PnLCardData(trade: trade, hidesAmounts: true)
        XCTAssertNil(hidden.amount)
        XCTAssertEqual(hidden.chipParts.map(\.text), ["ABC", "$7.5 Strike", "Exp. Apr 17, 2026"])
        XCTAssertEqual(hidden.stats.map(\.value), ["\u{2212}20.00%", "$10.00", "$8.00"])
    }
}

final class MonthCardStoreTests: XCTestCase {
    func testKeepsPhotoAndStylePerMonth() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MonthCardStore(directory: directory)
        let april = YearMonth(year: 2026, month: 4).id, may = YearMonth(year: 2026, month: 5).id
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

final class TradeAnalysisTests: XCTestCase {
    private let trades = [
        Fixture.closing("ABC 17APR26 120 C", "2026-01-10", "10:00:00", 1, usd: 100, eur: 90),
        // One winning and one losing closing are a single winning position.
        Fixture.closing("ABC 17APR26 130 C", "2026-01-12", "10:00:00", 3, usd: 300, eur: 200),
        Fixture.closing("ABC 17APR26 130 C", "2026-01-13", "10:00:00", 1, usd: -100, eur: -20),
        Fixture.closing("XYZ 20FEB26 50 P", "2026-02-01", "16:00:00", 1, usd: -60, eur: -50),
        Fixture.closing("XYZ 20FEB26 45 P", "2025-12-01", "16:00:00", 1, usd: -10, eur: -9),
    ]

    func testGroupsByStockAndRight() throws {
        let year = try XCTUnwrap(TradeAnalysis(trades: trades, openings: [], range: .year(2026), currency: .eur))
        XCTAssertEqual(year.stocks.map(\.name), ["ABC", "XYZ"])
        XCTAssertEqual(year.stocks.map(\.amount), [270, -50])
        XCTAssertEqual(year.all.positionCount, 3)
        XCTAssertEqual(year.all.winCount, 2)
        XCTAssertEqual(year.calls?.amount, 270)
        XCTAssertEqual(year.puts?.winRate, 0)
        XCTAssertEqual(year.averageWin, 135)
        XCTAssertEqual(year.averageLoss, -50)

        let active = try XCTUnwrap(TradeAnalysis(trades: trades, openings: [], range: .active, currency: .usd))
        XCTAssertEqual(active.puts?.amount, -70)
        XCTAssertEqual(active.averageWin, 150)
        XCTAssertEqual(active.averageLoss, -35)
        XCTAssertNil(TradeAnalysis(trades: trades, openings: [], range: .year(2024), currency: .eur))
    }

    func testHoldingTimeIsWeightedByQuantityAndSkipsMissingOpenings() throws {
        let openings = [
            Fixture.opening("ABC 17APR26 120 C", "2026-01-09", "22:00:00", 1),   // 0.5 days
            Fixture.opening("ABC 17APR26 130 C", "2026-01-10", "10:00:00", 4),   // 3 × 2 days, 1 × 3 days
        ]
        let analysis = try XCTUnwrap(TradeAnalysis(trades: trades, openings: openings, range: .year(2026), currency: .eur))
        XCTAssertEqual(try XCTUnwrap(analysis.averageHoldingDays), (0.5 + 2.25) / 2, accuracy: 1e-9)
        XCTAssertEqual(analysis.positionsWithoutOpening, 1)
    }

    /// A position from before the import must not be paired with a later purchase of the same contract.
    func testClosingIsNeverMatchedToALaterOpening() {
        let symbol = "ABC 17APR26 120 C"
        let matching = OptionMatching(
            closings: [Fixture.closing(symbol, "2026-01-05", "10:00:00", 1, usd: 1, eur: 1),
                       Fixture.closing(symbol, "2026-01-25", "10:00:00", 1, usd: 1, eur: 1)],
            openings: [Fixture.opening(symbol, "2026-01-20", "10:00:00", 1)]
        )
        XCTAssertEqual(matching.matches, [.init(opening: 0, closing: 1, quantity: 1)])
        XCTAssertEqual(matching.closingsWithoutOpening, [0])
    }

    func testDurationText() {
        XCTAssertEqual(TradeAnalysisView.duration(3.24), "3,2 Tage")
        XCTAssertEqual(TradeAnalysisView.duration(1), "1 Tag")
        XCTAssertEqual(TradeAnalysisView.duration(0.2), "5 Std.")
        XCTAssertEqual(TradeAnalysisView.duration(12.0 / 1440), "12 Min.")
    }
}

final class YearCardTests: XCTestCase {
    private let trades = [
        Fixture.closing("ABC 17APR26 120 C", "2026-01-10", "10:00:00", 2, usd: 1000, eur: 800, cost: 2000),
        Fixture.closing("ABC 17APR26 130 C", "2026-03-12", "10:00:00", 1, usd: -250, eur: -400, cost: 1000),
        Fixture.closing("ABC 17APR26 130 C", "2025-03-12", "10:00:00", 1, usd: 7777, eur: 7777, cost: 1),
    ]

    func testYearCard() throws {
        let year = try XCTUnwrap(YearSummary(year: 2026, trades: trades, currency: .eur))
        let card = PnLCardData(year: year)
        XCTAssertEqual(card.period, "2026")
        XCTAssertEqual(card.percent, "+25.00%")
        XCTAssertEqual(card.amount, "+€400")
        XCTAssertEqual(card.date, "Jan 10 – Mar 12, 2026")
        XCTAssertEqual(card.chipParts.map(\.text), ["Options", "2 Trades", "3× Contracts"])
        XCTAssertEqual(card.bars.count, 12)
        XCTAssertEqual(card.bars.prefix(3).map(\.value), [1, 0, -0.5])
        XCTAssertNil(YearSummary(year: 2024, trades: trades, currency: .eur))
    }

    /// The same results at a hundred times the size must give the very same card.
    func testHiddenCardDoesNotDependOnTheAmount() throws {
        let large = trades.map {
            RealizedTrade(symbol: $0.symbol, closeDay: $0.closeDay, reportDay: $0.reportDay, quantity: $0.quantity * 100,
                          amountUSD: $0.amountUSD * 100, amountEUR: $0.amountEUR * 100, costUSD: $0.costUSD.map { $0 * 100 })
        }
        let cards = try [trades, large].map {
            PnLCardData(year: try XCTUnwrap(YearSummary(year: 2026, trades: $0, currency: .eur)), hidesAmounts: true)
        }
        XCTAssertEqual(cards[0], cards[1])
        XCTAssertNil(cards[0].amount)
    }
}

final class AccountReturnTests: XCTestCase {
    private let april = YearMonth(year: 2026, month: 4)

    private func period(_ start: String, _ end: String, _ startValue: Double, _ endValue: Double = 0) -> AccountPeriod {
        AccountPeriod(startDay: start, endDay: end, startValue: startValue, endValue: endValue)
    }

    func testDepositCountsForTheDaysItWasThere() throws {
        let result = try XCTUnwrap(AccountReturn(
            month: april, trades: [Fixture.trade("2026-04-20", usd: 1, eur: 150)], openings: [],
            periods: [period("2026-04-01", "2026-04-30", 1000)], flows: [CashFlow(day: "2026-04-16", amountEUR: 1000)]
        ))
        XCTAssertEqual(result.capital, 1500, accuracy: 1e-9)
        XCTAssertEqual(result.percent, 10, accuracy: 1e-9)
        XCTAssertFalse(result.isEstimated)
    }

    func testWithdrawalLowersTheCapital() throws {
        let result = try XCTUnwrap(AccountReturn(
            month: april, trades: [Fixture.trade("2026-04-20", usd: 1, eur: -75)], openings: [],
            periods: [period("2026-04-01", "2026-04-30", 1000)], flows: [CashFlow(day: "2026-04-16", amountEUR: -500)]
        ))
        XCTAssertEqual(result.percent, -10, accuracy: 1e-9)
    }

    func testCarriesTheValueForwardInsideALongStatement() throws {
        let trades = [Fixture.trade("2026-03-10", usd: 1, eur: 200), Fixture.trade("2026-04-20", usd: 1, eur: 170)]
        let flows = [CashFlow(day: "2026-03-20", amountEUR: 500)]
        let long = period("2026-03-01", "2026-06-30", 1000, 1870)
        let estimated = try XCTUnwrap(AccountReturn(month: april, trades: trades, openings: [], periods: [long], flows: flows))
        XCTAssertEqual(estimated.capital, 1700, accuracy: 1e-9)
        XCTAssertTrue(estimated.isEstimated)

        // A monthly statement knows the exact value.
        let exact = try XCTUnwrap(AccountReturn(
            month: april, trades: trades, openings: [], periods: [long, period("2026-03-01", "2026-03-31", 1000, 1600)], flows: flows
        ))
        XCTAssertEqual(exact.capital, 1600, accuracy: 1e-9)
        XCTAssertFalse(exact.isEstimated)
    }

    /// Interest, fees and currency effects show only in the final value of the statement.
    func testAlignsTheEstimateWithTheNextKnownValue() throws {
        let symbol = "ABC 17APR26 120 C"
        let trades = [Fixture.trade("2026-03-10", usd: 1, eur: -900), Fixture.trade("2026-04-20", usd: 1, eur: -300)]
        // -900 and -300 leave -200, but the account ends at 200: 400 came from elsewhere, 300 of it by the end of March.
        let periods = [period("2026-03-01", "2026-06-30", 1000, 200)]
        let aligned = try XCTUnwrap(AccountReturn(month: april, trades: trades, openings: [], periods: periods, flows: []))
        XCTAssertEqual(aligned.capital, 400, accuracy: 1e-9)
        XCTAssertEqual(aligned.percent, -75, accuracy: 1e-9)

        // With an open position the final value says nothing about the realized results.
        let open = [Fixture.opening(symbol, "2026-05-02", "10:00:00", 3)]
        let carried = try XCTUnwrap(AccountReturn(month: april, trades: trades, openings: open, periods: periods, flows: []))
        XCTAssertEqual(carried.capital, 100, accuracy: 1e-9)
    }

    func testNewAccountStartsWithItsFirstDeposit() throws {
        let result = try XCTUnwrap(AccountReturn(
            month: april, trades: [Fixture.trade("2026-04-29", usd: 1, eur: 50)], openings: [],
            periods: [period("2026-04-01", "2026-04-30", 0)], flows: [CashFlow(day: "2026-04-28", amountEUR: 1000)]
        ))
        XCTAssertEqual(result.percent, 5, accuracy: 1e-9)
    }

    func testUnknownWithoutAccountValueOrTrades() {
        let trades = [Fixture.trade("2026-04-20", usd: 1, eur: 150)]
        XCTAssertNil(AccountReturn(month: april, trades: trades, openings: [], periods: [], flows: []))
        XCTAssertNil(AccountReturn(month: april, trades: trades, openings: [], periods: [period("2026-01-01", "2026-03-31", 1000, 1000)], flows: []))
        XCTAssertNil(AccountReturn(month: april.next, trades: trades, openings: [], periods: [period("2026-01-01", "2026-06-30", 1000)], flows: []))
    }

    func testReadsDepositsAndConvertsForeignCurrencies() throws {
        let statement = try IBKRStatementParser.parse(Fixture.statement(trades: [], euro: [], account: Fixture.account(
            start: "\"1,000.50\"", end: "2000", total: "1290",
            deposits: ["EUR,2026-01-15,Electronic Fund Transfer,\"1,200\"", "Total,,,1200",
                       "USD,2026-02-02,Electronic Fund Transfer,150", "USD,2026-02-20,Disbursement,-50",
                       "Total,,,100", "Total in EUR,,,90", "Total Deposits & Withdrawals in EUR,,,1290"]
        )))
        let account = try XCTUnwrap(statement.account)
        XCTAssertEqual(account.period, period("2026-01-01", "2026-03-31", 1000.5, 2000))
        XCTAssertEqual(account.flows.map(\.day), ["2026-01-15", "2026-02-02", "2026-02-20"])
        XCTAssertEqual(account.flows.map(\.amountEUR), [1200, 135, -45])
    }

    func testIgnoresAccountThatDoesNotAddUp() throws {
        let missing = Fixture.account(start: "1000", end: "2000", total: "900", deposits: [])
        let order = Fixture.order("ABC 17APR26 120 C", "2026-01-20", -1, 10, "C")
        for account in [missing, []] {
            let statement = try IBKRStatementParser.parse(Fixture.statement(
                trades: [order], euro: [("ABC 17APR26 120 C", "9")], account: account
            ))
            XCTAssertNil(statement.account)
            XCTAssertEqual(statement.trades.count, 1)
        }
    }

    @MainActor
    func testStoreKeepsAccountDataWithoutDuplicates() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        // Second file version: closings and openings, no account data.
        try Data("""
        {"trades":[{"id":"6F1C1C1E-0000-4000-8000-000000000001","symbol":"ABC 17APR26 120 C","closeDay":"2026-01-10",\
        "reportDay":"2026-01-10","quantity":1,"amountUSD":10,"amountEUR":9}],"openings":[]}
        """.utf8).write(to: file)
        let store = RealizedPnLStore(file: file)
        XCTAssertEqual(store.trades.count, 1)
        XCTAssertNil(store.accountReturn(for: YearMonth(year: 2026, month: 1)))

        let statement = try IBKRStatementParser.parse(Fixture.statement(
            trades: [Fixture.order("ABC 17APR26 120 C", "2026-01-20", -1, 10, "C")], euro: [("ABC 17APR26 120 C", "100")],
            account: Fixture.account(start: "1000", end: "1500", total: "500", deposits: ["EUR,2026-02-15,Transfer,500"])
        ))
        try store.apply(statement)
        try store.apply(statement)
        let reloaded = RealizedPnLStore(file: file)
        XCTAssertEqual(reloaded.cashFlows, [CashFlow(day: "2026-02-15", amountEUR: 500)])
        XCTAssertEqual(reloaded.accountPeriods.count, 1)
        XCTAssertEqual(try XCTUnwrap(reloaded.accountReturn(for: YearMonth(year: 2026, month: 1))).percent, 10, accuracy: 1e-9)
    }
}

// MARK: - Invented data

private enum Fixture {
    static func statement(
        trades: [String],
        euro: [(symbol: String, total: String)],
        period: String = "January 1, 2026 - March 31, 2026",
        base: String = "EUR",
        account: [String] = []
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
        ] + account).joined(separator: "\n") + "\n"
    }

    static func account(start: String, end: String, total: String, deposits: [String]) -> [String] {
        [
            "Change in NAV,Header,Field Name,Field Value",
            "Change in NAV,Data,Starting Value,\(start)",
            "Change in NAV,Data,Deposits & Withdrawals,\(total)",
            "Change in NAV,Data,Ending Value,\(end)",
        ] + (deposits.isEmpty ? [] : ["Deposits & Withdrawals,Header,Currency,Settle Date,Description,Amount"])
            + deposits.map { "Deposits & Withdrawals,Data,\($0)" }
    }

    static func closing(
        _ symbol: String, _ day: String, _ time: String, _ quantity: Double, usd: Double, eur: Double, cost: Double? = nil
    ) -> RealizedTrade {
        RealizedTrade(symbol: symbol, closeDay: day, reportDay: day, quantity: quantity,
                      amountUSD: usd, amountEUR: eur, closeTime: time, price: 1, costUSD: cost)
    }

    static func opening(_ symbol: String, _ day: String, _ time: String, _ quantity: Double) -> OptionOpening {
        OptionOpening(symbol: symbol, day: day, time: time, reportDay: day, quantity: quantity, price: 1)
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
