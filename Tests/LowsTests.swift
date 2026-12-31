import XCTest
@testable import Sukkari

final class LowsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// Steady at 110 for two days, with one steep low that springs back 30 hours ago and one slow one 10 hours ago.
    private var readings: [GlucoseReading] {
        let steep = [66, 55, 52, 54, 58, 64], slow = [92, 84, 77, 72, 68, 65, 63, 62, 64, 66, 69, 72, 76, 81, 88, 96]
        return (0..<577).map { i in
            var v = 110
            if (216..<222).contains(i) { v = steep[i - 216] }
            if (456..<472).contains(i) { v = slow[i - 456] }
            return GlucoseReading(date: now.addingTimeInterval(Double(i - 576) * 300), mgdl: v)
        }
    }

    func testTheLowsAndTheirShape() throws {
        let all = LowSpell.all(readings, sugar: [], judged: [], now: now)
        XCTAssertEqual(all.map(\.lowest), [62, 52], "newest first")
        XCTAssertEqual(all.map(\.looksPressed), [false, true])
        XCTAssertEqual(all.map(\.minutes), [35, 30])
        XCTAssertFalse(LowSpell.all(readings, sugar: [all[1].start.addingTimeInterval(600)], judged: [], now: now)[1].looksPressed, "sugar taken makes it a real one")
        let j = Judgement(start: all[1].start.addingTimeInterval(300), end: all[1].end, isPressed: true)
        XCTAssertEqual(LowSpell.all(readings, sugar: [], judged: [j], now: now).map(\.isPressed), [nil, true], "a start that moved a little is the same low")
    }

    func testALowGoingOnIsNotSorted() {
        let r = (0..<40).map { GlucoseReading(date: now.addingTimeInterval(Double($0 - 39) * 300), mgdl: $0 < 34 ? 110 : 60) }
        XCTAssertTrue(LowSpell.all(r, sugar: [], judged: [], now: now).isEmpty)
    }

    func testAPressedLowLeavesOnlyTheStatistics() throws {
        let db = try Database(url: nil), from = now.addingTimeInterval(-3 * 86400)
        try db.add(readings)
        let l = LowSpell.all(readings, sugar: [], judged: [], now: now)[1]
        let before = try db.stats(from: from, to: now)
        try db.save(Judgement(start: l.start, end: l.end, isPressed: true))
        let after = try db.stats(from: from, to: now)
        XCTAssertEqual(before.veryLow * Double(before.count), 1, accuracy: 0.01)
        XCTAssertEqual(after.veryLow, 0)
        let same = Stats(try db.readings(from: from, honest: true))
        XCTAssertEqual(after.count, same.count)
        XCTAssertEqual(after.cv, same.cv, accuracy: 1e-9)
        XCTAssertEqual(after.below, same.below, accuracy: 1e-9)
        XCTAssertEqual(try db.readings(from: from).count, 577, "the chart and the alerts read everything")
        try db.save(Judgement(start: l.start.addingTimeInterval(300), end: l.end, isPressed: false))
        XCTAssertEqual(try db.judgements().map(\.isPressed), [false], "one word for one low")
        XCTAssertEqual(try db.stats(from: from, to: now), before)
        try db.forget(low: l.start)
        XCTAssertTrue(try db.judgements().isEmpty)
    }

    /// The bedtime estimate decides a warning, so it never loses a night to his sorting.
    func testNightsKeepEveryLow() {
        let some = readings.filter { $0.mgdl >= 70 }
        let a = InsightReport.make(readings: some, everything: readings, doses: [], labs: [], rules: AlertRules(), now: now)
        let b = InsightReport.make(readings: readings, doses: [], labs: [], rules: AlertRules(), now: now)
        XCTAssertEqual(a.night, b.night)
        XCTAssertLessThan(a.periods[14]!.below, b.periods[14]!.below)
    }

    func testClaudesForecastsAgainstWhatCame() throws {
        let db = try Database(url: nil), t = now.addingTimeInterval(-5 * 3600)
        let e = Expected(id: "a", date: t, start: 110, path: [30: 120, 60: 100, 120: 130], phone: [30: 115, 60: 95], low: 5, why: "كبسة")
        try db.save(e); try db.save(e)
        XCTAssertEqual(try db.expected(from: t.addingTimeInterval(-60)), [e])
        let late = Expected(id: "b", date: now.addingTimeInterval(-40 * 60), start: 110, path: [30: 110, 60: 110, 120: 110], phone: [30: 130, 60: 120])
        let m = Expected.misses([e, late], readings: readings)
        XCTAssertEqual(m.map(\.minutes), [30, 60, 120])
        XCTAssertEqual(m.map(\.count), [2, 1, 1], "what has not come yet is not counted")
        XCTAssertEqual(m[0].claude, 5, accuracy: 0.01)
        XCTAssertEqual(m[0].phone ?? 0, 12.5, accuracy: 0.01)
        XCTAssertNil(m[2].phone)
    }

    func testMealsEatenBefore() {
        func meal(_ n: String, _ c: Int, _ daysAgo: Double, fast: Bool = false) -> Meal { Meal(date: now.addingTimeInterval(-daysAgo * 86400), name: n, carbs: c, guessed: c, fat: 32, isFast: fast) }
        let all = [meal("كبسة دجاج", 70, 9), meal("تفاحة", 20, 1), meal(" كبسة  دجاج ", 85, 2), meal("كارب سريع", 15, 0.1, fast: true), meal("وجبة", 40, 0.2), meal("ماء", 0, 0.3)]
        let h = MealHabit.all(all, results: [MealResult(meal: all[0], units: 9, start: 112, peak: 178, end: 121, wentLow: false, roseLate: false, isAlone: true)])
        XCTAssertEqual(h.map(\.count), [2, 1])
        XCTAssertEqual(h[0].guess.carbs, 85, "as he last corrected it")
        XCTAssertEqual(h[0].guess.sure, .high)
        XCTAssertTrue(h[0].words?.contains("178") ?? false, "the last one that could be followed to its end")
        XCTAssertNil(h[1].words)
    }
}
