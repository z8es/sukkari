import XCTest
@testable import Sukkari

/// Units for a meal, how a ratio is judged, and what steps go with.
final class MealTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }
    private let noon = ISO8601DateFormatter().date(from: "2026-12-20T13:00:00+03:00")!
    private var rules: MealRules { var r = MealRules(); r.ratio = 10; r.drop = 40; return r }

    private func plan(_ carbs: Int, _ mgdl: Int?, fatty: Bool = false, ahead: Bool = false, doses: [Dose] = [], _ r: MealRules? = nil) -> MealPlan {
        MealPlan.make(carbs: carbs, fatty: fatty, mgdl: mgdl, lowAhead: ahead, doses: doses, rules: r ?? rules, doseMinutes: 180, now: noon, calendar: calendar)
    }

    func testPlainArithmetic() {
        XCTAssertEqual(plan(60, 110).units, 6)
        XCTAssertEqual(plan(65, 110).units, 6, "down from the middle")
        XCTAssertEqual(plan(60, 190).units, 8, "80 above the target is two more")
        XCTAssertEqual(plan(60, 80).units, 5, "below the target takes away")
        XCTAssertEqual(plan(60, nil).units, 6, "no live number, no correction")
        XCTAssertEqual(plan(0, 75).units, 0)
    }

    func testWhatStillWorksIsNotGivenTwice() {
        let hourAgo = [Dose(date: noon.addingTimeInterval(-3600), units: 4)]
        let p = plan(60, 190, doses: hourAgo)
        XCTAssertGreaterThan(p.working, 2)
        XCTAssertEqual(p.units, 6, "what is working covers the correction, not the food")
        XCTAssertEqual(MealPlan.left(minutes: 0, lasts: 180), 1)
        XCTAssertEqual(MealPlan.left(minutes: 240, lasts: 180), 0)
        var last = 1.0
        for t in stride(from: 5.0, through: 240, by: 5) { let x = MealPlan.left(minutes: t, lasts: 180); XCTAssertLessThanOrEqual(x, last + 1e-9); XCTAssertGreaterThanOrEqual(x, 0); last = x }
        XCTAssertEqual(MealPlan.left(minutes: 100, lasts: 180), 0.45, accuracy: 0.12)
    }

    func testWhenItGivesNoUnits() {
        XCTAssertEqual(plan(60, 65).hold, .low)
        XCTAssertEqual(plan(60, 120, ahead: true).hold, .lowAhead)
        XCTAssertEqual(plan(60, 120, MealRules()).hold, .noRatio)
        XCTAssertEqual(plan(200, 110).hold, .tooMany(20))
        for p in [plan(60, 65), plan(60, 120, ahead: true), plan(60, 120, MealRules()), plan(200, 110)] { XCTAssertEqual(p.units + p.later, 0) }
    }

    /// Told an hour later: the rise is the meal's own, so it is not corrected for; much later, only kept.
    func testAMealEatenEarlier() {
        func at(_ minutes: Double, _ mgdl: Int) -> MealPlan { MealPlan.make(carbs: 60, fatty: false, mgdl: mgdl, lowAhead: false, doses: [], rules: rules, doseMinutes: 180, now: noon, eaten: noon.addingTimeInterval(-minutes * 60), calendar: calendar) }
        XCTAssertEqual(at(5, 190).units, 8)
        XCTAssertEqual(at(40, 190).units, 6)
        XCTAssertEqual(at(40, 80).units, 5, "below the target still takes away")
        XCTAssertEqual(at(120, 190).hold, .late)
        XCTAssertEqual(at(120, 190).units, 0)
        XCTAssertEqual(at(120, 62).hold, .low)
    }

    func testAFattyMealInTwoParts() {
        let p = plan(80, 110, fatty: true)
        XCTAssertEqual([p.units, p.later, p.laterAfter], [5, 3, 90])
        var once = rules; once.nowShare = 100
        XCTAssertEqual(plan(80, 110, fatty: true, once).units, 8)
        XCTAssertEqual(plan(20, 110, fatty: true).later, 0, "two units stay together")
        for carbs in 0...150 { let a = plan(carbs, 130, fatty: true), b = plan(carbs, 130); XCTAssertEqual(a.units + a.later, b.units, "splitting never adds") }
        XCTAssertTrue(Meal.isFatty(fat: 42, protein: 30)); XCTAssertTrue(Meal.isFatty(fat: 22, protein: 45)); XCTAssertFalse(Meal.isFatty(fat: 22, protein: 20))
    }

    func testItsOwnRatioForPartOfTheDay() {
        var r = rules; r.byTime = [0, 12, 0, 0]
        XCTAssertEqual(plan(60, 110, r).units, 5)
        XCTAssertEqual(r.ratio(.evening), 10)
    }

    // MARK: Learning

    private func day(_ n: Int, start: Int = 110, end: Int, dip: Int? = nil, units: Int = 6, extra: Bool = false) -> (Meal, [Dose], [GlucoseReading]) {
        let at = noon.addingTimeInterval(-Double(n) * 86400), dose = Dose(date: at, units: units)
        var doses = [dose]
        if extra { doses.append(Dose(date: at.addingTimeInterval(7200), units: 2)) }
        let line = (-6...54).map { i -> GlucoseReading in
            let x = Double(max(0, i)) / 48
            let v = i == 20 || i == 21 ? dip ?? 150 : Int(Double(start) + Double(end - start) * min(1, x))
            return GlucoseReading(date: at.addingTimeInterval(Double(i) * 300), mgdl: v, rate: nil)
        }
        return (Meal(date: at, name: "وجبة", carbs: 60, guessed: 55, dose: dose.id), doses, line)
    }

    private func advice(_ all: [(Meal, [Dose], [GlucoseReading])]) -> RatioAdvice? {
        let results = MealResult.all(meals: all.map(\.0), doses: all.flatMap(\.1).sorted { $0.date < $1.date }, readings: all.flatMap(\.2).sorted { $0.date < $1.date })
        XCTAssertEqual(results.count, all.count)
        return RatioAdvice.make(results: results, rules: rules, calendar: calendar)
    }

    func testARatioIsReadOffCleanMeals() throws {
        // 60 g and 6 units, and 50 higher after four hours: 1.25 units short, so 60 / 7.25 = 8.3.
        let a = try XCTUnwrap(advice((1...7).map { day($0, end: 160) }))
        XCTAssertEqual(a.time, .midday)
        XCTAssertEqual([a.old, a.new], [10, 8.5])
        XCTAssertNil(advice((1...7).map { day($0, end: 112) }), "it fits already")
        XCTAssertNil(advice((1...4).map { day($0, end: 160) }), "too few")
        XCTAssertNil(advice((1...7).map { day($0, end: 160, extra: true) }), "another dose was at work")
        XCTAssertNil(advice((1...7).map { day($0, end: 160, dip: $0 < 2 ? 62 : nil) }), "no more insulin where lows followed")
        let less = try XCTUnwrap(advice((1...7).map { day($0, start: 150, end: 80) }))
        XCTAssertEqual(less.new, 12, "a fifth at most in one step")
    }

    func testMealsAreKept() throws {
        let db = try Database(url: nil)
        var m = Meal(date: noon, name: "كبسة", carbs: 70, guessed: 85, fat: 31, protein: 30, dose: UUID(), later: 3, laterAt: noon.addingTimeInterval(5400))
        try db.save(m)
        XCTAssertEqual(try db.meals(from: .distantPast), [m])
        m.later = 0; m.laterAt = nil; m.dose = nil
        try db.save(m)
        XCTAssertEqual(try db.meals(from: .distantPast), [m])
        try db.delete(meal: m.id)
        XCTAssertEqual(try db.meals(from: .distantPast), [])
    }

    func testALateRiseIsNamed() {
        let m = Meal(date: noon, name: "برجر", carbs: 60, guessed: 60, fat: 40, protein: 30)
        let rise = Alert(kind: .risingNoDose, title: "x", body: "y", mgdl: 190)
        XCTAssertEqual(MealWatch.reword(rise, meals: [m], now: noon.addingTimeInterval(4 * 3600)).title, "ارتفاع متأخر من وجبتك")
        XCTAssertEqual(MealWatch.reword(rise, meals: [m], now: noon.addingTimeInterval(9 * 3600)), rise)
        let low = Alert(kind: .low, title: "x", body: "y", mgdl: 60)
        XCTAssertEqual(MealWatch.reword(low, meals: [m], now: noon.addingTimeInterval(4 * 3600)), low)
    }

    func testTheSecondPartHoldsWhenLow() {
        let when = noon.addingTimeInterval(5400), m = Meal(date: noon, name: "برجر", carbs: 60, guessed: 60, later: 3, laterAt: when)
        func said(_ v: Int, _ ahead: Bool = false) -> String { MealWatch.laterBody(m, latest: .init(date: when.addingTimeInterval(-120), mgdl: v, rate: nil), lowAhead: ahead, at: when) }
        XCTAssertTrue(said(82).contains("لا تأخذ")); XCTAssertTrue(said(120, true).contains("لا تأخذ")); XCTAssertFalse(said(150).contains("لا تأخذ"))
    }

    func testPressureHasAShape() {
        func run(_ v: [Double]) -> Run { Run(dates: v.indices.map { noon.addingTimeInterval(Double($0) * 300) }, values: v) }
        XCTAssertTrue(LowShape.looksPressed(run([110, 108, 106, 66, 58, 55, 57, 62, 88, 104, 106]), 3))
        XCTAssertFalse(LowShape.looksPressed(run([95, 90, 84, 79, 74, 69, 66, 64, 63, 65, 68, 71, 75, 79]), 5))
    }

    func testTheAnswerIsReadAndTidied() throws {
        let json = #"{"is_food":true,"name":"كبسة","items":[{"name":"رز","carbs":60}],"carbs":70,"carbs_low":90,"carbs_high":50,"fat":15,"protein":900,"sure":"high","note":"","minutes_ago":45}"#
        let g = try JSONDecoder().decode(MealGuess.self, from: Data(json.utf8)).tidy
        XCTAssertEqual([g.carbs, g.carbsLow, g.carbsHigh, g.protein], [70, 70, 70, 200])
        let q = ClaudeClient.question(system: "s", text: "t", jpeg: Data([1, 2]), schema: MealGuess.schema)
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: q))
        XCTAssertEqual(((MealGuess.schema["required"] as? [String]) ?? []).count, 11)
        let a = try ClaudeClient.answer(Data(#"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},{"type":"text","text":"{}"}],"usage":{"input_tokens":2000,"output_tokens":500}}"#.utf8))
        XCTAssertEqual(a.text, "{}"); XCTAssertEqual(a.cost, 0.018, accuracy: 1e-9)
        XCTAssertThrowsError(try ClaudeClient.answer(Data(#"{"stop_reason":"refusal","content":[]}"#.utf8)))
    }

    func testAToolIsReadFromTheStream() throws {
        var p = ClaudeClient.StreamParser()
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_start","content_block":{"type":"tool_use","id":"1","name":"remind","input":{}}}"#), [])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_delta","delta":{"type":"input_json_delta","partial_json":"{\"text\":"}}"#), [])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_delta","delta":{"type":"input_json_delta","partial_json":"\"ماء\"}"}}"#), [])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_stop"}"#), [.tool("remind", #"{"text":"ماء"}"#)])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_stop"}"#), [])
    }

    func testWalkingIsWeighed() {
        let walks = (0..<8).map { noon.addingTimeInterval(-Double($0) * 86400) }, sits = walks.map { $0.addingTimeInterval(6 * 3600) }
        func outcome(_ d: Date, _ rise: Double) -> DoseOutcome { DoseOutcome(dose: Dose(date: d, units: 6), start: 110, peak: 110 + rise, minutesToPeak: 60, end: 120, wentLow: false, overlapped: false, late: false, time: .midday, curve: []) }
        let a = StepLog(hours: walks.reversed().flatMap { [StepLog.Hour(start: $0, steps: 2400), .init(start: $0.addingTimeInterval(6 * 3600), steps: 100)] })
        XCTAssertEqual(a.steps(from: noon, to: noon.addingTimeInterval(1800)), 1200)
        XCTAssertEqual(a.today(noon, calendar: calendar), 2500)
        XCTAssertEqual(a.days(noon, calendar: calendar).count, 7)
        let f = a.findings(outcomes: walks.map { outcome($0, 30) } + sits.map { outcome($0, 80) }, readings: [], now: noon, calendar: calendar)
        XCTAssertEqual(f.map(\.title), ["المشي بعد الجرعة يقلل ارتفاعك"])
    }

    func testSugarIsNotAMeal() throws {
        var (m, doses, line) = day(1, end: 160)
        XCTAssertTrue(MealResult.all(meals: [m], doses: doses, readings: line)[0].isAlone)
        let s = Meal.sugar(15, at: m.date.addingTimeInterval(5400)), r = MealResult.all(meals: [m, s], doses: doses, readings: line)
        XCTAssertEqual(r.count, 1); XCTAssertFalse(r[0].isAlone, "sugar moved the end")
        let db = try Database(url: nil)
        try db.save(s)
        XCTAssertEqual(try db.meals(from: .distantPast), [s])
        m.isFast = true; doses = []; line = []
    }
}
