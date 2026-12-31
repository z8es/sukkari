import XCTest
@testable import Sukkari

/// The range, the swing and the daily doses on the first screen.
final class BalanceTests: XCTestCase {
    private var riyadh: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date { riyadh.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))! }

    /// The database's sums and the plain count say the same, over every stretch.
    func testTheDatabaseCountsAsTheAppDoes() throws {
        let now = at(20, 15), h = Demo.history(now: now, falling: false, days: 95, swing: 2)
        let db = try Database(url: nil)
        try db.add(h.readings)
        for span in Span.allCases {
            let from = span.start(now, calendar: riyadh), a = try db.stats(from: from, to: now)
            let b = Stats(try db.readings(from: from, to: now))
            XCTAssertEqual(a.count, b.count, span.label)
            XCTAssertGreaterThan(a.count, 100)
            for (x, y) in [(a.mean, b.mean), (a.cv, b.cv), (a.veryLow, b.veryLow), (a.low, b.low), (a.inRange, b.inRange), (a.high, b.high), (a.veryHigh, b.veryHigh), (a.days, b.days)] {
                XCTAssertEqual(x, y, accuracy: 1e-9, span.label)
            }
            XCTAssertEqual(a.below + a.inRange + a.above, 1, accuracy: 1e-9)
        }
        XCTAssertEqual(try Database(url: nil).stats(from: .distantPast, to: now), Stats([]))
    }

    func testSpans() {
        let now = at(20, 15, 30)
        XCTAssertEqual(Span.today.start(now, calendar: riyadh), at(20, 0))
        XCTAssertEqual(Span.week.start(now, calendar: riyadh), at(13, 15, 30))
        XCTAssertEqual(Span.allCases.map(\.label), ["اليوم", "7 أيام", "14 يوماً", "30 يوماً", "90 يوماً"])
    }

    func testColoursFollowTheGoals() {
        func stats(_ low: Int, _ inRange: Int, _ high: Int) -> Stats { Stats(count: 100, sum: 11000, squares: 1_300_000, zones: [0, low, inRange, high, 0]) }
        XCTAssertEqual(stats(3, 90, 7).lowMark, .good)
        XCTAssertEqual(stats(4, 90, 6).lowMark, .off)
        XCTAssertEqual([stats(0, 70, 30), stats(0, 69, 31), stats(0, 49, 51)].map(\.rangeMark), [.good, .close, .off])
        XCTAssertEqual([stats(0, 76, 24), stats(0, 75, 25), stats(0, 50, 50)].map(\.highMark), [.good, .close, .off])
        var s = stats(0, 90, 10)
        for (cv, mark, word) in [(0.29, Mark.good, "مستقر"), (0.33, .close, "قريب من الحد"), (0.36, .close, "قريب من الحد"), (0.37, .off, "متذبذب")] {
            s.cv = cv
            XCTAssertEqual(s.swingMark, mark)
            XCTAssertEqual(s.swingWord, word)
        }
        XCTAssertEqual([0, 0.002, 0.294, 0.9].map(Stats.percent), ["0%", "<1%", "29%", "90%"])
        XCTAssertFalse(Stats(count: 11, sum: 1100, squares: 110_000, zones: [0, 0, 11, 0, 0]).isEnough)
    }

    /// Today is counted by itself and stays out of the averages, and so do days with nothing logged.
    func testDailyDoses() {
        let now = at(20, 15)
        let doses = [Dose(date: at(20, 1), units: 5), Dose(date: at(20, 11), units: 9),
                     Dose(date: at(19, 9), units: 10), Dose(date: at(19, 14), units: 6), Dose(date: at(19, 23, 59), units: 4),
                     Dose(date: at(17, 13), units: 8), Dose(date: at(1, 13), units: 30), Dose(date: at(20, 18), units: 99)]
        let t = DoseTally.make(doses: doses, now: now, calendar: riyadh)
        XCTAssertEqual(t.today.units, 14)
        XCTAssertEqual(t.today.shots, 2)
        XCTAssertEqual(t.days.map(\.units), [30, 8, 20])
        XCTAssertEqual(t.average(.week, calendar: riyadh), .init(units: 14, shots: 2, days: 2))
        XCTAssertEqual(t.average(.month, calendar: riyadh)?.days, 3)
        XCTAssertNil(t.average(.today, calendar: riyadh))
        XCTAssertNil(DoseTally.make(doses: [], now: now, calendar: riyadh).average(.quarter, calendar: riyadh))
        XCTAssertEqual([25.24, 4.0, 4.96].map(Say.decimal), ["25.2", "4", "5"])
        XCTAssertEqual([1, 2, 4, 12].map { Say.shots($0) }, ["إبرة واحدة", "إبرتين", "4 إبر", "12 إبرة"])
        XCTAssertEqual([1, 2].map { Say.shots($0, subject: true) }, ["إبرة", "إبرتان"])
    }

    func testWhenADoseWasTaken() {
        let now = at(20, 15)
        XCTAssertEqual(DoseWhen.ago(5).date(now: now), at(20, 14, 55))
        XCTAssertEqual(DoseWhen.at(at(20, 11, 18)).date(now: now), at(20, 11, 18))
        XCTAssertEqual(DoseWhen.at(at(20, 16)).date(now: now), now, "never in the future")
    }
}
