import CoreFoundation
import XCTest

@MainActor
final class SessionSafetyUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ flags: [String], scenario: String = "empty") {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi", "--guided-capture"] + flags
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        dismissPermission()
        let ready = flags.contains("--start-spotlight") ? app.buttons["tour.next"] : app.tabBars.buttons["Settings"]
        XCTAssertTrue(ready.waitForExistence(timeout: 18))
    }

    private func dismissPermission() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = springboard.alerts.buttons[name]
            if button.exists && button.isHittable { button.tap() }
        }
    }

    private func ready(_ element: XCUIElement, timeout: TimeInterval = 12) {
        let predicate = NSPredicate(format: "exists == true AND hittable == true")
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: timeout), .completed, element.description)
    }

    private func revealSettingsRow(_ row: XCUIElement) {
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        for _ in 0..<5 {
            if row.exists && row.isHittable { break }
            list.swipeUp()
        }
        ready(row)
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let shot = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func checkSheetActions(_ buttons: XCUIElement...) {
        for button in buttons {
            ready(button)
            XCTAssertTrue(button.isEnabled)
            XCTAssertTrue(app.frame.contains(button.frame), "Clipped action: " + button.label)
        }
    }

    // The pending state is transient. Read the geometry and mutually exclusive
    // controls in one accessibility snapshot, and hit-test the live button.
    private func checkPendingClear(_ hide: XCUIElement, capture name: String) throws {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let screen = try app.snapshot()
        var nodes: [any XCUIElementSnapshot] = [screen]
        var index = 0
        while index < nodes.count {
            let children = nodes[index].children
            nodes.append(contentsOf: children)
            index += 1
        }
        XCTAssertTrue(nodes.contains { $0.identifier == "safety.pending" })
        XCTAssertFalse(nodes.contains { $0.identifier == "safety.retry" || $0.identifier == "safety.unconfirmed" })
        let action = try XCTUnwrap(nodes.first { $0.elementType == .button && $0.label == "Hide" })
        XCTAssertTrue(action.isEnabled && !action.frame.isEmpty)
        XCTAssertTrue(screen.frame.contains(action.frame), "Clipped Hide action")
        XCTAssertTrue(hide.isHittable)
    }

    private func tour(simple: Bool) {
        launch(["--start-spotlight"] + (simple ? ["--tour-simple"] : []))
        let prefix = simple ? "S" : "A"
        let next = app.buttons["tour.next"].firstMatch
        for i in 1...6 {
            let step = app.staticTexts["tour.step.\(i)"].firstMatch
            ready(step)
            let screen = i < 4 ? i : (2 * i - 4)
            XCTAssertTrue(app.staticTexts["Quick tour · \(screen) of 9"].waitForExistence(timeout: 5))
            if i == 1 {
                Thread.sleep(forTimeInterval: 1.4)
                dismissPermission()
            }
            if i == 3 {
                let example = app.descendants(matching: .any)["tour.updateAccepted"].firstMatch
                let explanation = app.staticTexts.matching(
                    NSPredicate(format: "label CONTAINS[c] %@", "green check")).firstMatch
                ready(explanation)
                XCTAssertTrue(example.exists)
                XCTAssertTrue(app.frame.contains(example.frame))
                XCTAssertTrue(app.frame.contains(explanation.frame))
            }
            if i >= 4 {
                let title = ["Appearance", "Connection", "Session safety"][i - 4]
                capture(prefix + "0\(i)-a-find-" + title)
                ready(next)
                next.tap()
                XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10))
                ready(step)
                XCTAssertTrue(app.staticTexts["Quick tour · \(screen + 1) of 9"].waitForExistence(timeout: 5))
                if i == 4 {
                    let picker = app.segmentedControls["appearance.mapView"]
                    let option = picker.buttons[simple ? "Simple" : "Advanced"]
                    ready(option)
                    XCTAssertTrue(option.isSelected)
                    XCTAssertLessThan(picker.frame.maxY, step.frame.minY)
                }
            }
            capture(prefix + "0\(i)-b-step")
            ready(next)
            XCTAssertGreaterThan(next.frame.minY, step.frame.maxY)
            XCTAssertTrue(app.frame.contains(next.frame))
            if i == 5 { XCTAssertEqual(step.label, "Check your connection") }
            next.tap()
        }
        XCTAssertTrue(next.waitForNonExistence(timeout: 6))
        ready(app.tabBars.buttons["Settings"])
        app.tabBars.buttons["Settings"].tap()
        let replay = app.buttons["settings.replayTour"]
        revealSettingsRow(replay)
        replay.tap()
        ready(app.buttons["tour.skip"])
        app.buttons["tour.skip"].tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 6))
    }

    func testSimpleTour() { tour(simple: true) }
    func testAdvancedTour() { tour(simple: false) }

    private func startHold(_ args: String...) {
        // Resolve the system prompt before the first write starts the safety clock.
        launch(args + ["--prepare-held-session"], scenario: "held-location")
        let teleport = app.buttons["Teleport"].firstMatch
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if !teleport.exists, allow.waitForExistence(timeout: 3) { allow.tap() }
        dismissPermission()
        // The first-use prompt can arrive after launch. Keep watching until
        // the prepared pin is available within the existing setup deadline.
        requireValidationStart(teleport, timeout: 12)
        teleport.tap()
    }

    private func durationOption(_ title: String) -> XCUIElement {
        // A native menu can expose an action as a button or a menu item.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND (elementType == %d OR elementType == %d)", title,
            XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.menuItem.rawValue
        )).firstMatch
    }

    private func expectDuration(_ title: String, on picker: XCUIElement) {
        let selected = NSPredicate(format: "exists == true AND (value == %@ OR label CONTAINS %@)", title, title)
        let changed = XCTNSPredicateExpectation(predicate: selected, object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, picker.description)
    }

    func testCheckInAndSafetySettings() {
        startHold("--check-in-due")
        checkSheetActions(app.buttons["safety.promptStop"], app.buttons["safety.keep"])
        XCTAssertTrue(app.staticTexts["safety.noLimit"].exists)
        capture("T01-hourly-sheet")
        app.buttons["safety.keep"].tap()
        ready(app.buttons["session.stop"])
        app.tabBars.buttons["Settings"].tap()
        let entry = app.buttons["settings.sessionSafety"]
        revealSettingsRow(entry)
        capture("T01-session-safety-entry")
        entry.tap()
        XCTAssertTrue(app.navigationBars["Session safety"].waitForExistence(timeout: 7))
        capture("T02-active-without-limit")
        let limit = app.buttons["safety.limit"].firstMatch
        revealSettingsRow(limit)
        expectDuration("Off", on: limit)
        limit.tap()
        let two = durationOption("2 hours")
        ready(two)
        capture("T03-auto-stop-options")
        two.tap()
        expectDuration("2 hours", on: limit)
        let deadline = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Auto-stop at ")).firstMatch
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        let originalDeadline = deadline.label
        capture("T04-active-deadline")
        let check = app.buttons["safety.interval"].firstMatch
        revealSettingsRow(check)
        expectDuration("1 hour", on: check)
        check.tap()
        let half = durationOption("30 minutes")
        ready(half)
        // Looking up hit points on nonexistent menu items can stall XCTest.
        // Require Off to be absent, even as a disabled option, and verify the
        // full range before making a single selection.
        XCTAssertFalse(app.buttons["Off"].exists)
        XCTAssertFalse(durationOption("Off").exists)
        for option in ["1 hour", "2 hours", "3 hours", "4 hours", "5 hours"] {
            XCTAssertTrue(durationOption(option).isHittable, option)
        }
        capture("T05-check-in-options")
        half.tap()
        expectDuration("30 minutes", on: check)
        XCTAssertTrue(durationOption("5 hours").waitForNonExistence(timeout: 2),
                      "Check-in menu stayed open after selection")
        expectDuration("2 hours", on: limit)
        XCTAssertEqual(deadline.label, originalDeadline)
        capture("T05-active-check-in")
        app.navigationBars["Session safety"].buttons.firstMatch.tap()
        revealSettingsRow(entry)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Session safety"].waitForExistence(timeout: 7))
        expectDuration("30 minutes", on: check)
        expectDuration("2 hours", on: limit)
        XCTAssertEqual(deadline.label, originalDeadline)
        capture("T05-safety-reopened")
    }

    func testReviewSafetyNotice() {
        launch([])
        let settings = app.tabBars.buttons["Settings"]
        ready(settings)
        dismissPermission()
        settings.tap()
        let limits = app.buttons["settings.sessionSafety"]
        if !limits.waitForExistence(timeout: 5), !settings.isSelected {
            dismissPermission()
            settings.tap()
        }
        ready(limits)
        capture("settings-safety-directory")
        limits.tap()
        XCTAssertTrue(app.navigationBars["Session safety"].waitForExistence(timeout: 5))
        let rows = app.descendants(matching: .any)
        let recovery = rows["safety.recovery"].firstMatch
        revealSettingsRow(recovery)
        capture("settings-safety-recovery")
        recovery.tap()
        let trip = app.navigationBars["Trip recovery"]
        XCTAssertTrue(trip.waitForExistence(timeout: 5))
        trip.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Session safety"].waitForExistence(timeout: 5))
        let notice = rows["safety.notice"].firstMatch
        revealSettingsRow(notice)
        notice.tap()
        ready(app.staticTexts["safety.title"])
        XCTAssertFalse(app.buttons["safety.acknowledge"].exists)
        XCTAssertFalse(app.buttons["safety.continue"].exists)
        capture("T10-review-notice")
        app.buttons["safety.terms"].tap()
        XCTAssertTrue(app.staticTexts["welcome.legal.terms"].waitForExistence(timeout: 8))
    }

    func testCheckInWithDeadline() {
        startHold("--check-in-due", "--check-in-with-limit")
        checkSheetActions(app.buttons["safety.promptStop"], app.buttons["safety.keep"])
        XCTAssertTrue(app.staticTexts["safety.limitTime"].exists)
        XCTAssertFalse(app.staticTexts["safety.noLimit"].exists)
        capture("T07-check-in-deadline")
        app.buttons["safety.promptStop"].tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 6))
    }

    func testUnconfirmedClear() throws {
        startHold("--auto-stop-due", "--inspect-pending-clear", "--fail-clear")
        let pending = app.staticTexts["safety.pending"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        let hide = app.buttons["Hide"].firstMatch
        XCTAssertTrue(hide.isHittable)
        try checkPendingClear(hide, capture: "T08-checking")
        XCTAssertTrue(pending.exists)
        let retry = app.buttons["safety.retry"]
        let acknowledged = XCTDarwinNotificationExpectation(
            notificationName: "com.n3mostudio.elsepin.validation.clear-released")
        let release = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.release-clear" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), release, nil, nil, true)
        XCTAssertTrue(retry.waitForExistence(timeout: 14))
        XCTAssertEqual(XCTWaiter.wait(for: [acknowledged], timeout: 1), .completed,
                       "The simulator must acknowledge release with a valid token within the real clear deadline")
        XCTAssertFalse(pending.exists)
        XCTAssertFalse(hide.exists)
        XCTAssertEqual(retry.label, "Retry clear")
        let done = app.buttons["Done"].firstMatch
        checkSheetActions(retry, done)
        XCTAssertTrue(app.staticTexts["safety.unconfirmed"].exists)
        XCTAssertFalse(app.staticTexts["safety.cleared"].exists)
        capture("T09-unconfirmed")
        done.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 6))
        ready(app.buttons["map.retryClear"])
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("T09-map-retry-available")
    }

    func testQueuedClearCanFinishAfterVisibleTimeout() {
        startHold("--auto-stop-due", "--inspect-pending-clear", "--release-late-clear")
        XCTAssertTrue(app.staticTexts["safety.pending"].waitForExistence(timeout: 5))
        let retry = app.buttons["safety.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["safety.unconfirmed"].exists)
        let status = app.staticTexts["safety.cleared"]
        XCTAssertFalse(status.exists)

        // Do not tap Retry. Only the original queued clear can resolve this.
        let release = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.release-clear" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), release, nil, nil, true)
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(status.label, "Clear request accepted")
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(app.staticTexts["safety.unconfirmed"].exists)
        capture("T14-late-clear-accepted")
    }

    func testClearAcceptedAwaitingFreshLocation() {
        startHold("--auto-stop-due")
        let status = app.staticTexts["safety.cleared"]
        XCTAssertTrue(status.waitForExistence(timeout: 14))
        XCTAssertEqual(status.label, "Clear request accepted")
        checkSheetActions(app.buttons["Done"].firstMatch)
        capture("T11-accepted")
    }

    func testRetryThenHidePendingClearKeepsMapWarning() throws {
        // Both requests stay in flight before the simulator adapter rejects them.
        startHold("--auto-stop-due", "--wait-clear", "--fail-clear")
        let pending = app.staticTexts["safety.pending"]
        let retry = app.buttons["safety.retry"]
        let hide = app.buttons["Hide"].firstMatch
        let warning = app.staticTexts["safety.unconfirmed"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        try checkPendingClear(hide, capture: "T13-initial-clear-pending")

        ready(retry, timeout: 15)
        XCTAssertTrue(warning.exists)
        XCTAssertEqual(retry.label, "Retry clear")
        checkSheetActions(retry, app.buttons["Done"].firstMatch)
        capture("T13-retry-on-sheet")
        retry.tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        try checkPendingClear(hide, capture: "T13-retry-pending")
        hide.tap()

        let mapPending = app.staticTexts["map.clearPending"]
        let mapRetry = app.buttons["map.retryClear"]
        XCTAssertTrue(pending.waitForNonExistence(timeout: 5))
        XCTAssertTrue(mapPending.waitForExistence(timeout: 5))
        // Capture while the retry is pending. The adapter can finish while
        // XCTest takes further snapshots of the map controls.
        let pendingShot = XCTAttachment(screenshot: app.screenshot())
        pendingShot.name = "T13-pending-after-hide"
        pendingShot.lifetime = .keepAlways
        add(pendingShot)
        XCTAssertTrue(mapPending.exists)
        XCTAssertFalse(mapRetry.exists || app.buttons["session.stop"].exists)
        ready(app.buttons["map.clearDetails"])

        ready(mapRetry, timeout: 15)
        XCTAssertTrue(mapRetry.isEnabled)
        XCTAssertEqual(mapRetry.label, "Retry clear")
        XCTAssertEqual(app.buttons["map.connectionStatus"].label, "Location may still be simulated")
        XCTAssertFalse(mapPending.exists || app.buttons["session.stop"].exists)
        XCTAssertFalse(warning.exists || app.staticTexts["safety.cleared"].exists)
        capture("T13-retry-on-map")
    }

    func testContradictoryReadingRequiresRetry() {
        startHold("--auto-stop-due", "--post-clear-simulated")
        let retry = app.buttons["safety.retry"]
        ready(retry)
        XCTAssertTrue(app.staticTexts["safety.unconfirmed"].exists)
        XCTAssertFalse(app.staticTexts["safety.cleared"].exists)
        capture("T12-contradictory")
    }

    func testAutoStopClears() {
        startHold("--auto-stop-due", "--post-clear-device")
        XCTAssertTrue(app.staticTexts["safety.cleared"].waitForExistence(timeout: 14))
        XCTAssertEqual(app.staticTexts["safety.cleared"].label, "Simulation cleared")
        let done = app.buttons["Done"].firstMatch
        checkSheetActions(done)
        capture("T06-limit-reached")
        done.tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 6))
    }
}

/// Reference stills only. The app, simulator adapter and media are unchanged.
extension SessionSafetyUITests {
    private func referenceManualStop(_ key: String, active: String) {
        XCTAssertTrue(app.staticTexts[active].waitForExistence(timeout: 16))
        let button = app.buttons["session.stop"]
        ready(button)
        capture(key + "-01-active")
        button.tap()
        let prompt = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        XCTAssertTrue(prompt.buttons["Cancel"].isHittable)
        capture(key + "-02-confirmation")
        prompt.buttons["Stop spoofing"].tap()
    }

    private func referenceSuccess(_ key: String, status title: String) {
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        if film.waitForExistence(timeout: 7) {
            capture(key + "-04-simulator-media")
            XCTAssertTrue(film.waitForNonExistence(timeout: 25))
        }
        let status = app.buttons["map.connectionStatus"]
        ready(status, timeout: 15)
        capture(key + "-05-return")
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.staticTexts["safety.cleared"].exists)
        XCTAssertEqual(status.label, title)
        status.tap()
        XCTAssertTrue(app.navigationBars["Connection details"].waitForExistence(timeout: 9))
        capture(key + "-06-info")
        XCTAssertEqual(app.staticTexts["connection.status"].label, title)
    }

    func testReferenceStopRoute() {
        launch(["--wait-clear"], scenario: "moving")
        defer { app.terminate() }
        let start = app.buttons["validation.start"]
        requireValidationStart(start, timeout: 18)
        start.tap()
        referenceManualStop("Route", active: "Following route")
        XCTAssertTrue(app.staticTexts["map.clearPending"].waitForExistence(timeout: 5))
        capture("Route-03-pending")
        XCTAssertTrue(app.staticTexts["map.clearPending"].waitForNonExistence(timeout: 17))
        referenceSuccess("Route", status: "Clear request accepted")
    }

    func testReferenceStopPin() {
        startHold("--post-clear-device")
        defer { app.terminate() }
        referenceManualStop("Pin", active: "Holding location")
        referenceSuccess("Pin", status: "Simulation cleared")
    }

    func testReferenceStopFailureDetails() {
        startHold("--wait-clear", "--fail-clear")
        defer { app.terminate() }
        referenceManualStop("Failure", active: "Holding location")
        XCTAssertTrue(app.staticTexts["map.clearPending"].waitForExistence(timeout: 5))
        capture("Failure-03-pending")
        let retry = app.buttons["map.retryClear"]
        ready(retry, timeout: 20)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("Failure-04-warning")
        app.buttons["map.clearDetails"].tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        capture("Failure-05-details")
        let button = app.buttons["connection.retryClear"]
        revealSettingsRow(button)
        capture("Failure-06-retry-row")
        button.tap()
        capture("Failure-07-retry-wait")
        ready(button, timeout: 19)
        capture("Failure-08-retry-result")
        details.buttons["Done"].tap()
        ready(retry)
        capture("Failure-09-map-again")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }
}
