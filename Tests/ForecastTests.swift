import XCTest
@testable import Sukkari

/// The Swift engine against the same maths written separately in Python (lab/golden.py).
final class ForecastTests: XCTestCase {
    private struct Golden: Decodable {
        struct Window: Decodable { var x, middle, lower, upper, hidden: [Double]; var soon, hour: Double }
        struct Check: Decodable { var index: Int; var hour, soon, middle30, lower60, upper60: Double }
        struct Report: Decodable { var lows, warned, lead: Int; var extra, days, before, after: Double }
        var windows: [Window], start: Double, values: [Int], doses: [[Double]], checks: [Check], threshold: Double, report: Report
    }

    private func golden() throws -> Golden {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "golden", withExtension: "json"))
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func testNetworkMatches() throws {
        for w in try golden().windows {
            let o = Forecaster.shared.run(w.x)
            for (a, b) in zip(o.middle + o.lower + o.upper, w.middle + w.lower + w.upper) { XCTAssertEqual(a, b, accuracy: 1e-4) }
            XCTAssertEqual(o.lowSoonLogit, w.soon, accuracy: 1e-5)
            XCTAssertEqual(o.lowHourLogit, w.hour, accuracy: 1e-5)
            for (a, b) in zip(o.hidden, w.hidden) { XCTAssertEqual(a, b, accuracy: 1e-6) }
        }
    }

    func testLearningMatches() throws {
        let g = try golden()
        let readings = g.values.enumerated().map { GlucoseReading(date: Date(timeIntervalSince1970: g.start + Double($0.offset) * 300), mgdl: $0.element, rate: nil) }
        let doses = g.doses.map { Dose(date: Date(timeIntervalSince1970: $0[0]), units: Int($0[1])) }
        let began = Date()
        let m = try XCTUnwrap(Trainer.train(readings: readings, doses: doses, caution: .balanced, now: readings.last!.date, calendar: utc))
        let took = Date().timeIntervalSince(began)
        print("learned from \(Int(m.days)) days in \(String(format: "%.1f", took)) s")
        XCTAssertEqual(m.threshold, g.threshold, accuracy: 1e-9)
        XCTAssertEqual(m.report.lows, g.report.lows)
        XCTAssertEqual(m.report.warned, g.report.warned)
        XCTAssertEqual(m.report.medianLead, g.report.lead)
        XCTAssertEqual(m.report.extraPerDay, g.report.extra, accuracy: 1e-6)
        XCTAssertEqual(m.report.missBefore, g.report.before, accuracy: 1e-3)
        XCTAssertEqual(m.report.missAfter, g.report.after, accuracy: 1e-3)

        let run = Run.split(readings)[0]
        for c in g.checks {
            let date = run.dates[c.index]
            let f = Forecast.make(window: run.window(endingAt: c.index)!, date: date, doses: doses.filter { $0.date <= date }, model: m, calendar: utc)
            XCTAssertEqual(f.lowHour, c.hour, accuracy: 1e-4)
            XCTAssertEqual(f.lowSoon, c.soon, accuracy: 1e-4)
            XCTAssertEqual(f.middle[5], c.middle30, accuracy: 0.01)
            XCTAssertEqual(f.lower[11], min(max(c.lower60, 39), f.middle[11]), accuracy: 0.01)
            XCTAssertEqual(f.upper[11], c.upper60, accuracy: 0.01)
        }
    }

    func testTooLittleHistoryTeachesNothing() {
        let r = (0..<400).map { GlucoseReading(date: Date(timeIntervalSince1970: 1_800_000_000 + Double($0) * 300), mgdl: 120, rate: nil) }
        XCTAssertNil(Trainer.train(readings: r, doses: [], caution: .balanced, now: r.last!.date))
    }

    func testForecastStaysOrderedAndInRange() {
        for w in [[45, 60, 80, 100, 120, 140, 160, 180, 200, 220, 240, 260, 280], [398, 380, 360, 340, 320, 300, 280, 260, 240, 220, 200, 180, 160], Array(repeating: 39.0, count: 13), Array(repeating: 401.0, count: 13)] {
            let f = Forecast.make(window: w, date: Date(), doses: [], model: nil)
            for k in 0..<12 {
                XCTAssertTrue(39...401 ~= f.lower[k] && f.lower[k] <= f.middle[k] && f.middle[k] <= f.upper[k] && f.upper[k] <= 401)
            }
            XCTAssertTrue((0...1).contains(f.lowHour) && (0...1).contains(f.lowSoon))
        }
    }

    /// One missing reading is bridged; a long gap starts over, and nothing is read across it.
    func testGaps() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func r(_ minute: Double, _ v: Int) -> GlucoseReading { .init(date: t.addingTimeInterval(minute * 60), mgdl: v, rate: nil) }
        let runs = Run.split([r(0, 100), r(5, 104), r(15, 112), r(20, 116), r(60, 150), r(65, 155), r(66, 156)])
        XCTAssertEqual(runs.map(\.values), [[100, 104, 108, 112, 116], [150, 155]])
        XCTAssertNil(runs[0].window(endingAt: 4))
        XCTAssertEqual(runs[0].paddedWindow(), [116, 112, 108, 104] + Array(repeating: 100, count: 9))
        XCTAssertNil(runs[1].paddedWindow())
    }
}
