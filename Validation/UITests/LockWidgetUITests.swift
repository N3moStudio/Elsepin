import XCTest

final class LockWidgetUITests: XCTestCase {
    func testLockShortcutsAndLiveProgress() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "widget-settings"
        app.launch()
        defer { app.terminate() }
        let link = app.buttons["widgets.lockScreen"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(app.navigationBars["Lock Screen widgets"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Following route"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["42% complete"].firstMatch.exists)
        capture("lock-widget-01-moving", app)
        app.buttons["Paused"].tap()
        XCTAssertTrue(app.staticTexts["Route paused"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any)["42% complete"].firstMatch.exists)
        capture("lock-widget-02-paused", app)
        app.buttons["Stale"].tap()
        XCTAssertTrue(app.staticTexts["Status unverified"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["42% complete"].firstMatch.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("lock-widget-03-unverified", app)
    }

    private func capture(_ title: String, _ app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
