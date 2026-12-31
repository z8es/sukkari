import XCTest
@testable import Sukkari

/// What the slower widgets are drawn from.
final class AlmanacTests: XCTestCase {
    private var riyadh: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }
    /// Midnight in Riyadh.
    private var midnight: Date { riyadh.date(from: DateComponents(year: 2026, month: 12, day: 30))! }
    private func at(_ hour: Double, day: Int = 0) -> Date { midnight.addingTimeInterval((Double(day) * 24 + hour) * 3600) }
    private func flat(_ mgdl: Int, from: Date, to: Date) -> [GlucoseReading] {
        stride(from: from.timeIntervalSince1970, to: to.timeIntervalSince1970, by: 300).map { GlucoseReading(date: Date(timeIntervalSince1970: $0), mgdl: mgdl, rate: 0) }
    }

    func testTheWorstReadingDecidesAQuarter() {
        let r = [120, 68, 119, 250, 251, 181, 53, 300, 60].enumerated().map { GlucoseReading(date: midnight.addingTimeInterval(Double($0.offset) * 300), mgdl: $0.element, rate: nil) }
        let cells = DayStrip.cells(r, start: midnight)
        XCTAssertEqual(cells.count, 96)
        XCTAssertEqual(String(cells.prefix(4)), "2510")
        let day = DayStrip(start: midnight, cells: "3332100334", inRange: 0, mean: 0, lows: 0, lowest: 0)
        XCTAssertEqual(day.stretches, [.init(zone: .inRange, from: 0, to: 3), .init(zone: .low, from: 3, to: 5), .init(zone: nil, from: 5, to: 7), .init(zone: .inRange, from: 7, to: 9), .init(zone: .high, from: 9, to: 10)])
        XCTAssertTrue(day.hasLow)
    }

    func testDaysFollowTheLocalMidnight() {
        let readings = flat(100, from: at(0, day: -1), to: at(12, day: -1)) + flat(200, from: at(12, day: -1), to: at(0)) + flat(60, from: at(0), to: at(0.5)) + flat(110, from: at(0.5), to: at(6))
        let doses = [Dose(date: at(23.9, day: -1), units: 5), Dose(date: at(0.1), units: 3), Dose(date: at(4), units: 2)]
        let days = DayStrip.days(readings, doses: doses, calendar: riyadh)
        XCTAssertEqual(days.map(\.start), [at(0, day: -1), at(0)])
        XCTAssertEqual(days.map(\.inRange), [50, 92])
        XCTAssertEqual(days.map(\.mean), [150, 106])
        XCTAssertEqual(days.map(\.lows), [0, 1])
        XCTAssertEqual(days.map(\.lowest), [100, 60])
        XCTAssertEqual(days.map(\.doses), [1, 2])
        XCTAssertEqual(days.map(\.units), [5, 5])
        XCTAssertEqual(days[1].cells, String(repeating: "2", count: 2) + String(repeating: "3", count: 22) + String(repeating: "0", count: 72))
    }

    func testLineLeavesGapsEmpty() {
        let r = flat(100, from: at(0), to: at(0.25)) + flat(140, from: at(0.75), to: at(1))
        XCTAssertEqual(DayStrip.line(r, from: at(0)), [100, 0, 0, 140])
        XCTAssertEqual(DayStrip.line([], from: at(0)), [])
        XCTAssertEqual(DayStrip.line(r, from: at(0.5)), [0, 140])
    }

    func testNights() {
        var rules = AlertRules()
        rules.bedtime = 23 * 60
        let calm = flat(110, from: at(20, day: -2), to: at(12, day: -1))
        let low = flat(100, from: at(12, day: -1), to: at(3)) + flat(62, from: at(3), to: at(3.5)) + flat(104, from: at(3.5), to: at(12))
        let a = Almanac.make(readings: calm + low, doses: [], labs: [], rules: rules, now: at(12), calendar: riyadh)
        XCTAssertEqual(a.nights.map(\.morning), [at(0, day: -1), at(0)])
        XCTAssertEqual(a.nights.map(\.lows), [0, 1])
        XCTAssertEqual(a.nights.map(\.lowest), [110, 62])
        XCTAssertEqual(a.nights.last?.lowestAt, at(3))
        XCTAssertEqual(a.nightLine.count, 36) // 11 pm to 8 am
        XCTAssertEqual(a.nightLine[16], 62)
        XCTAssertTrue(a.nights.allSatisfy(\.isOver))

        // At 5 am the night is still running, and is shown with what it has so far.
        let early = Almanac.make(readings: (calm + low).filter { $0.date < at(5) }, doses: [], labs: [], rules: rules, now: at(5), calendar: riyadh)
        XCTAssertEqual(early.nights.last?.isOver, false)
        XCTAssertEqual(early.nights.last?.lowest, 62)
        // A night with an hour of readings is not a night.
        let gap = Almanac.make(readings: flat(90, from: at(1), to: at(2)), doses: [], labs: [], rules: rules, now: at(12), calendar: riyadh)
        XCTAssertTrue(gap.nights.isEmpty)
    }

    func testMonthsAndWeeks() {
        let readings = flat(150, from: at(0, day: -100), to: at(0, day: -30)) + flat(120, from: at(0, day: -30), to: at(9))
        let a = Almanac.make(readings: readings, doses: [], labs: [], rules: AlertRules(), now: at(9), calendar: riyadh)
        XCTAssertEqual(a.days.count, 13)
        XCTAssertEqual(a.days.last?.start, at(0, day: -1))
        XCTAssertEqual(a.typical.count, 48)
        XCTAssertEqual(a.usual(at: at(9), calendar: riyadh), .init(minute: 540, low: 120, mid: 120, high: 120))
        XCTAssertEqual(a.weeks.count, 12)
        XCTAssertEqual(a.weeks.first, 150)
        XCTAssertEqual(a.weeks.last, 120)
        XCTAssertEqual(a.a1c!.before!, Stats.a1c(mean: 150), accuracy: 0.02)
        XCTAssertEqual(a.a1c!.value, Stats.a1c(mean: 135), accuracy: 0.03)
        XCTAssertTrue(a.a1c!.isReady)
    }

    /// Both are written to the keychain, one of them after every reading.
    func testWhatIsSharedStaysSmall() throws {
        let now = at(21), h = Demo.history(now: now, falling: false, days: 125)
        let a = Almanac.make(readings: h.readings, doses: h.doses, labs: [], rules: AlertRules(), now: now, calendar: riyadh)
        XCTAssertLessThan(try JSONEncoder().encode(a).count, 7000)
        XCTAssertEqual(a.days.count, 13)
        XCTAssertEqual(a.nights.count, 7)
        XCTAssertEqual(try JSONDecoder().decode(Almanac.self, from: JSONEncoder().encode(a)), a)
    }

    /// What the widget gallery shows before there is any history.
    func testSamplesAreComplete() {
        let s = Snapshot.sample, a = Almanac.sample
        XCTAssertEqual(a.days.count, 13)
        XCTAssertEqual(a.nights.count, 7)
        XCTAssertEqual(a.typical.count, 48)
        XCTAssertEqual(a.weeks.count, 12)
        XCTAssertGreaterThan(Set(a.days.map(\.inRange)).count, 3)
        XCTAssertTrue(a.days.contains { $0.hasLow } && a.days.contains { !$0.hasLow })
        XCTAssertTrue(a.days.allSatisfy { $0.cells.count == 96 && $0.inRange > 70 && $0.start < Calendar.current.startOfDay(for: Date()) })
        XCTAssertEqual(s.today?.cells.count, 96)
        XCTAssertNotNil(s.sensorEnd)
        XCTAssertNotNil(s.activeDose(at: Date()))
        XCTAssertFalse(s.lowAhead)
    }

    func testWordsForWhatIsLeft() {
        XCTAssertEqual(Say.left(98 * 60), "1:38")
        XCTAssertEqual(Say.left(97 * 60 + 1), "1:38")
        XCTAssertEqual(Say.left(4 * 60), "0:04")
        XCTAssertEqual(Say.left(-5), "0:00")
        XCTAssertEqual([0, 9 * 60 + 5, 780].map { Say.time(Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double($0) * 60)) }, ["12:00", "9:05", "1:00"])
        XCTAssertEqual(Say.span(3.4 * 86400), "3 أيام")
        XCTAssertEqual(Say.span(2.1 * 86400), "يومان")
        XCTAssertEqual(Say.span(31 * 3600), "31 ساعة")
        XCTAssertEqual(Say.span(7.5 * 3600), "7 ساعات")
        XCTAssertEqual(Say.span(1200), "أقل من ساعة")
        XCTAssertEqual(Say.lows(2, subject: true), "هبوطان")
        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        XCTAssertEqual(Say.weekday(noon, now: noon), "اليوم")
        XCTAssertEqual(Say.weekday(noon.addingTimeInterval(86400), now: noon), "غداً")
        XCTAssertEqual(Say.weekday(noon.addingTimeInterval(-86400), now: noon), "أمس")
    }

    // MARK: Refreshing within what iOS allows

    private func snap(_ mgdl: Int?, _ rate: Double? = 0, low: Bool = false) -> Snapshot {
        var s = Snapshot(mgdl: mgdl, rate: rate, date: midnight)
        s.lowAhead = low
        return s
    }

    func testRefreshesWhenThePictureChanges() {
        var p = WidgetPace()
        XCTAssertEqual(Set(p.due(snap(112), now: at(10), inFront: false, calendar: riyadh)), Set(WidgetKind.readings + WidgetKind.hours))
        let soon = at(10).addingTimeInterval(300)
        for (name, s, isDue) in [("same", snap(114), false), ("far", snap(127), true), ("falling fast", snap(108, -2.2), true), ("warning", snap(105, -1, low: true), true),
                                 ("under 70", snap(69), true), ("sensor lost", snap(nil, nil), true), ("small arrow", snap(110, -1.2), false)] {
            var q = p
            XCTAssertEqual(!q.due(s, now: soon, inFront: false, calendar: riyadh).isEmpty, isDue, name)
        }
        var q = p
        XCTAssertEqual(Set(q.due(snap(112), now: soon, inFront: true, calendar: riyadh)), Set(WidgetKind.readings + WidgetKind.hours))
        q = p
        XCTAssertEqual(q.due(snap(113), now: at(10).addingTimeInterval(900), inFront: false, calendar: riyadh), WidgetKind.readings)
    }

    func testAnOrdinaryDayFitsTheBudget() {
        let h = Demo.history(now: at(24), falling: false, days: 4).readings.filter { $0.date >= at(0) }
        var p = WidgetPace(), fast = 0, slow = 0
        for r in h {
            let due = p.due(snap(r.mgdl, r.rate), now: r.date, inFront: false, calendar: riyadh)
            if due.contains(.glance) { fast += 1 }
            if due.contains(.today) { slow += 1 }
        }
        print("refreshes in a day:", fast, slow)
        XCTAssertGreaterThan(h.count, 250)
        XCTAssertLessThan(fast, 125)
        XCTAssertLessThan(slow, 50)
    }

    func testTimesAWidgetChangesByItself() {
        var s = snap(112)
        s.date = at(10).addingTimeInterval(-60)
        s.doses = [Dose(date: at(9), units: 6)]
        for kind in WidgetKind.allCases {
            let t = kind.times(s, now: at(10), calendar: riyadh)
            XCTAssertEqual(t, t.sorted())
            XCTAssertEqual(t.first, at(10), kind.rawValue)
            XCTAssertLessThan(t.count, 62)
            XCTAssertTrue(t.contains(at(24)), kind.rawValue)
        }
        XCTAssertTrue(WidgetKind.glance.times(s, now: at(10), calendar: riyadh).contains(s.date!.addingTimeInterval(ReadingLog.staleAfter)))
        XCTAssertTrue(WidgetKind.countdown.times(s, now: at(10), calendar: riyadh).contains(at(12)))
        XCTAssertEqual(WidgetKind.countdown.times(snap(112), now: at(10), calendar: riyadh).count, 2)
    }
}
