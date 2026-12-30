import XCTest

@MainActor
final class SettingsSearchUITests: XCTestCase {
    private let app = XCUIApplication()

    func testSigningSearchOpensConnectionAndDoctor() {
        continueAfterFailure = false
        launchHistoryFixture()
        defer { app.terminate() }
        tap(app.tabBars.buttons["Settings"])
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable { app.collectionViews.firstMatch.swipeDown() }
        tap(search)
        search.typeText("App Group")
        XCTAssertEqual(search.value as? String, "App Group")
        let connection = app.buttons["settings.connection"]
        ready(connection)
        XCTAssertEqual(app.buttons.matching(identifier: "settings.connection").count, 1)
        capture("settings-signing-01-result")
        connection.tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        let doctor = app.buttons["connection.doctor"]
        reveal(doctor)
        capture("settings-signing-02-connection")
        doctor.tap()
        XCTAssertTrue(app.navigationBars["Connection Doctor"].waitForExistence(timeout: 8))
        let signing = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Extensions & signing")).firstMatch
        reveal(signing)
        capture("settings-signing-03-doctor")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testAppLockSearchAndCancelDeleteAllSavedPins() {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test", "--guided-capture", "--retained-library-item"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-native-library"
        app.launch()
        defer { app.terminate() }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = springboard.alerts.buttons[label]
            if button.exists && button.isHittable { button.tap() }
        }
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 18))
        tap(settings)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable { app.collectionViews.firstMatch.swipeDown() }
        tap(search)
        search.typeText("App Lock")
        XCTAssertEqual(search.value as? String, "App Lock")
        let privacy = app.buttons["Privacy & history"]
        ready(privacy)
        capture("settings-01-app-lock-results")
        privacy.tap()

        let page = app.navigationBars["Privacy & history"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Require Face ID or passcode"].firstMatch.waitForExistence(timeout: 5))
        capture("settings-02-privacy")
        let deletePins = app.buttons["Delete all saved pins…"]
        reveal(deletePins)
        capture("settings-03-saved-library")
        deletePins.tap()
        let warning = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Permanently deletes all saved pins, including those in Recently Deleted."
        )).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("This cannot be undone."))
        let confirm = app.alerts["Delete all saved pins?"]
        let cancel = confirm.buttons["Cancel"]
        ready(cancel)
        let delete = confirm.buttons["Delete"]
        ready(delete)
        XCTAssertFalse(cancel.frame.intersects(delete.frame))
        XCTAssertTrue(app.frame.contains(cancel.frame))
        capture("settings-04-delete-pins-warning")
        cancel.tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
        XCTAssertTrue(page.exists)
        XCTAssertTrue(deletePins.isEnabled)
        capture("settings-05-cancelled")

        tap(app.tabBars.buttons["Library"])
        tap(app.buttons["library.category.pins"])
        ready(app.buttons["Riverside Park"])
        ready(app.buttons["Hudson Greenway"])
        capture("settings-06-saved-pins-kept")
        let deleted = app.buttons["library.recentlyDeleted"]
        reveal(deleted)
        deleted.tap()
        XCTAssertTrue(app.navigationBars["Recently Deleted"].waitForExistence(timeout: 5))
        tap(app.buttons["recentlyDeleted.select"])
        ready(app.buttons["recentlyDeleted.row.Old pin"])
        capture("settings-07-deleted-pin-kept")
    }

    func testRecentHistoryCancelStopAndResumeAcrossRelaunch() {
        continueAfterFailure = false
        defer { app.terminate() }
        launchHistoryFixture()
        previewSavedPin("Riverside Park")
        openPrivacy()
        assertHistory(retention: "Until I delete them", hasRecents: true)
        capture("recents-01-saving")
        tap(retentionPicker)
        for option in ["Until I delete them", "24 hours", "7 days", "30 days"] {
            XCTAssertTrue(app.buttons[option].firstMatch.waitForExistence(timeout: 5), option)
        }
        capture("recents-02-durations")
        tap(app.buttons["7 days"])
        assertHistory(retention: "7 days", hasRecents: true)
        stopSaving(confirm: false)
        assertHistory(retention: "7 days", hasRecents: true)
        capture("recents-04-cancelled")

        launchHistoryFixture(relaunch: true)
        checkRecentPin("Riverside Park", captureAs: "recents-05-kept-after-cancel")
        openPrivacy()
        assertHistory(retention: "7 days", hasRecents: true)
        stopSaving(confirm: true)
        assertHistory(retention: nil, hasRecents: false)
        capture("recents-07-off")

        launchHistoryFixture(relaunch: true)
        checkRecentPin(nil, captureAs: "recents-08-cleared")
        previewSavedPin("Hudson Greenway")
        checkRecentPin(nil, captureAs: "recents-09-no-record-while-off")
        openPrivacy()
        assertHistory(retention: nil, hasRecents: false)
        pressSavingSwitch(currentlyOn: false)
        XCTAssertFalse(app.buttons["Stop saving & clear"].exists)
        assertHistory(retention: "7 days", hasRecents: false)
        capture("recents-10-resumed")

        launchHistoryFixture(relaunch: true)
        checkRecentPin(nil, captureAs: "recents-11-no-restored-history")
        previewSavedPin("Hudson Greenway")
        checkRecentPin("Hudson Greenway", captureAs: "recents-12-new-history")
        openPrivacy()
        assertHistory(retention: "7 days", hasRecents: true)
        capture("recents-13-retention-kept")

        tap(app.tabBars.buttons["Library"])
        ready(app.buttons["Riverside Park"])
        ready(app.buttons["Hudson Greenway"])
        ready(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch)
        capture("recents-14-saved-library-kept")
    }

    func testRecentRouteDeleteFailureRetainsRowAndRetryPersists() {
        continueAfterFailure = false
        defer { app.terminate() }
        launchHistoryFixture(recentRouteDelete: true)
        let rows = app.buttons.matching(identifier: "placeSearch.recentRoute")
        let saved = rows.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        let other = rows.matching(NSPredicate(format: "label CONTAINS %@", "Boathouse"))
        let warning = app.staticTexts["Couldn’t delete this recent route. Try again."]
        func deleteSavedVisit() {
            ready(saved)
            let start = saved.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5))
            let end = saved.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
            tap(app.buttons["Delete"].firstMatch)
        }

        readyButton(app.buttons.matching(identifier: "map.whereTo")).tap()
        ready(saved)
        readyButton(other)
        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(warning.exists)
        capture("recent-route-01-before-delete")
        deleteSavedVisit()
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        ready(saved)
        readyButton(other)
        XCTAssertEqual(rows.count, 2)
        capture("recent-route-02-failed-kept")
        deleteSavedVisit()
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5))
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
        readyButton(other)
        XCTAssertEqual(rows.count, 1)
        capture("recent-route-03-retry")

        launchHistoryFixture(relaunch: true)
        readyButton(app.buttons.matching(identifier: "map.whereTo")).tap()
        readyButton(other)
        XCTAssertEqual(rows.count, 1)
        XCTAssertFalse(saved.exists)
        XCTAssertFalse(warning.exists)
        capture("recent-route-04-reopened")
        tap(app.navigationBars["Where to?"].buttons["Cancel"])
        tap(app.tabBars.buttons["Library"])
        ready(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch)
        capture("recent-route-05-saved-library-kept")
    }

    private var retentionPicker: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Keep recents")).firstMatch
    }

    private var savingSwitch: XCUIElement {
        let row = app.switches["Save recent pins & routes"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let thumb = row.descendants(matching: .switch).firstMatch
        return thumb.exists ? thumb : row
    }

    private func launchHistoryFixture(relaunch: Bool = false, recentRouteDelete: Bool = false, observeRecording: Bool = false) {
        if relaunch { app.terminate() }
        app.launchArguments = ["--elsepin-ui-test", "--guided-capture"]
        if recentRouteDelete { app.launchArguments.append("--recent-route-delete") }
        if observeRecording { app.launchArguments.append("--observe-recording") }
        if relaunch { app.launchArguments.append("--preserve-favorites") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-professional-demo"
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        for label in ["Allow Once", "Allow"] where prompts[label].exists { prompts[label].tap() }
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 18))
    }

    // Choose a local saved match without submitting a provider search or starting travel.
    private func previewSavedPin(_ name: String) {
        readyButton(app.buttons.matching(identifier: "map.whereTo")).tap()
        let query = app.textFields["route.searchField"]
        tap(query)
        query.typeText(name)
        // A route or provider result can start with the same place name.
        // The saved pin's type stays in its label as its address loads.
        let pin = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), Pin")).firstMatch
        tap(pin)
        XCTAssertTrue(app.navigationBars["Where to?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Teleport"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    private func checkRecentPin(_ name: String?, captureAs frame: String) {
        readyButton(app.buttons.matching(identifier: "map.whereTo")).tap()
        ready(app.buttons["placeSearch.dropPin"])
        let pins = app.buttons.matching(identifier: "placeSearch.recentPin")
        if let name {
            XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 5))
            XCTAssertEqual(pins.count, 1)
            XCTAssertTrue(pins.firstMatch.label.hasPrefix(name))
        } else {
            XCTAssertEqual(pins.count, 0)
            XCTAssertFalse(app.staticTexts["Recent pins"].exists)
        }
        capture(frame)
        let page = app.navigationBars["Where to?"]
        tap(page.buttons["Cancel"])
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
    }

    private func openPrivacy() {
        tap(app.tabBars.buttons["Settings"])
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let privacy = app.buttons["Privacy & history"]
        reveal(privacy)
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy & history"].waitForExistence(timeout: 5))
    }

    private func assertHistory(retention: String?, hasRecents: Bool) {
        let control = savingSwitch
        let state = retention == nil ? "0" : "1"
        checkSettingsControl(control, matches: NSPredicate(format: "value == %@", state))
        let trips = app.buttons["privacy.tripHistory"]
        if let retention {
            let picker = retentionPicker
            ready(picker)
            XCTAssertTrue(picker.label.contains(retention) || picker.value as? String == retention)
            ready(trips)
        } else {
            XCTAssertTrue(trips.waitForNonExistence(timeout: 5))
            XCTAssertFalse(retentionPicker.exists)
        }
        let clear = app.buttons["Clear recent pins & routes"]
        XCTAssertTrue(clear.exists)
        XCTAssertEqual(clear.isEnabled, hasRecents)
    }

    private func pressSavingSwitch(currentlyOn: Bool) {
        let control = savingSwitch
        XCTAssertTrue(control.isHittable && control.isEnabled)
        XCTAssertEqual(control.value as? String, currentlyOn ? "1" : "0")
        let x: CGFloat = control.frame.width > 100 ? 0.9 : (currentlyOn ? 0.75 : 0.25)
        control.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).press(forDuration: 0.15)
    }

    private func stopSaving(confirm: Bool) {
        pressSavingSwitch(currentlyOn: true)
        let stop = app.buttons["Stop saving & clear"]
        ready(stop)
        let warning = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "This clears recent pins, recent routes and completed trip summaries."
        )).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("Your saved pins, saved routes and active route are kept."))
        capture(confirm ? "recents-06-confirm" : "recents-03-before-cancel")
        tap(confirm ? stop : app.buttons["Cancel"])
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
    }

    // XCTest defers its first predicate poll by about a second. Start the
    // accessibility query immediately and charge it to the same five seconds.
    private func checkSettingsControl(_ element: XCUIElement, matches predicate: NSPredicate,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        let matched = predicate.evaluate(with: element)
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining >= 0 else {
            capture("settings-control-timeout")
            return XCTFail("Timed out reading \(element) for \(predicate) after \(5 - remaining)s (matched \(matched))",
                           file: file, line: line)
        }
        if matched { return }
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter.wait(for: [wait], timeout: remaining)
        if result != .completed { capture("settings-control-timeout") }
        XCTAssertEqual(result, .completed,
                       "\(element) must satisfy \(predicate)", file: file, line: line)
    }

    // Keep counts and absence checks on the unfiltered rows. For actions,
    // let XCTest resolve the enabled button during its live hit test.
    @discardableResult
    private func readyButton(_ buttons: XCUIElementQuery,
                             file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let button = buttons.matching(NSPredicate(format: "enabled == true")).element
        checkSettingsControl(button, matches: NSPredicate(format: "hittable == true"), file: file, line: line)
        return button
    }

    private func ready(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        // A successful snapshot resolves the element and reads its enabled
        // state in one query. Hit testing still needs the live element.
        let actionable = NSPredicate { _, _ in
            guard let snapshot = try? element.snapshot(), snapshot.isEnabled else { return false }
            return element.isHittable
        }
        checkSettingsControl(element, matches: actionable, file: file, line: line)
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        ready(element, file: file, line: line)
        element.tap()
    }

    private func reveal(_ row: XCUIElement) {
        for _ in 0..<4 {
            if row.exists && row.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        ready(row)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension SettingsSearchUITests {
    func testTimelineMarksOnlyWhileRecordingAndKeepsNoteAfterRelaunch() throws {
        continueAfterFailure = false
        defer { app.terminate() }
        launchHistoryFixture(observeRecording: true)

        let settings = app.navigationBars["Settings"]
        let diagnostics = app.navigationBars["Diagnostics"]
        let timeline = app.navigationBars["Session timeline"]
        let sheet = app.navigationBars["Mark this moment"]
        let mark = app.buttons["Mark this moment"]
        let off = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Recording is off.")).firstMatch
        let note = "Simulator moment " + String(UUID().uuidString.prefix(8))
        let entry = app.cells.containing(.staticText, identifier: note)

        func openDiagnostics() {
            tap(app.tabBars.buttons["Settings"])
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Diagnostics")).firstMatch
            reveal(link)
            link.tap()
            XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
        }

        func recordingSwitch() -> XCUIElement {
            let row = app.switches["Record developer log"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            let thumb = row.descendants(matching: .switch).firstMatch
            return thumb.exists ? thumb : row
        }

        func checkObservers(_ value: String) {
            let readout = app.staticTexts["validation.diagnosticObservers"]
            checkSettingsControl(readout, matches: NSPredicate(format: "label == %@", "\(value)/\(value)"))
        }

        func setRecording(_ value: String) {
            let control = recordingSwitch()
            ready(control)
            if control.value as? String != value {
                let x: CGFloat = control.frame.width > 100 ? 0.9 : 0.5
                control.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
            }
            checkSettingsControl(control, matches: NSPredicate(format: "value == %@", value))
            checkObservers(value)
        }

        func openTimeline() {
            let link = app.buttons["Session timeline"]
            if !link.exists { tap(app.buttons["Log tools"]) }
            tap(link)
            XCTAssertTrue(timeline.waitForExistence(timeout: 5))
            ready(mark)
            XCTAssertFalse(app.buttons["Something went wrong"].exists)
        }

        func backToDiagnostics() {
            tap(timeline.buttons.firstMatch)
            XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
            XCTAssertTrue(timeline.waitForNonExistence(timeout: 5))
            ready(recordingSwitch())
        }

        func checkMarker() {
            // The active timeline refreshes every five seconds. Do not pull to
            // refresh or reopen it to make a newly saved note appear.
            XCTAssertTrue(entry.firstMatch.waitForExistence(timeout: 12))
            XCTAssertEqual(entry.count, 1)
            let row = entry.firstMatch
            XCTAssertTrue(row.staticTexts["Moment you marked"].exists)
            XCTAssertFalse(row.staticTexts["Something went wrong"].exists)
            XCTAssertTrue(row.buttons["Export around this moment"].exists)
        }

        openDiagnostics()
        let original = try XCTUnwrap(recordingSwitch().value as? String)
        XCTAssertTrue(["0", "1"].contains(original))
        setRecording("0")
        capture("timeline-01-recording-off")
        openTimeline()
        XCTAssertTrue(off.waitForExistence(timeout: 8))
        capture("timeline-02-off")
        tap(mark)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let disabled = app.staticTexts["Developer log recording is off. Turn it on in Settings → Diagnostics, then mark a new moment."]
        XCTAssertTrue(disabled.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Moment saved"].exists)
        XCTAssertFalse(app.buttons["Save note"].exists)
        let timestamp = app.staticTexts["The timestamp stays in your local log. You choose whether to export it in Diagnostics."]
        XCTAssertFalse(timestamp.exists)
        capture("timeline-03-recording-required")
        tap(sheet.buttons["Done"])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        backToDiagnostics()

        setRecording("1")
        capture("timeline-04-recording-on")
        openTimeline()
        XCTAssertTrue(off.waitForNonExistence(timeout: 8))
        tap(mark)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Moment saved"].waitForExistence(timeout: 8))
        XCTAssertFalse(disabled.exists)
        let save = app.buttons["Save note"]
        XCTAssertTrue(save.exists)
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(timestamp.exists)
        capture("timeline-05-moment-saved")
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        tap(field)
        field.typeText(note)
        ready(save)
        capture("timeline-06-note")
        save.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 8))
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        checkMarker()
        capture("timeline-07-updated")
        backToDiagnostics()
        // Exercise the live unsubscribe even when this device started with
        // recording enabled. The app must remain open with both observers off.
        setRecording("0")
        XCTAssertEqual(app.state, .runningForeground)
        capture("timeline-07b-recording-stopped")
        if original != "0" { setRecording(original) }
        tap(diagnostics.buttons.firstMatch)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))

        launchHistoryFixture(relaunch: true, observeRecording: true)
        openDiagnostics()
        XCTAssertEqual(recordingSwitch().value as? String, original)
        checkObservers(original)
        openTimeline()
        checkMarker()
        XCTAssertEqual(off.exists, original == "0")
        capture("timeline-08-retained")
        backToDiagnostics()
        XCTAssertEqual(recordingSwitch().value as? String, original)
        tap(diagnostics.buttons.firstMatch)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        capture("timeline-09-back")
    }
}
