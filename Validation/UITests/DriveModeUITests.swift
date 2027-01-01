import XCTest

final class DriveModeUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openDrive(partial: Bool = false, shortGap: Bool = false, imported: Bool = true, liveMap: Bool = false) {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi", "--tour-simple", "--drive-limit-fixture", "--guided-capture"]
        if !imported { app.launchArguments.removeAll { $0 == "--drive-limit-fixture" } }
        if liveMap { app.launchArguments.append("--download-drive-preview") }
        if partial { app.launchArguments.append("--partial-drive-limits") }
        if shortGap { app.launchArguments.append("--short-drive-gap") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-pace-steady"
        app.launch()
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            if spring.buttons[title].exists { spring.buttons[title].tap() }
        }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Library"].tap()
        let drive = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test straight drive'")).firstMatch
        XCTAssertTrue(drive.waitForExistence(timeout: 10))
        drive.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
    }

    func testStartingPointCanDropNewPinAndCancelWithoutChangingRoute() {
        openDrive()
        let start = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label != %@ AND label != %@", "Start", "Start", "Start route"
        )).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        if !start.isHittable { app.swipeUp() }
        start.tap()
        let drop = app.buttons["placeSearch.dropPin"]
        XCTAssertTrue(drop.waitForExistence(timeout: 8))
        XCTAssertTrue(drop.isEnabled)
        drop.tap()
        let use = app.buttons["origin.usePin"]
        XCTAssertTrue(use.waitForExistence(timeout: 8))
        XCTAssertFalse(use.isEnabled)
        let first = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.46))
        first.tap()
        let selected = NSPredicate(format: "exists == true AND enabled == true AND label == 'Use this pin'")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: use)], timeout: 6), .completed)
        let marker = app.descendants(matching: .any)["picker.droppedPin"].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        XCTAssertEqual(marker.frame.midX, first.screenPoint.x, accuracy: 6)
        XCTAssertEqual(marker.frame.midY, first.screenPoint.y, accuracy: 6)
        let second = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.60))
        second.tap()
        XCTAssertEqual(marker.frame.midX, second.screenPoint.x, accuracy: 6)
        XCTAssertEqual(marker.frame.midY, second.screenPoint.y, accuracy: 6)
        capture("starting-point-fresh-pin")
        app.navigationBars["Drop a pin"].buttons["Cancel"].tap()
        XCTAssertTrue(drop.waitForExistence(timeout: 5))
        app.buttons["Use device location"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Device location"].waitForExistence(timeout: 6))
        let waiting = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Getting device location'")).firstMatch
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 8))
        capture("starting-point-location-result")
        let choices = app.buttons.matching(NSPredicate(format: "label == %@", "Drop a pin on map"))
        guard let action = choices.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            return XCTFail("The map fallback must remain available")
        }
        action.tap()
        XCTAssertTrue(app.navigationBars["Drop a pin"].waitForExistence(timeout: 8))
        XCTAssertFalse(use.isEnabled)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.48)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: use)], timeout: 6), .completed)
        use.tap()
        let confirmation = app.alerts.firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        let keep = confirmation.buttons["Keep current path"]
        XCTAssertTrue(keep.isHittable)
        XCTAssertTrue(confirmation.buttons["Recalculate route"].isHittable)
        capture("starting-point-keep-or-recalculate")
        keep.tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Start, Museum Mile"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Destination, Riverside Park"].exists)
        XCTAssertTrue(app.navigationBars["Plan a route"].exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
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

    private func openSpeedFromMenu() {
        let menu = app.buttons["route.actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["route.gapSpeed"].exists)
        XCTAssertFalse(app.buttons["route.targetSpeed"].exists)
        let sheet = app.navigationBars["Mode & speed"]
        XCTAssertFalse(sheet.exists)
        // A predicate lookup can block while the live map changes. Read
        // the whole window once per attempt, as in the active traffic test.
        let window = app.frame
        XCTAssertFalse(window.isEmpty || window.isInfinite)
        let start = ProcessInfo.processInfo.systemUptime
        menu.tap()
        let returned = ProcessInfo.processInfo.systemUptime
        let deadline = returned + 6
        var row: CGRect?
        var reads: [String] = []
        let state = routeControlReadback(timeout: 6, read: {
            let began = ProcessInfo.processInfo.systemUptime
            guard began < deadline else { return "deadline reached between queries" }
            defer { reads.append("finish=\(ProcessInfo.processInfo.systemUptime - returned)") }
            let selection: CGRect?
            do { selection = try app.movementMenuRow(in: window) }
            catch {
                let failure = error as NSError
                let reason = "\(failure.domain) code=\(failure.code)"
                reads.append(reason)
                return reason
            }
            reads.append("snapshot=\(ProcessInfo.processInfo.systemUptime - began)")
            guard let frame = selection else { return "missing, ambiguous, disabled or outside window" }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return "late snapshot" }
            row = frame
            return "ready"
        }, until: { $0 == "ready" })
        let finished = ProcessInfo.processInfo.systemUptime
        print("DRIVE_MENU tap=\(returned - start) lookup=\(finished - returned) state=\(state) \(reads)")
        guard let row, finished <= deadline else {
            capture("active-route-menu-missed")
            return XCTFail("Mode & speed missed the six-second deadline (\(state))")
        }
        let movement = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: row.midX - window.minX, dy: row.midY - window.minY))
        capture("active-route-menu")
        // A second AX hit-point lookup can invalidate a visible menu row
        // while the map moves. Require one actual hit on the measured center
        // to present the previously absent sheet and its speed control.
        movement.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].exists)
        XCTAssertFalse(app.buttons["More options"].exists)
    }

    // Avoid resolving the control again during a tap while the map moves.
    private func tapVisibleDriveAction(_ button: XCUIElement) {
        let window = app.frame
        let row = button.frame
        guard button.isHittable, button.isEnabled, !row.isEmpty, window.contains(row) else {
            return XCTFail("Drive action is not fully visible and enabled: \(button)")
        }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: row.midX - window.minX, dy: row.midY - window.minY)).tap()
    }

    func testTurnOffTrafficDuringDrive() {
        openDrive()
        defer { app.terminate() }
        _ = chooseHeavyTraffic()
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let speed = app.staticTexts["route.activeStatus"]
        XCTAssertTrue(speed.waitForExistence(timeout: 15))
        openSpeedFromMenu()
        let off = app.buttons["Turn off simulated traffic"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 8))
        if !off.isHittable { app.swipeUp() }
        capture("traffic-03-active")
        tapVisibleDriveAction(off)
        XCTAssertTrue(off.waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].exists)
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        openSpeedFromMenu()
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].waitForExistence(timeout: 6))
        XCTAssertFalse(off.exists)
        capture("traffic-04-disabled")
    }

    private func openRoadLimits() {
        let road = app.buttons["route.roadLimits"]
        for _ in 0..<7 {
            if road.exists, road.isHittable, road.frame.maxY < app.buttons["Show route"].frame.minY { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.77))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.35)))
        }
        XCTAssertTrue(road.isHittable)
        road.tap()
        XCTAssertTrue(app.navigationBars["Road limits"].waitForExistence(timeout: 8))
    }

    func testRouteOffersLocalStateMap() {
        openDrive(imported: false)
        defer { app.terminate() }
        openRoadLimits()
        let download = app.buttons["roadLimits.download"]
        XCTAssertTrue(download.waitForExistence(timeout: 10))
        if !download.isHittable { app.swipeUp() }
        XCTAssertTrue(download.label.contains("MB"))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'New York'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("road-limits-state-download")
    }

    func testLiveStateMapDownloadAndReopen() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ELSEPIN_LIVE_MAP"] == "1",
                          "A live GitHub download needs an explicitly selected integration run")
        openDrive(imported: false, liveMap: true)
        defer { app.terminate() }
        openRoadLimits()
        let download = app.buttons["roadLimits.download"]
        XCTAssertTrue(download.waitForExistence(timeout: 12))
        if !download.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["California"].exists)
        capture("california-01-download")
        download.tap()
        let coverage = app.staticTexts["roadLimits.coverage"]
        XCTAssertTrue(coverage.waitForExistence(timeout: 105))
        let label = coverage.label
        XCTAssertTrue(label.contains("mapped"))
        XCTAssertFalse(download.exists)
        capture("california-02-matched")
        app.navigationBars["Road limits"].buttons.firstMatch.tap()
        app.navigationBars["Plan a route"].buttons["Cancel"].tap()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Library"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test straight drive'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        saved.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        openRoadLimits()
        XCTAssertTrue(coverage.waitForExistence(timeout: 12))
        XCTAssertEqual(coverage.label, label)
        XCTAssertFalse(download.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("california-03-reused")
    }

    private func applySavedRoadMap() {
        openRoadLimits()
        let useMap = app.buttons["roadLimits.useSaved"]
        XCTAssertTrue(useMap.waitForExistence(timeout: 6))
        useMap.tap()
        XCTAssertTrue(app.switches["movement.driveSpeedMode"].firstMatch.waitForExistence(timeout: 8))
    }

    func testNoMapSpeedCanBeSetAndResetWithoutClaimingCoverage() {
        openDrive(imported: false)
        defer { app.terminate() }
        openRoadLimits()
        let first = app.buttons["roadLimits.stretch.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        if !first.isHittable { app.swipeUp() }
        first.tap()
        let editor = app.navigationBars["Stretch speed"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let speed = app.staticTexts["movement.targetSpeed"]
        let original = speed.label
        app.buttons["Increase speed"].tap()
        let chosen = speed.label
        XCTAssertNotEqual(chosen, original)
        editor.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Speeds along route"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["roadLimits.coverage"].exists)
        XCTAssertTrue(app.buttons["roadLimits.download"].exists)
        if !first.isHittable { app.swipeUp() }
        first.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(speed.label, chosen)
        app.buttons["roadLimits.stretchReset"].tap()
        XCTAssertEqual(speed.label, original)
        editor.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Speeds along route"].waitForNonExistence(timeout: 6))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testShortGapEstimateIsOptionalAndDoesNotChangeCoverage() {
        openDrive(shortGap: true)
        defer { app.terminate() }
        applySavedRoadMap()
        let first = app.buttons["roadLimits.stretch.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let coverage = app.staticTexts["roadLimits.coverage"].label
        let target = app.staticTexts["movement.targetSpeed"]
        let fallback = target.label
        if !first.isHittable { app.swipeUp() }
        first.tap()
        let editor = app.navigationBars["Stretch speed"]
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        let estimate = app.staticTexts["roadLimits.estimate"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 5))
        XCTAssertTrue(estimate.label.contains("25.0 mph"), estimate.label)
        XCTAssertTrue(app.staticTexts["The limits on both sides match. The limit here could differ."].exists)
        XCTAssertEqual(target.label, fallback)
        capture("road-limits-optional-estimate")
        let useEstimate = app.buttons["roadLimits.useEstimate"]
        XCTAssertTrue(useEstimate.isHittable)
        useEstimate.tap()
        XCTAssertEqual(target.label, "25.0 mph")
        XCTAssertFalse(useEstimate.exists)
        capture("road-limits-chosen-estimate")
        editor.buttons["Done"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["roadLimits.coverage"].label, coverage)
        XCTAssertEqual(target.label, fallback)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testMissingStretchSpeeds() {
        openDrive(partial: true)
        defer { app.terminate() }
        applySavedRoadMap()
        let first = app.buttons["roadLimits.stretch.0"]
        capture("road-limits-partial")
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let coverage = app.staticTexts["roadLimits.coverage"].label
        let target = app.staticTexts["movement.targetSpeed"]
        let fallback = target.label
        capture("road-limits-stretches")
        if !first.isHittable { app.swipeUp() }
        first.tap()
        let editor = app.navigationBars["Stretch speed"]
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        let next = app.buttons["roadLimits.stretchNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 6))
        let length = app.staticTexts["roadLimits.stretchLength"]
        XCTAssertTrue(length.label.contains("mi long") || length.label.contains("ft long"), length.label)
        let number = app.staticTexts["roadLimits.stretchNumber"]
        let initial = number.label
        // The first gap has no recorded speed before it.
        XCTAssertFalse(app.staticTexts["roadLimits.estimate"].exists)
        app.buttons["Increase speed"].tap()
        let chosen = target.label
        XCTAssertNotEqual(chosen, fallback)
        capture("road-limits-stretch-editor")
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertNotEqual(number.label, initial)
        // Matching sides aren't enough for the roughly 1.67 km gap in this fixture.
        XCTAssertFalse(app.staticTexts["roadLimits.estimate"].exists)
        XCTAssertFalse(app.buttons["roadLimits.useEstimate"].exists)
        XCTAssertEqual(target.label, fallback)
        capture("road-limits-long-gap")
        app.buttons["Decrease speed"].tap()
        XCTAssertNotEqual(target.label, fallback)
        app.buttons["roadLimits.stretchReset"].tap()
        XCTAssertEqual(target.label, fallback)
        editor.buttons["Done"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertEqual(target.label, fallback)
        XCTAssertEqual(app.staticTexts["roadLimits.coverage"].label, coverage)
        let distances = app.buttons["Speeds along route"]
        XCTAssertTrue(distances.waitForExistence(timeout: 5))
        if !distances.isHittable { app.swipeDown() }
        distances.tap()
        let distanceList = app.navigationBars["Speeds along route"]
        XCTAssertTrue(distanceList.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[chosen].firstMatch.waitForExistence(timeout: 5))
        capture("road-limits-distances")
        distanceList.buttons.firstMatch.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        let follow = app.switches["movement.driveSpeedMode"].firstMatch
        if !follow.isHittable { app.swipeDown() }
        follow.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 5))
        follow.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        app.navigationBars["Road limits"].buttons.firstMatch.tap()
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let status = app.staticTexts["route.activeStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 14))
        XCTAssertTrue(status.label.contains("Custom speed") && status.label.contains(chosen), status.label)
    }

    private func changeMappedLimits(_ row: XCUIElement, to enabled: Bool) {
        XCTAssertTrue(row.isHittable && row.isEnabled)
        let expected = enabled ? "1" : "0"
        XCTAssertEqual(row.value as? String, enabled ? "0" : "1")
        // Exercise both ends of the row. Restore during travel by touching
        // the actual switch area once, never by tapping again on failure.
        row.coordinate(withNormalizedOffset: CGVector(dx: enabled ? 0.91 : 0.25, dy: 0.5)).tap()
        let value = routeControlReadback(timeout: 6, read: { row.value as? String ?? "missing" },
                                        until: { $0 == expected })
        if value != expected { capture("speed-mode-switch-missed") }
        XCTAssertEqual(value, expected, "Follow mapped limits should switch after one tap")
    }

    func testManualSpeedAndReturnToLimits() {
        // The complete planner and live trip took 668s on an Intel runner.
        // Leave the per-tap timeouts unchanged and allow time for teardown.
        executionTimeAllowance = 900
        openDrive()
        defer { app.terminate() }
        applySavedRoadMap()
        let manual = app.switches["movement.driveSpeedMode"].firstMatch
        let target = app.staticTexts["movement.targetSpeed"]
        let planned = target.label
        capture("speed-mode-01-road-limits")
        XCTAssertEqual(manual.value as? String, "1")
        changeMappedLimits(manual, to: false)
        XCTAssertEqual(manual.value as? String, "0")
        app.buttons["Increase speed"].tap()
        let edited = target.label
        XCTAssertNotEqual(edited, planned)
        capture("speed-mode-02-manual")
        app.navigationBars["Road limits"].buttons.firstMatch.tap()
        let incoming = app.buttons["Movement to Riverside Park"]
        XCTAssertTrue(incoming.waitForExistence(timeout: 6) && incoming.isHittable)
        let movement = incoming.value as? String ?? ""
        XCTAssertTrue(movement == "Drive · \(edited)" || movement.hasPrefix("Drive · \(edited), "), movement)
        capture("speed-mode-02b-target-in-draft")
        incoming.tap()
        let leg = app.navigationBars["Leg movement"]
        XCTAssertTrue(leg.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Planned speed"].exists)
        XCTAssertTrue(app.staticTexts[planned].exists)
        XCTAssertTrue(app.staticTexts["Driving stays at \(edited) until you turn on Follow mapped limits."].exists)
        capture("speed-mode-02c-preserved-plan")
        let back = leg.buttons.matching(NSPredicate(format: "label != 'Done'")).firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(leg.waitForNonExistence(timeout: 6))
        XCTAssertTrue(incoming.waitForExistence(timeout: 6))
        XCTAssertEqual(incoming.value as? String, movement)
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let status = app.staticTexts["route.activeStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 14))
        XCTAssertTrue(status.label.contains("Manual") && status.label.contains(edited), status.label)
        capture("speed-mode-03-moving")
        openSpeedFromMenu()
        XCTAssertTrue(manual.waitForExistence(timeout: 6))
        app.buttons["Increase speed"].tap()
        let live = target.label
        XCTAssertNotEqual(edited, live)
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 6))
        XCTAssertTrue(status.label.contains(live), status.label)
        openSpeedFromMenu()
        let limits = app.switches["movement.driveSpeedMode"].firstMatch
        XCTAssertTrue(limits.waitForExistence(timeout: 6))
        XCTAssertEqual(limits.value as? String, "0")
        capture("speed-mode-03b-manual-sheet")
        changeMappedLimits(limits, to: true)
        let restored = routeControlReadback(timeout: 8, read: { target.label }, until: { $0 == planned })
        XCTAssertEqual(restored, planned, "One tap should restore the planned leg speed")
        XCTAssertEqual(limits.value as? String, "1")
        let detail = app.staticTexts["movement.driveSpeedStatus"]
        XCTAssertTrue(detail.exists)
        XCTAssertEqual(detail.label, "Limited to 25.0 mph here.")
        XCTAssertGreaterThan(detail.frame.minY, limits.frame.minY)
        XCTAssertFalse(app.buttons["More options"].exists)
        capture("speed-mode-04-restored")
        app.navigationBars["Mode & speed"].buttons["Done"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 6))
        XCTAssertTrue(status.label.contains("Road limit · 25.0 mph"), status.label)
        capture("speed-mode-05-mapped")
    }
}

extension DriveModeUITests {
    func testReferenceSpeedMaps() {
        openDrive(imported: false)
        defer { app.terminate() }
        openRoadLimits()
        func openSection(_ title: String) {
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            for _ in 0..<5 {
                if row.exists && row.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(row.isHittable, title)
            row.tap()
        }
        openSection("Manage speed maps")
        let choose = app.buttons["roadLimits.choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 6))
        app.swipeUp()
        capture("ref-R4-manage")
        openSection("Map sources")
        app.swipeUp()
        capture("ref-R5a-sources")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "MotoSema")).firstMatch.exists)
        XCTAssertTrue(choose.isHittable)
        choose.tap()
        let files = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        let ready = files.waitForExistence(timeout: 12)
        Thread.sleep(forTimeInterval: 1)
        capture("ref-R5b-files")
        XCTAssertTrue(ready || app.buttons["Cancel"].exists || app.navigationBars["Recents"].exists)
    }
}
