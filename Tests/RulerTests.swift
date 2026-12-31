import XCTest
@testable import Sukkari

/// The ruler under the chart: every numbered line stands at the hour it names.
final class RulerTests: XCTestCase {
    private var riyadh: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }()
    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testNumbersStandAtTheirHours() {
        for now in ["2026-12-15T08:21:37Z", "2026-12-15T21:00:00Z", "2026-12-15T22:03:01Z"].map(date) {
            for span in ChartHours.allCases {
                let from = now.addingTimeInterval(-Double(span.rawValue) * 3600), to = now.addingTimeInterval(3900)
                let ticks = Tick.clock(from: from, to: to, span.ruler, calendar: riyadh), length = to.timeIntervalSince(from)
                XCTAssertEqual(ticks.map(\.at), ticks.map(\.at).sorted())
                XCTAssertTrue(ticks.allSatisfy { (0...1).contains($0.at) })
                for t in ticks {
                    let c = riyadh.dateComponents([.hour, .minute, .second], from: from.addingTimeInterval((t.at * length).rounded()))
                    XCTAssertEqual(c.second, 0)
                    if t.size == .long {
                        XCTAssertEqual(c.minute, 0)
                        XCTAssertEqual(t.label, Say.clock(minute: c.hour! * 60))
                        XCTAssertEqual(c.hour! % (span == .day ? 6 : span == .twelve ? 3 : span == .six ? 2 : 1), 0)
                    } else { XCTAssertNil(t.label) }
                }
                // Even steps, over midnight too.
                let gaps = zip(ticks, ticks.dropFirst()).map { ($1.at - $0.at) * length / 60 }
                XCTAssertTrue(gaps.allSatisfy { abs($0 - Double(span.ruler.short)) < 0.01 })
                XCTAssertTrue((3...5).contains(ticks.filter { $0.size == .long }.count), "few enough to read at a glance")
            }
        }
    }

    func testMinutesFromTheBeginning() {
        let t = Tick.minutes(240, .init(short: 30, long: 60)) { "\($0 / 60)" }
        XCTAssertEqual(t.count, 9)
        XCTAssertEqual(t.compactMap(\.label), ["0", "1", "2", "3", "4"])
        XCTAssertEqual(t.filter { $0.size == .short }.map { ($0.at * 240).rounded() }, [30, 90, 150, 210])
        XCTAssertEqual(t.last?.at, 1)
    }

    func testTheValueAtAnHour() throws {
        let t0 = date("2026-12-15T08:00:00Z")
        let r = [(-420.0, 100), (-120, 110), (180, 130), (1500, 90)].map { GlucoseReading(date: t0.addingTimeInterval($0.0), mgdl: $0.1, rate: nil) }
        XCTAssertEqual(try XCTUnwrap(r.value(at: t0)), 118, accuracy: 0.001, "two fifths of the way from 110 to 130")
        XCTAssertEqual(r.value(at: t0.addingTimeInterval(180)), 130)
        XCTAssertNil(r.value(at: t0.addingTimeInterval(600)), "a gap stays a gap")
        XCTAssertNil(r.value(at: t0.addingTimeInterval(-900)))
        XCTAssertNil(r.value(at: t0.addingTimeInterval(3600)))
        XCTAssertNil([GlucoseReading]().value(at: t0))
    }
}
