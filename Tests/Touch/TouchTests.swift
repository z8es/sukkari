import XCTest

/// Turns the wheel and presses the buttons of the first screen, with invented readings, and photographs each step.
final class TouchTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
    }

    private func shoot(_ name: String) {
        let folder = URL(fileURLWithPath: "/tmp/sukkari-shots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("t-\(name).png"))
    }

    private var wheel: XCUIElement { app.descendants(matching: .any)["عدد الوحدات"].firstMatch }
    private var units: Int { Int(wheel.value as? String ?? "") ?? -1 }
    private func button(_ start: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }
    /// iOS puts invisible direction marks around a number inside an Arabic label, so these are found by their end.
    private func range(_ hours: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "آخر", hours)).firstMatch }
    private func text(_ start: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }

    /// The wheel stands in a screen that scrolls: a finger on it must turn it and leave the screen where it is.
    func testTheWheelTurnsAndTheScreenStays() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        shoot("1-now")
        let before = units, top = wheel.frame.minY
        let middle = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -96)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        shoot("2-wheel")
        XCTAssertEqual(units, before + 3, "96 points are three units")
        XCTAssertEqual(wheel.frame.minY, top, accuracy: 1, "the screen scrolled instead")
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 64)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        XCTAssertEqual(units, before + 1)
        XCTAssertEqual(wheel.frame.minY, top, accuracy: 1)
    }

    /// A held finger reads the chart and leaves the page where it is; a swipe that begins on the chart moves the page.
    func testTheChartUnderAFinger() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "منحنى السكر")).firstMatch
        XCTAssertTrue(chart.exists)
        let top = wheel.frame.minY, from = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        from.press(forDuration: 0.6, thenDragTo: from.withOffset(CGVector(dx: 90, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertEqual(wheel.frame.minY, top, accuracy: 1)
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -160)))
        sleep(2)
        XCTAssertLessThan(wheel.frame.minY, top - 60, "a swipe on the chart moves the page")
    }

    func testLoggingFiveMinutesAgoThenDeleting() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        button("قبل 5 د").tap()
        button("سجّل ").tap()
        XCTAssertTrue(text("سُجّلت").waitForExistence(timeout: 20))
        shoot("3-logged")
        button("احذفها").tap()
        XCTAssertTrue(button("سجّل ").waitForExistence(timeout: 20))
        button("وقت أدق").tap()
        XCTAssertTrue(button("اعتمد الوقت").waitForExistence(timeout: 20))
        button("قبل 3 دقائق").tap()
        button("دقيقة قبل").tap()
        sleep(1)
        shoot("4-time")
        button("اعتمد الوقت").tap()
        sleep(2)
        shoot("5-exact")
        XCTAssertFalse(button("وقت أدق").exists, "the chosen time takes its place")
    }

    func testChartRangeAndDoses() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        for (hours, name) in [("6 ساعات", "6-six"), ("12 ساعة", "7-twelve"), ("24 ساعة", "8-day")] {
            range(hours).tap()
            sleep(2)
            shoot(name)
        }
        range("3 ساعات").tap()
        app.swipeUp(velocity: .slow)
        sleep(2)
        shoot("9-balance")
        let quarter = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "90 يوماً")).firstMatch
        if quarter.exists { quarter.tap(); sleep(1); shoot("10-quarter") } else { XCTFail("no row for 90 days") }
        app.swipeUp()
        sleep(2)
        shoot("11-doses")
        let bins = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "احذف جرعة")), count = bins.count
        XCTAssertGreaterThan(count, 0)
        button("عدّل جرعة").tap()
        XCTAssertTrue(button("احفظ التعديل").waitForExistence(timeout: 20))
        sleep(1)
        shoot("12-editor")
        app.swipeDown(velocity: .fast)
        sleep(2)
        if bins.firstMatch.exists, bins.firstMatch.isHittable {
            bins.firstMatch.tap()
            sleep(1)
            shoot("13-asks")
            button("احذفها").tap()
            sleep(2)
            XCTAssertEqual(bins.count, count - 1)
            shoot("14-deleted")
        }
    }
}
