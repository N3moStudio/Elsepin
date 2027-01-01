import XCTest

@MainActor
final class DoctorUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ scenario: String, flags: [String] = [], guided: Bool = true) {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi"] + (guided ? ["--guided-capture"] : []) + flags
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
            let frame = button.frame
            XCTAssertTrue(app.frame.contains(frame))
            XCTAssertFalse(frame.isEmpty)
            // AX can subtract fractional window coordinates to produce a
            // height two ULPs below 44. Check the edges in window space.
            XCTAssertGreaterThanOrEqual(frame.maxY, frame.minY + 44, "Target frame \(frame)")
        }
    }

    private func hold(simple: Bool = false, flags: [String] = []) {
        launch("hold-relaunch", flags: flags + ["--prepare-held-session"] + (simple ? ["--tour-simple"] : []))
        let teleport = app.buttons[simple ? "simple.teleport" : "Teleport"]
        ready(teleport)
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
    }

    @discardableResult
    private func capture(_ name: String) -> XCUIScreenshot {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(data: screenshot.pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return screenshot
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
        let note = "Sample 4242"
        let toggle = app.switches["Add my own notes"].firstMatch
        let review = app.navigationBars["Review your report"]
        func preview(_ name: String, includesNote: Bool) {
            openSettingsRow("Preview report")
            XCTAssertTrue(review.waitForExistence(timeout: 8))
            ready(app.buttons["Share this report"])
            let heading = "ELSEPIN PROBLEM REPORT"
            let body = app.descendants(matching: .any).matching(NSPredicate(
                format: "label BEGINSWITH %@ OR value BEGINSWITH %@", heading, heading
            )).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 5))
            let text = body.label.hasPrefix(heading) ? body.label : (body.value as? String ?? "")
            XCTAssertTrue(text.contains("Automatic details exclude coordinates"))
            XCTAssertEqual(text.contains("NOTES ADDED BY YOU"), includesNote)
            XCTAssertEqual(text.contains(note), includesNote)
            capture(name)
            if includesNote {
                app.scrollViews.firstMatch.swipeUp()
                capture("report-04-note")
            }
            review.buttons["Back"].tap()
            XCTAssertTrue(review.waitForNonExistence(timeout: 8))
            XCTAssertTrue(app.buttons["Preview report"].isHittable)
        }
        func toggleNotes(to value: String) {
            let thumb = toggle.descendants(matching: .switch).firstMatch
            let control = thumb.exists ? thumb : toggle
            ready(control, checkSize: false)
            let x: CGFloat = control.frame.width > 100 ? 0.9 : 0.5
            control.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
            let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
        }
        capture("report-01-form")
        preview("report-02-default", includesNote: false)
        toggleNotes(to: "1")
        let editor = app.textViews.firstMatch
        ready(editor, checkSize: false)
        editor.tap()
        editor.typeText(note)
        XCTAssertEqual(editor.value as? String, note)
        capture("report-03-notes-enabled")
        preview("report-04-with-notes", includesNote: true)
        toggleNotes(to: "0")
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        preview("report-05-notes-excluded", includesNote: false)
        capture("report-06-back")
        app.tabBars.buttons["Map"].tap()
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testNamedAreaSaveReopenAndCancelEditKeepsOriginal() throws {
        launch("home-native-library")
        defer { app.terminate() }
        app.tabBars.buttons["Library"].tap()
        let areas = app.buttons["library.category.areas"]
        ready(areas)
        areas.tap()
        let add = app.buttons["library.add.areas"]
        ready(add, checkSize: false)
        capture("area-01-library")
        add.tap()

        let editor = app.navigationBars["Name an area"]
        let save = editor.buttons["Save"]
        let name = app.textFields["Area name, like School"]
        let canvas = app.descendants(matching: .any)["area.canvas"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        for (x, y) in [(0.28, 0.32), (0.72, 0.32), (0.55, 0.71)] {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        }
        XCTAssertEqual(canvas.value as? String, "3 corners")
        XCTAssertFalse(save.isEnabled)
        name.tap()
        name.typeText("Orchard")
        ready(save, checkSize: false)
        capture("area-02-ready-to-save")
        save.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))

        func reopenOriginal(_ frame: String) {
            let options = app.buttons["Options for Orchard"]
            ready(options)
            capture(frame)
            options.tap()
            let edit = app.buttons["Edit area"]
            ready(edit, checkSize: false)
            edit.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, "Orchard")
            XCTAssertTrue(canvas.waitForExistence(timeout: 5))
            XCTAssertEqual(canvas.value as? String, "3 corners")
            XCTAssertTrue(save.isEnabled)
        }
        reopenOriginal("area-03-saved")
        let enabled = capture("area-04-reopened")
        let saveFrame = save.frame
        app.buttons["Corner options"].tap()
        let remove = app.buttons["Delete corner"]
        ready(remove, checkSize: false)
        remove.tap()
        XCTAssertEqual(canvas.value as? String, "2 corners")
        XCTAssertFalse(save.isEnabled)
        let disabled = capture("area-05-unsaved-change")
        try assertActionDims(saveFrame, in: app.frame, active: enabled, inactive: disabled)
        editor.buttons["Cancel"].tap()
        let discard = app.buttons["Discard changes"]
        ready(discard, checkSize: false)
        capture("area-06-discard-prompt")
        discard.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        reopenOriginal("area-07-cancelled")
        capture("area-08-original-intact")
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
        capture("cloud-01-helper")
        openSettingsRow("Connect your helper")
        let setup = app.navigationBars["Connect cloud helper"]
        XCTAssertTrue(setup.waitForExistence(timeout: 8))
        let connect = app.buttons["Connect"]
        XCTAssertTrue(connect.exists)
        XCTAssertFalse(connect.isEnabled)
        capture("cloud-02-empty")
        let endpoint = app.textFields["Helper website URL"]
        endpoint.tap()
        endpoint.typeText("https://example.invalid")
        XCTAssertFalse(connect.isEnabled)
        capture("cloud-03-website")
        setup.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Cloud helper"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Connect your helper"].exists)
        capture("cloud-04-cancel")
    }

    func testWindowsHelperCanExitWithoutImportingOrPairing() {
        openHelper("Windows helper")
        defer { app.terminate() }
        capture("windows-01-helper")
        openSettingsRow("Set up computer checks")
        let setup = app.navigationBars["Connect Windows helper"]
        XCTAssertTrue(setup.waitForExistence(timeout: 8))
        ready(app.buttons["Import setup file"], checkSize: false)
        capture("windows-02-connect")
        setup.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Windows helper"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Set up computer checks"].exists)
        XCTAssertFalse(app.buttons["Disconnect computer"].exists)
        capture("windows-03-cancel")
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
        let confirm = app.alerts["session.stopConfirmation"]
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
        let confirm = app.alerts["session.stopConfirmation"]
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

    func testLargeInterruptedCheckpointRelaunchAndDiscard() throws {
        defer { app.terminate() }
        launch("home-recovery-seed", guided: false)
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "checkpoint saved"),
            object: app.staticTexts["validation.banner"])
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 20), .completed)
        app.terminate()

        let preserve = "--preserve-everyday-test-data"
        launch("hold-relaunch", flags: [preserve, "--trace-recovery-launch"])
        let interrupted = app.staticTexts["map.interruptedRoute"]
        let review = app.buttons["map.reviewRoute"]
        let discard = app.buttons["map.discardRecovery"]
        let stop = app.buttons["session.stop"]
        ready(review)
        ready(discard)
        ready(stop)
        XCTAssertTrue(interrupted.exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        XCTAssertFalse(app.buttons["Retry connection"].exists)
        let payload = try XCTUnwrap(interrupted.value as? String)
        let fields = try JSONDecoder().decode([String: Int].self, from: Data(payload.utf8))
        print("TRIP_RECOVERY_TRACE \(payload)")
        let read = try XCTUnwrap(fields["read_decode_us"])
        let validation = try XCTUnwrap(fields["validation_us"])
        XCTAssertGreaterThan(read, 0)
        XCTAssertGreaterThan(validation, 0)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(fields["session_us"]), read + validation)
        XCTAssertGreaterThan(try XCTUnwrap(fields["bytes"]), 0)
        XCTAssertEqual(fields["read_on_main"], 0, "Cold checkpoint work must stay off the main thread")
        XCTAssertEqual(fields["points"], 100_000)
        XCTAssertEqual(fields["zones"], 40_000)
        XCTAssertEqual(fields["stops"], 20)
        XCTAssertEqual(fields["first_stop"], 1)
        XCTAssertEqual(fields["wait_ms"], 59_500)
        XCTAssertEqual(fields["override_mph"], 37)
        XCTAssertEqual(fields["paused"], 1)
        XCTAssertEqual(fields["accepted_position"], 1)
        capture("recovery-01-interrupted-map")

        review.tap()
        let screen = app.navigationBars["Trip recovery"]
        XCTAssertTrue(screen.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Test long drive"].firstMatch.waitForExistence(timeout: 6))
        capture("recovery-02-review")
        screen.buttons["Done"].tap()
        ready(discard)
        discard.tap()
        let confirm = app.alerts["Discard saved progress?"].buttons["Discard"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        capture("recovery-03-confirm-discard")
        confirm.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 8))
        ready(stop)
        app.terminate()

        // Discard removes the saved route, not the last accepted location evidence.
        launch("hold-relaunch", flags: [preserve])
        ready(stop)
        ready(app.buttons["Retry connection"])
        XCTAssertEqual(app.buttons["map.connectionStatus"].label, "Last location unverified")
        XCTAssertFalse(review.exists || discard.exists || interrupted.exists)
        XCTAssertFalse(app.staticTexts["Following route"].exists)
        capture("recovery-04-reopened-without-route")
    }

    func testInterruptedBookmarkSurvivesRelaunchAndManualResume() throws {
        defer { app.terminate() }
        // Start the ordinary demo as an unsaved route on the unminimized Advanced map.
        launch("route-directions-demo")
        let start = app.buttons["validation.start"]
        requireValidationStart(start, timeout: 12)
        start.tap()
        XCTAssertTrue(app.staticTexts["Following route"].waitForExistence(timeout: 12))
        let pause = app.buttons["session.pause"]
        ready(pause)
        pause.tap()
        ready(app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label == 'Resume'")).firstMatch)
        app.terminate()

        let bookmark = app.buttons["map.favorite"]
        let review = app.buttons["map.reviewRoute"]
        let interrupted = app.staticTexts["map.interruptedRoute"]
        let banner = app.staticTexts["validation.banner"]
        func expectValue(_ element: XCUIElement, _ value: String) {
            let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 8), .completed)
        }
        func relaunch(deferred: Bool = false) {
            let flags = ["--bookmark-recovery"] + (deferred ? ["--defer-bookmark-library"] : [])
            launch("home-local-vpn-no-url", flags: flags, guided: false)
            ready(review)
            ready(bookmark)
            XCTAssertTrue(interrupted.exists)
            XCTAssertFalse(pause.exists)
        }

        relaunch()
        expectValue(banner, "-/interrupted/-/")
        expectValue(bookmark, "Not favorited")
        capture("bookmark-01-interrupted")
        bookmark.tap()
        let save = app.buttons["Save & Favorite"]
        ready(save, checkSize: false)
        save.tap()
        expectValue(bookmark, "Favorited")
        let linked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES %@",
            "[0-9a-fA-F-]{36}/interrupted/.*"), object: banner)
        XCTAssertEqual(XCTWaiter.wait(for: [linked], timeout: 8), .completed)
        let value = try XCTUnwrap(banner.value as? String)
        let id = try XCTUnwrap(UUID(uuidString: String(value.prefix(36)))).uuidString
        let expected = [id, "interrupted", id, id].joined(separator: "/")
        expectValue(banner, expected)
        capture("bookmark-02-saved-before-resume")
        app.terminate()

        relaunch()
        expectValue(banner, expected)
        expectValue(bookmark, "Favorited")
        capture("bookmark-03-reopened")

        // Retain the link but clear the favorite. A no-op can't pass the next
        // check. The Library read is held until the save dialog is requested.
        bookmark.tap()
        expectValue(bookmark, "Not favorited")
        XCTAssertFalse(save.exists)
        app.terminate()
        relaunch(deferred: true)
        expectValue(banner, expected)
        expectValue(bookmark, "Not favorited")
        bookmark.tap()
        ready(save, checkSize: false)
        capture("bookmark-03b-save-during-load")
        save.tap()
        expectValue(bookmark, "Favorited")
        expectValue(banner, expected)
        XCTAssertTrue(interrupted.exists)
        XCTAssertFalse(pause.exists)
        capture("bookmark-03c-same-route")
        // Resume below rereads both files and requires the original ID once.
        review.tap()
        XCTAssertTrue(app.navigationBars["Trip recovery"].waitForExistence(timeout: 8))
        let resume = app.buttons["recovery.resume"]
        if !resume.waitForExistence(timeout: 3) || !resume.isHittable { app.collectionViews.firstMatch.swipeUp() }
        // The embedded recovery map makes each AX lookup expensive. Resolve
        // existence and enabled state during the live hit test, as in Settings.
        // Keep the original budget, including time spent on a slow first read.
        let actionable = app.buttons.matching(identifier: "recovery.resume")
            .matching(NSPredicate(format: "enabled == true")).element
        let started = ProcessInfo.processInfo.systemUptime
        let hit = NSPredicate(format: "hittable == true")
        var reachable = hit.evaluate(with: actionable)
        let remaining = 12 - (ProcessInfo.processInfo.systemUptime - started)
        if !reachable, remaining > 0 {
            let available = XCTNSPredicateExpectation(predicate: hit, object: actionable)
            reachable = XCTWaiter.wait(for: [available], timeout: remaining) == .completed
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        print("BOOKMARK_RESUME hittable=\(reachable) duration_s=\(elapsed)")
        guard reachable, elapsed <= 12 else {
            capture("bookmark-04-resume-timeout")
            return XCTFail("Resume must be enabled and hittable within 12 seconds")
        }
        // Require a single unfiltered match and the same full-size target.
        let target = try resume.snapshot()
        XCTAssertTrue(target.isEnabled)
        XCTAssertTrue(app.frame.contains(target.frame))
        XCTAssertFalse(target.frame.isEmpty)
        XCTAssertGreaterThanOrEqual(target.frame.maxY, target.frame.minY + 44)
        capture("bookmark-04-review")
        resume.tap()
        XCTAssertTrue(app.staticTexts["Following route"].waitForExistence(timeout: 12))
        ready(pause)
        XCTAssertFalse(interrupted.exists || review.exists)
        expectValue(banner, [id, "active", id, id].joined(separator: "/"))
        expectValue(bookmark, "Favorited")
        capture("bookmark-05-resumed")
    }

    func testInterruptedRouteWaitsForReview() {
        launch("route-directions-demo")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let start = app.buttons["validation.start"]
        requireValidationStart(start, timeout: 12)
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

extension DoctorUITests {
    func testReferenceServiceChecks() {
        launch("direct-wifi-no-reply")
        defer { app.terminate() }
        app.tabBars.buttons["Settings"].tap()
        let connection = app.buttons["settings.connection"]
        ready(connection, checkSize: false)
        connection.tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        app.collectionViews.firstMatch.swipeUp()
        capture("ref-S1-connection")
        openSettingsRow("Find My & Life360")
        XCTAssertTrue(app.navigationBars["Find My & Life360"].waitForExistence(timeout: 8))
        capture("ref-S3-helpers")
    }

    func testReferenceProblemPicker() {
        launch("direct-wifi-no-reply")
        defer { app.terminate() }
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        openSettingsRow("Report a problem")
        XCTAssertTrue(app.navigationBars["Report a problem"].waitForExistence(timeout: 8))
        capture("ref-B4-form")
        openSettingsRow("What went wrong")
        let other = app.buttons["Something else"].firstMatch
        let found = other.waitForExistence(timeout: 5)
        capture("ref-B5-picker")
        XCTAssertTrue(found)
        other.tap()
        XCTAssertTrue(app.navigationBars["Report a problem"].waitForExistence(timeout: 5))
        capture("ref-B6-other")
    }

    func testReferenceBackupViewer() {
        launch("home-professional-demo")
        defer { app.terminate() }
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        openSettingsRow("Import & export")
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 8))
        capture("ref-B2-entry")
        let help = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Optional online JSON viewer")).firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 6))
        help.tap()
        // Only open the empty help website. Never supply an export or clipboard text.
        let browser = app.webViews.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        capture("ref-B2-viewer")
        XCTAssertTrue(browser || app.buttons["Done"].exists || app.otherElements["SafariViewService"].exists)
    }
}

extension DoctorUITests {
    func testReferenceBackupContents() {
        launch("home-professional-demo")
        defer { app.terminate() }
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        openSettingsRow("Import & export")
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 8))
        openSettingsRow("Backup contents")
        let settings = app.buttons["Settings"].firstMatch
        let presented = settings.waitForExistence(timeout: 6)
        Thread.sleep(forTimeInterval: 0.6)
        capture("ref-B1-backup-contents")
        XCTAssertTrue(presented)
        settings.tap()
        let scope = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup contents'")).firstMatch
        XCTAssertTrue(scope.waitForExistence(timeout: 6))
        XCTAssertTrue((scope.value as? String) == "Settings" || scope.label.contains("Settings"))
        capture("ref-B1-settings-only")
    }
}
