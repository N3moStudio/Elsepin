import XCTest

@MainActor
final class DoctorUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ scenario: String, flags: [String] = []) {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi", "--guided-capture"] + flags
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if flags.contains("--prepare-held-session") {
            let allow = spring.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: 6) { allow.tap() }
        }
        for title in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = spring.alerts.buttons[title]
            if button.exists && button.isHittable { button.tap() }
        }
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 18))
    }

    private func ready(_ button: XCUIElement, timeout: TimeInterval = 12, checkSize: Bool = true) {
        let available = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true AND hittable == true"),
            object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: timeout), .completed)
        if checkSize {
            XCTAssertTrue(app.frame.contains(button.frame))
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
    }

    private func hold(simple: Bool = false, flags: [String] = []) {
        launch("hold-relaunch", flags: flags + ["--prepare-held-session"] + (simple ? ["--tour-simple"] : []))
        let teleport = app.buttons[simple ? "simple.teleport" : "Teleport"]
        ready(teleport)
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLiveActivityHandoffKeepsSessionAndOpensDetails() {
        hold(flags: ["--activity-handoff-fixture"])
        defer { app.terminate() }
        let tap = app.buttons["validation.activityTap"]
        ready(tap, checkSize: false)
        tap.tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["session.stop"].exists)
    }

    func testInactiveActivityHandoffCannotStartASession() {
        launch("empty", flags: ["--activity-handoff-fixture"])
        defer { app.terminate() }
        let tap = app.buttons["validation.activityTap"]
        ready(tap, checkSize: false)
        tap.tap()
        XCTAssertFalse(app.navigationBars["Connection details"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
    }

    private func openDoctor() {
        let button = app.buttons["connection.doctor"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        // A map status tap opens a half-height sheet. Expand it to check the
        // entire action row, including the trailing part of the Stop button.
        let details = app.navigationBars["Connection details"]
        if details.exists && details.frame.minY > app.frame.height * 0.3 {
            details.swipeUp()
        }
        button.tap()
        XCTAssertTrue(app.navigationBars["Connection Doctor"].waitForExistence(timeout: 8))
    }

    private func openSettingsRow(_ label: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        for _ in 0..<6 {
            if button.exists && button.isHittable { break }
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        }
        ready(button, checkSize: false)
        button.tap()
    }

    func testProblemReportBackDoesNotShareOrStartMovement() {
        launch("direct-wifi-no-reply")
        defer { app.terminate() }
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        openSettingsRow("Report a problem")
        XCTAssertTrue(app.navigationBars["Report a problem"].waitForExistence(timeout: 8))
        openSettingsRow("Preview report")
        let review = app.navigationBars["Review your report"]
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        ready(app.buttons["Share this report"], checkSize: false)
        review.buttons["Back"].tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Preview report"].isHittable)
        app.tabBars.buttons["Map"].tap()
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    private func openHelper(_ title: String) {
        launch("direct-wifi-no-reply")
        app.tabBars.buttons["Settings"].tap()
        let connection = app.buttons["settings.connection"]
        ready(connection, checkSize: false)
        connection.tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        openSettingsRow("Find My & Life360")
        XCTAssertTrue(app.navigationBars["Find My & Life360"].waitForExistence(timeout: 8))
        openSettingsRow(title)
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
    }

    func testCloudHelperNeedsBothFieldsAndCanBackOut() {
        openHelper("Cloud helper")
        defer { app.terminate() }
        openSettingsRow("Connect your helper")
        let setup = app.navigationBars["Connect cloud helper"]
        XCTAssertTrue(setup.waitForExistence(timeout: 8))
        let connect = app.buttons["Connect"]
        XCTAssertTrue(connect.exists)
        XCTAssertFalse(connect.isEnabled)
        let endpoint = app.textFields["Helper website URL"]
        endpoint.tap()
        endpoint.typeText("https://example.invalid")
        XCTAssertFalse(connect.isEnabled)
        setup.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Cloud helper"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Connect your helper"].exists)
    }

    func testWindowsHelperCanExitWithoutImportingOrPairing() {
        openHelper("Windows helper")
        defer { app.terminate() }
        openSettingsRow("Set up computer checks")
        let setup = app.navigationBars["Connect Windows helper"]
        XCTAssertTrue(setup.waitForExistence(timeout: 8))
        ready(app.buttons["Import setup file"], checkSize: false)
        setup.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Windows helper"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Set up computer checks"].exists)
        XCTAssertFalse(app.buttons["Disconnect computer"].exists)
    }

    func testDoctorRetriesOnceWithoutSendingLocation() {
        // This adapter returns a transient failure and never opens a real socket.
        launch("direct-wifi-no-reply")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        let settings = app.buttons["settings.connection"]
        for _ in 0..<4 {
            if settings.exists && settings.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        openDoctor()
        let all = app.descendants(matching: .any)
        XCTAssertTrue(all["doctor.retried"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(all["doctor.issue"].firstMatch.exists)
        XCTAssertTrue(app.buttons["doctor.check"].isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("doctor-01-setup")
        let details = app.buttons["Extensions & signing"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        if !details.isHittable { app.swipeUp() }
        details.tap()
        XCTAssertTrue(all["doctor.group"].firstMatch.waitForExistence(timeout: 5))
        app.collectionViews.firstMatch.swipeUp()
        XCTAssertTrue(app.staticTexts["Signing profiles"].firstMatch.waitForExistence(timeout: 5))
        capture("doctor-signing-profiles")
    }

    func testDoctorShowsLastAcceptedUpdateOnRelaunch() {
        hold()
        app.terminate()
        launch("hold-relaunch", flags: ["--preserve-everyday-test-data"])
        let status = app.buttons["map.connectionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        XCTAssertEqual(status.label, "Last location unverified")
        XCTAssertFalse(app.staticTexts["Holding location"].exists)
        let retry = app.buttons["Retry connection"]
        ready(retry)
        ready(app.buttons["session.stop"])
        capture("doctor-02-interrupted-map")
        retry.tap()
        let review = app.alerts["Reconnect here?"]
        XCTAssertTrue(review.waitForExistence(timeout: 6))
        review.buttons["Cancel"].tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 6))
        XCTAssertEqual(status.label, "Last location unverified")
        status.tap()
        openDoctor()
        let all = app.descendants(matching: .any)
        XCTAssertTrue(all["doctor.lastAccepted"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(all["doctor.session"].firstMatch.label, "Session interrupted")
        XCTAssertFalse(app.buttons["doctor.check"].exists)
        let stop = app.buttons["doctor.stop"]
        ready(app.buttons["doctor.retryConnection"])
        ready(stop)
        capture("doctor-02-interrupted")
        stop.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let confirm = app.otherElements["session.stopConfirmation"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.buttons["Cancel"].tap()
        ready(stop)
        XCTAssertEqual(all["doctor.session"].firstMatch.label, "Session interrupted")
    }

    func testPendingClearAndRetryStayOnMap() {
        hold(simple: true, flags: ["--wait-clear", "--fail-clear"])
        let stop = app.buttons["session.stop"]
        ready(stop)
        stop.tap()
        let confirm = app.otherElements["session.stopConfirmation"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.buttons["Stop spoofing"].tap()
        XCTAssertTrue(app.staticTexts["map.clearPending"].waitForExistence(timeout: 5))
        let retry = app.buttons["map.retryClear"]
        let details = app.buttons["map.clearDetails"]
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(app.buttons["Retry connection"].exists)
        ready(details)
        capture("doctor-03-clear-pending-map")
        ready(retry, timeout: 15)
        XCTAssertFalse(stop.exists)
        let status = app.buttons["map.connectionStatus"]
        XCTAssertEqual(status.label, "Location may still be simulated")
        capture("doctor-04-clear-retry-map")
        details.tap()
        openDoctor()
        let session = app.descendants(matching: .any)["doctor.session"].firstMatch
        let doctorRetry = app.buttons["doctor.retryClear"]
        ready(doctorRetry)
        XCTAssertEqual(session.label, "Clear unconfirmed")
        XCTAssertFalse(app.buttons["doctor.check"].exists)
        XCTAssertFalse(app.buttons["doctor.retryConnection"].exists)
        capture("doctor-05-clear-retry")
        doctorRetry.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(doctorRetry.waitForNonExistence(timeout: 5))
        XCTAssertEqual(session.label, "Waiting for clear confirmation")
        capture("doctor-06-clear-pending")
        ready(doctorRetry, timeout: 15)
        XCTAssertEqual(session.label, "Clear unconfirmed")

        // The previous clear is still unresolved. This launch allows a reply
        // but supplies no fresh device reading.
        app.terminate()
        launch("hold-relaunch", flags: ["--preserve-everyday-test-data"])
        ready(retry)
        retry.tap()
        let accepted = app.buttons.matching(NSPredicate(
            format: "identifier == 'map.connectionStatus' AND label == 'Clear request accepted'")).firstMatch
        XCTAssertTrue(accepted.waitForExistence(timeout: 6))
        XCTAssertFalse(retry.exists)
        status.tap()
        openDoctor()
        XCTAssertTrue(session.waitForExistence(timeout: 6))
        XCTAssertEqual(session.label, "Clear request accepted")
        XCTAssertFalse(doctorRetry.exists)
        capture("doctor-07-clear-accepted")
    }

    func testInterruptedRouteWaitsForReview() {
        launch("route-directions-demo")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let start = app.buttons["validation.start"]
        ready(start, checkSize: false)
        start.tap()
        XCTAssertTrue(app.staticTexts["Following route"].waitForExistence(timeout: 12))
        app.buttons["session.pause"].tap()
        let resume = app.buttons.matching(NSPredicate(
            format: "identifier == 'session.pause' AND label == 'Resume'")).firstMatch
        ready(resume)
        app.terminate()

        // The hold-relaunch fixture preserves the interrupted route's sandbox
        // and does not add a validation start control over the recovered map.
        launch("hold-relaunch", flags: ["--preserve-everyday-test-data"])
        let review = app.buttons["map.reviewRoute"]
        let discard = app.buttons["map.discardRecovery"]
        let stop = app.buttons["session.stop"]
        ready(review)
        ready(discard)
        ready(stop)
        XCTAssertTrue(app.staticTexts["map.interruptedRoute"].exists)
        XCTAssertFalse(app.buttons["Retry connection"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        capture("doctor-08-interrupted-route-map")
        review.tap()
        let screen = app.navigationBars["Trip recovery"]
        XCTAssertTrue(screen.waitForExistence(timeout: 8))
        let resumeTrip = app.buttons["recovery.resume"]
        if !resumeTrip.waitForExistence(timeout: 3) || !resumeTrip.isHittable {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(resumeTrip.waitForExistence(timeout: 6))
        capture("doctor-09-route-review")
        screen.buttons["Done"].tap()
        ready(discard)
        discard.tap()
        let cancel = app.alerts["Discard saved progress?"].buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        capture("doctor-10-confirm-discard")
        cancel.tap()
        ready(review)
        ready(stop)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        XCTAssertFalse(app.staticTexts["Following route"].exists)
    }
}
