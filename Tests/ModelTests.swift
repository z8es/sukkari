import XCTest
@testable import Sukkari

/// The whole path a reading and a dose take, without Bluetooth or notifications.
final class ModelTests: XCTestCase {
    private func model(_ defaults: UserDefaults? = nil) throws -> AppModel {
        let d = defaults ?? UserDefaults(suiteName: UUID().uuidString)!
        d.set("DXCM00", forKey: "sensorID")
        SharedBox.inbox().forEach { SharedBox.remove($0.id) }
        return AppModel(defaults: d, database: try Database(url: nil), live: false)
    }

    private func series(_ values: [Int], endingAt end: Date) -> [GlucoseReading] {
        values.enumerated().map { i, v in GlucoseReading(date: end.addingTimeInterval(Double(i - values.count + 1) * 300), mgdl: v, rate: i == 0 ? nil : Double(v - values[i - 1]) / 5) }
    }

    func testAReadingIsStoredShownAndJudged() throws {
        let m = try model(), now = Date()
        let all = series(Array(repeating: 108, count: 18) + [124, 142], endingAt: now.addingTimeInterval(-20))
        m.receive(Array(all.prefix(18)), live: false)
        XCTAssertEqual(try m.database.alerts(from: .distantPast).count, 0)
        m.receive([all[18]], live: true)
        m.receive([all[19]], live: true)
        XCTAssertEqual(m.liveReading(at: now)?.mgdl, 142)
        XCTAssertEqual(m.forecast?.from, 142)
        XCTAssertEqual(try m.database.alerts(from: .distantPast).map(\.kind), ["risingNoDose"])
        XCTAssertNil(m.liveReading(at: now.addingTimeInterval(12 * 60)), "an old number is never shown as current")
        // The same reading again changes nothing.
        m.receive([all[19]], live: true)
        XCTAssertEqual(try m.database.alerts(from: .distantPast).count, 1)
        XCTAssertEqual(try m.database.readings(from: .distantPast).count, 20)
    }

    func testLateReadingsAreNotAnnounced() throws {
        let m = try model()
        m.receive(series([120, 112, 100, 86, 74, 66, 60, 61, 70, 84, 95], endingAt: Date().addingTimeInterval(-40 * 60)), live: false)
        XCTAssertEqual(try m.database.alerts(from: .distantPast).count, 0, "a low that is already over is history, not news")
    }

    /// A Clarity export shared to the app from anywhere: read once, counted at once, and the copy iOS made is cleared away.
    @MainActor func testAnOpenedFileIsRead() async throws {
        let m = try model(), clock = DateFormatter(), now = Date()
        clock.locale = Locale(identifier: "en_US_POSIX"); clock.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        var rows = ["Index,Timestamp (YYYY-MM-DDThh:mm:ss),Event Type,Event Subtype,Patient Info,Device Info,Source Device ID,Glucose Value (mg/dL),Insulin Value (u),Carb Value (grams),Duration (hh:mm:ss),Glucose Rate of Change (mg/dL/min),Transmitter Time (Long Integer),Transmitter ID"]
        for i in 0..<600 { rows.append("\(i + 2),\(clock.string(from: now.addingTimeInterval(-Double(i + 2) * 300))),EGV,,,,iOS G7,\(110 + i % 30),,,,,,") }
        rows.append("700,\(clock.string(from: now.addingTimeInterval(-86400))),Insulin,Fast-Acting,,,iOS G7,,6,,,,,")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Inbox", isDirectory: true), file = folder.appendingPathComponent("clarity.csv")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try rows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        m.open(file)
        for _ in 0..<100 where m.notice == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(m.notice, "أُضيفت 600 قراءة وجرعة. أتعلم منها الآن.")
        XCTAssertEqual(m.balance[.week]?.count, 600)
        XCTAssertEqual(m.doses.map(\.units), [6])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let again = await m.importFile(file)
        XCTAssertNotEqual(again, "", "a file that is gone is reported, not a crash")
    }

    func testDoseFromTheWheel() throws {
        let m = try model()
        let d = m.log(units: 6)
        XCTAssertEqual(m.justLogged, d)
        XCTAssertEqual(m.activeDoses(at: Date()).map(\.units), [6])
        XCTAssertNotNil(m.looksRepeated(6), "the same number again within minutes is questioned")
        XCTAssertNil(m.looksRepeated(5))
        XCTAssertEqual(m.activeDoses(at: Date().addingTimeInterval(181 * 60)), [])
        m.remove(d.id)
        XCTAssertEqual(m.doses, [])
        XCTAssertNil(m.justLogged)
        XCTAssertEqual(m.log(units: 99).units, 40)
    }

    func testNoUsualDoseIsShownBesideALow() throws {
        let m = try model(), now = Date()
        for d in 1...20 { try m.database.save(Dose(date: now.addingTimeInterval(-Double(d) * 86400), units: 9)) }
        m.receive(series(Array(repeating: 124, count: 20), endingAt: now.addingTimeInterval(-20)), live: false)
        XCTAssertEqual(m.usualUnits(), 9)
        let falling = try model()
        for d in 1...20 { try falling.database.save(Dose(date: now.addingTimeInterval(-Double(d) * 86400), units: 9)) }
        falling.receive(series(Array(repeating: 124, count: 12) + [118, 110, 101, 92, 84, 77], endingAt: now.addingTimeInterval(-20)), live: false)
        XCTAssertEqual(falling.usualUnits(), 1)
        XCTAssertEqual(falling.snapshot().usualUnits, 1)
    }

    func testDoseFromAWidgetReachesTheApp() throws {
        let m = try model(), d = Dose(date: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded()), units: 5, source: .widget)
        SharedBox.put(d)
        XCTAssertEqual(SharedBox.read().doses.last?.id, d.id, "the widget shows it at once")
        m.appeared()
        XCTAssertEqual(m.doses.map(\.id), [d.id])
        XCTAssertEqual(SharedBox.inbox(), [])
    }

    func testWidgetNumberStartsFromTheUsualDoseAndStaysInRange() {
        DosePad.clear()
        XCTAssertEqual(DosePad.current(usual: 7), 7)
        XCTAssertEqual(DosePad.current(usual: 70), 40)
        DosePad.step(1)
        let chosen = DosePad.current(usual: 7)
        XCTAssertEqual(DosePad.current(usual: 30), chosen, "a number he is choosing is kept")
        XCTAssertEqual(DosePad.current(usual: 30, now: Date().addingTimeInterval(601)), 30, "and forgotten after ten minutes")
        DosePad.clear()
    }

    func testSettingsKeepOldChoicesWhenNewOnesAppear() throws {
        let old = #"{"caution":"careful","rules":{"high":180,"doseMinutes":240},"finishedSetup":true}"#
        let s = try XCTUnwrap(AppSettings.read(Data(old.utf8)))
        XCTAssertEqual(s.caution, .careful)
        XCTAssertEqual(s.rules.high, 180)
        XCTAssertEqual(s.rules.doseMinutes, 240)
        XCTAssertEqual(s.rules.low, 70)
        XCTAssertTrue(s.finishedSetup && s.rules.nightCheck)
        XCTAssertNil(AppSettings.read(Data("nonsense".utf8)))
    }

    func testBriefCarriesTheNumbersAndNoKey() throws {
        let m = try model()
        m.receive(series(Array(repeating: 117, count: 20), endingAt: Date().addingTimeInterval(-30)), live: false)
        m.log(units: 4)
        let text = CoachBrief.data(m)
        XCTAssertTrue(text.contains("\"mgdl\":117") && text.contains("4u"), text)
        XCTAssertFalse(text.contains("sk-ant"))
    }

    func testScreenSaysWhatMatters() {
        let now = Date(), r = GlucoseReading(date: now, mgdl: 96, rate: -1.6)
        var f = Forecast(made: now, from: 96, middle: (1...12).map { 96 - Double($0) * 4 }, lower: Array(repeating: 60, count: 12), upper: Array(repeating: 130, count: 12), lowSoon: 0.4, lowHour: 0.6)
        func said(_ reading: GlucoseReading?, _ f: Forecast?, night: Double? = nil) -> Outlook.Words {
            Outlook.words(reading: reading, trend: .steady, forecast: f, threshold: 0.35, night: night, status: .following, known: true, last: r, now: now)
        }
        let falling = said(r, f)
        XCTAssertTrue(falling.line.contains("60%") && falling.detail?.contains("35 دقيقة") == true, "\(falling)")
        f.lowHour = 0.02
        f.middle = Array(repeating: 101, count: 12)
        XCTAssertEqual(said(r, f), .init(line: "مستقر، ولا يُتوقع هبوط"), "a calm hour is one line and no colour")
        XCTAssertTrue(said(r, f, night: 0.6).line.contains("قبل 8 ص"))
        XCTAssertEqual(said(r, f, night: 0.2).line, "مستقر، ولا يُتوقع هبوط")
        f.middle[11] = 214
        XCTAssertEqual(said(r, f).line, "متجه إلى 214 خلال ساعة")
        f.middle[11] = 205
        XCTAssertEqual(said(.init(date: now, mgdl: 227, rate: 0), f).line, "مرتفع، والمتوقع 205 بعد ساعة", "steady is not good news up there")
        XCTAssertEqual(said(.init(date: now, mgdl: 61, rate: -1), f).line, "تحت 70 الآن")
        XCTAssertTrue(said(nil, nil).detail?.contains("متوقفة") == true)
    }

    /// Deleted by mistake: it comes back whole, and only once.
    func testADeletedDoseComesBack() throws {
        let m = try model(), d = m.log(units: 7, at: Date().addingTimeInterval(-300))
        m.remove(d.id)
        XCTAssertEqual(m.doses, [])
        XCTAssertEqual(m.justRemoved?.id, d.id)
        m.restore()
        XCTAssertEqual(m.doses.map(\.units), [7])
        XCTAssertEqual(m.doses.first?.id, d.id)
        XCTAssertNil(m.justRemoved)
        m.restore()
        XCTAssertEqual(m.doses.count, 1)
    }

    /// The report becomes a PDF with something on it.
    @MainActor func testTheReportPrints() throws {
        let now = Date(), h = Demo.history(now: now, falling: false)
        let url = try XCTUnwrap(ReportView.pdf(Report.make(span: .fortnight, readings: h.readings, tally: DoseTally.make(doses: h.doses, now: now), meals: [], now: now)))
        XCTAssertGreaterThan(try Data(contentsOf: url).count, 20_000)
        try? FileManager.default.copyItem(at: url, to: URL(fileURLWithPath: "/tmp/sukkari-report.pdf"))
    }

    /// A photographed meal keeps its dose, its second part waits, and another injection settles it.
    func testAMealAndItsDose() throws {
        let m = try model(), g = MealGuess(name: "برجر", carbs: 80, carbsLow: 60, carbsHigh: 95, fat: 40, protein: 30)
        m.settings.meal.ratio = 10
        XCTAssertEqual(m.plan(carbs: 80, fatty: true).units, 5)
        m.log(g, carbs: 80, units: 5, later: 3, laterAfter: 90)
        XCTAssertEqual(m.meals.first?.dose, m.doses.first?.id)
        XCTAssertEqual(m.waitingMeal()?.later, 3)
        m.store(Dose(date: Date().addingTimeInterval(30 * 60), units: 3))
        XCTAssertNil(m.waitingMeal())
    }

    /// A dose logged before the meal was written down belongs to it, once.
    func testAMealJoinsTheDoseBesideIt() throws {
        let m = try model(), d = Dose(date: Date().addingTimeInterval(-70 * 60), units: 11)
        m.store(d)
        let eaten = Date().addingTimeInterval(-60 * 60), g = MealGuess(name: "كبسة", carbs: 90, carbsLow: 70, carbsHigh: 120, fat: 10, protein: 20)
        XCTAssertEqual(m.dose(near: eaten)?.id, d.id)
        XCTAssertNil(m.dose(near: Date()))
        m.log(g, carbs: 90, units: 0, eaten: eaten)
        XCTAssertEqual(m.meals.first?.dose, d.id)
        XCTAssertEqual(m.doses.count, 1)
        XCTAssertNil(m.dose(near: eaten), "it has its meal")
        var x = try XCTUnwrap(m.meals.first)
        x.date = x.date.addingTimeInterval(-600); x.carbs = 80
        m.change(x)
        XCTAssertEqual(m.meals.first?.carbs, 80)
        XCTAssertEqual(m.meals.count, 1)
    }

    func testSugarIsOnePressAndCanBeTakenBack() throws {
        let m = try model()
        m.takeSugar()
        XCTAssertEqual(m.meals.map(\.carbs), [15])
        XCTAssertEqual(m.meals.first?.isFast, true)
        XCTAssertNotNil(m.justTaken)
        m.undoSugar()
        XCTAssertTrue(m.meals.isEmpty)
        XCTAssertNil(m.justTaken)
    }

    func testWhatClaudeMayAskFor() {
        func a(_ n: String, _ j: String) -> CoachAction? { CoachAction(name: n, json: j) }
        XCTAssertEqual(a("log_dose", #"{"units":6,"minutes_ago":10}"#), .logDose(units: 6, minutesAgo: 10))
        XCTAssertNil(a("log_dose", #"{"units":60}"#))
        XCTAssertNil(a("change_dose", #"{"id":"ABCDEF12","units":90}"#), "out of bounds is not half done")
        XCTAssertEqual(a("change_dose", #"{"id":"ABCDEF12","minutes_ago":5}"#), .changeDose("ABCDEF12", units: nil, minutesAgo: 5))
        XCTAssertNil(a("delete_dose", #"{"id":"A"}"#), "too short to name one dose")
        XCTAssertEqual(a("log_sugar", "{}"), .logSugar(grams: 15, minutesAgo: 0))
        XCTAssertNil(a("change_setting", #"{"setting":"low","value":40}"#), "the alarm at 70 is not a setting")
        for s in CoachAction.Setting.allCases {
            for v in [s.bounds.lowerBound, s.bounds.upperBound] { var x = AppSettings(); s.put(v, in: &x); XCTAssertFalse(s.say(v).isEmpty) }
        }
        var s = AppSettings()
        CoachAction.Setting.bedtime.put(12 * 60, in: &s)
        XCTAssertTrue(BedtimePicker.choices.contains(s.rules.bedtime))
        XCTAssertTrue([CoachAction.logDose(units: 1, minutesAgo: 0), .deleteMeal("x"), .logSugar(grams: 15, minutesAgo: 0), .set(.ratio, 9)].allSatisfy(\.waits))
        XCTAssertTrue(CloudLink.isTask("https://api.anthropic.com/v1/claude_code/routines/trig_01ABCDEFG/fire"))
        XCTAssertFalse(CloudLink.isTask("https://api.anthropic.com.evil.example/v1/claude_code/routines/trig_01ABCDEFG/fire"))
        XCTAssertEqual(CloudLink.clean("\u{200F} sk-ant-\noat01 \u{200E}"), "sk-ant-oat01")
        XCTAssertNil(CloudLink.wrong(token: "sk-ant-oat01-" + String(repeating: "x", count: 60)))
        for bad in ["", "CK7S-3DAX", "https://api.anthropic.com/v1/claude_code/routines/trig_01ABCDEFG/fire", "sk-ant-api03-" + String(repeating: "x", count: 60), "sk-ant-oat01"] { XCTAssertNotNil(CloudLink.wrong(token: bad), bad) }
        XCTAssertNotEqual(CloudLink.sign([["kind": "dose", "items": [["id": "1"]]]]), CloudLink.sign([["kind": "dose", "items": [["id": "2"]]]]))
        XCTAssertEqual(CloudLink.sign([["kind": "dose", "from": 1, "items": []]]), CloudLink.sign([["kind": "dose", "from": 2, "items": []]]))
    }
}
