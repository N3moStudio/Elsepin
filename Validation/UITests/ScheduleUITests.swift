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
        app.launchArguments = ["--elsepin-ui-test", "--short-sample", "--guided-capture"]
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
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        button.tap()
    }

    private func manage() {
        tap(app.buttons["Options for Test park loop"])
        tap(app.buttons["Manage reminders"])
        XCTAssertTrue(app.navigationBars["Manage reminders"].waitForExistence(timeout: 8))
    }

    private func addReminder() {
        tap(app.buttons["routeReminder.add"])
        XCTAssertTrue(app.navigationBars["New reminder"].waitForExistence(timeout: 8))
    }

    private func save() {
        let save = app.buttons["routeReminder.save"]
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.buttons["routeReminder.edit"].firstMatch.waitForExistence(timeout: 10))
    }

    private func deleteInEditor() {
        tap(app.buttons["routeReminder.remove"])
        tap(app.alerts.buttons["Delete reminder"])
        XCTAssertTrue(app.buttons["routeReminder.save"].waitForNonExistence(timeout: 12))
    }

    func testReminderIsActiveOrExplicitlySavedWithAlertsOff() {
        launch()
        tap(app.tabBars.buttons["Library"])
        manage()
        addReminder()
        tap(app.buttons["routeReminder.preset.60"])
        let paused = app.buttons["routeReminder.savePaused"]
        let submit = app.buttons["routeReminder.save"]
        if submit.isEnabled { tap(submit) }
        let edit = app.buttons["routeReminder.edit"].firstMatch
        let off = paused.waitForExistence(timeout: 10)
        if off {
            let settings = app.buttons["Open notification settings"]
            for button in [settings, paused] {
                XCTAssertTrue(button.exists && button.isEnabled && button.isHittable)
                XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            }
            XCTAssertFalse(settings.frame.intersects(paused.frame))
            capture("reminder-alert-blocked")
            paused.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.18)).tap()
        }
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        let toggle = app.switches["routeReminder.toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, off ? "0" : "1")
        print("REMINDER_STATUS " + (off ? "saved with alerts off" : "scheduled"))
        capture("reminder-list-after-save")
        tap(app.buttons["routeReminder.done"])
        manage()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, off ? "0" : "1")
        tap(edit)
        deleteInEditor()
    }

    func testArriveByRestoresTimingAndKeepsManualStart() {
        launch()
        tap(app.tabBars.buttons["Library"])
        manage()
        addReminder()
        tap(app.buttons["routeReminder.preset.60"])
        let timing = app.segmentedControls["routeReminder.timing"]
        tap(timing.buttons["Arrive by"])
        // Query the concrete controls. Walking every descendant of the date
        // picker repeatedly was particularly expensive after reopening it.
        let preparation = app.steppers["routeReminder.preparation"]
        let leave = app.staticTexts["routeReminder.departure"]
        let trigger = app.staticTexts["routeReminder.trigger"]
        XCTAssertTrue(preparation.waitForExistence(timeout: 10))
        XCTAssertTrue(leave.exists)
        XCTAssertTrue(trigger.exists)
        XCTAssertTrue(app.staticTexts["Trip time"].exists)
        preparation.buttons["routeReminder.preparation-Increment"].tap()
        XCTAssertEqual(preparation.value as? String, "6 min")
        let departureLabel = leave.label
        let reminderLabel = trigger.label
        XCTAssertFalse(departureLabel.isEmpty)
        XCTAssertFalse(reminderLabel.isEmpty)
        capture("schedule-arrival")
        save()
        let toggleLabel = app.switches["routeReminder.toggle"].firstMatch.label
        XCTAssertTrue(toggleLabel.contains("Arrive by"))
        XCTAssertTrue(toggleLabel.contains("Next alert"))
        tap(app.buttons["routeReminder.done"])
        manage()
        tap(app.buttons["routeReminder.edit"])
        XCTAssertTrue(trigger.waitForExistence(timeout: 12))
        XCTAssertTrue(timing.buttons["Arrive by"].isSelected)
        XCTAssertEqual(preparation.value as? String, "6 min")
        XCTAssertEqual(leave.label, departureLabel)
        XCTAssertEqual(trigger.label, reminderLabel)
        capture("schedule-arrival-edit")
        tap(timing.buttons["Remind at"])
        tap(app.buttons["routeReminder.preset.15"])
        save()
        tap(app.buttons["routeReminder.edit"])
        XCTAssertTrue(timing.buttons["Remind at"].isSelected)
        deleteInEditor()
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testScheduleEditAndCancelReminder() {
        // This round trip opens the editor twice and returns to the Library.
        // Keep per-control deadlines, but allow a cold runner to finish teardown.
        executionTimeAllowance = 600
        launch()
        tap(app.tabBars.buttons["Library"])
        tap(app.buttons["library.category.routes"])
        manage()
        addReminder()
        XCTAssertTrue(app.buttons["routeReminder.save"].waitForExistence(timeout: 12))
        capture("schedule-01-time")
        tap(app.buttons["routeReminder.preset.60"])
        save()

        let toggle = app.switches["routeReminder.toggle"].firstMatch
        tap(toggle)
        XCTAssertEqual(toggle.value as? String, "0")
        tap(app.buttons["routeReminder.done"])
        manage()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        tap(toggle)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 12), .completed)
        tap(app.buttons["routeReminder.edit"])
        tap(app.buttons["routeReminder.preset.15"])
        capture("schedule-03-edit")
        save()

        addReminder()
        tap(app.buttons["routeReminder.preset.60"])
        tap(app.segmentedControls["routeReminder.timing"].buttons["Arrive by"])
        let repeatDays = app.buttons["routeReminder.repeat"]
        tap(repeatDays)
        let monday = app.buttons["routeReminder.day.2"]
        let friday = app.buttons["routeReminder.day.6"]
        tap(monday)
        tap(friday)
        XCTAssertTrue(monday.isSelected && friday.isSelected)
        capture("schedule-repeat")
        tap(app.navigationBars["Repeat"].buttons.firstMatch)
        XCTAssertTrue(app.navigationBars["New reminder"].waitForExistence(timeout: 8))
        capture("schedule-new")
        save()
        let edits = app.buttons.matching(identifier: "routeReminder.edit")
        XCTAssertEqual(edits.count, 2)
        capture("schedule-manage")
        tap(app.buttons["routeReminder.done"])
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["All reminders"].exists)
        capture("schedule-02-library")
        manage()
        let all = app.buttons["routeReminder.all"]
        tap(all)
        XCTAssertTrue(app.navigationBars["All reminders"].waitForExistence(timeout: 10))
        XCTAssertEqual(edits.count, 2)
        capture("schedule-all")
        // The fixed reminder is in 15 minutes. The weekly one is at least
        // an hour away, including when one of the selected days is today.
        tap(edits.element(boundBy: 1))
        tap(repeatDays)
        XCTAssertTrue(monday.waitForExistence(timeout: 10))
        XCTAssertTrue(monday.isSelected && friday.isSelected)
        tap(app.navigationBars["Repeat"].buttons.firstMatch)
        deleteInEditor()
        XCTAssertEqual(edits.count, 1)
        tap(edits.firstMatch)
        XCTAssertTrue(app.segmentedControls["routeReminder.timing"].buttons["Remind at"].isSelected)
        deleteInEditor()
        XCTAssertTrue(edits.firstMatch.waitForNonExistence(timeout: 10))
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
