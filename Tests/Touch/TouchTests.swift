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

    /// Three minutes ago is one touch.
    func testWhenItWasTaken() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        button("قبل 3 د").tap()
        sleep(1)
        shoot("4-ago")
        button("سجّل ").tap()
        XCTAssertTrue(text("سُجّلت").waitForExistence(timeout: 20))
        shoot("5-logged")
        button("احذفها").tap()
        XCTAssertTrue(button("تراجع").waitForExistence(timeout: 20))
        shoot("6-removed")
    }

    func testTheFourStretches() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        for (hours, name) in [("6 ساعات", "7-six"), ("12 ساعة", "8-twelve"), ("24 ساعة", "9-day")] {
            range(hours).tap()
            sleep(2)
            shoot(name)
        }
        range("3 ساعات").tap()
        app.swipeUp()
        sleep(2)
        shoot("10-below")
    }

    /// Touching a dose on the chart: one unit more, five minutes earlier, saved by touching elsewhere; then deleted, and brought back.
    func testTheBubbleOnADose() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        let doses = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "جرعة ")), first = doses.firstMatch, count = doses.count
        XCTAssertGreaterThan(count, 0)
        let was = first.label
        first.tap()
        XCTAssertTrue(button("وحدة أكثر").waitForExistence(timeout: 20))
        sleep(1)
        shoot("11-bubble")
        button("وحدة أكثر").tap()
        for _ in 0..<5 { button("قبلها بدقيقة").tap() }
        sleep(1)
        shoot("12-changed")
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        XCTAssertFalse(button("وحدة أكثر").exists)
        XCTAssertNotEqual(first.label, was)
        shoot("13-saved")
        first.tap()
        XCTAssertTrue(button("احذفها").waitForExistence(timeout: 20))
        button("احذفها").tap()
        XCTAssertTrue(button("تراجع").waitForExistence(timeout: 20))
        XCTAssertEqual(doses.count, count - 1)
        shoot("14-deleted")
        button("تراجع").tap()
        sleep(2)
        XCTAssertEqual(doses.count, count)
    }

    func testTheListOpensTheSameBubble() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        app.swipeUp()
        sleep(2)
        let lines = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "عدّل جرعة")), count = lines.count
        lines.firstMatch.tap()
        XCTAssertTrue(button("وحدة أقل").waitForExistence(timeout: 20))
        sleep(1)
        shoot("15-list")
        button("احذفها").tap()
        sleep(2)
        XCTAssertEqual(lines.count, count - 1)
    }

    /// The meal card: more carbohydrate gives more units, one press keeps both, and the wheel comes back.
    func testAMealFromItsPicture() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        button("صوّر وجبتك").tap()
        XCTAssertTrue(button("إغلاق").waitForExistence(timeout: 20))
        shoot("16-camera")
        button("إغلاق").tap()
        XCTAssertTrue(wheel.waitForExistence(timeout: 20))
        app.terminate()
        app.launchArguments = ["-demo", "-meal"]
        app.launch()
        XCTAssertTrue(button("كارب أكثر").waitForExistence(timeout: 240))
        sleep(1)
        shoot("17-meal")
        let before = button("سجّل ").label
        for _ in 0..<6 { button("كارب أكثر").tap() }
        sleep(1)
        shoot("18-more")
        XCTAssertNotEqual(button("سجّل ").label, before)
        button("سجّل ").tap()
        XCTAssertTrue(text("سُجّلت").waitForExistence(timeout: 20))
        shoot("19-kept")
    }

    /// A meal written in words without a key, an hour ago, then moved and deleted on the chart.
    func testAMealInWords() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        button("صوّر وجبتك").tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        sleep(2)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for b in ["Allow", "OK", "سماح"] where board.buttons[b].exists { board.buttons[b].tap() }
        field.tap()
        field.typeText("tuna\n")
        XCTAssertTrue(button("كارب أكثر").waitForExistence(timeout: 20))
        for _ in 0..<6 { button("كارب أكثر").tap() }
        for _ in 0..<5 { button("قبلها بخمس دقائق").tap() }
        sleep(1)
        shoot("20-words")
        button("احفظ الوجبة").exists ? button("احفظ الوجبة").tap() : button("سجّل ").tap()
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "وجبة ")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 20))
        sleep(1)
        shoot("21-on-chart")
        plate.tap()
        XCTAssertTrue(button("كارب أقل").waitForExistence(timeout: 20))
        for _ in 0..<5 { button("قبلها بدقيقة").tap() }
        sleep(1)
        shoot("22-meal-bubble")
        button("احذفها").tap()
        sleep(2)
        XCTAssertFalse(plate.exists)
    }

    /// Sugar with one press, and back again; near a low the button stands large.
    func testSugar() {
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        button("أخذت ").tap()
        XCTAssertTrue(button("تراجع").waitForExistence(timeout: 20))
        sleep(1)
        shoot("23-sugar")
        button("تراجع").tap()
        sleep(1)
        XCTAssertTrue(button("سجّل ").exists)
        app.terminate()
        app.launchArguments = ["-demo", "-falling"]
        app.launch()
        XCTAssertTrue(wheel.waitForExistence(timeout: 240))
        sleep(2)
        shoot("24-low")
    }

    /// A meal eaten before comes back with one press and no waiting.
    func testAMealAgain() {
        app.terminate()
        app.launchArguments = ["-demo", "-camera", "-habits"]
        app.launch()
        let again = button("كرّر ")
        XCTAssertTrue(again.waitForExistence(timeout: 240))
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for b in ["Allow", "OK", "سماح"] where board.buttons[b].exists { board.buttons[b].tap() }
        again.tap()
        XCTAssertTrue(button("كارب أكثر").waitForExistence(timeout: 20))
        sleep(1)
        shoot("25-again")
        XCTAssertTrue(button("سجّل ").exists || button("احفظ الوجبة").exists)
    }

    /// One low called pressure, and the word taken back.
    func testSortingALow() {
        app.terminate()
        app.launchArguments = ["-demo", "-insights", "-scroll", "9"]
        app.launch()
        let first = button("ضغط على الحساس")
        XCTAssertTrue(first.waitForExistence(timeout: 240))
        sleep(6)
        shoot("26-lows")
        let name = button("ضغط على الحساس").label
        first.tap()
        XCTAssertTrue(text("مع الضغط على الحساس").waitForExistence(timeout: 30), "the two shares appear")
        sleep(1)
        shoot("27-sorted")
        XCTAssertNotEqual(button("ضغط على الحساس").label, name, "the next one to sort moves up")
    }

    /// Writing to Claude again and again, with long answers, the keyboard and wishes coming and going: the screen must keep up.
    func testWritingToClaude() {
        app.terminate()
        app.launchArguments = ["-demo", "-talk"]
        app.launch()
        let field = app.descendants(matching: .any)["ask"].firstMatch, send = app.buttons["إرسال"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 240))
        shoot("28-opened")
        for n in 1...8 {
            let words = n % 2 == 0 ? "طيب شكرا \(n)" : "أكلت قبل نصف ساعة صحن رز مع دجاج وسلطة وكوب عصير برتقال صغير \(n)"
            field.tap()
            if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { print("TouchTests message \(n) passed over: a second tap for the keyboard"); field.tap(); sleep(1) }
            field.typeText(words)
            if n <= 2 { shoot("28-typed-\(n)") }
            let from = Date()
            send.tap()
            XCTAssertTrue(text(words).waitForExistence(timeout: 15), "message \(n) is shown")
            XCTAssertTrue(button("نفّذ").waitForExistence(timeout: 20), "the answer to \(n) came with its wish")
            print("TouchTests message \(n) passed in \(Date().timeIntervalSince(from)) s")
            if n <= 2 || n == 8 { shoot("29-answered-\(n)") }
            button("لا").exists ? button("لا").tap() : ()
            XCTAssertTrue(send.isHittable)
        }
    }

    /// The same with everything at once: an answer landing while he types, wishes left standing, the page scrolled away, the app left and opened again.
    func testWritingWhileThingsHappen() {
        app.terminate()
        app.launchArguments = ["-demo", "-talk"]
        app.launch()
        let field = app.descendants(matching: .any)["ask"].firstMatch, send = app.buttons["إرسال"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 240))
        for n in 1...6 {
            field.tap()
            field.typeText("أكلت قبل نصف ساعة صحن رز مع دجاج وسلطة \(n)")
            send.tap()
            field.tap()
            field.typeText("لا العصير كان كبير \(n)")
            if n == 2 || n == 3 { app.swipeDown(velocity: .fast); app.swipeUp(velocity: .slow); field.tap() }
            if n % 2 == 0 {
                XCUIDevice.shared.press(.home)
                sleep(2)
                app.activate()
                XCTAssertTrue(field.waitForExistence(timeout: 20))
            }
            if n == 4 { shoot("30-left-and-back") }
            let from = Date()
            send.tap()
            XCTAssertTrue(text("لا العصير كان كبير \(n)").waitForExistence(timeout: 15), "message \(n) is shown")
            print("TouchTests busy \(n) passed in \(Date().timeIntervalSince(from)) s")
        }
        sleep(3)
        shoot("31-busy")
        XCTAssertTrue(send.exists)
    }
}
