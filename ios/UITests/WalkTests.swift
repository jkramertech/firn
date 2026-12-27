// Walks through the app with made-up ski days and keeps a screenshot of every screen in ios/build/shots.
import XCTest

final class WalkTests: XCTestCase {
    private static let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private var app: XCUIApplication!
    private var look = ""

    override func setUp() { continueAfterFailure = false }

    private func launch(_ language: String, live: Bool = false) {
        look = language
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_CH" : "en_GB"]
        app.launchEnvironment["FIRN_IMPORT"] = Self.ios.appending(path: "UITests/demo").path
        if live { app.launchEnvironment["FIRN_LIVE"] = "1" }
        app.launch()
    }

    private func shot(_ name: String) {
        let folder = Self.ios.appending(path: "build/shots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: folder.appending(path: "\(look)-\(name).png"))
    }

    private func tab(_ i: Int) { app.tabBars.buttons.element(boundBy: i).tap(); sleep(1) }

    func testDays() {
        launch("en")
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 30))
        sleep(12)
        shot("01-start")
        tab(1); shot("02-days")
        app.scrollViews.buttons.firstMatch.tap()
        XCTAssert(app.buttons["day.menu"].waitForExistence(timeout: 10))
        sleep(2); shot("03-day")
        app.descendants(matching: .any)["day.map"].tap(); sleep(8); shot("03b-full-map")
        app.buttons["map.next"].tap(); sleep(3); shot("03c-first-run")
        app.buttons["map.previous"].tap(); sleep(1)
        let layers = app.buttons["map.layers"]
        layers.tap(); sleep(1); shot("03d-layers")
        app.descendants(matching: .any)["My lifts"].firstMatch.tap(); sleep(2); shot("03e-descents")
        layers.tap()
        app.descendants(matching: .any)["Pistes and lifts"].firstMatch.tap(); sleep(3); shot("03f-pistes")
        layers.tap()
        app.descendants(matching: .any)["Pistes and lifts"].firstMatch.tap()
        layers.tap()
        app.descendants(matching: .any)["Satellite"].firstMatch.tap(); sleep(5); shot("03g-satellite")
        layers.tap()
        app.descendants(matching: .any)["Satellite"].firstMatch.tap()
        app.buttons["map.close"].tap(); sleep(1)
        for i in 4...8 { app.swipeUp(velocity: 900); sleep(i == 4 ? 6 : 1); shot("0\(i)-day") }
        let run = app.buttons.matching(identifier: "segment.run").allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(run); run?.tap()
        sleep(6); shot("09-run"); app.swipeUp(); sleep(1); shot("10-run")
    }

    func testStatsAndSettings() {
        launch("de")
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 30))
        sleep(12)
        shot("01-start")
        tab(2); shot("11-stats")
        for i in 12...14 { app.swipeUp(velocity: 900); sleep(1); shot("\(i)-stats") }
        tab(3); sleep(10); shot("15-map")
        tab(4); shot("16-settings"); app.swipeUp(); sleep(1); shot("17-settings")
        tab(1)
        app.scrollViews.buttons.firstMatch.tap()
        app.descendants(matching: .any)["day.map"].tap(); sleep(5); shot("18-day-map")
        app.buttons["map.next"].tap(); sleep(3); shot("19-run-map")
    }

    func testReplay() {
        launch("en")
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 30))
        sleep(12)
        tab(1)
        app.scrollViews.buttons.firstMatch.tap()
        let b = app.buttons["day.replay"]
        XCTAssert(b.waitForExistence(timeout: 10))
        app.swipeUp()
        b.tap(); sleep(14); shot("20-replay")
    }

    func testRecording() {
        launch("de", live: true)
        XCTAssert(app.descendants(matching: .any)["stop"].waitForExistence(timeout: 60))
        sleep(3); shot("21-live")
        for (i, n) in ["22-live-stats", "23-live-runs", "24-live-map"].enumerated() { app.buttons["page.\(i + 1)"].tap(); sleep(i == 2 ? 9 : 2); shot(n) }
        app.buttons["page.0"].tap(); sleep(1)
        XCTAssert(app.descendants(matching: .any)["stop"].isHittable, "No way back from the map")
    }

    /// The real recorder: permission, simulated movement, hold to stop.
    func testRecordForReal() {
        app = XCUIApplication(); look = "en"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        let start = app.buttons["start"]
        XCTAssert(start.waitForExistence(timeout: 30))
        shot("30-first-start")
        start.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let allow = system.buttons["Allow While Using App"], ok = system.buttons["Allow"]
            if allow.waitForExistence(timeout: 6) { allow.tap() } else if ok.exists { ok.tap() }
        }
        let stop = app.descendants(matching: .any)["stop"]
        XCTAssert(stop.waitForExistence(timeout: 10))
        // The simulator drives along a line (see the workflow), so a speed has to show up.
        let speed = app.staticTexts["speed"], moving = expectation(for: NSPredicate(format: "label != '0'"), evaluatedWith: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 40), .completed, "No speed while moving")
        shot("31-recording")
        XCUIDevice.shared.press(.home); sleep(15)
        // Killed by iOS or by hand: the recording has to come back by itself.
        app.terminate(); app.launch()
        XCTAssert(stop.waitForExistence(timeout: 20), "The recording did not survive a restart")
        sleep(5); shot("32-resumed")
        stop.press(forDuration: 2)
        XCTAssert(app.alerts.firstMatch.waitForExistence(timeout: 10) || app.buttons["day.menu"].exists || app.tabBars.buttons.element(boundBy: 1).isSelected)
        shot("33-stopped")
        if app.alerts.firstMatch.exists { app.alerts.buttons.element(boundBy: 0).tap() }
        sleep(2); shot("34-after")
        XCTAssertFalse(stop.exists)
    }
}
