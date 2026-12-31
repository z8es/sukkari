import XCTest
@testable import Sukkari

final class ReadingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ minutesAgo: Double, _ value: Int) -> GlucoseReading {
        GlucoseReading(date: now.addingTimeInterval(-minutesAgo * 60), mgdl: value, rate: 0)
    }

    /// Packets recorded from real sensors, from G7SensorKit's own tests.
    func testRealSensorPackets() throws {
        let a = try XCTUnwrap(G7GlucoseMessage(data: XCTUnwrap(Data(hexadecimalString: "4e00a89c00008800000104008d0006038a000f"))))
        XCTAssertEqual(a.glucose, 141)
        XCTAssertEqual(a.trend, 0.3)
        XCTAssertEqual(a.glucoseTimestamp, 40100)
        XCTAssertTrue(a.hasReliableGlucose)

        let b = try XCTUnwrap(G7GlucoseMessage(data: XCTUnwrap(Data(hexadecimalString: "4e00c35501002601000106008a00060187000f"))))
        XCTAssertEqual(b.glucose, 138)

        let warmup = try XCTUnwrap(G7GlucoseMessage(data: XCTUnwrap(Data(hexadecimalString: "4e00f90100000400000105009100027effff02"))))
        XCTAssertFalse(warmup.hasReliableGlucose, "a warm-up value must never be shown")

        let expired = try XCTUnwrap(G7GlucoseMessage(data: XCTUnwrap(Data(hexadecimalString: "4e004d440e00d40b0001d46b650018036a000e"))))
        XCTAssertFalse(expired.hasReliableGlucose)
    }

    func testDisplayLimits() {
        XCTAssertEqual(reading(0, 39).display, "LOW")
        XCTAssertEqual(reading(0, 40).display, "40")
        XCTAssertEqual(reading(0, 400).display, "400")
        XCTAssertEqual(reading(0, 401).display, "HIGH")
    }

    func testTrendBands() {
        XCTAssertNil(Trend(rate: nil))
        let expected: [(Double, Trend)] = [(-3, .fallingFast), (-2, .falling), (-1, .fallingSlowly), (-0.9, .steady),
                                           (0.9, .steady), (1, .risingSlowly), (2, .rising), (3, .risingFast)]
        for (rate, trend) in expected { XCTAssertEqual(Trend(rate: rate), trend, "\(rate)") }
    }

    func testOldNumberIsNotLive() {
        XCTAssertTrue(ReadingLog.isLive(reading(10, 100).date, now: now))
        XCTAssertFalse(ReadingLog.isLive(reading(11, 100).date, now: now))
    }

    func testArabicCounting() {
        XCTAssertEqual([1, 2, 3, 10, 11, 40, 100, 102, 103].map { Say.units($0) },
                       ["وحدة", "وحدتين", "3 وحدات", "10 وحدات", "11 وحدة", "40 وحدة", "100 وحدة", "102 وحدة", "103 وحدات"])
        XCTAssertEqual(Say.units(2, subject: true), "وحدتان")
        XCTAssertEqual(Say.days(14), "14 يوماً")
        XCTAssertEqual(Say.duration(minutes: 165), "ساعتين و45 دقيقة")
        XCTAssertEqual(Say.duration(minutes: 180), "3 ساعات")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual([0.4, 12, 60, 82, 605].map { Say.agoShort(now.addingTimeInterval(-$0 * 60), now: now) }, ["الآن", "قبل 12 د", "قبل ساعة", "قبل ساعة و22 د", "قبل 10 ساعات و5 د"])
        XCTAssertEqual([0.02, 0.33, 0.5, 0.99].map(Say.percent), ["5%", "35%", "50%", "95%"])
    }

    /// The wheel must rest on a unit for most of the finger's travel and never settle between two.
    func testWheelRestsOnWholeUnits() {
        for k in 1...40 { XCTAssertEqual(DoseDial.detent(Double(k)), Double(k), accuracy: 1e-9) }
        XCTAssertLessThan(abs(DoseDial.detent(6.25) - 6), 0.08, "a quarter turn barely moves it")
        XCTAssertEqual(DoseDial.detent(6.499), 6.5, accuracy: 0.02)
        var last = 0.0
        for p in stride(from: 1.0, through: 40, by: 0.01) { let d = DoseDial.detent(p); XCTAssertGreaterThanOrEqual(d, last - 1e-9); last = d }
        // A finger that leaves while still creeping changes nothing; a flick goes on, and never by more than eight.
        XCTAssertEqual(DoseDial.coasting(from: -96, toward: -200, notch: 30), 0)
        XCTAssertEqual(DoseDial.coasting(from: -96, toward: -300, notch: 30), 2)
        XCTAssertEqual(DoseDial.coasting(from: 96, toward: 300, notch: 30), -2)
        XCTAssertEqual(DoseDial.coasting(from: -96, toward: -3000, notch: 30), 8)
    }
}
