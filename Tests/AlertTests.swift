import XCTest
@testable import Sukkari

final class AlertTests: XCTestCase {
    /// Noon in Riyadh.
    private let start = Date(timeIntervalSince1970: 1_800_003_600)

    /// Feeds readings five minutes apart through the same steps the app takes, and returns what was said and when.
    private func play(_ values: [Int], doses: [(minute: Double, units: Int)] = [], rules: AlertRules = .init(), threshold: Double = 0.35,
                      treatedAt: Int? = nil) -> [(minute: Int, alert: Alert)] {
        var engine = AlertEngine(), out: [(Int, Alert)] = []
        let all = values.enumerated().map { i, v in
            GlucoseReading(date: start.addingTimeInterval(Double(i) * 300), mgdl: v, rate: i == 0 ? nil : Double(v - values[i - 1]) / 5)
        }
        let doses = doses.map { Dose(date: start.addingTimeInterval($0.minute * 60), units: $0.units) }
        for i in all.indices {
            let seen = Array(all[max(0, i - 24)...i]), known = doses.filter { $0.date <= all[i].date }
            let run = Run.split(seen).last!
            let window = run.window(endingAt: run.count - 1) ?? run.paddedWindow()
            let f = window.map { Forecast.make(window: $0, date: all[i].date, doses: known, model: nil) }
            for a in engine.step(.init(readings: seen, doses: known, forecast: f, threshold: threshold, rules: rules)) { out.append((i * 5, a)) }
            if treatedAt == i * 5 { engine.treated(at: all[i].date) }
        }
        return out
    }

    private func ramp(_ from: Int, _ to: Int, _ steps: Int) -> [Int] { (1...steps).map { from + (to - from) * $0 / steps } }

    func testAQuietDaySaysNothing() {
        let day = (0..<288).map { 112 + Int((9 * sin(Double($0) / 23)).rounded()) }
        XCTAssertEqual(play(day).map(\.alert.kind), [])
    }

    func testRiseWithoutADoseAsksOnce() {
        let said = play(Array(repeating: 105, count: 13) + ramp(105, 215, 12) + Array(repeating: 216, count: 6))
        let asked = said.filter { $0.alert.kind == .risingNoDose }
        XCTAssertEqual(asked.count, 1)
        XCTAssertLessThanOrEqual(asked[0].minute, 60 + 25, "within 25 minutes of the climb starting")
    }

    func testRiseAfterADoseDoesNotAsk() {
        let said = play(Array(repeating: 105, count: 13) + ramp(105, 215, 12), doses: [(55, 7)])
        XCTAssertFalse(said.contains { $0.alert.kind == .risingNoDose })
        let fast = said.filter { $0.alert.kind == .risingFast }
        XCTAssertLessThanOrEqual(fast.count, 1)
    }

    func testFastRiseNamesTheDose() throws {
        let said = play(Array(repeating: 120, count: 13) + ramp(120, 240, 7), doses: [(50, 6)])
        let fast = try XCTUnwrap(said.first { $0.alert.kind == .risingFast })
        XCTAssertTrue(fast.alert.body.contains("6 وحدات"), fast.alert.body)
    }

    func testSteadyFallWarnsWellBeforeSeventy() throws {
        let values = Array(repeating: 170, count: 13) + ramp(170, 60, 22)
        let said = play(values)
        let under = try XCTUnwrap(values.firstIndex { $0 < 70 }) * 5
        let first = try XCTUnwrap(said.first { [.lowEarly, .lowSoon].contains($0.alert.kind) })
        XCTAssertGreaterThanOrEqual(under - first.minute, 20, "at least 20 minutes of notice on a steady fall")
        XCTAssertTrue(said.contains { $0.alert.kind == .low && $0.minute == under })
    }

    func testFastFallFromHighIsSaid() {
        let said = play(Array(repeating: 215, count: 13) + ramp(215, 125, 5))
        XCTAssertTrue(said.contains { $0.alert.kind == .fallingFast || $0.alert.kind == .lowEarly || $0.alert.kind == .lowSoon })
    }

    func testLowIsFollowedUntilItEnds() {
        let said = play(Array(repeating: 80, count: 13) + [72, 66, 63, 61, 61, 62, 63, 70, 78, 88, 96, 101])
        let kinds = said.map(\.alert.kind)
        XCTAssertEqual(kinds.filter { $0 == .low }.count, 2, "once at the start, once after 15 minutes")
        XCTAssertEqual(kinds.filter { $0 == .recovered }.count, 1)
        XCTAssertFalse(kinds.contains(.urgentLow))
        XCTAssertFalse(kinds.contains(.risingNoDose), "sugar taken for a low is not a missed dose")
    }

    func testUrgentLowRepeatsAndTreatedHoldsIt() {
        let deep = Array(repeating: 78, count: 13) + [66, 57, 52, 50, 49, 49, 50, 50, 51, 52]
        let plain = play(deep).filter { $0.alert.kind == .urgentLow }
        XCTAssertEqual(plain.map(\.minute), [75, 85, 95, 105])
        let held = play(deep, treatedAt: 80).filter { $0.alert.kind == .urgentLow }
        XCTAssertEqual(held.map(\.minute), [75, 95, 105], "a quiet quarter of an hour after «عالجته»")
        let deeper = play(Array(repeating: 78, count: 13) + [66, 63, 58, 53, 52, 52], treatedAt: 65).filter { $0.alert.kind == .urgentLow }
        XCTAssertEqual(deeper.map(\.minute), [80, 90], "going under 55 always sounds")
    }

    func testTreatingEarlyKeepsTheLowQuiet() {
        let values = Array(repeating: 84, count: 13) + [76, 72, 68, 71, 77, 84, 90]
        XCTAssertEqual(play(values, treatedAt: 65).filter { $0.alert.kind == .low }.count, 0)
        XCTAssertEqual(play(values).filter { $0.alert.kind == .low }.count, 1)
        XCTAssertEqual(play(Array(values.prefix(16)) + [66, 66, 67, 68], treatedAt: 65).filter { $0.alert.kind == .low }.map(\.minute), [80, 95], "still low a quarter of an hour later: it checks")
    }

    func testClimbingOutIsNotNagged() {
        let said = play(Array(repeating: 78, count: 13) + [66, 60, 57, 63, 69, 76, 84])
        XCTAssertEqual(said.filter { $0.alert.kind == .low }.count, 1)
    }

    func testAnHourHighIsSaidOnceInTwoHours() {
        let said = play(Array(repeating: 190, count: 6) + Array(repeating: 232, count: 30), doses: [(0, 5)])
        let stuck = said.filter { $0.alert.kind == .highStuck }
        XCTAssertEqual(stuck.count, 1)
        XCTAssertTrue(stuck[0].alert.body.contains("5 وحدات"))
    }

    func testOffMeansOffExceptForRealLows() {
        var rules = AlertRules()
        rules.warnsBeforeLow = false; rules.warnsOnFall = false; rules.warnsOnRise = false; rules.warnsOnHigh = false
        let said = play(Array(repeating: 150, count: 13) + ramp(150, 62, 12) + ramp(62, 240, 14) + Array(repeating: 240, count: 14), rules: rules)
        XCTAssertEqual(Set(said.map(\.alert.kind)), [.low, .recovered])
    }

    func testAnOldReadingIsNotJudgedTwice() {
        var engine = AlertEngine()
        let r = GlucoseReading(date: start, mgdl: 64, rate: -1)
        let input = AlertEngine.Input(readings: [r], doses: [], forecast: nil, threshold: 0.35, rules: .init())
        XCTAssertEqual(engine.step(input).map(\.kind), [.low])
        XCTAssertEqual(engine.step(input), [])
    }

    func testEngineSurvivesARestart() throws {
        var engine = AlertEngine()
        _ = engine.step(.init(readings: [GlucoseReading(date: start, mgdl: 64, rate: -1)], doses: [], forecast: nil, threshold: 0.35, rules: .init()))
        let back = try JSONDecoder().decode(AlertEngine.self, from: JSONEncoder().encode(engine))
        XCTAssertEqual(back, engine)
    }

    func testLowWatchNeedsTwoReadingsForAnEarlyWord() {
        var w = LowWatch()
        XCTAssertNil(w.step(glucose: 110, lowHour: 0.4, lowSoon: 0.1, threshold: 0.35))
        XCTAssertEqual(w.step(glucose: 105, lowHour: 0.45, lowSoon: 0.1, threshold: 0.35), .early)
        XCTAssertNil(w.step(glucose: 100, lowHour: 0.6, lowSoon: 0.2, threshold: 0.35), "said once")
        XCTAssertEqual(w.step(glucose: 88, lowHour: 0.9, lowSoon: 0.7, threshold: 0.35), .soon)
        XCTAssertNil(w.step(glucose: 82, lowHour: 0.95, lowSoon: 0.9, threshold: 0.35))
    }

    func testNightAlarmHours() {
        var riyadh = Calendar(identifier: .gregorian)
        riyadh.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        func at(_ h: Int) -> Date { riyadh.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: h))! }
        XCTAssertEqual([22, 23, 3, 8, 9, 14].map { LoudAlarm.Mode.night.rings(at: at($0), calendar: riyadh) }, [false, true, true, true, false, false])
        XCTAssertTrue(LoudAlarm.Mode.always.rings(at: at(14), calendar: riyadh))
        XCTAssertFalse(LoudAlarm.Mode.off.rings(at: at(3), calendar: riyadh))
    }

    func testDoseEndTextSaysWhatIsStillWorking() {
        let a = Dose(date: start, units: 6), b = Dose(date: start.addingTimeInterval(5400), units: 3)
        let body = Notifier.doseEndBody(a, latest: GlucoseReading(date: start.addingTimeInterval(165 * 60 - 60), mgdl: 131, rate: 0.1), rate: 0.1, forecast: nil, others: [a, b], rules: .init(), at: start.addingTimeInterval(165 * 60))
        XCTAssertTrue(body.contains("6 وحدات") && body.contains("131") && body.contains("3 وحدات"), body)
    }
}
