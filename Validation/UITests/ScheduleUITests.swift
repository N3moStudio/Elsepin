import XCTest

final class ScheduleUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 240
    }

    override func tearDownWithError() throws {
        if let app {
            capture("schedule-final")
            app.terminate()
        }
    }

    private func launch(preview: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--short-sample"]
        if preview { app.launchArguments.append("--preview-route-reminder") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-reconnect"
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        for title in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = springboard.alerts.buttons[title]
            if button.exists { button.tap() }
        }
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func tap(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCTAssertTrue(button.isEnabled)
        button.tap()
    }

    func testArriveByRestoresTimingAndKeepsManualStart() {
        launch()
        tap(app.tabBars.buttons["Library"])
        let options = app.buttons["Options for Test park loop"]
        tap(options)
        tap(app.buttons["Schedule reminder"])
        tap(app.buttons["routeReminder.preset.60"])
        let timing = app.segmentedControls["routeReminder.timing"]
        tap(timing.buttons["Arrive by"])
        let preparation = app.descendants(matching: .any)["routeReminder.preparation"].firstMatch
        let leave = app.descendants(matching: .any)["routeReminder.departure"].firstMatch
        let trigger = app.descendants(matching: .any)["routeReminder.trigger"].firstMatch
        XCTAssertTrue(preparation.waitForExistence(timeout: 10))
        XCTAssertTrue(leave.exists)
        XCTAssertTrue(trigger.exists)
        preparation.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(preparation.value as? String, "6 min")
        let departureLabel = leave.label
        let reminderLabel = trigger.label
        capture("schedule-arrival")
        let save = app.buttons["routeReminder.save"]
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        tap(options)
        tap(app.buttons["Edit reminder"])
        XCTAssertTrue(trigger.waitForExistence(timeout: 12))
        XCTAssertTrue(timing.buttons["Arrive by"].isSelected)
        XCTAssertEqual(preparation.value as? String, "6 min")
        XCTAssertEqual(leave.label, departureLabel)
        XCTAssertEqual(trigger.label, reminderLabel)
        capture("schedule-arrival-edit")
        tap(timing.buttons["Remind at"])
        tap(app.buttons["routeReminder.preset.15"])
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        tap(options)
        tap(app.buttons["Edit reminder"])
        tap(app.buttons["routeReminder.remove"])
        XCTAssertTrue(save.waitForNonExistence(timeout: 12))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testScheduleEditAndCancelReminder() {
        launch()
        tap(app.tabBars.buttons["Library"])
        let options = app.buttons["Options for Test park loop"]
        tap(options)
        tap(app.buttons["Schedule reminder"])
        let save = app.buttons["routeReminder.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        capture("schedule-01-time")
        tap(app.buttons["routeReminder.preset.60"])
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        capture("schedule-02-library")
        tap(options)
        tap(app.buttons["Edit reminder"])
        tap(app.buttons["routeReminder.preset.15"])
        capture("schedule-03-edit")
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        tap(options)
        tap(app.buttons["Edit reminder"])
        tap(app.buttons["routeReminder.remove"])
        XCTAssertTrue(save.waitForNonExistence(timeout: 12))
        tap(options)
        XCTAssertTrue(app.buttons["Schedule reminder"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    // Inject the tap into the same cold-launch queue used by the OS delegate.
    // Notification timing and physical device delivery need a separate check.
    func testReminderOffersReviewWithoutStarting() {
        launch(preview: true)
        let review = app.buttons["routeReminder.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 18))
        XCTAssertTrue(app.descendants(matching: .any)["routeReminder.doctor"].exists)
        capture("schedule-04-reminder")
        tap(review)
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("schedule-05-review")
    }
}
