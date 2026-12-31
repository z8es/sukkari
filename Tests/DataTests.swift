import XCTest
@testable import Sukkari

final class DataTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var riyadh: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }

    // MARK: Storage

    func testReadingsSurviveARestartAndNeverDouble() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("a.sqlite")
        do {
            let db = try Database(url: url)
            XCTAssertEqual(try db.add([.init(date: t0, mgdl: 123, rate: -1.2), .init(date: t0.addingTimeInterval(300), mgdl: 119, rate: nil)]), 2)
            // The same two minutes later, as when a live reading is also in the backfill.
            XCTAssertEqual(try db.add([.init(date: t0.addingTimeInterval(4), mgdl: 124, rate: nil), .init(date: t0.addingTimeInterval(600), mgdl: 900, rate: nil)]), 0)
        }
        let again = try Database(url: url)
        let r = try again.readings(from: .distantPast)
        XCTAssertEqual(r.map(\.mgdl), [123, 119])
        XCTAssertEqual(r[0].rate, -1.2)
        XCTAssertNil(r[1].rate)
        XCTAssertEqual(try again.readings(from: t0.addingTimeInterval(1)).count, 1)
    }

    func testDoses() throws {
        let db = try Database(url: nil)
        var d = Dose(date: t0, units: 6)
        try db.save(d)
        d.units = 7
        try db.save(d)
        XCTAssertEqual(try db.doses(from: .distantPast), [d])
        XCTAssertEqual(try db.importDoses([Dose(date: t0.addingTimeInterval(30), units: 7, source: .clarity), Dose(date: t0.addingTimeInterval(3600), units: 3, source: .clarity)]), 1)
        try db.delete(dose: d.id)
        XCTAssertEqual(try db.doses(from: .distantPast).map(\.units), [3])
    }

    /// A dose he wrote down here and in the Dexcom app, minutes apart, is one dose; two like it in the Dexcom app are two.
    func testADoseWrittenDownInTwoApps() throws {
        let db = try Database(url: nil)
        try db.save(Dose(date: t0, units: 6))
        let there = [Dose(date: t0.addingTimeInterval(9 * 60), units: 6, source: .clarity), Dose(date: t0.addingTimeInterval(9 * 60), units: 4, source: .clarity),
                     Dose(date: t0.addingTimeInterval(7200), units: 5, source: .clarity), Dose(date: t0.addingTimeInterval(7200 + 300), units: 5, source: .clarity)]
        XCTAssertEqual(try db.importDoses(there), 3)
        XCTAssertEqual(try db.importDoses(there), 0, "the same file again brings nothing")
        XCTAssertEqual(try db.doses(from: .distantPast).map(\.units), [6, 4, 5, 5])
    }

    /// Text goes in as a value, never as SQL.
    func testTextIsBound() throws {
        let db = try Database(url: nil)
        let nasty = "'); DROP TABLE chat; -- \u{202E}س"
        try db.save(.init(id: "1", date: t0, fromUser: true, text: nasty))
        XCTAssertEqual(try db.chat().map(\.text), [nasty])
    }

    // MARK: Clarity

    func testClarityFile() throws {
        let csv = """
        \u{FEFF}Index,Timestamp (YYYY-MM-DDThh:mm:ss),Event Type,Event Subtype,Patient Info,Device Info,Source Device ID,Glucose Value (mg/dL),Insulin Value (u),Carb Value (grams),Duration (hh:mm:ss),Glucose Rate of Change (mg/dL/min),Transmitter Time (Long Integer),Transmitter ID
        1,,FirstName,,"Test, A",,,,,,,,,
        2,,Alert,Fall,,,iOS G7,,,,,3,,
        3,2026-12-01T13:05:11,EGV,,,,iOS G7,141,,,,,1000,X
        4,2026-12-01T13:10:11,EGV,,,,iOS G7,Low,,,,,1300,X
        5,2026-12-01T13:15:11,EGV,,,,iOS G7,High,,,,,1600,X
        6,2026-12-01T13:07:00,Insulin,Fast-Acting,,,iOS G7,,6,,,,,
        7,2026-12-01T22:00:00,Insulin,Long-Acting,,,iOS G7,,24,,,,,
        8,2026-12-01T13:07:00,Carbs,,,,iOS G7,,,45,,,,
        """
        let c = try ClarityFile.parse(csv, timeZone: TimeZone(identifier: "Asia/Riyadh")!)
        XCTAssertEqual(c.readings.map(\.mgdl), [141, 39, 401])
        XCTAssertEqual(c.readings[0].date, ISO8601DateFormatter().date(from: "2026-12-01T10:05:11Z"))
        XCTAssertEqual(c.doses.map(\.units), [6], "the basal dose is not a meal")
        XCTAssertThrowsError(try ClarityFile.parse("a,b,c\n1,2,3"))
        XCTAssertThrowsError(try ClarityFile.parse(""))
        XCTAssertEqual(ClarityFile.fields("a,\"b, \"\"c\"\"\",,d"), ["a", "b, \"c\"", "", "d"])
    }

    // MARK: Expected A1c and findings

    private func flat(_ value: Int, days: Double, ending: Date) -> [GlucoseReading] {
        let n = Int(days * 288)
        return (0..<n).map { GlucoseReading(date: ending.addingTimeInterval(-Double(n - 1 - $0) * 300), mgdl: value, rate: nil) }
    }

    func testExpectedA1c() throws {
        let r = flat(154, days: 95, ending: t0)
        let a = try XCTUnwrap(A1cEstimate.make(readings: r, labs: [], now: t0))
        XCTAssertEqual(a.value, 1 / (15.36 / 154 + 0.0426), accuracy: 1e-9)
        XCTAssertTrue(a.ready)
        // A lab that read half a point higher pulls the estimate half of the way.
        let withLab = try XCTUnwrap(A1cEstimate.make(readings: r, labs: [.init(date: t0.addingTimeInterval(-20 * 86400), a1c: a.value + 0.5)], now: t0))
        XCTAssertEqual(withLab.value, a.value + 0.25, accuracy: 1e-9)
        let short = try XCTUnwrap(A1cEstimate.make(readings: flat(120, days: 5, ending: t0), labs: [], now: t0))
        XCTAssertFalse(short.ready)
        XCTAssertNil(A1cEstimate.make(readings: [], labs: [], now: t0))
    }

    func testRecentWeeksCountMore() throws {
        let r = flat(200, days: 30, ending: t0.addingTimeInterval(-60 * 86400)) + flat(200, days: 30, ending: t0.addingTimeInterval(-30 * 86400)) + flat(100, days: 30, ending: t0)
        let a = try XCTUnwrap(A1cEstimate.make(readings: r, labs: [], now: t0))
        XCTAssertEqual(a.value, Stats.a1c(mean: 150), accuracy: 0.01)
    }

    /// The two numbers are not the same thing, and only one of them is the expected lab result.
    func testGmiIsNotTheA1c() throws {
        let a = try XCTUnwrap(A1cEstimate.make(readings: flat(113, days: 95, ending: t0), labs: [], now: t0))
        XCTAssertEqual(a.value, 5.60, accuracy: 0.005)
        XCTAssertEqual(a.gmi, 6.01, accuracy: 0.005)
        XCTAssertEqual(a.average, 113, accuracy: 1e-9)
        // The same equation in the units of the paper: mmol/mol from mmol/L, then to percent.
        for mean in [70.0, 113, 154, 200, 280] {
            let paper = 1 / (0.07808 / (mean / 18.016) + 0.003889) - 23.497
            XCTAssertEqual(Stats.a1c(mean: mean), paper * 0.09148 + 2.152, accuracy: 0.02)
        }
        // And near the table every lab uses: 126 is 6%, 154 is 7%, 183 is 8%.
        for (mean, table) in [(126.0, 6.0), (154, 7), (183, 8)] { XCTAssertEqual(Stats.a1c(mean: mean), table, accuracy: 0.15) }
    }

    func testStats() {
        let s = Stats([50, 60, 100, 180, 181, 251].enumerated().map { .init(date: t0.addingTimeInterval(Double($0.offset) * 300), mgdl: $0.element, rate: nil) })
        XCTAssertEqual([s.veryLow, s.low, s.inRange, s.high, s.veryHigh].map { Int(($0 * 6).rounded()) }, [1, 1, 2, 1, 1])
    }

    /// Lows planted at 4 am must be found at 4 am, and overlapping doses named when lows follow them.
    func testFindsPlantedPatterns() throws {
        let cal = riyadh, end = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 23, minute: 58))!
        var readings: [GlucoseReading] = [], doses: [Dose] = []
        for i in 0..<(30 * 288) {
            let d = end.addingTimeInterval(-Double(30 * 288 - 1 - i) * 300)
            let c = cal.dateComponents([.day, .hour, .minute], from: d), minute = (c.hour! * 60) + c.minute!, odd = c.day! % 2 == 1
            let low = odd && (240..<275).contains(minute)
            readings.append(.init(date: d, mgdl: low ? 61 : 118 + (i % 7), rate: nil))
        }
        for day in 0..<29 {
            let base = cal.startOfDay(for: end).addingTimeInterval(-Double(day) * 86400), odd = cal.component(.day, from: base) % 2 == 1
            doses.append(Dose(date: base.addingTimeInterval(13 * 3600), units: 6))
            doses.append(Dose(date: base.addingTimeInterval(19 * 3600), units: 6))
            if odd { doses.append(Dose(date: base.addingTimeInterval(2 * 3600), units: 6)); doses.append(Dose(date: base.addingTimeInterval(3.2 * 3600), units: 4)) }
        }
        let rep = InsightReport.make(readings: readings, doses: doses, labs: [], rules: .init(), now: end, calendar: cal)
        let hours = try XCTUnwrap(rep.insights.first { $0.id == "low-hours" }?.title)
        XCTAssertTrue(["2", "3", "4"].contains { hours.contains("بين \($0) ص") }, hours)
        XCTAssertNotNil(rep.insights.first { $0.id == "overlap" && $0.tone == .attention })
        XCTAssertNil(rep.insights.first { $0.id == "nights" }, "the hours already say it is the night")
        XCTAssertEqual(rep.night.nights, 30)
        XCTAssertEqual(rep.night.lows, 15, accuracy: 1)
        XCTAssertEqual(rep.day.count, 48)
        XCTAssertFalse(rep.insights.contains { $0.detail.contains("nan") || $0.title.contains("nan") })
    }

    /// Afternoons that swing and a fortnight of larger doses are both named, with their numbers.
    func testFindsTheSwingAndTheChangeInUnits() throws {
        let cal = riyadh, end = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!, midnight = cal.startOfDay(for: end)
        let readings = (0..<(30 * 288)).map { i -> GlucoseReading in
            let d = end.addingTimeInterval(-Double(30 * 288 - 1 - i) * 300), h = cal.component(.hour, from: d)
            return .init(date: d, mgdl: (15..<18).contains(h) ? (i / 9 % 2 == 0 ? 75 : 175) : 110 + i % 9, rate: nil)
        }
        let doses = (1...28).flatMap { n -> [Dose] in
            let day = cal.date(byAdding: .day, value: -n, to: midnight)!
            return [9.0, 14, 21].map { Dose(date: day.addingTimeInterval($0 * 3600), units: n <= 14 ? 10 : 8) }
        } + [Dose(date: midnight.addingTimeInterval(9 * 3600), units: 2)] // today is not over and must not pull the average down
        let found = InsightReport.make(readings: readings, doses: doses, labs: [], rules: .init(), now: end, calendar: cal).insights
        let swing = try XCTUnwrap(found.first { $0.id == "swing-hours" }), units = try XCTUnwrap(found.first { $0.id == "units" })
        XCTAssertEqual(swing.title, "أكثر تذبذبك بين 3 م و6 م")
        XCTAssertEqual(swing.tone, .attention)
        XCTAssertEqual(units.title, "جرعاتك اليومية زادت 25%")
        XCTAssertTrue(units.detail.contains("30 وحدة في اليوم، وكان 24 "), units.detail)
        // The same doses all along say nothing.
        let even = doses.map { Dose(date: $0.date, units: 8) }
        XCTAssertNil(InsightReport.make(readings: readings, doses: even, labs: [], rules: .init(), now: end, calendar: cal).insights.first { $0.id == "units" })
    }

    func testEmptyHistoryDoesNotCrash() {
        let rep = InsightReport.make(readings: [], doses: [], labs: [], rules: .init(), now: t0)
        XCTAssertNil(rep.a1c)
        XCTAssertEqual(rep.insights, [])
    }

    func testNightCheck() throws {
        let cal = riyadh
        func night(_ hour: Double, _ from: Int, _ to: Int) -> [GlucoseReading] {
            let end = cal.date(from: DateComponents(year: 2026, month: 12, day: 31))!.addingTimeInterval(hour * 3600)
            return (0...6).map { .init(date: end.addingTimeInterval(Double($0 - 6) * 300), mgdl: from + (to - from) * $0 / 6, rate: nil) }
        }
        let own = NightCheck.Record(nights: 20, lows: 6)
        func risk(_ hour: Double, _ from: Int, _ to: Int, _ r: NightCheck.Record? = nil) -> Double? { NightCheck.risk(readings: night(hour, from, to), record: r ?? own, calendar: cal) }
        // Worked by hand from the same formula in lab/night.py: 95 and falling 0.5 a minute at 1 am.
        XCTAssertEqual(try XCTUnwrap(risk(1, 110, 95)), 0.4919, accuracy: 0.0005)
        XCTAssertGreaterThan(risk(1, 110, 85)!, risk(1, 110, 140)!)
        XCTAssertGreaterThan(risk(1, 130, 120, .init(nights: 20, lows: 14))!, risk(1, 130, 120, .init(nights: 20, lows: 1))!)
        XCTAssertNil(risk(14, 110, 95), "an afternoon is not a night")
        XCTAssertNil(risk(1, 80, 66), "already low")

        // Two nights, one with a low at 4 am.
        let first = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let r = (0..<(48 * 12)).map { i -> GlucoseReading in
            let d = first.addingTimeInterval(Double(i) * 300), low = i >= 16 * 12 && i < 16 * 12 + 5
            return .init(date: d, mgdl: low ? 62 : 120, rate: nil)
        }
        XCTAssertEqual(NightCheck.record(r, bedtime: 60, calendar: cal), .init(nights: 2, lows: 1))
        XCTAssertEqual(NightCheck.record(r, bedtime: 23 * 60, calendar: cal), .init(nights: 2, lows: 1))
        XCTAssertEqual(NightCheck.record(r, bedtime: 5 * 60, calendar: cal), .init(nights: 2, lows: 0))
    }

    func testUsualDoseFollowsTheHour() {
        let cal = riyadh, day0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        var doses: [Dose] = []
        for d in 0..<25 { for (h, u) in [(9.0, 4), (14.0, 9), (21.0, 7)] { doses.append(Dose(date: day0.addingTimeInterval((Double(d) * 24 + h) * 3600), units: u)) } }
        let last = day0.addingTimeInterval(25 * 86400)
        XCTAssertEqual(UsualDose.units(at: last.addingTimeInterval(9.2 * 3600), doses: doses, calendar: cal), 4)
        XCTAssertEqual(UsualDose.units(at: last.addingTimeInterval(14.1 * 3600), doses: doses + [Dose(date: last.addingTimeInterval(9 * 3600), units: 4)], calendar: cal), 9)
        XCTAssertEqual(UsualDose.units(at: last, doses: [], calendar: cal), 4)
    }

    // MARK: Claude

    func testStreamParser() throws {
        var p = ClaudeClient.StreamParser()
        XCTAssertEqual(try p.read("event: message_start"), [])
        XCTAssertEqual(try p.read(#"data: {"type":"message_start","message":{"usage":{"input_tokens":2000,"output_tokens":1}}}"#), [])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"…"}}"#), [])
        XCTAssertEqual(try p.read(#"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"ليلتك "}}"#), [.text("ليلتك ")])
        XCTAssertEqual(try p.read(#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":500}}"#), [.cost(0.018)])
        XCTAssertThrowsError(try p.read(#"data: {"type":"error","error":{"type":"overloaded_error","message":"x"}}"#)) { XCTAssertEqual($0 as? ClaudeClient.Failure, .busy) }
        XCTAssertThrowsError(try p.read(#"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#)) { XCTAssertEqual($0 as? ClaudeClient.Failure, .declined) }
    }

    func testFailuresAreNamed() {
        XCTAssertEqual(ClaudeClient.failure(401, ""), .badKey)
        XCTAssertEqual(ClaudeClient.failure(400, #"{"error":{"message":"Your credit balance is too low"}}"#), .noCredit)
        XCTAssertEqual(ClaudeClient.failure(529, ""), .busy)
    }

    func testBriefHoldsTheLine() {
        XCTAssertTrue(CoachBrief.system.contains("Never give or confirm an insulin dose"))
        XCTAssertTrue(CoachBrief.system.contains("997"))
        XCTAssertFalse(Coach.looksLikeKey("sk-ant-short"))
        XCTAssertTrue(Coach.looksLikeKey(" sk-ant-api03-" + String(repeating: "a", count: 40) + "\n"))
    }
}
