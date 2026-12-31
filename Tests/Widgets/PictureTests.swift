import SwiftUI
import UIKit
import WidgetKit
import XCTest

/// Draws every widget at its real size, as a check that each state lays out, and lays them out on sheets to look at.
final class PictureTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/tmp/sukkari-shots")

    private enum Place { case paper, standby, tinted, lock }

    private struct Size {
        var small, medium, large, page: CGSize
        static let wide = Size(small: .init(width: 170, height: 170), medium: .init(width: 364, height: 170), large: .init(width: 364, height: 382), page: .init(width: 364, height: 594))
        static let narrow = Size(small: .init(width: 155, height: 155), medium: .init(width: 329, height: 155), large: .init(width: 329, height: 345), page: .init(width: 329, height: 535))
    }

    // MARK: States

    private let now = Date()
    private func moment(units: Int = 6, saved: Dose? = nil, almanac: Almanac = .sample, _ change: (inout Snapshot) -> Void = { _ in }) -> Moment {
        var s = Snapshot.sample
        change(&s)
        return Moment(date: now, snapshot: s, almanac: almanac, units: units, saved: saved)
    }

    private var calm: Moment { moment() }
    private var falling: Moment {
        moment(units: 1) { s in
            s.mgdl = 92; s.rate = -2.1; s.lowHour = 0.62; s.lowAhead = true; s.usualUnits = 1
            let v = [168, 171, 170, 166, 161, 157, 152, 148, 141, 136, 130, 121, 114, 103, 92]
            s.history = []
            s.ahead = []
            for (i, value) in v.enumerated() { s.history.append(.init(t: now.addingTimeInterval(TimeInterval(i - 14) * 300 - 60), v: value)) }
            for i in 1...12 { s.ahead.append(.init(t: now.addingTimeInterval(TimeInterval(i) * 300 - 60), mid: max(58, 92 - i * 5), low: max(44, 92 - i * 8), high: 92 + i * 2)) }
        }
    }
    private var ageing: Moment { moment { $0.date = now.addingTimeInterval(-16 * 60) } }
    private var gone: Moment { moment { $0.date = now.addingTimeInterval(-46 * 60) } }
    private var empty: Moment { Moment(date: now, snapshot: .empty, almanac: .empty) }
    private var logged: Moment {
        let dose = Dose(date: now, units: 7, source: .widget)
        return moment(units: 7, saved: dose) { $0.doses.append(dose) }
    }
    private var twoDoses: Moment { moment { $0.doses.append(Dose(date: now.addingTimeInterval(-20 * 60), units: 3)) } }
    private var noDose: Moment { moment { $0.doses = [Dose(date: now.addingTimeInterval(-5 * 3600), units: 8)] } }
    private var newSensor: Moment { moment { $0.sensorEnd = now.addingTimeInterval(7 * 3600); $0.sensorStart = now.addingTimeInterval(-9.7 * 86400) } }
    /// Half past eleven at night, and half past nine in the morning, whatever the clock says now.
    private func at(_ hour: Double, _ change: (inout Snapshot) -> Void = { _ in }) -> Moment {
        let t = Calendar.current.startOfDay(for: now).addingTimeInterval(hour * 3600)
        var m = moment { s in s.date = t.addingTimeInterval(-60); change(&s) }
        m.date = t
        return m
    }
    private var bedtime: Moment { at(23.5) { $0.nightRisk = 0.55 } }
    private var morning: Moment { at(9.5) }
    private var early: Moment {
        var a = Almanac.empty
        a.a1c = .init(value: 6.1, before: nil, days: 5, isReady: false)
        return moment(almanac: a)
    }

    // MARK: Drawing

    @MainActor private func picture<V: View>(_ size: CGSize, _ view: V) throws -> UIImage { try picture(size, .paper, view) }

    @MainActor private func picture<V: View>(_ size: CGSize, _ place: Place, _ view: V) throws -> UIImage {
        let isLock = place == .lock, back: Color = place == .paper ? Theme.paper : place == .standby ? .black : Color(red: 0.36, green: 0.44, blue: 0.47)
        let look: Look = place == .paper ? .paper : place == .standby ? .night : .glass
        let host = UIHostingController(rootView: view.padding(isLock ? 0 : 16).frame(width: size.width, height: size.height).background(back)
            .environment(\.forcedLook, look).environment(\.colorScheme, place == .paper ? .light : .dark).foregroundStyle(look.ink).arabic())
        host.safeAreaRegions = []
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        let image = UIGraphicsImageRenderer(size: size).image { _ in host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true) }
        window.isHidden = true
        XCTAssertGreaterThan(image.size.width, 0)
        return image
    }

    private func sheet(_ name: String, columns: Int, _ images: [UIImage], corner: CGFloat = 22) throws {
        let gap: CGFloat = 14, cell = images.reduce(CGSize.zero) { CGSize(width: max($0.width, $1.size.width), height: max($0.height, $1.size.height)) }
        let rows = (images.count + columns - 1) / columns
        let size = CGSize(width: CGFloat(columns) * (cell.width + gap) + gap, height: CGFloat(rows) * (cell.height + gap) + gap)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor(red: 0.86, green: 0.84, blue: 0.79, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            for (i, picture) in images.enumerated() {
                let r = CGRect(origin: CGPoint(x: gap + CGFloat(i % columns) * (cell.width + gap), y: gap + CGFloat(i / columns) * (cell.height + gap)), size: picture.size)
                c.cgContext.saveGState()
                UIBezierPath(roundedRect: r, cornerRadius: corner).addClip()
                picture.draw(in: r)
                c.cgContext.restoreGState()
            }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("w-\(name).png"))
    }

    @MainActor private func smalls(_ size: CGSize, _ place: Place) throws -> [UIImage] {
        [try picture(size, place, GlanceFace(moment: calm, family: .systemSmall)), try picture(size, place, GlanceFace(moment: falling, family: .systemSmall)),
         try picture(size, place, CountdownFace(moment: calm, family: .systemSmall)), try picture(size, place, HourFace(moment: falling, family: .systemSmall)),
         try picture(size, place, TodayFace(moment: calm, family: .systemSmall)), try picture(size, place, NightFace(moment: bedtime, family: .systemSmall)),
         try picture(size, place, A1cFace(moment: calm, family: .systemSmall)), try picture(size, place, SensorFace(moment: calm, family: .systemSmall))]
    }

    @MainActor func testSmall() throws {
        let s = Size.wide.small
        try sheet("small", columns: 4, try smalls(s, .paper) + [
            try picture(s, DoseFace(moment: calm, small: true)), try picture(s, DoseFace(moment: logged, small: true)), try picture(s, HourFace(moment: calm, family: .systemSmall)), try picture(s, NightFace(moment: morning, family: .systemSmall)),
            try picture(s, GlanceFace(moment: ageing, family: .systemSmall)), try picture(s, GlanceFace(moment: gone, family: .systemSmall)), try picture(s, GlanceFace(moment: empty, family: .systemSmall)), try picture(s, HourFace(moment: ageing, family: .systemSmall)),
            try picture(s, CountdownFace(moment: twoDoses, family: .systemSmall)), try picture(s, CountdownFace(moment: noDose, family: .systemSmall)), try picture(s, SensorFace(moment: newSensor, family: .systemSmall)), try picture(s, SensorFace(moment: empty, family: .systemSmall)),
            try picture(s, TodayFace(moment: empty, family: .systemSmall)), try picture(s, NightFace(moment: empty, family: .systemSmall)), try picture(s, A1cFace(moment: early, family: .systemSmall)), try picture(s, DoseFace(moment: ageing, small: true))])
    }

    @MainActor func testMedium() throws {
        let s = Size.wide.medium
        try sheet("medium", columns: 2, [
            try picture(s, PadFace(moment: calm)), try picture(s, PadFace(moment: falling)), try picture(s, PadFace(moment: logged)), try picture(s, PadFace(moment: ageing)),
            try picture(s, DoseFace(moment: calm, small: false)), try picture(s, DoseFace(moment: logged, small: false)), try picture(s, ProfileFace(moment: calm, large: false)), try picture(s, ProfileFace(moment: ageing, large: false)),
            try picture(s, HourFace(moment: calm, family: .systemMedium)), try picture(s, HourFace(moment: falling, family: .systemMedium)), try picture(s, TodayFace(moment: calm, family: .systemMedium)), try picture(s, WeekFace(moment: calm, large: false)),
            try picture(s, TypicalFace(moment: calm, large: false)), try picture(s, NightFace(moment: morning, family: .systemMedium)), try picture(s, A1cFace(moment: calm, family: .systemMedium)), try picture(s, NightFace(moment: bedtime, family: .systemMedium)),
            try picture(s, WeekFace(moment: empty, large: false)), try picture(s, TypicalFace(moment: empty, large: false)), try picture(s, A1cFace(moment: early, family: .systemMedium)), try picture(s, HourFace(moment: gone, family: .systemMedium))])
    }

    @MainActor func testLarge() throws {
        let s = Size.wide.large
        try sheet("large", columns: 3, [
            try picture(s, BoardFace(moment: calm, isPage: false)), try picture(s, BoardFace(moment: falling, isPage: false)), try picture(s, BoardFace(moment: logged, isPage: false)),
            try picture(s, WeekFace(moment: calm, large: true)), try picture(s, TypicalFace(moment: calm, large: true)), try picture(s, ProfileFace(moment: calm, large: true))])
        try sheet("page", columns: 3, [
            try picture(Size.wide.page, BoardFace(moment: calm, isPage: true)), try picture(Size.wide.page, BoardFace(moment: logged, isPage: true)), try picture(Size.narrow.page, BoardFace(moment: falling, isPage: true))])
    }

    /// The smallest phone that runs the app.
    @MainActor func testNarrowPhone() throws {
        let n = Size.narrow
        try sheet("narrow-small", columns: 4, try smalls(n.small, .paper) + [try picture(n.small, DoseFace(moment: calm, small: true)), try picture(n.small, NightFace(moment: morning, family: .systemSmall))], corner: 20)
        try sheet("narrow-medium", columns: 2, [
            try picture(n.medium, PadFace(moment: calm)), try picture(n.medium, HourFace(moment: falling, family: .systemMedium)), try picture(n.medium, TodayFace(moment: calm, family: .systemMedium)), try picture(n.medium, WeekFace(moment: calm, large: false)),
            try picture(n.medium, TypicalFace(moment: calm, large: false)), try picture(n.medium, NightFace(moment: morning, family: .systemMedium)), try picture(n.medium, A1cFace(moment: calm, family: .systemMedium)), try picture(n.medium, DoseFace(moment: calm, small: false))], corner: 20)
        try sheet("narrow-large", columns: 3, [try picture(n.large, BoardFace(moment: calm, isPage: false)), try picture(n.large, WeekFace(moment: calm, large: true)), try picture(n.large, TypicalFace(moment: calm, large: true))], corner: 20)
    }

    /// StandBy takes the paper away and leaves black; a tinted or clear Home Screen paints everything in one tone.
    @MainActor func testOtherPlaces() throws {
        try sheet("standby", columns: 4, try smalls(Size.wide.small, .standby))
        let m = Size.wide.medium
        try sheet("tinted", columns: 4, try smalls(Size.wide.small, .tinted))
        try sheet("tinted-medium", columns: 2, [
            try picture(m, .tinted, PadFace(moment: calm)), try picture(m, .tinted, DoseFace(moment: calm, small: false)), try picture(m, .tinted, WeekFace(moment: calm, large: false)),
            try picture(m, .tinted, TypicalFace(moment: calm, large: false)), try picture(m, .tinted, ProfileFace(moment: calm, large: false)), try picture(m, .tinted, NightFace(moment: morning, family: .systemMedium))])
    }

    @MainActor func testLockScreen() throws {
        let c = CGSize(width: 72, height: 72), r = CGSize(width: 172, height: 76), f = WidgetFamily.accessoryCircular, w = WidgetFamily.accessoryRectangular
        try sheet("lock-circles", columns: 6, [
            try picture(c, .lock, GlanceFace(moment: calm, family: f)), try picture(c, .lock, GlanceFace(moment: ageing, family: f)), try picture(c, .lock, CountdownFace(moment: calm, family: f)), try picture(c, .lock, CountdownFace(moment: noDose, family: f)),
            try picture(c, .lock, HourFace(moment: falling, family: f)), try picture(c, .lock, HourFace(moment: gone, family: f)), try picture(c, .lock, TodayFace(moment: calm, family: f)), try picture(c, .lock, A1cFace(moment: calm, family: f)),
            try picture(c, .lock, A1cFace(moment: early, family: f)), try picture(c, .lock, SensorFace(moment: calm, family: f)), try picture(c, .lock, SensorFace(moment: newSensor, family: f)), try picture(c, .lock, SensorFace(moment: empty, family: f))], corner: 38)
        try sheet("lock-lines", columns: 3, [
            try picture(r, .lock, GlanceFace(moment: calm, family: w)), try picture(r, .lock, GlanceFace(moment: falling, family: w)), try picture(r, .lock, GlanceFace(moment: ageing, family: w)), try picture(r, .lock, CountdownFace(moment: calm, family: w)),
            try picture(r, .lock, CountdownFace(moment: noDose, family: w)), try picture(r, .lock, HourFace(moment: calm, family: w)), try picture(r, .lock, HourFace(moment: gone, family: w)), try picture(r, .lock, TodayFace(moment: calm, family: w)),
            try picture(r, .lock, NightFace(moment: bedtime, family: w)), try picture(r, .lock, NightFace(moment: morning, family: w)), try picture(r, .lock, NightFace(moment: empty, family: w)), try picture(r, .lock, GlanceFace(moment: gone, family: w))], corner: 8)
    }

    @MainActor func testLockScreenCard() throws {
        let cards = try [("calm", calm), ("falling", falling), ("old", gone)].map { name, m in
            let s = m.snapshot, dose = name == "falling" ? nil : s.doses.last
            let state = LiveCard.ContentState(mgdl: s.mgdl ?? 0, rate: s.rate, date: s.date ?? Date(), inHalfHour: s.inHalfHour, lowHour: s.lowHour, lowAhead: s.lowAhead, units: dose?.units,
                                              doseStart: dose?.date, doseEnd: dose?.date.addingTimeInterval(180 * 60), history: s.history.map(\.v))
            return try picture(CGSize(width: 372, height: 150), LockCard(state: state, isOld: name == "old").padding(-16))
        }
        try sheet("card", columns: 1, cards)
    }

    /// The system refuses a card whose state is over 4 KB.
    func testCardStateIsSmall() throws {
        let state = LiveCard.ContentState(mgdl: 112, rate: -0.2, date: Date(), inHalfHour: 118, lowHour: 0.1, lowAhead: false, units: 6, doseStart: Date(), doseEnd: Date(), history: Array(repeating: 300, count: 24))
        XCTAssertLessThan(try JSONEncoder().encode(state).count, 1000)
    }

    /// Two lows on one day, half a turn apart: nothing may cross the middle of the ring.
    @MainActor func testTwoLowsStayOnTheRing() throws {
        var cells = Array(repeating: Character("3"), count: 96)
        cells[2] = "2"; cells[50] = "2"; cells[70] = "4"; cells[20] = "4"
        let day = DayStrip(start: Calendar.current.startOfDay(for: now), cells: String(cells), inRange: 96, mean: 120, lows: 2, lowest: 64)
        let image = try picture(CGSize(width: 180, height: 180), DayRing(strip: day, now: now, namesHours: false))
        func pixel(_ x: Double, _ y: Double) throws -> [UInt8] {
            let c = try XCTUnwrap(image.cgImage), k = Double(c.width) / 180
            var out = [UInt8](repeating: 0, count: 4)
            let one = try XCTUnwrap(CGContext(data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            one.draw(try XCTUnwrap(c.cropping(to: CGRect(x: x * k, y: y * k, width: 1, height: 1))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return out
        }
        let paper = try pixel(3, 3)
        for (x, y) in [(90.0, 90.0), (80, 90), (100, 90), (90, 60), (90, 120)] { XCTAssertEqual(try pixel(x, y), paper, "at \(x), \(y)") }
        try sheet("two-lows", columns: 1, [image])
    }

    // MARK: What a widget may say

    func testAnOldReadingLosesItsArrowThenItsNumber() {
        XCTAssertEqual(calm.age, .live)
        XCTAssertEqual(ageing.age, .ageing)
        XCTAssertEqual(gone.age, .gone)
        XCTAssertEqual(empty.age, .gone)
        XCTAssertFalse(ageing.isLive)
        XCTAssertEqual(falling.relevance?.score, 100)
    }

    /// Yesterday's day never passes for today's once midnight has gone.
    func testTodayEndsAtMidnight() {
        var m = calm
        XCTAssertNotNil(m.today)
        XCTAssertEqual(m.days(7).count, 7)
        m.date = Calendar.current.startOfDay(for: now).addingTimeInterval(86400 + 600)
        XCTAssertNil(m.today)
        XCTAssertEqual(m.days(7).count, 7)
    }
}
