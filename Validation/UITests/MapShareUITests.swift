import XCTest

final class MapShareUITests: XCTestCase {
    func testReminderOpensBeforeWaitingGoogleDirections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--preview-route-reminder", "--pending-google-share", "--short-sample"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-reconnect"
        app.launch()
        defer { app.terminate() }
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let reminder = app.buttons["routeReminder.review"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 18))
        XCTAssertFalse(app.buttons["maps.review"].exists)
        app.navigationBars["Route reminder"].buttons["Close"].tap()
        let review = app.buttons["maps.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 12))
        review.tap()
        let build = app.buttons["maps.build"]
        XCTAssertTrue(build.waitForExistence(timeout: 10))
        XCTAssertTrue(build.isEnabled)
        XCTAssertFalse(reminder.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "share-04-google"
        attachment.lifetime = .keepAlways
        add(attachment)
        let discard = app.buttons["maps.discard"]
        if !discard.isHittable { app.swipeUp() }
        discard.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Map"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testSharedApplePinOpensForReviewWithoutMovement() {
        checkProvider(text: false)
    }

    func testSharedGoogleTextOpensForReviewWithoutMovement() {
        checkProvider(text: true)
    }

    private func checkProvider(text: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        if text { app.launchArguments.append("--shared-text") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "map-share"
        app.launch()
        defer { app.terminate() }
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        func capture(_ label: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = text ? "text-" + label : label
            shot.lifetime = .keepAlways
            add(shot)
        }
        let save = app.buttons["Save for review"]
        if !save.waitForExistence(timeout: 15) {
            capture("share-reader-failure")
            return XCTFail("Missing Save for review button. " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " "))
        }
        capture("share-00-source")
        save.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Saved for review"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        let review = app.buttons["maps.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 20))
        capture("share-01-receive")
        review.tap()
        let pin = app.buttons["maps.previewPin"]
        XCTAssertTrue(pin.waitForExistence(timeout: 10))
        if !pin.isHittable { app.swipeUp() }
        capture("share-02-review")
        pin.tap()
        XCTAssertTrue(app.buttons["simple.route"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("share-03-pin")
    }
}
