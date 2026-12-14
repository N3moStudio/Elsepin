import XCTest

final class DriveModeUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openDrive() {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi", "--tour-simple", "--drive-limit-fixture"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-pace-steady"
        app.launch()
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            if spring.buttons[title].exists { spring.buttons[title].tap() }
        }
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Library"].tap()
        let drive = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test straight drive'")).firstMatch
        XCTAssertTrue(drive.waitForExistence(timeout: 10))
        drive.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
    }

    private func chooseHeavyTraffic() -> XCUIElement {
        let control = app.descendants(matching: .any)["route.simulatedTraffic"].firstMatch
        for _ in 0..<6 {
            if control.exists && control.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(control.isHittable)
        control.tap()
        let heavy = app.buttons["Heavy"].firstMatch
        XCTAssertTrue(heavy.waitForExistence(timeout: 5))
        capture("traffic-01-choices")
        heavy.tap()
        XCTAssertTrue(app.staticTexts["Speed varies. No simulated stops on this drive."].waitForExistence(timeout: 6))
        capture("traffic-02-selected")
        XCTAssertFalse(app.buttons["session.stop"].exists)
        return control
    }

    func testSimulatedTrafficBeforeStarting() {
        openDrive()
        defer { app.terminate() }
        let control = chooseHeavyTraffic()
        control.tap()
        let off = app.buttons["Off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        off.tap()
        XCTAssertTrue(app.staticTexts["Speed varies. No simulated stops on this drive."].waitForNonExistence(timeout: 5))
    }

    func testTurnOffTrafficDuringDrive() {
        openDrive()
        defer { app.terminate() }
        _ = chooseHeavyTraffic()
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let speed = app.buttons["route.gapSpeed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 15))
        speed.tap()
        let off = app.buttons["Turn off simulated traffic"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 8))
        if !off.isHittable { app.swipeUp() }
        capture("traffic-03-active")
        off.tap()
        XCTAssertTrue(off.waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].exists)
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        speed.tap()
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].waitForExistence(timeout: 6))
        XCTAssertFalse(off.exists)
        capture("traffic-04-disabled")
    }

    func testManualSpeedAndReturnToLimits() {
        openDrive()
        defer { app.terminate() }
        let road = app.buttons["route.roadLimits"]
        for _ in 0..<7 {
            if road.exists, road.isHittable, road.frame.maxY < app.buttons["Show route"].frame.minY { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.77))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.35)))
        }
        XCTAssertTrue(road.isHittable)
        road.tap()
        let useMap = app.buttons["roadLimits.useSaved"]
        XCTAssertTrue(useMap.waitForExistence(timeout: 6))
        useMap.tap()
        let manual = app.buttons["Manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 8))
        let target = app.staticTexts["movement.targetSpeed"]
        let planned = target.label
        capture("speed-mode-01-road-limits")
        manual.tap()
        app.buttons["Increase speed"].tap()
        let edited = target.label
        XCTAssertNotEqual(edited, planned)
        capture("speed-mode-02-manual")
        app.navigationBars["Road limits"].buttons.firstMatch.tap()
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let status = app.buttons["route.gapSpeed"]
        XCTAssertTrue(status.waitForExistence(timeout: 14))
        XCTAssertTrue(status.label.contains("Manual") && status.label.contains(edited), status.label)
        capture("speed-mode-03-moving")
        status.tap()
        XCTAssertTrue(manual.waitForExistence(timeout: 6))
        app.buttons["Increase speed"].tap()
        let live = target.label
        XCTAssertNotEqual(edited, live)
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 6))
        XCTAssertTrue(status.label.contains(live), status.label)
        status.tap()
        let limits = app.buttons["Road limits"]
        XCTAssertTrue(limits.waitForExistence(timeout: 6))
        limits.tap()
        XCTAssertEqual(target.label, planned)
        capture("speed-mode-04-restored")
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 6))
        XCTAssertTrue(status.label.contains("Road limit"), status.label)
        capture("speed-mode-05-mapped")
    }
}
