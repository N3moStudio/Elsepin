import CoreFoundation
import CoreImage
import Foundation
import CoreLocation
import XCTest

/// No AX queries occur here. Output is emitted only after the original waiter returns.
private final class MarkerPredicateObservation: @unchecked Sendable {
    struct Token { let sequence: Int; let start: Int }
    struct Sample {
        let token: Token
        let selectedEnd: Int
        let end: Int
        let selected: Bool
        let previewMatches: Bool
    }
    private let origin = ProcessInfo.processInfo.systemUptime
    private let lock = NSLock()
    private var started = 0
    private var completed = 0
    private var countCapped = false
    private var samples: [Sample] = []

    func milliseconds() -> Int {
        Int(min(max((ProcessInfo.processInfo.systemUptime - origin) * 1_000, 0), 1_200_000))
    }
    func begin() -> Token {
        lock.lock(); defer { lock.unlock() }
        guard started < 65_535 else { countCapped = true; return Token(sequence: 0, start: milliseconds()) }
        started += 1
        return Token(sequence: started, start: milliseconds())
    }
    func finish(_ token: Token, selectedEnd: Int, end: Int, selected: Bool, previewMatches: Bool) {
        guard token.sequence > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        completed += 1
        // Keep the first eight and most recent eight completions, not an unbounded log.
        if samples.count == 16 { samples.remove(at: 8) }
        samples.append(Sample(token: token, selectedEnd: selectedEnd, end: end,
                              selected: selected, previewMatches: previewMatches))
    }
    func emit(journey: String?, target: String, result: XCTWaiter.Result, waitStart: Int, waitEnd: Int) {
        guard let journey, ["marker_active", "marker_idle", "marker_paged"].contains(journey),
              ["held", "moving"].contains(target) else { return }
        let resultName: String
        switch result {
        case .completed: resultName = "completed"
        case .timedOut: resultName = "timed_out"
        case .incorrectOrder: resultName = "incorrect_order"
        case .invertedFulfillment: resultName = "inverted_fulfillment"
        case .interrupted: resultName = "interrupted"
        @unknown default: resultName = "other"
        }
        lock.lock()
        let saved = samples
        let startedCount = started
        let completedCount = completed
        let capped = countCapped
        lock.unlock()
        let rows: [[String: Any]] = saved.sorted { $0.token.sequence < $1.token.sequence }.map { sample in
            ["sequence": sample.token.sequence, "start_ms": sample.token.start,
             "selection_ms": sample.selectedEnd - sample.token.start,
             "preview_ms": sample.end - sample.selectedEnd, "end_ms": sample.end,
             "selected": sample.selected, "preview_evaluated": sample.selected,
             "preview_matches": sample.previewMatches]
        }
        let payload: [String: Any] = [
            "journey": journey, "target": target, "result": resultName,
            "wait_start_ms": waitStart, "wait_end_ms": waitEnd, "wait_ms": waitEnd - waitStart,
            "started_count": startedCount, "completed_count": completedCount,
            "in_flight": startedCount - completedCount, "count_capped": capped,
            "samples_capped": completedCount > 16, "samples": rows
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        FileHandle.standardError.write(Data(("ELSEPIN_MARKER_PREDICATE " + json + "\n").utf8))
    }
}

final class ElsepinFlowUITests: XCTestCase {
    private var app: XCUIApplication!
    private var restoreAccessibility = false
    private var diagnosticJourney: String?
    private var diagnosticStarted = ProcessInfo.processInfo.systemUptime
    private var capturesFinalState = true
    private var clearsInstallationLockOnTearDown = false

    /// Only fixed test phases and elapsed time leave the runner; no UI content.
    private func diagnosticPhase(_ phase: String) {
        guard let diagnosticJourney else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - diagnosticStarted
        let message = String(format: "ELSEPIN_UI_PHASE %@ %@ elapsed_seconds=%.3f\n",
                             diagnosticJourney, phase, elapsed)
        FileHandle.standardError.write(Data(message.utf8))
    }
    override func setUpWithError() throws {
        continueAfterFailure = false
        diagnosticJourney = nil
        diagnosticStarted = ProcessInfo.processInfo.systemUptime
        capturesFinalState = true
        clearsInstallationLockOnTearDown = false
    }
    override func tearDownWithError() throws {
        diagnosticPhase("teardown_begin")
        if let app, app.state == .runningForeground {
            if capturesFinalState {
                diagnosticPhase("teardown_capture_begin")
                capture("final-" + name)
                diagnosticPhase("teardown_capture_complete")
            }
            diagnosticPhase("terminate_begin")
            app.terminate()
        }
        if clearsInstallationLockOnTearDown {
            app.terminate()
            app.launchArguments.append("--reset-welcome-installation-lock")
            app.launch()
            app.terminate()
        }
        // XCTest can abort through Objective-C when continueAfterFailure is false;
        // a Swift defer in the test method is not a reliable cleanup boundary.
        if restoreAccessibility {
            configureAccessibility(false)
            restoreAccessibility = false
        }
        diagnosticPhase("teardown_complete")
    }
    private func launch(_ scenario: String, large: Bool = false, dark: Bool = false, fallback: Bool = false,
                        narrow: Bool = true, cellular: Bool? = nil, cellularHandoff: Bool = false, failClear: Bool = false,
                        traceSpeed: Bool = false, speedResetScope: Bool = false, restorePlan: DriveRestorePlan? = nil,
                        liveSpeedSweep: Bool = false,
                        freshCellular: Bool = false, joystickViewport: Bool = false, joystickNudge: Bool = false,
                        guidedCapture: Bool = false, welcomePairing: Bool = false, retainedLibraryItem: Bool = false,
                        resetWelcomeInstallationLock: Bool = false, seedLegacyWelcomeLock: Bool = false, routeBrowserFixture: Bool = false,
                        simpleDrive: Bool = false, missingPairing: Bool = false, extendedUndo: Bool = false, pairingUIFixture: Bool = false,
                        prepareHold: Bool = false, starredSavedRoute: Bool = false, savedRouteConflict: Bool = false,
                        previewDirection: String? = nil, readRoutePoints: Bool = false, heartbeatCase: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        if starredSavedRoute { app.launchArguments.append("--starred-saved-route") }
        if savedRouteConflict { app.launchArguments.append("--saved-route-conflict") }
        if pairingUIFixture { app.launchArguments.append("--pairing-ui-fixture") }
        if prepareHold { app.launchArguments.append("--prepare-held-session") }
        if let heartbeatCase { app.launchEnvironment["ELSEPIN_HELD_HEARTBEAT"] = heartbeatCase }
        if extendedUndo { app.launchArguments += ["-locus.teleportUndoSeconds", "30"] }
        if missingPairing { app.launchArguments.append("--missing-pairing-fixture") }
        if simpleDrive { app.launchArguments.append("--tour-simple") }
        if readRoutePoints { app.launchArguments.append("--read-route-points") }
        if let previewDirection { app.launchEnvironment["ELSEPIN_PREVIEW_DIRECTION"] = previewDirection }
        if routeBrowserFixture { app.launchArguments.append("--route-browser-fixture") }
        if guidedCapture { app.launchArguments.append("--guided-capture") }
        if welcomePairing { app.launchArguments += ["--welcome-pairing-fixture", "--spotlight-tour"] }
        if seedLegacyWelcomeLock { app.launchArguments.append("--seed-legacy-welcome-lock") }
        if resetWelcomeInstallationLock { app.launchArguments.append("--reset-welcome-installation-lock") }
        if narrow { app.launchArguments.append("--narrow") }
        if large { app.launchArguments.append("--large-text") }
        if dark { app.launchArguments.append("--dark") }
        if fallback { app.launchArguments.append("--accessibility-fallback") }
        if let cellular { app.launchArguments.append(cellular ? "--stop-cellular" : "--stop-wifi") }
        if cellularHandoff { app.launchArguments.append("--cellular-handoff") }
        if failClear { app.launchArguments.append("--fail-clear") }
        if traceSpeed { app.launchArguments.append("--speed-slider-trace") }
        if speedResetScope { app.launchArguments.append("--speed-reset-scope") }
        if liveSpeedSweep { app.launchArguments.append("--live-speed-sweep") }
        if let restorePlan { app.launchArguments.append("--speed-restore-\(restorePlan.rawValue)") }
        if freshCellular { app.launchArguments.append("--fresh-cellular") }
        if joystickViewport { app.launchArguments.append("--joystick-viewport") }
        if joystickNudge { app.launchArguments.append("--joystick-nudge") }
        if retainedLibraryItem { app.launchArguments.append("--retained-library-item") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        if let diagnosticJourney, ["marker_paged", "marker_active", "marker_idle"].contains(diagnosticJourney) {
            app.launchEnvironment["ELSEPIN_MARKER_PROBE_JOURNEY"] = diagnosticJourney
        }
        diagnosticPhase("launch_requested")
        app.launch()
        diagnosticPhase("launch_returned")
        diagnosticPhase("permissions_begin")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let startsSession = scenario.hasPrefix("route-identity-") ||
            ["moving", "paused", "connecting", "failed", "map-pins", "route-search-replacement",
             "route-search-coverage", "route-camera", "route-directions-step", "route-directions-demo", "route-stop-loss"].contains(scenario)
        // A new simulator can present the notification prompt before XCTest
        // obtains its first snapshot of the validation app.
        if startsSession || prepareHold {
            let allow = springboard.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: prepareHold ? 6 : 3) { allow.tap() }
        }
        for label in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using", "Change to Always Allow"] {
            let button = springboard.buttons[label]
            if button.exists { button.tap() }
        }
        diagnosticPhase("permissions_complete")
        diagnosticPhase("banner_wait_begin")
        let banner = app.staticTexts["validation.banner"]
        if !guidedCapture || startsSession {
            XCTAssertTrue(banner.waitForExistence(timeout: 20))
        }
        diagnosticPhase("banner_ready")
        if startsSession {
            let start = app.buttons["validation.start"]
            if !start.isEnabled, springboard.buttons["Allow"].waitForExistence(timeout: 5) {
                springboard.buttons["Allow"].tap()
            }
            // The first cold MapKit accessibility snapshot on the shared Mac
            // can take 20 s. This deadline precedes the simulated session.
            requireValidationStart(start, timeout: scenario.hasPrefix("route-identity-") ? 60 : 10)
            start.tap()
        }
    }
    @discardableResult
    private func capture(_ name: String, layoutEvidence: String? = nil, screen: Bool = false) -> XCUIScreenshot {
        let screenshot = screen ? XCUIScreen.main.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        if let layoutEvidence { captureLayout(layoutEvidence, screenshot) }
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-accessibility-tree"; tree.lifetime = .keepAlways; add(tree)
        return screenshot
    }
    private func captureLayout(_ name: String, _ image: XCUIScreenshot) {
        if name.hasPrefix("guided-") { assertNoDiagnosticBanner(in: image) }
        let attachment = XCTAttachment(data: image.pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    // Check the delivered pixels. Asking XCTest to find a nonexistent AX node
    // during simulator startup can time out before the first screen appears.
    private func assertNoDiagnosticBanner(in screenshot: XCUIScreenshot) {
        guard let image = CIImage(image: screenshot.image) else {
            XCTFail("Could not check the screenshot for a diagnostic banner.")
            return
        }
        let screenWidth = Double(image.extent.width)
        let width = Int(screenWidth * 0.42)
        let height = Int(ceil(image.extent.height * 0.16))
        let bounds = CGRect(x: image.extent.midX - CGFloat(width) / 2,
                            y: image.extent.maxY - CGFloat(height),
                            width: CGFloat(width), height: CGFloat(height))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: width * 4, bounds: bounds,
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var bannerRows = 0
        for y in 0..<height {
            var first = width, last = -1, yellow = 0
            for x in 0..<width {
                let i = (y * width + x) * 4
                if pixels[i] >= 252, (202...217).contains(pixels[i+1]), pixels[i+2] <= 12 {
                    first = min(first, x)
                    last = x
                    yellow += 1
                }
            }
            let span = last - first
            let centered = Double(abs(first + last - width)) < screenWidth * 0.025
            let spanMatches = Double(span) > screenWidth * 0.21 && Double(span) < screenWidth * 0.34
            let matches = centered && spanMatches && Double(yellow) > Double(span) * 0.34
            bannerRows = matches ? bannerRows + 1 : 0
            if bannerRows >= Int((screenWidth * 0.02).rounded()) {
                XCTFail("The yellow simulator diagnostic banner is visible in the product screenshot.")
                return
            }
        }
    }
    private func captureRouteDemo(_ name: String) {
        let instruction = app.buttons["map.routeInstruction"]
        let pause = app.buttons["session.pause"]
        let stop = app.buttons["session.stop"]
        let window = app.windows.firstMatch.frame
        let tabBar = app.tabBars.firstMatch
        capture(name)
        XCTAssertTrue(instruction.isHittable)
        reachable("session.pause"); reachable("session.stop")
        XCTAssertTrue(window.contains(instruction.frame))
        XCTAssertGreaterThanOrEqual(pause.frame.width, 44)
        XCTAssertGreaterThanOrEqual(stop.frame.width, 44)
        XCTAssertFalse(instruction.frame.intersects(pause.frame))
        XCTAssertFalse(instruction.frame.intersects(stop.frame))
        XCTAssertFalse(pause.frame.intersects(stop.frame))
        XCTAssertTrue(tabBar.exists)
        XCTAssertLessThanOrEqual(max(pause.frame.maxY, stop.frame.maxY), tabBar.frame.minY,
                                 "Route actions must clear native navigation")
        print("DEMO_LAYOUT \(name) window=\(window) instruction=\(instruction.frame) pause=\(pause.frame) stop=\(stop.frame) tabs=\(tabBar.frame)")
    }

    private func tapCenter(of frame: CGRect, in window: CGRect) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - window.minX, dy: frame.midY - window.minY)).tap()
    }

    private func confirmStop(waitForFilm: Bool = true) {
        app.buttons["session.stop"].tap()
        acceptStopConfirmation(waitForFilm: waitForFilm)
    }

    private func acceptStopConfirmation(waitForFilm: Bool) {
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Stop spoofing"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        if waitForFilm {
            let film = app.descendants(matching: .any)["session.daisies"].firstMatch
            if film.waitForExistence(timeout: 2) {
                XCTAssertTrue(film.waitForNonExistence(timeout: 24))
            }
        }
    }

    func testStopDaisiesRequireOneFullPlayThenAllowSkipAfterRelaunch() {
        // Resolve the OS notification prompt before starting the held-pin timer.
        launch("hold-relaunch", narrow: false, cellular: false, prepareHold: true)
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        let skip = app.buttons["session.skipFilm"]
        for first in [true, false] {
            let teleport = app.buttons["Teleport"]
            guard teleport.waitForExistence(timeout: 12) else { XCTFail("Missing test pin"); return }
            teleport.tap()
            guard app.staticTexts["Holding location"].waitForExistence(timeout: 12) else {
                XCTFail("Missing held session")
                return
            }
            XCTAssertFalse(film.exists)
            let start = ProcessInfo.processInfo.systemUptime
            confirmStop(waitForFilm: false)
            guard film.waitForExistence(timeout: 6) else { XCTFail("Missing stop film"); return }
            if first {
                XCTAssertFalse(skip.exists)
                Thread.sleep(forTimeInterval: 6)
                XCTAssertTrue(film.exists)
                XCTAssertFalse(skip.exists)
                capture("daisies-first-viewing")
                XCTAssertTrue(film.waitForNonExistence(timeout: 16))
                XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - start, 14)
                app.terminate()
                app.launchArguments.append("--preserve-everyday-test-data")
                app.launch()
            } else {
                XCTAssertTrue(skip.waitForExistence(timeout: 4))
                XCTAssertTrue(skip.isHittable)
                capture("daisies-repeat-viewing")
                skip.tap()
                XCTAssertTrue(film.waitForNonExistence(timeout: 3))
                XCTAssertFalse(app.buttons["session.stop"].exists)
            }
        }
    }

    func testResetReviewShowsLossAndRetentionBeforeConfirming() {
        launch("reset-review", dark: true, narrow: false)
        app.buttons["Wipe everything…"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wipe data, keep setup")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Confirm reset"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Saved pins, routes, named areas, recent history and Recently Deleted."].exists)
        XCTAssertTrue(app.staticTexts["Saved cloud and Windows helper connections. You’ll need to reconnect them."].exists)
        let keptSetup = app.staticTexts["Device pairing, tunnel address and setup progress."]
        if !keptSetup.exists { app.swipeUp() }
        XCTAssertTrue(keptSetup.exists)
        let keptMaps = app.staticTexts["Downloaded speed maps and copies imported from Files."]
        if !keptMaps.isHittable { app.swipeUp() }
        XCTAssertTrue(keptMaps.isHittable)
        capture("reset-review-keep-setup")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Wipe everything"].waitForExistence(timeout: 5))

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wipe everything & restart setup")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Confirm reset"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Device pairing, tunnel address and setup progress. You’ll need to set up Elsepin again."].exists)
        if !keptMaps.isHittable { app.swipeUp() }
        XCTAssertTrue(keptMaps.isHittable)
        XCTAssertFalse(keptSetup.exists)
        capture("reset-review-full")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Wipe everything"].waitForExistence(timeout: 5))
    }

    func testJoystickDirectionMovesExactlyOneStep() throws {
        launch("joystick-presets", narrow: false, joystickNudge: true)
        let up = app.buttons["Move up on map"]
        XCTAssertTrue(up.waitForExistence(timeout: 10))
        up.tap()
        let result = app.staticTexts["Joystick nudge measured"]
        XCTAssertTrue(result.waitForExistence(timeout: 8), app.debugDescription)
        let fields = try XCTUnwrap(result.value as? String).split(separator: ",")
        guard fields.count == 3 else { return XCTFail("Malformed nudge measurement") }
        XCTAssertEqual(fields[0], "1", "A direction tap must issue exactly one movement")
        XCTAssertEqual(fields[1], "true", "Up on a 90° map must move east")
        XCTAssertEqual(try XCTUnwrap(Double(fields[2])), 3 * 0.44704 * 0.25, accuracy: 0.001)
    }

    func testJoystickUsesUsualSpeedsBetweenEditsAndRestarts() throws {
        launch("joystick-presets")
        let result = app.staticTexts["Joystick presets passed"]
        XCTAssertTrue(result.waitForExistence(timeout: 35), app.debugDescription)
        let data = Data(try XCTUnwrap(result.value as? String).utf8)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Double]])
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.compactMap { $0["targetMPH"] }, [3, 85, 90])
        for row in rows {
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(row["acceptedWriteCount"]), 12)
            for field in ["acceptedMPH", "acceptedWritesPerSecond", "medianWriteIntervalMilliseconds",
                          "medianAdapterLatencyMilliseconds"] {
                let value = try XCTUnwrap(row[field])
                XCTAssertTrue(value.isFinite && value > 0, field)
            }
        }
        let evidence = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        evidence.name = "joystick-adapter-measurements"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private func launchRoutes(large: Bool = false, mixedLeg: Bool = false, roadLimits: Bool = false,
                              savedPins: Bool = false, starredSavedRoute: Bool = false) {
        let scenario = mixedLeg ? "route-editing-mixed" : "route-editing"
        let fixture = roadLimits ? "route-editing-limits" : scenario
        launch(savedPins ? "route-editing-saved-pins" : fixture, large: large, narrow: false, starredSavedRoute: starredSavedRoute)
        let report = app.staticTexts["validation.routeRules"]
        let passed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Passed'"), object: report)
        XCTAssertEqual(XCTWaiter.wait(for: [passed], timeout: 20), .completed, report.label)
    }

    func testMapsReviewSavesMixedLegsInOneBuild() throws {
        launchRoutes()
        let initial = try savedSnapshot()
        let requests = try XCTUnwrap(initial["directionsRequests"] as? Int)
        let drive = try XCTUnwrap(initial["usualDrive"] as? Double)
        app.buttons["New drawn route"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        routeControl(app.buttons["route.importMaps"]).tap()
        let link = app.textFields["maps.link"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        link.typeText("https://www.google.com/maps/dir/37.801,-122.349/37.802,-122.345/37.801,-122.341")
        app.buttons["maps.review"].tap()
        let toggle = app.switches["maps.separateLegs"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        routeControl(app.descendants(matching: .any)["maps.leg.1"].firstMatch).tap()
        let modePicker = app.buttons["maps.mode.1"].firstMatch
        routeControl(modePicker).tap()
        XCTAssertTrue(app.buttons["Walk"].waitForExistence(timeout: 5))
        app.buttons["Walk"].tap()
        let slider = app.sliders.matching(NSPredicate(format: "label == %@", "Walk speed in miles per hour")).firstMatch
        routeControl(slider).adjust(toNormalizedSliderPosition: 0.35)
        let speed = try XCTUnwrap(slider.value as? String)
        let walk = try XCTUnwrap(Double(speed.components(separatedBy: " ")[0]))
        capture("maps-mixed-review")
        routeControl(app.buttons["maps.build"]).tap()
        let save = app.buttons["Save route & show"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        save.tap()
        acceptRouteName()
        XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 5))
        let snapshot = try savedSnapshot()
        XCTAssertEqual(snapshot["directionsRequests"] as? Int, requests + 1)
        let trip = try XCTUnwrap(snapshot["saved"] as? [String: Any])
        let legs = try XCTUnwrap(trip["travelSections"] as? [[String: Any]])
        let stop = try XCTUnwrap((trip["stops"] as? [[String: Any]])?.first)
        XCTAssertEqual(stop["waitSeconds"] as? Double, 0)
        XCTAssertEqual(legs.compactMap { $0["mode"] as? String }, ["walk", "drive"])
        XCTAssertEqual(legs.first?["id"] as? String, stop["id"] as? String)
        XCTAssertEqual(try XCTUnwrap(legs.first?["speedMPH"] as? Double), walk, accuracy: 0.11)
        XCTAssertEqual(try XCTUnwrap(legs.last?["speedMPH"] as? Double), drive, accuracy: 0.11)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testMapsLinkReviewBuildsOneDriveWithoutStarting() throws {
        launchRoutes(roadLimits: true)
        let requests = try XCTUnwrap(savedSnapshot()["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        routeControl(app.buttons["route.importMaps"]).tap()
        let link = app.textFields["maps.link"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        link.typeText("https://www.google.com/maps/dir/37.801,-122.349/37.802,-122.345/37.801,-122.341")
        app.buttons["maps.review"].tap()
        XCTAssertTrue(app.navigationBars["Review stops"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["maps.place.1"].exists)
        routeControl(app.buttons["maps.build"]).tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        // The practice button scrolls out with the top map. The persistent
        // Show route footer confirms this drive is still only a preview.
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        routeControl(app.buttons["route.roadLimits"]).tap()
        XCTAssertTrue(app.navigationBars["Road limits"].waitForExistence(timeout: 5))
        let useSaved = app.buttons["roadLimits.useSaved"]
        XCTAssertTrue(useSaved.waitForExistence(timeout: 5))
        XCTAssertEqual(useSaved.label, "Use 2 saved road maps")
        let target = app.staticTexts["movement.targetSpeed"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        let original = target.label
        app.buttons["Increase speed"].tap()
        XCTAssertNotEqual(original, target.label)
        let edited = target.label
        capture("road-speed-01-manual")
        useSaved.tap()
        let gap = app.staticTexts["roadLimits.gap"].firstMatch
        XCTAssertTrue(gap.waitForExistence(timeout: 8))
        XCTAssertEqual(edited, target.label)
        capture("road-speed-02-partial")
        let follow = app.switches["movement.driveSpeedMode"].firstMatch
        XCTAssertTrue(follow.isHittable)
        XCTAssertFalse(app.buttons["roadLimits.turnOff"].exists)
        follow.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Speeds along route"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(gap.exists)
        captureLayout("road-limits-one-speed", app.screenshot())
        follow.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Speeds along route"].waitForExistence(timeout: 5))
        XCTAssertEqual(edited, target.label)
        app.navigationBars["Road limits"].buttons.firstMatch.tap()
        closeRoute()
        XCTAssertEqual(try savedSnapshot()["directionsRequests"] as? Int, requests + 1)
    }

    func testPreviewVisitsStartStopsFinishAndOverview() throws {
        launchRoutes()
        let before = try savedSnapshot()["directionsRequests"] as? Int
        app.buttons["Open saved route"].tap()
        let cycle = app.buttons["planner.cycleStops"]
        XCTAssertTrue(cycle.waitForExistence(timeout: 6))
        let preview = app.buttons["Preview without changing location"]
        XCTAssertTrue(preview.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["planner.searchPlaces"].exists)
        for (step, label) in ["Start", "Stop 1", "Stop 2", "Finish", "Overview", "Start"].enumerated() {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Show " + label), object: cycle)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed)
            XCTAssertGreaterThanOrEqual(cycle.frame.height, 44)
            XCTAssertLessThanOrEqual(cycle.frame.height, 52, "The focus control must stay compact at standard text size")
            XCTAssertGreaterThanOrEqual(cycle.frame.width, 80, "Leave room for the icon and next action")
            XCTAssertTrue(app.frame.contains(cycle.frame))
            XCTAssertFalse(cycle.frame.intersects(preview.frame))
            if step == 0 || step == 2 || step == 4 { captureLayout("preview-focus-\(step)", app.screenshot()) }
            if step < 5 { cycle.tap() }
        }
        app.navigationBars["Plan a route"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 6))
        XCTAssertEqual(try savedSnapshot()["directionsRequests"] as? Int, before)
    }

    func testUnavailableWalkCanSwitchToDrive() throws {
        launchRoutes()
        let before = try XCTUnwrap(savedSnapshot()["directionsRequests"] as? Int)
        app.buttons["Unavailable walk"].tap()
        let retry = app.buttons["Retry directions"]
        XCTAssertTrue(retry.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["planner.searchPlaces"].exists)
        let movement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Movement to ")).firstMatch
        let edit = routeControl(movement)
        let destination = edit.label
        XCTAssertTrue(edit.isEnabled)
        captureLayout("walk-unavailable", app.screenshot())
        edit.tap()
        let drive = app.buttons["Drive"]
        XCTAssertTrue(drive.waitForExistence(timeout: 5))
        drive.tap()
        XCTAssertFalse(app.buttons["Keep path"].exists)
        captureLayout("walk-change-mode", app.screenshot())
        app.navigationBars["Leg movement"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Preview without changing location"].waitForExistence(timeout: 8))
        XCTAssertFalse(retry.exists)
        XCTAssertTrue(app.buttons[destination].exists)
        captureLayout("walk-recovered", app.screenshot())
        app.navigationBars["Plan a route"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 6))
        let after = try savedSnapshot()
        XCTAssertEqual(after["draftMode"] as? String, "drive")
        XCTAssertEqual(after["directionsRequests"] as? Int, before + 2)
    }

    func testDrivingDirectionsWithEBikeDefault() {
        launchRoutes()
        app.buttons["Route defaults"].tap()
        XCTAssertTrue(app.navigationBars["Route defaults"].waitForExistence(timeout: 5))
        app.buttons["speeds.path"].tap()
        app.buttons["Driving"].tap()
        app.buttons["speeds.movement"].tap()
        app.buttons["E-bike"].tap()
        captureLayout("defaults-01-driving-ebike", app.screenshot())
        app.navigationBars["Route defaults"].buttons["Done"].tap()
        app.buttons["New planned route"].tap()
        let leg = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Movement to ")).firstMatch
        XCTAssertTrue(leg.waitForExistence(timeout: 8))
        let value = leg.value as? String ?? ""
        XCTAssertTrue(value.contains("E-bike") && value.contains("Driving route"), value)
        XCTAssertFalse(app.buttons["route.roadLimits"].exists)
        captureLayout("defaults-02-new-route", app.screenshot())
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testRoadLimitsAppearAfterSwitchingABikeLegToDrive() {
        launchRoutes()
        app.buttons["Open saved route"].tap()
        let leg = app.buttons["Movement to Test cafe"]
        routeControl(leg).tap()
        app.buttons["E-bike"].tap()
        routeControl(app.buttons["Keep path"]).tap()
        app.navigationBars["Leg movement"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        XCTAssertTrue((routeControl(leg).value as? String)?.contains("E-bike") == true)
        leg.tap()
        app.buttons["Drive"].tap()
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        app.buttons["New directions"].tap()
        app.navigationBars["Leg movement"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        let road = routeControl(app.buttons["route.roadLimits"])
        XCTAssertTrue(road.label.contains("Road speed limits"))
        captureLayout("road-limits-01-mixed-leg", app.screenshot())
        road.tap()
        let page = app.navigationBars["Road limits"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let target = app.staticTexts["movement.targetSpeed"]
        XCTAssertEqual(target.label, "85.0 mph")
        app.buttons["Increase speed"].tap()
        XCTAssertEqual(target.label, "86.0 mph")
        captureLayout("road-limits-02-adjust-target", app.screenshot())
        page.buttons.firstMatch.tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Plan a route"].exists)
        // The leg is above Road speed limits and can be unmounted by List.
        let updated = routeControl(leg, towardTopWhenMissing: true)
        XCTAssertTrue(updated.isHittable)
        XCTAssertTrue((updated.value as? String)?.contains("Drive · 86.0 mph") == true)
        captureLayout("road-limits-03-updated-leg", app.screenshot())
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testNextRouteAndSmoothingExplainTheirActions() {
        launchRoutes()
        app.buttons["Open saved route"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        let next = routeControl(app.buttons["route.next"])
        XCTAssertEqual(next.value as? String, "None")
        captureLayout("planner-next-route", app.screenshot())
        next.tap()
        let editor = app.navigationBars["Next route"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let start = app.buttons["nextRoute.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.pickerWheels.firstMatch.exists)
        captureLayout("next-route-manual", app.screenshot())
        start.tap()
        app.buttons["After a delay"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 4))
        captureLayout("next-route-delay", app.screenshot())
        start.tap()
        app.buttons["On arrival"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForNonExistence(timeout: 4))
        captureLayout("next-route-arrival", app.screenshot())
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        let options = routeControl(app.buttons["Options"])
        captureLayout("planner-options-closed", app.screenshot())
        options.tap()
        let help = routeControl(app.buttons["About smooth route movement"])
        let smoothing = app.switches["Smooth route movement"].firstMatch
        XCTAssertTrue(smoothing.waitForExistence(timeout: 4))
        let original = smoothing.value as? String
        XCTAssertNotNil(original)
        XCTAssertFalse(app.buttons["Draw an exact path"].exists)
        captureLayout("planner-options-open", app.screenshot())
        help.tap()
        let info = app.alerts["Smooth route movement"]
        XCTAssertTrue(info.waitForExistence(timeout: 4))
        captureLayout("planner-smoothing-info", app.screenshot())
        info.buttons["OK"].tap()
        XCTAssertTrue(info.waitForNonExistence(timeout: 4))
        XCTAssertEqual(smoothing.value as? String, original)
        routeControl(options).tap()
        XCTAssertTrue(help.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.navigationBars["Plan a route"].exists)
    }

    func testSecondaryRouteMapsReuseGeometryAndKeepControls() throws {
        launchRoutes()
        let requests = try XCTUnwrap(savedSnapshot()["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 5))

        let preview = app.buttons["Preview without changing location"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        let practice = app.navigationBars["Route preview"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        let seek = app.sliders["Preview position"]
        let start = seek.value as? String
        seek.adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertNotEqual(seek.value as? String, start)
        practice.buttons["Done"].tap()

        routeControl(app.buttons["Stop and route options"]).tap()
        app.buttons["Pause on this path"].tap()
        let pause = app.navigationBars["Pause along path"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        let position = app.sliders["Stop position along route"]
        let midpoint = position.value as? String
        position.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertNotEqual(position.value as? String, midpoint)
        pause.buttons.element(boundBy: 0).tap()

        routeControl(app.buttons["Options"]).tap()
        let movePlaces = routeControl(app.buttons["Move places on map"])
        captureLayout("planner-options-full-rows", app.screenshot())
        XCTAssertGreaterThan(movePlaces.frame.width, app.frame.width * 0.60)
        movePlaces.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let editor = app.navigationBars["Edit route on map"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        app.buttons["Add stop"].tap()
        XCTAssertTrue(app.staticTexts["Tap the map to add a stop"].exists)
        app.buttons["Cancel add"].tap()
        let handle = app.descendants(matching: .any)["waypoint.start"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let original = handle.frame
        captureLayout("route-map-before-drag", app.screenshot())
        let center = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let delta = CGVector(dx: original.midX < app.frame.midX ? 53 : -53,
                             dy: original.midY < app.frame.midY ? 46 : -46)
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(delta))
        XCTAssertEqual(handle.frame.midX, original.midX + delta.dx, accuracy: 6)
        XCTAssertEqual(handle.frame.midY, original.midY + delta.dy, accuracy: 6)
        captureLayout("route-map-after-drag", app.screenshot())
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertEqual(handle.frame.midX, original.midX, accuracy: 3)
        XCTAssertEqual(handle.frame.midY, original.midY, accuracy: 3)
        XCTAssertFalse(undo.isEnabled, "A continuous drag should create exactly one edit")
        captureLayout("route-map-after-undo", app.screenshot())
        editor.buttons["Done"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 5))
        closeRoute()
        XCTAssertEqual(try savedSnapshot()["directionsRequests"] as? Int, requests)
    }

    func testLiveAppleCyclingDirections() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ELSEPIN_LIVE_CYCLING"] == "1",
                          "Only an explicitly selected run may contact Apple Maps")
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "live-cycling"
        app.launch()
        let result = app.staticTexts["validation.cyclingResult"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'Complete'"), object: result)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 110), .completed)
        let output = result.label
        print("CYCLING_CHECK " + output)
        capture("cycling-mapkit")
        XCTAssertTrue(output.contains("NY ride ") && output.contains("CA ride "), output)
    }

    func testLargeTripLibraryRenamePreservesOrderedHistory() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "library-rename-latency"
        app.launch()
        let report = app.staticTexts["validation.libraryRename"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "label BEGINSWITH 'Passed ' OR label BEGINSWITH 'Failed'"), object: report)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
        let result = report.label
        print("LIBRARY_RENAME_TRACE \(result)")
        guard result.hasPrefix("Passed ") else { return XCTFail(result) }
        let fields = try JSONDecoder().decode([String: Int].self, from: Data(result.dropFirst(7).utf8))
        XCTAssertEqual(fields["trips"], 50)
        XCTAssertEqual(fields["versions"], 150)
        XCTAssertEqual(fields["points"], 1_000)
        for key in ["first", "second", "repeat"] {
            XCTAssertGreaterThan(try XCTUnwrap(fields[key + "_bytes"]), 8_000_000)
            XCTAssertGreaterThan(try XCTUnwrap(fields[key + "_us"]), 0)
        }
        XCTAssertEqual(try XCTUnwrap(fields["repeat_replaced"]), 0, "An unchanged route name replaced Trips.json")
    }

    func testLargeRouteGeometryIsReusedOnReopen() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "geometry-latency"
        app.launch()
        let report = app.staticTexts["validation.geometryLatency"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'Passed' OR label BEGINSWITH 'Failed'"), object: report)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
        print("GEOMETRY_LATENCY \(report.label)")
        XCTAssertTrue(report.label.hasPrefix("Passed"), report.label)
    }

    private func routeControl(_ element: XCUIElement, towardTopWhenMissing: Bool = false) -> XCUIElement {
        for _ in 0..<9 {
            var bottom = app.frame.maxY - 60
            for label in ["Show route", "Save route & show", "End route"] {
                let action = app.buttons[label]
                if action.exists && action.isHittable { bottom = min(bottom, action.frame.minY - 24) }
            }
            let top = app.frame.minY + 150
            // XCTest can call a partially covered row hittable even though
            // its center lies beneath the sticky preview or playback controls.
            if element.exists && element.isHittable && element.frame.minY >= top && element.frame.maxY <= bottom { return element }
            let isAbove = element.exists ? element.frame.minY < top : towardTopWhenMissing
            if app.launchArguments.contains("--large-text") {
                // The fixed Show route footer can reach the usual swipe start.
                // Stay in the exposed scroll band and outside the preview map.
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let x = app.frame.width - 8
                let upper = origin.withOffset(CGVector(dx: x, dy: top - app.frame.minY + 24))
                let lower = origin.withOffset(CGVector(dx: x, dy: bottom - app.frame.minY - 12))
                (isAbove ? upper : lower).press(forDuration: 0.05, thenDragTo: isAbove ? lower : upper)
                continue
            }
            // Start on the list below the map, not inside the pannable preview.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: isAbove ? 0.35 : 0.77))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: isAbove ? 0.77 : 0.35)))
        }
        XCTAssertTrue(element.exists && element.isHittable, "Unreachable route control: \(element)")
        return element
    }

    private func savedSnapshot() throws -> [String: Any] {
        app.buttons["Read saved data"].tap()
        let text = app.staticTexts["validation.savedSnapshot"].label
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(value["loadError"] as? String, "")
        return value
    }

    private func savedTrip() throws -> [String: Any] {
        try XCTUnwrap(savedSnapshot()["saved"] as? [String: Any])
    }

    private func closeRoute() {
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 5))
    }

    private func saveRouteChanges() {
        routeControl(app.buttons["Save changes"]).tap()
        acceptRouteName()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 5))
    }

    private func acceptRouteName() {
        let save = app.alerts["Save trip"].buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)
        save.tap()
    }

    func testRouteNameSuggestionCancelSaveAndRename() throws {
        launchRoutes()
        let count = try XCTUnwrap(savedSnapshot()["count"] as? Int)
        app.buttons["New drawn route"].tap()
        let finish = app.buttons["Save route & show"]
        XCTAssertTrue(finish.waitForExistence(timeout: 8))
        func labelEndpoint(_ old: String, as new: String) {
            routeControl(app.buttons["Options for " + old]).tap()
            let edit = app.buttons["Label in this route"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            XCTAssertTrue(edit.isEnabled && !edit.frame.isEmpty && app.frame.contains(edit.frame))
            tapCenter(of: edit.frame, in: app.frame)
            let prompt = app.alerts["Label in this route"]
            let input = prompt.textFields.firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            XCTAssertEqual(input.value as? String, old)
            input.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + new)
            XCTAssertEqual(input.value as? String, new)
            prompt.buttons["Save"].tap()
            XCTAssertTrue(app.buttons["Options for " + new].waitForExistence(timeout: 5))
        }
        labelEndpoint("Path start", as: "Columbus Circle")
        labelEndpoint("Path end", as: "Bow Bridge")
        let suggestion = "Columbus Circle → Bow Bridge"
        let custom = "Bow Bridge walk"
        let alert = app.alerts["Save trip"]
        let field = alert.textFields.firstMatch
        let save = alert.buttons["Save"]
        let summarySave = routeControl(app.buttons["Save route"])
        capture("route-01-01-library-draft")
        summarySave.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.placeholderValue, suggestion)
        field.tap()
        XCTAssertEqual(field.placeholderValue, suggestion)
        XCTAssertTrue(save.isEnabled)
        capture("route-01-02-focused-suggestion")
        field.typeText(custom)
        XCTAssertEqual(field.value as? String, custom)
        capture("route-01-03-custom")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: custom.count))
        XCTAssertEqual(field.placeholderValue, suggestion)
        XCTAssertTrue(save.isEnabled)
        capture("route-01-04-erased")
        let overLimit = String(repeating: "9", count: 41)
        field.typeText(overLimit)
        XCTAssertEqual(field.value as? String, overLimit)
        XCTAssertFalse(save.isEnabled)
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(save.isEnabled)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(summarySave.isHittable && finish.isHittable)
        XCTAssertFalse(app.buttons["Save changes"].exists)
        capture("route-01-05-cancelled")
        finish.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.placeholderValue, suggestion)
        acceptRouteName()
        XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 8))
        let snapshot = try savedSnapshot()
        XCTAssertEqual(snapshot["count"] as? Int, count + 1)
        let saved = try XCTUnwrap(snapshot["saved"] as? [String: Any])
        let id = try XCTUnwrap(saved["id"] as? String)
        XCTAssertEqual(saved["name"] as? String, suggestion)
        app.buttons["Reopen last saved route"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 8))
        routeControl(app.buttons["Save changes"]).tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, suggestion)
        capture("route-01-06-saved-name")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: suggestion.count))
        // Let SwiftUI propagate the final deletion to the native alert.
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 5), .completed)
        XCTAssertFalse(save.isEnabled)
        field.typeText(custom)
        XCTAssertEqual(field.value as? String, custom)
        acceptRouteName()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 5))
        capture("route-01-07-renamed")
        closeRoute()
        let after = try savedSnapshot()
        XCTAssertEqual(after["count"] as? Int, count + 1)
        let renamed = try XCTUnwrap(after["saved"] as? [String: Any])
        XCTAssertEqual(renamed["id"] as? String, id)
        XCTAssertEqual(renamed["name"] as? String, custom)
        XCTAssertEqual(renamed["originName"] as? String, "Columbus Circle")
        XCTAssertEqual(renamed["destinationName"] as? String, "Bow Bridge")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    @discardableResult private func setVisibleSpeed(_ mode: String, position: CGFloat) throws -> Double {
        let slider = routeControl(app.sliders["\(mode) speed in miles per hour"])
        slider.adjust(toNormalizedSliderPosition: position)
        let text = try XCTUnwrap(slider.value as? String)
        return try XCTUnwrap(Double(text.components(separatedBy: " ")[0]))
    }

    private func setDriveSpeedToMaximum() {
        let slider = routeControl(app.sliders["Drive speed in miles per hour"])
        slider.adjust(toNormalizedSliderPosition: 0.5)
        // Normalized adjustments can stop short of the last value. Drag
        // the thumb to the edge of the control.
        let center = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let edge = slider.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: edge)
        XCTAssertEqual(slider.value as? String, "90.0 mph")
    }

    func testUsualSpeedsApplyToNewRoutesAndPersist() throws {
        launchRoutes()
        app.buttons["Route defaults"].tap()
        // XCUITest's normalized slider drag stops short of the track ends, so this
        // check uses a mid-range usual speed; RouteInteractionTests covers the bounds.
        let walk = try setVisibleSpeed("Walk", position: 0.9)
        XCTAssertGreaterThan(walk, 1)
        XCTAssertLessThan(walk, 6)
        capture("24-settings-walk-usual-speed")
        app.buttons["Done"].tap()
        XCTAssertEqual(try XCTUnwrap(savedSnapshot()["usualWalk"] as? Double), walk, accuracy: 0.05)
        for action in ["New drawn route", "New planned route"] {
            app.buttons[action].tap()
            let save = app.buttons["Save route & show"]
            XCTAssertTrue(save.waitForExistence(timeout: 5))
            let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: save)
            XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
            capture("25-" + action)
            save.tap()
            acceptRouteName()
            XCTAssertTrue(app.buttons["Read saved data"].waitForExistence(timeout: 5))
            let saved = try savedTrip()
            XCTAssertEqual(try XCTUnwrap(saved["speedMPH"] as? Double), walk, accuracy: 0.05)
            XCTAssertEqual(saved["mode"] as? String, "walk")
            app.buttons["Reopen last saved route"].tap()
            closeRoute()
            XCTAssertEqual(try XCTUnwrap(savedSnapshot()["draftSpeed"] as? Double), walk, accuracy: 0.05)
        }
        // A previously saved route must keep its assigned speed, not take 6.
        app.buttons["Open saved route"].tap()
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        XCTAssertTrue(app.staticTexts["1.4 mph"].exists)
        capture("26-existing-speed-preserved")
    }

    func testSavedLegModeAndCustomSpeedsSurviveReopening() throws {
        launchRoutes()
        let snapshotBefore = try savedSnapshot()
        let before = try XCTUnwrap(snapshotBefore["saved"] as? [String: Any])
        let requestsBefore = try XCTUnwrap(snapshotBefore["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        app.buttons["Drive"].tap()
        XCTAssertTrue(app.staticTexts["85.0 mph"].exists)
        XCTAssertEqual(app.staticTexts["leg.currentPath"].label, "Walk/Run path")
        let keepPath = routeControl(app.buttons["Keep path"])
        XCTAssertTrue(keepPath.isSelected)
        capture("leg-walk-to-drive-inline")
        keepPath.tap()
        setDriveSpeedToMaximum()
        let drive = 90.0
        capture("27-custom-drive-leg")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        let keptDrive = routeControl(app.buttons["Movement to Test cafe"])
        XCTAssertEqual(keptDrive.value as? String, "Drive · 90.0 mph, Walking path")
        XCTAssertTrue(app.staticTexts["Walking paths · Mode set by leg"].exists)
        capture("27b-kept-path-before-second-leg")
        routeControl(app.buttons["Movement to Test pond"]).tap()
        app.buttons["E-bike"].tap()
        XCTAssertTrue(app.staticTexts["31.0 mph"].exists)
        routeControl(app.buttons["Keep path"]).tap()
        let bike = try setVisibleSpeed("E-bike", position: 0.35)
        app.buttons["Done"].tap()
        saveRouteChanges()
        closeRoute()
        let snapshotAfter = try savedSnapshot()
        let saved = try XCTUnwrap(snapshotAfter["saved"] as? [String: Any])
        XCTAssertEqual(snapshotAfter["directionsRequests"] as? Int, requestsBefore)
        let originalPoints = try XCTUnwrap(before["points"] as? [[String: Any]])
        let keptPoints = try XCTUnwrap(saved["points"] as? [[String: Any]])
        XCTAssertEqual(keptPoints as NSArray, originalPoints as NSArray)
        XCTAssertEqual(saved["id"] as? String, before["id"] as? String)
        let sections = try XCTUnwrap(saved["travelSections"] as? [[String: Any]])
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[0]["mode"] as? String, "drive")
        XCTAssertEqual(try XCTUnwrap(sections[0]["speedMPH"] as? Double), drive, accuracy: 0.11)
        XCTAssertEqual(sections[1]["mode"] as? String, "eBike")
        XCTAssertEqual(try XCTUnwrap(sections[1]["speedMPH"] as? Double), bike, accuracy: 0.11)
        app.buttons["Reopen last saved route"].tap()
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        XCTAssertEqual(try XCTUnwrap(Double((app.sliders.firstMatch.value as? String ?? "").components(separatedBy: " ")[0])), drive, accuracy: 0.11)
        capture("28-reopened-custom-drive-speed")
        app.buttons["Done"].tap()
        let keptBike = routeControl(app.buttons["Movement to Test pond"])
        let bikeLabel = try XCTUnwrap(keptBike.value as? String)
        XCTAssertTrue(bikeLabel.hasPrefix("E-bike · ") && bikeLabel.hasSuffix("mph, Walking path"), bikeLabel)
        XCTAssertTrue(app.staticTexts["Bikes follow walking paths. Check for stairs or bike restrictions."].exists)
        captureLayout("29-reopened-path-and-speed", app.screenshot())
        keptBike.tap()
        XCTAssertEqual(try XCTUnwrap(Double((app.sliders.firstMatch.value as? String ?? "").components(separatedBy: " ")[0])), bike, accuracy: 0.11)
        capture("29-reopened-custom-ebike-speed")
    }

    func testAddStopIncludesUnstarredSavedPinsAndPreservesExistingRoute() throws {
        launchRoutes(savedPins: true)
        let before = try savedSnapshot()
        let original = try XCTUnwrap(before["saved"] as? NSDictionary)
        let requests = try XCTUnwrap(before["directionsRequests"] as? Int)
        let planner = app.navigationBars["Plan a route"]
        let addStop = app.buttons["Add stop"]
        let originalPond = app.buttons["Stop 2, Test pond"]
        let inserted = app.buttons["Stop 2, Willow arch"]
        func selectPin(_ step: String) -> XCUIElement {
            routeControl(addStop).tap()
            XCTAssertTrue(app.navigationBars["Find a stop"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["Coffee"].waitForExistence(timeout: 8))
            let cedar = app.buttons["Cedar overlook"]
            let willow = app.buttons["Willow arch"]
            let birch = revealLayoutElement(app.buttons["Birch bridge"])
            XCTAssertTrue(cedar.isHittable && willow.isHittable)
            XCTAssertLessThan(cedar.frame.maxY, willow.frame.midY)
            XCTAssertLessThan(willow.frame.maxY, birch.frame.midY)
            XCTAssertFalse(app.buttons["Distant station"].exists)
            captureLayout("saved-stop-\(step)-picker", app.screenshot())
            willow.tap()
            let confirm = app.alerts["Recalculate this path?"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 8))
            XCTAssertTrue(confirm.buttons["Keep current path"].isHittable)
            XCTAssertTrue(confirm.buttons["Recalculate route"].isHittable)
            captureLayout("saved-stop-\(step)-confirm", app.screenshot())
            return confirm
        }

        app.buttons["Open saved route"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 5))
        XCTAssertTrue(routeControl(originalPond).exists)
        captureLayout("saved-stop-01-original", app.screenshot())
        let keep = selectPin("02")
        keep.buttons["Keep current path"].tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
        XCTAssertTrue(routeControl(originalPond).exists)
        XCTAssertFalse(inserted.exists)
        captureLayout("saved-stop-03-kept", app.screenshot())

        let recalculate = selectPin("04")
        recalculate.buttons["Recalculate route"].tap()
        XCTAssertTrue(recalculate.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        XCTAssertTrue(routeControl(inserted).isHittable)
        XCTAssertTrue(routeControl(app.buttons["Wait at Willow arch, 1 min"]).exists)
        captureLayout("saved-stop-05-edited", app.screenshot())
        XCTAssertTrue(routeControl(app.buttons["Stop 3, Test pond"]).exists)
        XCTAssertTrue(routeControl(app.buttons["Save changes"]).isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        captureLayout("saved-stop-05a-before-cancel", app.screenshot())
        closeRoute()

        let after = try savedSnapshot()
        XCTAssertEqual(after["directionsRequests"] as? Int, requests + 1)
        XCTAssertEqual(after["count"] as? Int, before["count"] as? Int)
        XCTAssertEqual(try XCTUnwrap(after["saved"] as? NSDictionary), original)
        app.buttons["Reopen last saved route"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 5))
        XCTAssertTrue(routeControl(originalPond).exists)
        XCTAssertFalse(inserted.exists)
        captureLayout("saved-stop-06-reopened", app.screenshot())
        closeRoute()
    }

    func testPassThroughStopCancelsAndPersistsAfterReopening() throws {
        launchRoutes()
        let beforeSnapshot = try savedSnapshot()
        let before = try XCTUnwrap(beforeSnapshot["saved"] as? [String: Any])
        let beforeStops = try XCTUnwrap(before["stops"] as? [[String: Any]])
        XCTAssertEqual(beforeStops.count, 2)
        let fixed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wait at Test cafe,")).firstMatch
        let pass = app.buttons["Wait at Test cafe, Pass through"]
        let waitEditor = app.navigationBars["Wait at stop"]
        let preset = app.buttons["Pass through without waiting"]

        app.buttons["Open saved route"].tap()
        routeControl(fixed).tap()
        XCTAssertTrue(waitEditor.waitForExistence(timeout: 5))
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(preset.frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["Wait 15 sec"].frame.height, 44)
        captureLayout("pass-through-before-cancel", app.screenshot())
        preset.tap()
        waitEditor.buttons["Cancel"].tap()
        XCTAssertTrue(fixed.waitForExistence(timeout: 5))
        XCTAssertFalse(pass.exists)
        routeControl(fixed).tap()
        XCTAssertTrue(waitEditor.waitForExistence(timeout: 5))
        preset.tap()
        waitEditor.buttons["Done"].tap()
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        saveRouteChanges()
        closeRoute()

        let afterSnapshot = try savedSnapshot()
        let after = try XCTUnwrap(afterSnapshot["saved"] as? [String: Any])
        let afterStops = try XCTUnwrap(after["stops"] as? [[String: Any]])
        XCTAssertEqual(afterStops.count, 2)
        XCTAssertEqual(afterSnapshot["count"] as? Int, beforeSnapshot["count"] as? Int)
        XCTAssertEqual(afterSnapshot["directionsRequests"] as? Int, beforeSnapshot["directionsRequests"] as? Int)
        XCTAssertEqual(after["id"] as? String, before["id"] as? String)
        XCTAssertEqual(after["points"] as? NSArray, before["points"] as? NSArray)
        XCTAssertEqual(afterStops[0]["id"] as? String, beforeStops[0]["id"] as? String)
        XCTAssertEqual(afterStops[0]["name"] as? String, "Test cafe")
        XCTAssertEqual(afterStops[0]["metres"] as? Double, beforeStops[0]["metres"] as? Double)
        XCTAssertEqual(afterStops[0]["waitSeconds"] as? Double, 0)
        XCTAssertEqual(afterStops[1] as NSDictionary, beforeStops[1] as NSDictionary)

        app.buttons["Reopen last saved route"].tap()
        routeControl(pass).tap()
        XCTAssertTrue(waitEditor.waitForExistence(timeout: 5))
        XCTAssertTrue(preset.isSelected)
        capture("reopened-saved-pass-through-stop")
    }

    func testInlineLegPathChoiceResetsAndBackDiscardsAtLargestText() throws {
        launchRoutes(large: true)
        let requestsBefore = try XCTUnwrap(savedSnapshot()["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        let previewHeading = app.staticTexts["Route preview"]
        let searchAroundPreview = app.buttons["planner.searchPlaces"]
        XCTAssertTrue(previewHeading.waitForExistence(timeout: 5))
        XCTAssertFalse(searchAroundPreview.exists)
        capture("route-preview-largest-text")
        let moveToCafe = app.buttons["Movement to Test cafe"]
        routeControl(moveToCafe).tap()
        let drive = app.buttons["Drive"]
        let walk = app.buttons["Walk"]
        let keepPath = app.buttons["Keep path"]
        let newDirections = app.buttons["New directions"]

        routeControl(drive).tap()
        XCTAssertTrue(routeControl(keepPath).isSelected)
        XCTAssertFalse(app.segmentedControls.buttons["Keep path"].exists)
        capture("leg-walk-to-drive-inline-largest-text")
        XCTAssertGreaterThanOrEqual(keepPath.frame.height, 44)
        // Adjacent rows can report their shared edge with different floating-point rounding.
        XCTAssertGreaterThanOrEqual(newDirections.frame.minY + 0.001, keepPath.frame.maxY)
        let scopeNote = app.staticTexts["Only the movement and speed change."]
        XCTAssertTrue(routeControl(scopeNote).isHittable)
        capture("leg-walk-to-drive-inline-largest-text-scrolled")

        routeControl(keepPath).tap()
        XCTAssertTrue(keepPath.isSelected)
        routeControl(walk).tap()
        XCTAssertTrue(newDirections.waitForNonExistence(timeout: 5))
        routeControl(drive).tap()
        XCTAssertTrue(routeControl(keepPath).isSelected)
        let back = app.navigationBars["Leg movement"].buttons.matching(NSPredicate(format: "label != 'Done'")).firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))

        routeControl(moveToCafe).tap()
        XCTAssertTrue(walk.isSelected)
        XCTAssertFalse(newDirections.exists)
        back.tap()
        closeRoute()
        XCTAssertEqual(try savedSnapshot()["directionsRequests"] as? Int, requestsBefore)
    }

    func testInlineNewLegDirectionsRecalculatesOnceAndPreservesSavedStops() throws {
        launchRoutes()
        let snapshotBefore = try savedSnapshot()
        let before = try XCTUnwrap(snapshotBefore["saved"] as? [String: Any])
        XCTAssertNil(before["favorite"], "Start with a saved route that has never been starred")
        let requestsBefore = try XCTUnwrap(snapshotBefore["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        app.buttons["Drive"].tap()
        let newDirections = routeControl(app.buttons["New directions"])
        let keep = app.buttons["Keep path"]
        XCTAssertTrue(keep.isSelected)
        XCTAssertLessThan(keep.frame.midX, newDirections.frame.midX)
        captureLayout("leg-keep-original-path", app.screenshot())
        newDirections.tap()
        XCTAssertTrue(newDirections.isSelected)
        captureLayout("leg-request-directions", app.screenshot())
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        saveRouteChanges()
        closeRoute()

        let snapshotAfter = try savedSnapshot()
        let saved = try XCTUnwrap(snapshotAfter["saved"] as? [String: Any])
        XCTAssertEqual(snapshotAfter["directionsRequests"] as? Int, requestsBefore + 1)
        XCTAssertEqual(snapshotAfter["count"] as? Int, snapshotBefore["count"] as? Int)
        XCTAssertEqual(saved["id"] as? String, before["id"] as? String)
        XCTAssertNil(saved["favorite"], "Save changes must leave the unstarred route's flag untouched")
        let sections = try XCTUnwrap(saved["travelSections"] as? [[String: Any]])
        XCTAssertEqual(sections.map { $0["mode"] as? String }, ["drive", "walk", "walk"])
        let originalStops = try XCTUnwrap(before["stops"] as? [[String: Any]])
        let savedStops = try XCTUnwrap(saved["stops"] as? [[String: Any]])
        XCTAssertEqual(savedStops.count, originalStops.count)
        for (newStop, oldStop) in zip(savedStops, originalStops) {
            XCTAssertEqual(newStop["id"] as? String, oldStop["id"] as? String)
            XCTAssertEqual(newStop["name"] as? String, oldStop["name"] as? String)
            XCTAssertEqual(newStop["waitSeconds"] as? Double, oldStop["waitSeconds"] as? Double)
        }
    }

    func testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle() throws {
        launchRoutes(starredSavedRoute: true)
        let original = try savedSnapshot()
        let trip = try XCTUnwrap(original["saved"] as? [String: Any])
        XCTAssertEqual(trip["favorite"] as? Bool, true, "Start with a starred route on disk")
        let originalID = try XCTUnwrap(trip["id"] as? String)
        let points = try XCTUnwrap(trip["points"] as? NSArray)
        let requests = try XCTUnwrap(original["directionsRequests"] as? Int)
        app.buttons["Open saved route"].tap()
        let leg = app.buttons["Movement to Test cafe"]
        let plannerBar = app.navigationBars["Plan a route"]
        let show = app.buttons["Show route"]
        func openCafeLeg(_ phase: String) {
            XCTAssertTrue(plannerBar.waitForExistence(timeout: 5), "\(phase): \(app.debugDescription)")
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: show)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, "\(phase): \(app.debugDescription)")
            // Both visits start near the top of the planner. Keep drags within
            // the scrolling list, clear of its preview map and fixed footer.
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let x = app.frame.width - 8
            let top = plannerBar.frame.maxY + 8
            let bottom = show.frame.minY - 35
            let middle = (top + bottom) / 2
            let upper = origin.withOffset(CGVector(dx: x, dy: middle - app.frame.minY))
            let lower = origin.withOffset(CGVector(dx: x, dy: bottom - app.frame.minY))
            for _ in 0..<6 {
                if leg.exists && leg.isHittable && leg.frame.midY >= top && leg.frame.midY <= bottom {
                    leg.tap()
                    XCTAssertTrue(app.navigationBars["Leg movement"].waitForExistence(timeout: 5), "\(phase): \(app.debugDescription)")
                    return
                }
                if leg.exists && leg.frame.midY < top {
                    upper.press(forDuration: 0.05, thenDragTo: lower)
                } else {
                    lower.press(forDuration: 0.05, thenDragTo: upper)
                }
            }
            XCTFail("\(phase): café leg unreachable. \(app.debugDescription)")
        }
        openCafeLeg("Open original leg")
        app.buttons["Drive"].tap()
        let speed = try setVisibleSpeed("Drive", position: 0.6)
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        app.buttons["New directions"].tap()
        app.buttons["Done"].tap()
        openCafeLeg("Reopen recalculated leg")
        XCTAssertFalse(app.switches["leg.switchPath"].exists)
        XCTAssertTrue(app.buttons["Drive"].isSelected)
        XCTAssertEqual(app.staticTexts["leg.currentPath"].label, "Drive path")
        captureLayout("route-leg-recalculated-drive", app.screenshot())
        routeControl(app.buttons["Run"]).tap()
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        routeControl(app.buttons["Keep path"]).tap()
        XCTAssertTrue(app.buttons["Keep path"].isSelected)
        XCTAssertEqual(app.staticTexts["leg.currentPath"].label, "Drive path")
        captureLayout("route-leg-keep-drive-path", app.screenshot())
        routeControl(app.buttons["Cycle"]).tap()
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        routeControl(app.buttons["Drive"]).tap()
        XCTAssertFalse(app.switches["leg.switchPath"].exists)
        XCTAssertFalse(app.buttons["Keep path"].exists)
        XCTAssertTrue(app.staticTexts[String(format: "%.1f mph", speed)].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(plannerBar.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This path includes sections with different travel modes."].waitForExistence(timeout: 5))
        captureLayout("route-planner-after-leg-edit", app.screenshot())
        saveRouteChanges()
        closeRoute()

        let result = try savedSnapshot()
        let saved = try XCTUnwrap(result["saved"] as? [String: Any])
        XCTAssertEqual(saved["id"] as? String, originalID)
        XCTAssertEqual(saved["favorite"] as? Bool, true)
        XCTAssertEqual(result["count"] as? Int, original["count"] as? Int)
        XCTAssertEqual(result["directionsRequests"] as? Int, requests + 1)
        XCTAssertNotEqual(try XCTUnwrap(saved["points"] as? NSArray), points)
        let legs = try XCTUnwrap(saved["travelSections"] as? [[String: Any]])
        XCTAssertEqual(legs.first?["mode"] as? String, "drive")
        XCTAssertEqual(try XCTUnwrap(legs.first?["speedMPH"] as? Double), speed, accuracy: 0.11)
    }

    func testMixedLegUsesIncomingSettingsAndUnchangedDonePreservesSections() throws {
        launchRoutes(mixedLeg: true)
        let snapshotBefore = try savedSnapshot()
        let before = try XCTUnwrap(snapshotBefore["saved"] as? [String: Any])
        let originalSections = try XCTUnwrap(before["travelSections"] as? [[String: Any]])
        XCTAssertEqual(originalSections.map { $0["mode"] as? String }, ["walk", "drive", "walk", "walk"])
        let requestsBefore = try XCTUnwrap(snapshotBefore["directionsRequests"] as? Int)

        app.buttons["Open saved route"].tap()
        let moveToCafe = app.buttons["Movement to Test cafe"]
        routeControl(moveToCafe).tap()
        XCTAssertTrue(app.buttons["Drive"].isSelected)
        XCTAssertEqual(app.sliders["Drive speed in miles per hour"].value as? String, "23.0 mph")
        captureLayout("route-mixed-leg-incoming-drive", app.screenshot())
        app.buttons["Done"].tap()
        saveRouteChanges()
        closeRoute()
        let unchanged = try savedSnapshot()
        XCTAssertEqual(unchanged["directionsRequests"] as? Int, requestsBefore)
        let saved = try XCTUnwrap(unchanged["saved"] as? [String: Any])
        let savedSections = try XCTUnwrap(saved["travelSections"] as? [[String: Any]])
        XCTAssertEqual(savedSections as NSArray, originalSections as NSArray)

        app.buttons["Open saved route"].tap()
        routeControl(moveToCafe).tap()
        app.buttons["Walk"].tap()
        XCTAssertTrue(app.staticTexts["leg.currentPath"].exists)
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        app.buttons["New directions"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
        let walking = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", "Walk · "), object: moveToCafe)
        XCTAssertEqual(XCTWaiter.wait(for: [walking], timeout: 8), .completed)
        captureLayout("route-mixed-leg-after-walk-edit", app.screenshot())
        saveRouteChanges()
        closeRoute()
        XCTAssertEqual(try savedSnapshot()["directionsRequests"] as? Int, requestsBefore + 1)
    }

    func testRecalculateSavedRouteRetainsStopsAndSavesNewSpeed() throws {
        // This end-to-end edit goes through three sheets, saves, then reopens
        // the route. Give cold runners the suite's full per-test budget.
        executionTimeAllowance = 900
        launchRoutes()
        let original = try savedSnapshot()
        let countBefore = try XCTUnwrap(original["count"] as? Int)
        let before = try XCTUnwrap(original["saved"] as? [String: Any])
        app.buttons["Open saved route"].tap()
        let cafeWait = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wait at Test cafe,")).firstMatch
        routeControl(cafeWait).tap()
        let waitEditor = app.navigationBars["Wait at stop"]
        XCTAssertTrue(waitEditor.waitForExistence(timeout: 5))
        app.buttons["Pass through without waiting"].tap()
        waitEditor.buttons["Done"].tap()
        routeControl(app.buttons["Stop and route options"]).tap()
        app.buttons["Recalculate with another mode"].tap()
        app.buttons["E-bike"].tap()
        XCTAssertEqual(app.sliders["E-bike speed in miles per hour"].value as? String, "31.0 mph")
        let speed = try setVisibleSpeed("E-bike", position: 0.65)
        capture("30-recalculate-same-stops")
        routeControl(app.buttons["route.recalculate.confirm"]).tap()
        XCTAssertTrue(app.buttons["Movement to Test cafe"].waitForExistence(timeout: 5))
        saveRouteChanges()
        closeRoute()
        let updated = try savedSnapshot()
        let saved = try XCTUnwrap(updated["saved"] as? [String: Any])
        XCTAssertEqual(updated["count"] as? Int, countBefore,
                       "Save changes must update the existing route instead of creating a duplicate")
        for key in ["id", "name", "originName", "destinationName"] {
            XCTAssertEqual(saved[key] as? String, before[key] as? String, key)
        }
        XCTAssertEqual(saved["mode"] as? String, "eBike")
        XCTAssertEqual(try XCTUnwrap(saved["speedMPH"] as? Double), speed, accuracy: 0.11)
        XCTAssertEqual(saved["smoothMovement"] as? Bool, true)
        XCTAssertEqual(saved["arrival"] as? String, before["arrival"] as? String)
        let stops = try XCTUnwrap(saved["stops"] as? [[String: Any]])
        let originalStops = try XCTUnwrap(before["stops"] as? [[String: Any]])
        XCTAssertEqual(stops.count, 2)
        for index in stops.indices {
            for key in ["id", "name"] { XCTAssertEqual(stops[index][key] as? String, originalStops[index][key] as? String) }
            XCTAssertEqual(stops[index]["waitSeconds"] as? Double, index == 0 ? 0 : originalStops[index]["waitSeconds"] as? Double)
        }
        let points = try XCTUnwrap(saved["points"] as? [[String: Any]])
        let oldPoints = try XCTUnwrap(before["points"] as? [[String: Any]])
        XCTAssertTrue(NSDictionary(dictionary: points.first!).isEqual(to: oldPoints.first!))
        XCTAssertTrue(NSDictionary(dictionary: points.last!).isEqual(to: oldPoints.last!))
        let sections = try XCTUnwrap(saved["travelSections"] as? [[String: Any]])
        XCTAssertEqual(sections.count, 3)
        for section in sections {
            XCTAssertEqual(section["mode"] as? String, "eBike")
            XCTAssertEqual(try XCTUnwrap(section["speedMPH"] as? Double), speed, accuracy: 0.11)
        }
        app.buttons["Reopen last saved route"].tap()
        XCTAssertTrue(routeControl(app.buttons["Wait at Test cafe, Pass through"]).exists)
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        XCTAssertEqual(try XCTUnwrap(Double((app.sliders.firstMatch.value as? String ?? "").components(separatedBy: " ")[0])), speed, accuracy: 0.11)
        capture("31-reopened-recalculated-route")
    }

    func testCollapsedRouteTrayReclaimsVisibleMapSpace() {
        launch("paused", narrow: false)
        let tray = app.descendants(matching: .any)["route.controlTray"].firstMatch
        let collapse = app.buttons["Collapse route details"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Route paused"].waitForExistence(timeout: 10))
        let speed = app.staticTexts["route.recentSpeed"]
        XCTAssertTrue(speed.isHittable)
        let zero = 0.0.formatted(.number.precision(.fractionLength(1)))
        XCTAssertEqual(speed.label, "Recent speed, \(zero) mph", "A paused route must show zero recent speed.")
        XCTAssertTrue(tray.exists)
        let expanded = tray.frame
        captureLayout("route-tray-expanded", app.screenshot())
        collapse.tap()
        XCTAssertTrue(app.buttons["Expand route details"].waitForExistence(timeout: 5))
        let shrank = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            tray.frame.height < expanded.height - 20
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [shrank], timeout: 5), .completed)
        XCTAssertEqual(tray.frame.maxY, expanded.maxY, accuracy: 3)
        XCTAssertFalse(speed.exists)
        XCTAssertTrue(app.staticTexts["Route paused"].exists)
        reachable("route.actions")
        reachable("session.pause")
        reachable("session.stop")
        captureLayout("route-tray-collapsed", app.screenshot())
    }

    func testPreparedRouteTrayCollapsesWithoutSeparatingShortcuts() {
        launch("route-reconnect", narrow: false)
        openInterfaceScale()
        let scale = revealLayoutElement(app.sliders["appearance.interfaceScale"])
        scale.adjust(toNormalizedSliderPosition: 0)
        expectInterfaceScale("Ultra compact", towardTop: true)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test park loop")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        let show = app.buttons["Show route"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertTrue(show.isHittable)
        show.tap()

        let start = app.buttons["Start route"]
        let discard = app.buttons["Discard route preview"]
        verifyCompactMapTray(primary: start, alternate: discard, evidence: "prepared-route-tray")
        XCTAssertLessThan(discard.frame.midX, start.frame.midX)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        discard.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Saved"].exists)
        XCTAssertTrue(app.buttons["Joystick"].isHittable)
    }

    func testJoystickTrayCollapsesWithoutSeparatingShortcuts() {
        launch("held-location", narrow: false, cellular: false)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        let joystick = app.buttons["Joystick"]
        XCTAssertTrue(joystick.isHittable)
        joystick.tap()

        let stop = app.buttons["session.stop"]
        verifyCompactMapTray(primary: stop, evidence: "joystick-tray")
        stop.tap()
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        captureLayout("joystick-tray-stop-confirmation", app.screenshot())
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(stop.isHittable && joystick.isHittable)
        XCTAssertTrue(app.buttons["Adjust movement speed"].isHittable)
        let actionTray = app.descendants(matching: .any)["map.actionTray"].firstMatch
        let pad = app.descendants(matching: .any)["validation.joystickPad"].firstMatch
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        let expanded = actionTray.frame.union(pad.frame)
        XCTAssertEqual(pad.frame.width, 92, accuracy: 1)
        let handle = app.buttons["map.trayHandle"]
        handle.tap()
        let directions = app.buttons.matching(identifier: "Move up on map")
        let compactReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            handle.label == "Expand controls" && directions.count == 1 && directions.firstMatch.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [compactReady], timeout: 5), .completed,
                       "The compact pad must expose one enabled direction after the transition")
        let changes = app.staticTexts["validation.joystickTrayPointChanges"]
        XCTAssertTrue(changes.waitForExistence(timeout: 5))
        let before = Int(changes.label) ?? -1
        XCTAssertGreaterThanOrEqual(before, 0)

        // Include the steering pad when measuring space taken from the map.
        // Touch the real upper ring, independently of its VoiceOver controls.
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        let bounds = pad.frame
        let tray = actionTray.frame
        let compact = tray.union(bounds)
        let window = app.frame
        print("JOYSTICK_COLLAPSE expanded=\(expanded) compact=\(compact) bar=\(tray) pad=\(bounds)")
        XCTAssertEqual(bounds.width, 82, accuracy: 1)
        XCTAssertEqual(bounds.height, 82, accuracy: 1)
        XCTAssertFalse(bounds.intersects(tray))
        XCTAssertTrue(window.contains(compact))
        XCTAssertLessThan(compact.height, expanded.height - 20)
        if window.width >= 375 {
            XCTAssertGreaterThanOrEqual(bounds.minX - tray.maxX, 8)
            XCTAssertEqual(bounds.maxY, tray.maxY, accuracy: 2)
            XCTAssertEqual(compact.height, 82, accuracy: 1)
        }
        let point = CGPoint(x: bounds.midX, y: bounds.midY - 22)
        XCTAssertTrue(bounds.contains(point))
        XCTAssertTrue(window.contains(point))
        let touch = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - window.minX, dy: point.y - window.minY))
        touch.press(forDuration: 0.95)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (Int(changes.label) ?? -1) > before
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed,
                       "A touch on the compact pad must move the last confirmed synthetic position")
        captureLayout("joystick-after-first-movement", app.screenshot())
        confirmStop()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
    }

    func testHeldJoystickCaptionHandoffKeepsOneMarkerAndStop() throws {
        try checkHeldJoystickCaption(dark: false)
    }

    func testDarkHeldJoystickCaptionHandoffKeepsOneMarkerAndStop() throws {
        try checkHeldJoystickCaption(dark: true)
    }

    private func checkHeldJoystickCaption(dark: Bool) throws {
        launch("held-location", dark: dark, narrow: false, cellular: false, joystickViewport: true, prepareHold: true)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        app.buttons["map.follow"].tap()
        let annotations = app.descendants(matching: .any)
        let held = annotations["map.heldLocationMarker"].firstMatch
        let moving = annotations["map.movingLocationMarker"].firstMatch
        let joystick = app.buttons["Joystick"]
        let stop = app.buttons["session.stop"]
        // Read both markers and the command generation together. Looking
        // up a missing annotation separately can block the live map.
        let application = try XCTUnwrap(app)
        func checkMarker(_ expected: String) throws -> Int {
            let ids: Set<String> = ["map.heldLocationMarker", "map.movingLocationMarker", "map.lastKnownLocationMarker"]
            // Sample immediately. An AX read can take longer than the whole
            // wait, so check its completion time even when the marker matches.
            let start = ProcessInfo.processInfo.systemUptime
            var reads = 0
            var elapsed: TimeInterval
            var markers: [String] = []
            var generations: [String] = []
            repeat {
                reads += 1
                markers.removeAll(keepingCapacity: true)
                generations.removeAll(keepingCapacity: true)
                if let screen = try? application.snapshot(), !screen.frame.isEmpty, !screen.frame.isInfinite {
                    var nodes: [any XCUIElementSnapshot] = [screen]
                    while let node = nodes.popLast() {
                        if ids.contains(node.identifier) { markers.append(node.identifier) }
                        if node.identifier == "validation.commandGeneration" { generations.append(node.label) }
                        nodes.append(contentsOf: node.children)
                    }
                }
                elapsed = ProcessInfo.processInfo.systemUptime - start
                print("JOYSTICK_MARKER expected=\(expected) read=\(reads) elapsed_s=\(elapsed) markers=\(markers) generations=\(generations)")
                if markers.contains(expected) || elapsed >= 5 { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            } while ProcessInfo.processInfo.systemUptime - start < 5
            XCTAssertLessThanOrEqual(elapsed, 5)
            XCTAssertEqual(markers, [expected])
            XCTAssertEqual(generations.count, 1)
            return try XCTUnwrap(generations.first.flatMap { Int($0) })
        }
        let generation = try checkMarker("map.heldLocationMarker")
        XCTAssertTrue(held.isHittable)
        captureLayout("joystick-caption-01-held", XCUIScreen.main.screenshot())

        joystick.tap()
        // Read pixels before another accessibility query. The fading native
        // title in build 172 was visible even with a single marker in the tree.
        captureLayout("joystick-caption-02-opening", XCUIScreen.main.screenshot())
        XCTAssertEqual(try checkMarker("map.movingLocationMarker"), generation)
        XCTAssertTrue(stop.isHittable && joystick.isHittable)
        captureLayout("joystick-caption-03-open", XCUIScreen.main.screenshot())

        joystick.tap()
        captureLayout("joystick-caption-04-closing", XCUIScreen.main.screenshot())
        XCTAssertEqual(try checkMarker("map.heldLocationMarker"), generation)
        XCTAssertTrue(held.isHittable)
        captureLayout("joystick-caption-05-held-again", XCUIScreen.main.screenshot())
        confirmStop()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
        XCTAssertFalse(held.exists || moving.exists)
    }

    private func mapTiming(_ phase: String) {
        let uptime = Int(ProcessInfo.processInfo.systemUptime * 1_000)
        FileHandle.standardError.write(Data("MAP_TIMING \(phase) ms=\(uptime)\n".utf8))
    }

    private func openDriveJoystick() {
        launch("held-location", narrow: false, cellular: false, joystickViewport: true)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        app.buttons["Joystick"].tap()
        mapTiming("mode")
        app.buttons["Change travel mode"].tap()
        mapTiming("drive")
        app.buttons["Drive"].tap()
        mapTiming("speed")
    }

    private struct CameraReading {
        let center: CLLocation
        let point: CLLocation
        let zoom: Double
        let heading: Double
        let marker: CGPoint
        let manual: Bool

        init?(_ label: String) {
            let values = label.split(separator: "|").compactMap { Double($0) }
            guard values.count == 9 else { return nil }
            center = CLLocation(latitude: values[0], longitude: values[1])
            point = CLLocation(latitude: values[2], longitude: values[3])
            zoom = values[4]
            heading = values[5]
            marker = CGPoint(x: values[6], y: values[7])
            manual = values[8] == 1
        }
    }

    private func readJoystickCamera(_ evidence: XCUIElement, step: String,
                                    record: @escaping (String) -> Void = { _ in },
                                    matching predicate: @escaping (CameraReading) -> Bool) throws -> CameraReading {
        var sample: CameraReading?
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = try? evidence.snapshot(), let value = CameraReading(state.label),
                  predicate(value) else { return false }
            if let trace = state.value as? String, !trace.isEmpty { record(trace) }
            sample = value
            return true
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, "\(step): \(evidence.label)")
        return try XCTUnwrap(sample)
    }

    // Measure the first close zoom and following pan separately from the
    // tray and Settings journey. The host samples the main thread only on a delay.
    func testJoystickCameraResponseAtRest() throws {
        openDriveJoystick()
        let close = app.buttons["validation.joystickCloseCamera"]
        let evidence = app.staticTexts["validation.joystickViewport"]
        XCTAssertTrue(close.waitForExistence(timeout: 5) && close.isHittable)
        mapTiming("zoom")
        close.tap()
        mapTiming("zoom-returned")
        let before = try readJoystickCamera(evidence, step: "close") {
            abs($0.zoom - 335) < 15 && abs($0.heading - 30) < 2 && !$0.manual
                && $0.center.distance(from: $0.point) < 10
        }
        captureLayout("camera-at-rest-close", app.screenshot())
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.46))
        let end = start.withOffset(CGVector(dx: 180, dy: 18))
        mapTiming("pan")
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        mapTiming("pan-returned")
        let after = try readJoystickCamera(evidence, step: "pan") {
            $0.manual && $0.center.distance(from: before.center) > 20
        }
        XCTAssertEqual(before.point.distance(from: after.point), 0, accuracy: 1)
        XCTAssertEqual(before.zoom, after.zoom, accuracy: 15)
        // The pad's geometry probe intentionally returns nil from hitTest.
        let pad = app.descendants(matching: .any)["validation.joystickPad"].firstMatch
        XCTAssertTrue(pad.exists && pad.frame.width >= 44 && app.frame.contains(pad.frame))
        XCTAssertTrue(app.buttons["Stop movement"].isEnabled && app.buttons["session.stop"].isHittable)
        captureLayout("camera-at-rest-pan", app.screenshot())
        confirmStop()
    }

    func testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates() throws {
        openDriveJoystick()
        app.buttons["Adjust movement speed"].tap()
        let slider = app.sliders["movement.speedSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "90.0 mph")
        let movementBar = app.navigationBars["Mode & speed"]
        XCTAssertTrue(slider.isHittable && movementBar.buttons["Done"].isHittable)
        let sheetHeight = app.frame.maxY - movementBar.frame.minY
        XCTAssertLessThanOrEqual(sheetHeight, 300)
        print("MOVEMENT_SHEET joystickHeightFromBar=\(sheetHeight)")
        capture("joystick-speed-sheet")
        app.navigationBars["Mode & speed"].buttons["Done"].tap()

        let evidence = app.staticTexts["validation.joystickViewport"]
        var settingsTrace = ""
        let close = app.buttons["validation.joystickCloseCamera"]
        let tray = app.descendants(matching: .any)["map.actionTray"].firstMatch
        let status = app.buttons["map.connectionStatus"]
        let stopMovement = app.buttons["Stop movement"]
        let pad = app.descendants(matching: .any)["validation.joystickPad"].firstMatch
        func reading(_ step: String, matching predicate: @escaping (CameraReading) -> Bool) throws -> CameraReading {
            try readJoystickCamera(evidence, step: step, record: { settingsTrace = $0 }, matching: predicate)
        }
        func verifyMap(name: String, minimized: Bool) throws {
            XCTAssertTrue(close.waitForExistence(timeout: 5) && close.isHittable)
            XCTAssertTrue(pad.waitForExistence(timeout: 5))
            let bounds = pad.frame
            let window = app.frame
            func coordinate(at point: CGPoint) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: point.x - window.minX, dy: point.y - window.minY))
            }
            XCTAssertTrue(window.contains(bounds))
            XCTAssertEqual(bounds.width, minimized ? 82 : 92, accuracy: 1)
            XCTAssertEqual(bounds.height, bounds.width, accuracy: 1)
            // The minimized layout has separate joystick and Stop rows.
            let trayBounds: CGRect
            if minimized {
                let closePad = app.buttons["Close joystick"]
                let stop = app.buttons["session.stop"]
                XCTAssertTrue(closePad.isHittable && stop.isHittable)
                trayBounds = bounds.union(closePad.frame).union(stop.frame)
            } else {
                XCTAssertTrue(tray.exists)
                trayBounds = tray.frame
                let mode = app.buttons["Change travel mode"]
                let speed = app.buttons["Adjust movement speed"]
                let stop = app.buttons["session.stop"]
                let shortcut = app.buttons["Joystick"]
                let handle = app.buttons["map.trayHandle"]
                let controls = [mode, speed, stop, shortcut, handle]
                let frames = controls.map { $0.frame }
                print("JOYSTICK_TRAY frame=\(trayBounds) controls=\(frames) pad=\(bounds)")
                captureLayout("joystick-drive-controls", app.screenshot())
                for (i, control) in controls.enumerated() {
                    let frame = frames[i]
                    XCTAssertTrue(control.isEnabled && control.isHittable, control.label)
                    XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44, control.label)
                    XCTAssertTrue(trayBounds.insetBy(dx: -1, dy: -1).contains(frame), control.label)
                    XCTAssertFalse(frame.intersects(bounds), control.label)
                    for other in frames.dropFirst(i + 1) {
                        XCTAssertFalse(frame.intersects(other), control.label)
                    }
                }
                // Default Ultra compact at standard system text on a regular iPhone.
                if window.width >= 375 {
                    XCTAssertLessThanOrEqual(trayBounds.height, 116, "Keep both rows beside the full-size pad")
                    XCTAssertEqual(mode.frame.midY, speed.frame.midY, accuracy: 2)
                    XCTAssertEqual(stop.frame.midY, shortcut.frame.midY, accuracy: 2)
                    XCTAssertEqual(stop.frame.midY, handle.frame.midY, accuracy: 2)
                }
            }
            XCTAssertTrue(trayBounds.insetBy(dx: -1, dy: -1).contains(bounds))
            close.tap()
            let initial = try reading("\(name) close") {
                abs($0.zoom - 335) < 15 && abs($0.heading - 30) < 2 && !$0.manual
                    && $0.center.distance(from: $0.point) < 10
            }

            let y = (max(status.frame.maxY, close.frame.maxY) + trayBounds.minY) / 2
            // At this zoom a 100 pt drag moved the camera only 18.8 m.
            // Cross the middle of the open map, away from both tool rails.
            let panStart = CGPoint(x: window.midX - 90, y: y)
            let panEnd = CGPoint(x: window.midX + 90, y: y + 18)
            XCTAssertTrue(window.contains(panStart) && window.contains(panEnd))
            captureLayout(name + "-before-pan", app.screenshot())
            coordinate(at: panStart).press(forDuration: 0.05,
                thenDragTo: coordinate(at: panEnd),
                withVelocity: .slow, thenHoldForDuration: 0)
            let panned = try reading("\(name) pan") { $0.manual && $0.center.distance(from: initial.center) > 20 }
            print("JOYSTICK_PAN \(name) metres=\(panned.center.distance(from: initial.center))")
            XCTAssertEqual(panned.point.distance(from: initial.point), 0, accuracy: 1,
                           "A map pan must move only the camera")

            // "Stop movement" is a virtual accessibility action. Its layout
            // need not match the stationary circular touch pad.
            XCTAssertTrue(stopMovement.isEnabled)
            let touch = pad.frame
            print("JOYSTICK_GEOMETRY \(name) touch=\(touch) stopAction=\(stopMovement.frame)")
            XCTAssertEqual(touch.midX, bounds.midX, accuracy: 1)
            XCTAssertEqual(touch.midY, bounds.midY, accuracy: 1)
            let center = CGPoint(x: touch.midX, y: touch.midY)
            let end = CGPoint(x: center.x + 23, y: center.y - 23)
            XCTAssertTrue(touch.contains(end))
            captureLayout(name + "-panned", app.screenshot())
            coordinate(at: center).press(forDuration: 0.05,
                thenDragTo: coordinate(at: end),
                withVelocity: .slow, thenHoldForDuration: 2.0)

            XCTAssertEqual(app.frame, window, "Steering must not resize the map window")
            let clearTop = status.frame.maxY + 22
            let clearBottom = trayBounds.minY - 22
            let steered = try reading("\(name) steer") {
                !$0.manual && $0.point.distance(from: panned.point) > 35
                    && $0.center.distance(from: panned.center) > 20
                    && $0.marker.x > window.minX + 22 && $0.marker.x < window.maxX - 22
                    && $0.marker.y > clearTop && $0.marker.y < clearBottom
            }
            XCTAssertEqual(steered.zoom, panned.zoom, accuracy: 15)
            XCTAssertEqual(steered.heading, panned.heading, accuracy: 2)
            // Standard text spans about 113 pt and ends 41 pt below the
            // marker. Include the full caption when checking both tray sizes.
            let markerWithLabel = CGRect(x: steered.marker.x - 60, y: steered.marker.y - 30,
                                         width: 120, height: 74)
            XCTAssertFalse(markerWithLabel.intersects(trayBounds), "Tray covers the marker")
            for control in [status, app.buttons["map.follow"], app.buttons["Map options"], tray,
                            app.buttons["Map, switch tab"], app.tabBars.firstMatch]
                where control.exists {
                XCTAssertFalse(markerWithLabel.intersects(control.frame), "\(control.label) covers the marker")
            }
            capture(name)
        }

        try verifyMap(name: "joystick-expanded-after-diagonal-steering", minimized: false)
        enableMinimalFollow(joystick: true)
        try verifyMap(name: "joystick-minimized-after-diagonal-steering", minimized: true)
        confirmStop()

        let reports = settingsTrace.split(separator: "#", omittingEmptySubsequences: false)
        guard reports.count == 2 else { return XCTFail("Missing joystick return evidence") }
        let held = reports[1].split(separator: "|").compactMap { Int($0) }
        guard held.count == 6 else { return XCTFail("Incomplete joystick return evidence") }
        print("JOYSTICK_RETURN elapsed_ms=\(held[0]) age_ms=\(held[1]) limit_ms=\(held[2]) refreshed=\(held[3]) stationary=\(held[4]) active=\(held[5])")
        XCTAssertGreaterThanOrEqual(held[1], 0)
        XCTAssertLessThan(held[1], held[2], "Map returned with stale evidence")
        if held[0] >= held[2] { XCTAssertEqual(held[3], 1, "The previous receipt has expired") }
        XCTAssertEqual(held[4], 1, "Settings must not move a released joystick")
        XCTAssertEqual(held[5], 1, "Settings must preserve the live session")
        let parts = reports[0].split(separator: ";", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return XCTFail("Missing joystick Settings phase report") }
        let times = parts[0].split(separator: "|").compactMap { Int($0) }
        guard times.count == 7 else { return XCTFail("Missing joystick Settings timing evidence") }
        print("JOYSTICK_SETTINGS_PHASES \(parts[1])")
        let fields = parts[1].split(separator: " ").compactMap { Int($0.split(separator: "=").last ?? "") }
        guard fields.count == 13 else { return XCTFail("Incomplete joystick Settings phase report") }
        XCTAssertGreaterThanOrEqual(fields[0], times[1])
        XCTAssertLessThanOrEqual(fields[0], times[4])
        print("JOYSTICK_SETTINGS_TRACE request_ms=0 queued_ms=\(times[0]) tab_ms=\(times[1]) row_ms=\(times[2]) pulse_ms=\(times[3]) next_main_ms=\(times[4]) initial_age_ms=\(times[5]) end_age_ms=\(times[6])")
        XCTAssertTrue(times.prefix(5).allSatisfy { $0 >= 0 })
        XCTAssertGreaterThanOrEqual(times[1], times[0])
        XCTAssertGreaterThanOrEqual(times[2], times[0])
        XCTAssertGreaterThanOrEqual(times[3], times[2])
        XCTAssertGreaterThanOrEqual(times[4], times[3])
    }

    // Keep the selector used by the responsiveness workflow.
    func testMinimizedScaleLeadsFollowInNarrowMap() {
        launch("home-solid-pin-layout", guidedCapture: true)
        enableMinimalFollow()
    }

    private func enableMinimalFollow(joystick: Bool = false) {
        if joystick {
            // The active joystick replaces the tab bar with a compact menu.
            let menu = app.buttons["Map, switch tab"]
            XCTAssertTrue(menu.isHittable)
            mapTiming("compact")
            menu.tap()
            mapTiming("settings")
            guard let settings = app.routeButtonCenter("Settings", timeout: 5) else { return }
            FileHandle.standardError.write(Data("JOYSTICK_SETTINGS_REQUEST\n".utf8))
            let started = ProcessInfo.processInfo.systemUptime
            settings.tap()
            let idle = ProcessInfo.processInfo.systemUptime
            let connection = app.buttons["settings.connection"]
            XCTAssertTrue(connection.waitForExistence(timeout: 5))
            let state = connection.label
            print("JOYSTICK_SETTINGS tapToIdle=\(idle - started) tapToStatus=\(ProcessInfo.processInfo.systemUptime - started)")
            XCTAssertTrue(state.contains("Location update sent"), "Lost the joystick session opening Settings: \(state)")
            captureLayout("joystick-settings-connected", app.screenshot())
        } else {
            app.tabBars.buttons["Settings"].tap()
        }
        setMinimizeEnabled(true, using: openMinimizeSettings())
        let camera = app.descendants(matching: .any)["mapInterface.group.camera"].firstMatch
        revealLayoutElement(camera).tap()
        let toggle = revealLayoutElement(app.switches["mapInterface.option.follow"].firstMatch)
        XCTAssertFalse(app.switches["mapInterface.option.scale"].exists)
        XCTAssertEqual(nativeSwitch(in: toggle).value as? String, "0")
        setMinimizeEnabled(true, using: toggle)
        // Enabling Follow creates a custom preset and inserts rows above Camera.
        // Rebuild the disclosure and check the new switch without pressing it again.
        revealLayoutElement(camera).tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5))
        revealLayoutElement(camera).tap()
        let reopened = revealLayoutElement(app.switches["mapInterface.option.follow"].firstMatch)
        XCTAssertEqual(nativeSwitch(in: reopened).value as? String, "1")
        captureLayout("minimal-camera-follow-reopened", app.screenshot())
        app.tabBars.buttons["Map"].tap()
        reachable("map.follow")
        XCTAssertFalse(app.descendants(matching: .any)["map.distanceLegend"].firstMatch.exists)
    }

    private func verifyCompactMapTray(primary: XCUIElement, alternate: XCUIElement? = nil, evidence: String) {
        let tray = app.descendants(matching: .any)["map.actionTray"].firstMatch
        let handle = app.buttons["map.trayHandle"]
        XCTAssertFalse(app.buttons["Saved"].exists)
        let shortcut = alternate == nil ? app.buttons["Joystick"] : app.buttons["Route options"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10))
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertEqual(handle.label, "Collapse controls")

        func verifyControls() {
            let controls = [primary, shortcut, handle] + (alternate.map { [$0] } ?? [])
            for control in controls {
                XCTAssertTrue(control.isHittable && control.isEnabled, control.label)
                XCTAssertGreaterThanOrEqual(control.frame.width, 43, control.label)
                XCTAssertGreaterThanOrEqual(control.frame.height, 43, control.label)
                XCTAssertTrue(tray.frame.insetBy(dx: -1, dy: -1).contains(control.frame), control.label)
            }
            XCTAssertEqual(shortcut.frame.midY, handle.frame.midY, accuracy: 3)
            XCTAssertFalse(shortcut.frame.insetBy(dx: 1, dy: 1).intersects(handle.frame))
            if alternate != nil { XCTAssertFalse(app.buttons["Joystick"].exists) }
            if let alternate {
                XCTAssertEqual(primary.frame.midY, alternate.frame.midY, accuracy: 3)
                XCTAssertFalse(primary.frame.insetBy(dx: 1, dy: 1).intersects(alternate.frame))
            }
        }

        verifyControls()
        let expanded = tray.frame.height
        captureLayout(evidence + "-expanded", app.screenshot())
        handle.tap()
        let shrank = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            handle.label == "Expand controls" && tray.frame.height < expanded - 20
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [shrank], timeout: 5), .completed)
        verifyControls()
        let gap = primary.frame.minY - tray.frame.minY
        XCTAssertGreaterThanOrEqual(gap, -1)
        XCTAssertLessThanOrEqual(gap, 17, "Collapsing must remove space above the primary action")
        captureLayout(evidence + "-collapsed", app.screenshot())
        handle.tap()
        let expandedAgain = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            handle.label == "Collapse controls" && tray.frame.height >= expanded - 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expandedAgain], timeout: 5), .completed)
        verifyControls()
    }

    func testSpeedEditorContentDragKeepsScreenAndLeadingEdgeGoesBack() {
        launchRoutes()
        app.buttons["Open saved route"].tap()
        routeControl(app.buttons["Movement to Test cafe"]).tap()
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        let center = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let trailing = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: trailing)
        XCTAssertTrue(slider.isHittable)
        let frame = app.frame
        let interior = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.width * 0.35, dy: slider.frame.midY - frame.minY - 8))
        interior.press(forDuration: 0.05, thenDragTo: trailing)
        XCTAssertTrue(slider.isHittable)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.48))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.48))
        edge.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 5))
    }

    func testScaleAtReportedZoomLevels() {
        launch("map-pins", narrow: false)
        let legend = app.descendants(matching: .any)["map.distanceLegend"].firstMatch
        let width = app.staticTexts["validation.pinWidth"]
        let settled = app.staticTexts["validation.pinSettled"]
        XCTAssertTrue(settled.waitForExistence(timeout: 15))
        // Keep the export names for these zooms. The camera probe measures the
        // ground span in miles independently of the retired distance ruler.
        for (camera, name) in [("feet", "scale-100-ft"), ("miles", "scale-2-mi")] {
            let control = app.buttons["validation.pin." + camera]
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            let previous = Int(settled.label) ?? -1
            control.tap()
            let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let count = Int(settled.label), count > previous,
                      let miles = Double(width.label), miles > 0 else { return false }
                return camera == "feet" ? miles < 1 : miles > 1
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 12), .completed)
            XCTAssertFalse(legend.exists)
            reachable("map.follow")
            captureLayout(name, app.screenshot())
            captureLayout(name + "-detail", app.buttons["map.follow"].screenshot())
        }
    }

    func testSavedPinsCrossCutoffDuringPinchAndStayVisibleWhenRotated() {
        launch("map-pins", narrow: false)
        reachable("session.pause"); reachable("session.stop")
        XCTAssertEqual(app.staticTexts["validation.pinDateLine"].label, "EW/EW/Far")
        app.buttons["Collapse route details"].tap()
        func requestCamera(_ action: String) {
            let button = app.buttons["validation.pin." + action]
            XCTAssertTrue(button.isHittable)
            button.tap()
            let ack = app.staticTexts["validation.pinRequest"]
            let received = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", action), object: ack)
            XCTAssertEqual(XCTWaiter.wait(for: [received], timeout: 5), .completed)
        }
        requestCamera("near")
        let count = app.staticTexts["validation.pinCount"]
        func expectPins(_ shown: Bool) {
            let deadline = ProcessInfo.processInfo.systemUptime + 8
            let sample = routeControlReadback(timeout: 8, read: { count.label }, until: { value in
                guard let number = Int(value) else { return false }
                return shown ? number > 0 : number == 0
            })
            XCTAssertLessThanOrEqual(ProcessInfo.processInfo.systemUptime, deadline, "Last pin count: \(sample)")
            guard let number = Int(sample) else { return XCTFail("Invalid pin count: \(sample)") }
            XCTAssertTrue(shown ? number > 0 : number == 0, "Last pin count: \(sample)")
        }
        func value(_ id: String) -> Int { Int(app.staticTexts[id].label) ?? -1 }
        expectPins(true)
        let legend = app.descendants(matching: .any)["map.distanceLegend"].firstMatch
        XCTAssertFalse(legend.exists)
        let width = app.staticTexts["validation.pinWidth"]
        XCTAssertLessThan(Double(width.label) ?? 2, 1)
        capture("18-pins-near-active-route", layoutEvidence: "moving-route-close")
        let pinchArea = app.otherElements["validation.pinchSurface"]
        XCTAssertLessThan(pinchArea.frame.maxY, app.buttons["Expand route details"].frame.minY - 16,
                          "Both pinch fingers must stay above the route tray")
        let hides = value("validation.pinLiveHides")
        pinchArea.pinch(withScale: 0.2, velocity: -0.5)
        expectPins(false)
        XCTAssertGreaterThan(Double(width.label) ?? 0, 1)
        XCTAssertGreaterThan(value("validation.pinLiveHides"), hides, "Pins must hide in a continuous callback, before camera settles")
        XCTAssertFalse(legend.exists)
        capture("19-pins-hidden-after-live-crossing", layoutEvidence: "moving-route-wide")
        let shows = value("validation.pinLiveShows")
        pinchArea.pinch(withScale: 5, velocity: 0.5)
        expectPins(true)
        XCTAssertLessThan(Double(width.label) ?? 2, 1)
        XCTAssertGreaterThan(value("validation.pinLiveShows"), shows, "Pins must reappear in a continuous callback, before camera settles")
        requestCamera("edge")
        expectPins(true)
        // Wait for this camera's settled sample before comparing its heading.
        let edge = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let miles = Double(width.label) ?? 0
            return miles > 0.85 && miles < 0.95
        }, object: nil)
        let edgeResult = XCTWaiter.wait(for: [edge], timeout: 8)
        let observed = Int(((Double(width.label) ?? -1) * 1_000).rounded())
        let evidence = XCTAttachment(string: "Projected horizontal width in thousandths of a mile")
        evidence.name = "pin-edge-millimiles-" + String(observed)
        evidence.lifetime = .keepAlways
        add(evidence)
        XCTAssertEqual(edgeResult, .completed)
        let before = Double(width.label)!
        let settled = value("validation.pinSettled")
        requestCamera("rotate")
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let heading = Double(self.app.staticTexts["validation.pinHeading"].label) ?? -1
            return value("validation.pinSettled") > settled && abs(heading - 45) < 0.5
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 8), .completed)
        expectPins(true)
        XCTAssertEqual(Double(width.label) ?? 0, before, accuracy: 0.03, "Rotation alone must not change visible-up-to width")
        XCTAssertFalse(legend.exists)
        reachable("session.pause"); reachable("session.stop")
        capture("20-pins-rotated-at-same-ground-scale")
    }
    private func reachable(_ id: String) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 12), id)
        XCTAssertTrue(button.isHittable, id)
        XCTAssertGreaterThanOrEqual(button.frame.height, 43, id)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame), id)
    }

    private func visibleRouteRemainingDistance() -> String {
        let status = app.staticTexts["route.activeStatus"]
        let distance = app.staticTexts["route.remainingDistance"]
        let following = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            status.exists && status.label == "Following route"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [following], timeout: 10), .completed)
        XCTAssertTrue(distance.waitForExistence(timeout: 5))

        let window = app.windows.firstMatch.frame
        let instructionFrame = app.buttons["map.routeInstruction"].frame
        let pauseFrame = app.buttons["session.pause"].frame
        let stopFrame = app.buttons["session.stop"].frame
        let followFrame = app.buttons["map.follow"].frame
        let navFrame = app.tabBars.firstMatch.frame
        let tray = app.descendants(matching: .any)["route.controlTray"].firstMatch
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        let trayFrame = tray.frame
        let statusFrame = status.frame
        let distanceFrame = distance.frame
        let details = app.scrollViews["route.detailsScroll"]
        let detailsFrame = details.exists ? details.frame : nil
        print("ROUTE_SUMMARY_LAYOUT window=\(window) tray=\(trayFrame) instruction=\(instructionFrame) status=\(statusFrame) total=\(distanceFrame) details=\(String(describing: detailsFrame)) pause=\(pauseFrame) stop=\(stopFrame) tabs=\(navFrame)")
        XCTAssertFalse(statusFrame.isEmpty)
        XCTAssertFalse(distanceFrame.isEmpty)
        XCTAssertTrue(window.contains(statusFrame), "Route status should be visible before scrolling")
        XCTAssertTrue(window.contains(distanceFrame), "Remaining distance should be visible before scrolling")
        XCTAssertLessThanOrEqual(instructionFrame.maxY, statusFrame.minY)
        XCTAssertLessThanOrEqual(followFrame.maxY, statusFrame.minY, "The map tools and route summary must have separate space")
        let trayBounds = trayFrame.insetBy(dx: -1, dy: -1)
        for frame in [statusFrame, distanceFrame, pauseFrame, stopFrame] {
            XCTAssertTrue(trayBounds.contains(frame), "All fixed route controls must fit inside the tray")
        }
        XCTAssertLessThanOrEqual(max(pauseFrame.maxY, stopFrame.maxY), navFrame.minY,
                                 "Native tabs must not cover route controls")
        XCTAssertLessThanOrEqual(statusFrame.maxY, distanceFrame.minY)
        XCTAssertLessThanOrEqual(distanceFrame.maxY, pauseFrame.minY)
        if let detailsFrame {
            XCTAssertLessThanOrEqual(distanceFrame.maxY, detailsFrame.minY,
                                     "The total should be visible above the details viewport")
        }
        XCTAssertTrue(distance.label.hasSuffix(" remaining"), distance.label)
        return distance.label
    }
    func testDeletedSelectionAfterLongListScroll() {
        launch("deleted-selection", narrow: false)
        app.buttons["recentlyDeleted.select"].tap()
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        app.swipeDown(velocity: .slow)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recentlyDeleted.row.Test deleted pin"))
            .allElementsBoundByIndex.filter {
                $0.value != nil && $0.isHittable && $0.frame.minY > 160 && $0.frame.maxY < app.frame.maxY - 150
            }.sorted { $0.frame.minY < $1.frame.minY }
        guard rows.count >= 3 else { XCTFail("Expected three visible selection rows"); return }
        let first = rows[0], third = rows[2]
        first.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 42, dy: 0))
            .press(forDuration: 0.1, thenDragTo: third.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 42, dy: 0)))
        let delete = app.buttons["recentlyDeleted.deleteSelected"]
        XCTAssertTrue(app.staticTexts["3 selected"].waitForExistence(timeout: 5))
        for row in rows.prefix(3) { XCTAssertTrue(row.isSelected) }
        capture("31-deleted-selection-after-scroll")
        delete.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.firstMatch.buttons["Cancel"].tap()
        XCTAssertTrue(first.exists)
    }
    func testSavedPinLowerEdgeHoldOnlyMovesPreview() {
        launch("pin-adjustment", narrow: false)
        // The place card's address toggle shares the annotation's title.
        let pin = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@",
            "Test botanical garden walking route beside the riverside observatory and community orchard",
            "map.pinAddressToggle")).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 12))
        // MapKit can report a visible custom annotation as unhittable.
        // Exercise the actual gesture surface at the annotation’s lower edge.
        let coordinate = app.staticTexts["validation.adjustedPin"]
        let before = coordinate.label
        XCTAssertNotEqual(before, "none")
        var adjusted = false
        for attempt in 1...3 where !adjusted {
            // A missed hold can pan the map. A fixed screen point would now
            // press bare ground. Always use the same lower edge of the pin.
            let frame = pin.frame
            XCTAssertFalse(frame.isEmpty)
            XCTAssertTrue(app.frame.contains(frame))
            let bottom = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.minY + frame.height * 0.85))
            // Keep the original recognition threshold. Leave the lens visible
            // after dragging so the recording also shows the zoomed map tiles.
            bottom.press(forDuration: 0.35, thenDragTo: bottom.withOffset(CGVector(dx: 65, dy: -35)),
                         withVelocity: .slow, thenHoldForDuration: 4)
            let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in coordinate.label != before }, object: nil)
            adjusted = XCTWaiter.wait(for: [moved], timeout: 6) == .completed
            XCTAssertEqual(app.staticTexts["validation.pinCommand"].label, "No location sent")
            if !adjusted { capture("pin-missed-hold-\(attempt)") }
        }
        XCTAssertTrue(adjusted, "Holding the pin's lower edge must move only the preview")
        XCTAssertNotEqual(coordinate.label, "none")
        XCTAssertEqual(app.staticTexts["validation.pinCommand"].label, "No location sent")
        capture("32-pin-lower-edge-adjustment")
    }

    func testHeldHeartbeatExpiredBeforeAdmissionCannotRevive() throws {
        try verifyHeartbeat(expired: true)
    }

    func testHeldHeartbeatAcceptedBeforeDelayedCallbackStaysConnected() throws {
        try verifyHeartbeat(expired: false)
    }

    private func verifyHeartbeat(expired: Bool) throws {
        let scenario = expired ? "expired" : "delayed"
        launch("held-location", narrow: false, cellular: false, prepareHold: true, heartbeatCase: scenario)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let held = app.staticTexts["Holding location"]
        XCTAssertTrue(held.waitForExistence(timeout: 10))
        captureLayout("heartbeat-\(scenario)-01-holding", app.screenshot())

        // The monitor releases the transport, not XCTest. The snapshot is frozen
        // after the callback so a later ordinary heartbeat cannot mask a duplicate.
        let evidence = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND value BEGINSWITH %@",
            "validation.banner", "heartbeat ")).firstMatch
        guard evidence.waitForExistence(timeout: 40) else { return XCTFail("No heartbeat callback evidence") }
        let trace = try XCTUnwrap(evidence.value as? String)
        print("HELD_HEARTBEAT \(scenario) \(trace)")
        let expected = "heartbeat stale=true lost=\(expired) refused=\(expired)"
            + " attempts=2 accepted=\(expired ? 1 : 2) stamp=true sameEpoch=\(!expired) parentOpen=\(!expired)"
            + " phase=\(expired ? "disconnected" : "active")"
        XCTAssertEqual(trace, expected)

        let stop = app.buttons["session.stop"]
        let retry = app.buttons["Retry connection"]
        let status = app.buttons["map.connectionStatus"]
        XCTAssertEqual(status.label, expired ? "Connection lost" : "Location update sent")
        XCTAssertEqual(retry.exists, expired)
        XCTAssertEqual(held.exists, !expired)
        XCTAssertTrue(stop.isHittable)
        captureLayout("heartbeat-\(scenario)-02-after-callback", app.screenshot())
        confirmStop()
        let cleared = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "map.connectionStatus", "Clear request accepted"))
        XCTAssertTrue(cleared.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(held.exists || stop.exists || retry.exists || app.buttons["map.retryClear"].exists)
        captureLayout("heartbeat-\(scenario)-03-cleared", app.screenshot())
    }

    func testHeldLocationMarkerChangesSymbolWithoutPreparingOrSendingAnotherLocation() {
        launch("held-location", narrow: false)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        app.buttons["map.follow"].tap()

        let marker = app.descendants(matching: .any)["map.heldLocationMarker"].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 10))
        XCTAssertTrue(marker.isHittable)
        XCTAssertEqual(marker.value as? String, "Automatic")
        let generation = app.staticTexts["validation.commandGeneration"].label
        marker.press(forDuration: 0.7)
        let star = app.buttons["Star"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()

        XCTAssertEqual(marker.value as? String, "Star")
        XCTAssertTrue(app.staticTexts["Holding location"].exists)
        XCTAssertFalse(teleport.exists)
        XCTAssertEqual(app.staticTexts["validation.commandGeneration"].label, generation)
        capture("held-location-marker-star")
    }

    func testHeldLocationReopensUnverifiedUntilExplicitStop() {
        launch("hold-relaunch", narrow: false, cellular: false)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        captureLayout("held-place-label", app.screenshot())
        app.terminate()
        app.launchArguments.append("--preserve-everyday-test-data")
        app.launch()
        let lastKnown = app.descendants(matching: .any)["map.lastKnownLocationMarker"].firstMatch
        XCTAssertTrue(lastKnown.waitForExistence(timeout: 10))
        capture("reopened-last-known-marker")
        XCTAssertFalse(app.staticTexts["Holding location"].exists)
        let status = app.buttons["map.connectionStatus"]
        XCTAssertEqual(status.label, "Last location unverified")
        XCTAssertFalse(app.buttons["Try clearing location"].exists)
        checkRetainedLocationConnectionHelp(from: status)
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        revealLayoutElement(app.buttons["validation.vpnDiagnostics"]).tap()
        revealLayoutElement(app.buttons["developmentTunnel.startupTest"]).tap()
        let connect = app.buttons["developmentTunnel.connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["End your active session and disconnect LocalDevVPN before starting this test."].exists)
        XCTAssertFalse(connect.isEnabled)
        app.tabBars.buttons["Map"].tap()
        #endif
        XCTAssertTrue(lastKnown.exists)
        XCTAssertEqual(status.label, "Last location unverified")
        let stop = app.buttons["session.stop"]
        XCTAssertEqual(stop.label, "Stop spoofing")
        stop.tap()
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(lastKnown.exists)
        XCTAssertEqual(status.label, "Last location unverified")
        stop.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Stop spoofing"].tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
        XCTAssertTrue(lastKnown.waitForNonExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Map"].waitForExistence(timeout: 10))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(lastKnown.exists)
    }

    private func checkRetainedLocationConnectionHelp(from status: XCUIElement) {
        XCTAssertTrue(status.isHittable)
        status.tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", "Last location unverified")).firstMatch.exists)
        let actions = app.buttons.matching(identifier: "connection.doctor")
        let doctor = revealLayoutElement(actions.firstMatch)
        XCTAssertEqual(actions.count, 1)
        XCTAssertFalse(app.buttons["Connection help"].exists)
        XCTAssertGreaterThanOrEqual(doctor.frame.height, 43)
        captureLayout("connection-details-single-doctor", app.screenshot())
        doctor.tap()

        let heading = app.navigationBars["Connection Doctor"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        let session = app.descendants(matching: .any)["doctor.session"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 5))
        XCTAssertEqual(session.label, "Session interrupted")
        XCTAssertTrue(app.buttons["localDevVPN.openOrInstall"].firstMatch.waitForExistence(timeout: 5))
        captureLayout("connection-doctor-retained-location", app.screenshot())

        heading.buttons.firstMatch.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
    }

    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    private func attachScreenshot(_ name: String) {
        captureLayout(name, app.screenshot())
    }

    private func openDevelopmentTunnelSettings() {
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        let rows = app.descendants(matching: .any)
        revealLayoutElement(rows["settings.connection"].firstMatch).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        revealLayoutElement(rows["validation.vpnDiagnostics"].firstMatch).tap()
        XCTAssertTrue(rows["developmentTunnel.service"].firstMatch.waitForExistence(timeout: 8))
    }

    private func checkDirectWiFiFixture(_ scenario: String) {
        launch(scenario, narrow: false, cellular: false, guidedCapture: true)
        openDevelopmentTunnelSettings()
        expectDirectWiFiStatus("Unchecked", path: "LocalDevVPN")
        let check = app.buttons["developmentTunnel.checkService"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: check)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        XCTAssertTrue(revealLayoutElement(check).isHittable)
        if scenario == "direct-wifi-accepted" { attachScreenshot("W30-direct-trial") }
        check.tap()
    }

    func testDirectWiFiFixtureUsesVerifiedEndpointForTeleportAndClear() {
        checkDirectWiFiFixture("direct-wifi-accepted")
        let external = app.buttons["Use LocalDevVPN for Teleport"]
        XCTAssertTrue(external.waitForExistence(timeout: 10))
        expectDirectWiFiStatus("Paired service reached", path: "Direct Wi-Fi")
        XCTAssertTrue(external.isEnabled)
        attachScreenshot("W31-direct-ready")
        app.tabBars.buttons["Map"].tap()
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 5))
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
        // Stop hides the controls even if the adapter rejects the clear endpoint.
        let accepted = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "map.connectionStatus", "Clear request accepted"))
        XCTAssertTrue(accepted.firstMatch.waitForExistence(timeout: 10))
    }

    func testDirectWiFiFixtureKeepsExternalPathWhenServiceIsUnavailable() {
        let outcomes = [
            ("direct-wifi-no-reply", "No reply over Wi-Fi", "W34-direct-no-reply"),
            ("direct-wifi-pairing-rejected", "Pairing failed", "W35-direct-pairing-failed"),
            ("direct-wifi-unavailable", "Developer service unavailable", "W36-direct-unavailable")
        ]
        for (scenario, status, screenshot) in outcomes {
            checkDirectWiFiFixture(scenario)
            expectDirectWiFiStatus(status, path: "LocalDevVPN")
            XCTAssertFalse(app.buttons["Use LocalDevVPN for Teleport"].exists)
            attachScreenshot(screenshot)
        }
    }

    private func expectDirectWiFiStatus(_ status: String, path: String) {
        let service = app.descendants(matching: .any)["developmentTunnel.service"].firstMatch
        let statusPredicate = NSPredicate(format: "value == %@ OR label CONTAINS %@", status, status)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: statusPredicate, object: service)],
                                      timeout: 10), .completed)
        let selection = app.descendants(matching: .any)["developmentTunnel.teleportPath"].firstMatch
        XCTAssertTrue(selection.isHittable)
        XCTAssertTrue((selection.value as? String)?.contains(path) == true || selection.label.contains(path))
    }

    func testBuiltInVPNMapAndSettingsOpenTheSameServiceStatus() {
        launch("home-solid-pin-layout", narrow: false)
        let icon = app.buttons["map.developmentVPN"]
        let nav = app.navigationBars["Development tunnel"]
        let service = app.descendants(matching: .any)["developmentTunnel.service"].firstMatch
        XCTAssertFalse(icon.exists)
        enableMapVPNShortcut()
        reachable("map.developmentVPN")
        attachScreenshot("vpn-map-shortcut-enabled")
        icon.tap()
        XCTAssertTrue(nav.waitForExistence(timeout: 5))
        XCTAssertTrue(revealLayoutElement(service).isHittable)
        XCTAssertTrue(app.buttons["developmentTunnel.checkService"].exists)
        let mapStatus = service.value as? String
        XCTAssertFalse(mapStatus?.isEmpty ?? true)
        attachScreenshot("vpn-status-from-map")
        nav.buttons["Done"].tap()
        XCTAssertTrue(nav.waitForNonExistence(timeout: 5))
        XCTAssertTrue(icon.isHittable)
        openDevelopmentTunnelSettings()
        XCTAssertTrue(nav.waitForExistence(timeout: 5))
        XCTAssertTrue(revealLayoutElement(service).isHittable)
        XCTAssertEqual(service.value as? String, mapStatus)
        attachScreenshot("vpn-status-from-settings")
        let toggle = revealLayoutElement(app.switches["developmentTunnel.showMapShortcut"], towardTop: true)
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
        nav.buttons.firstMatch.tap()
        app.tabBars.buttons["Map"].tap()
        XCTAssertTrue(icon.waitForNonExistence(timeout: 5))
    }

    private func enableMapVPNShortcut() {
        openDevelopmentTunnelSettings()
        let nav = app.navigationBars["Development tunnel"]
        XCTAssertTrue(nav.waitForExistence(timeout: 5))
        let toggle = revealLayoutElement(app.switches["developmentTunnel.showMapShortcut"])
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        nav.buttons.firstMatch.tap()
        let connection = app.navigationBars["Connection"]
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        connection.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Map"].tap()
    }

    func testBuiltInTunnelConnectRequiresConfirmation() {
        launch("home-solid-pin-layout", narrow: false, guidedCapture: true)
        openDevelopmentTunnelSettings()
        XCTAssertFalse(app.buttons["developmentTunnel.connect"].exists)
        revealLayoutElement(app.descendants(matching: .any)["developmentTunnel.startupTest"].firstMatch).tap()
        let connect = app.buttons["developmentTunnel.connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 8))
        let enabled = NSPredicate(format: "enabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: connect)],
                                      timeout: 10), .completed)
        XCTAssertTrue(app.descendants(matching: .any)["developmentTunnel.systemStatus"].firstMatch.exists)
        attachScreenshot("W32-elsepin-vpn")
        let local = app.buttons["developmentTunnel.connectLocal"]
        XCTAssertTrue(local.waitForExistence(timeout: 6))
        revealLayoutElement(local).tap()
        let localPrompt = app.alerts["Connect Elsepin VPN?"]
        XCTAssertTrue(localPrompt.waitForExistence(timeout: 5))
        XCTAssertTrue(localPrompt.buttons["Connect and check"].isHittable)
        attachScreenshot("W37-local-confirmation")
        localPrompt.buttons["Cancel"].tap()
        XCTAssertTrue(localPrompt.waitForNonExistence(timeout: 5))
        XCTAssertTrue(local.isEnabled)
        revealLayoutElement(connect).tap()
        let consent = app.alerts["Connect Elsepin’s test VPN?"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.buttons["Connect test VPN"].isHittable)
        let cancel = consent.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        attachScreenshot("W33-elsepin-vpn-confirmation")
        cancel.tap()
        XCTAssertTrue(consent.waitForNonExistence(timeout: 5))
        XCTAssertTrue(connect.isEnabled)
        XCTAssertFalse(app.buttons["Disconnect"].exists)
        XCTAssertFalse(app.buttons["Remove test configuration"].exists)
    }
    #endif

    func testSavedWireGuardPairingRetriesSlowRouteWithoutWiFi() {
        launch("home-wireguard-delay", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        let row = revealLayoutElement(app.buttons["connection.method"])
        XCTAssertTrue(row.label.contains("WireGuard"), row.label)
        let transport = app.descendants(matching: .any)["connection.transport"].firstMatch
        XCTAssertTrue(transport.waitForExistence(timeout: 6))
        XCTAssertEqual(transport.value as? String, "Detected")
        let phone = app.descendants(matching: .any)["connection.phoneCheck"].firstMatch
        XCTAssertEqual(phone.value as? String, "Not checked")
        revealLayoutElement(app.buttons["connection.check"]).tap()
        let verified = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Verified'"), object: phone)
        XCTAssertEqual(XCTWaiter.wait(for: [verified], timeout: 12), .completed)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("wireguard-transient-recovered")
    }

    func testDoctorPreservesPairingWhenWireGuardProfileIsMissing() {
        launch("home-wireguard-missing", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        revealLayoutElement(app.buttons["connection.doctor"]).tap()
        let issue = app.descendants(matching: .any)["doctor.issue"].firstMatch
        XCTAssertTrue(issue.waitForExistence(timeout: 10))
        XCTAssertEqual(issue.label, "WireGuard profile unavailable")
        XCTAssertFalse(app.descendants(matching: .any)["doctor.retried"].firstMatch.exists)
        XCTAssertFalse(app.buttons["connection.pairOnDevice"].exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("wireguard-profile-missing")
    }

    func testLocalVPNTunnelWithoutURLHandlerCanFinishSetup() {
        // Simulate a working VPN whose first endpoint check races tunnel startup.
        launch("home-local-vpn-no-url", narrow: false, guidedCapture: true)
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        let method = revealLayoutElement(app.buttons["connection.method"])
        XCTAssertTrue(method.label.contains("LocalDevVPN"), method.label)
        let transport = app.descendants(matching: .any)["connection.transport"].firstMatch
        XCTAssertTrue(transport.waitForExistence(timeout: 6))
        XCTAssertEqual(transport.value as? String, "Detected")
        let phone = app.descendants(matching: .any)["connection.phoneCheck"].firstMatch
        XCTAssertEqual(phone.value as? String, "Not checked")
        captureLayout("local-vpn-01-detected", app.screenshot())
        method.tap()
        let picker = app.navigationBars["Connection method"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let builtIn = app.buttons["connection.method.Elsepin VPN"]
        XCTAssertTrue(builtIn.waitForExistence(timeout: 6))
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        XCTAssertTrue(builtIn.isEnabled)
        XCTAssertTrue(builtIn.label.contains("Experimental"))
        attachScreenshot("checklist-built-in-options")
        #else
        XCTAssertFalse(builtIn.isEnabled)
        XCTAssertTrue(builtIn.label.contains("Unavailable"))
        #endif
        XCTAssertFalse(app.buttons["connection.method.Direct Wi-Fi"].exists)
        let row = app.buttons["connection.method.LocalDevVPN"]
        XCTAssertTrue(row.isEnabled)
        let wireGuard = app.buttons["connection.method.WireGuard"]
        let clash = app.buttons["connection.method.Clash Mi"]
        XCTAssertLessThan(builtIn.frame.midY, row.frame.midY)
        XCTAssertLessThan(row.frame.midY, clash.frame.midY)
        XCTAssertLessThan(clash.frame.midY, wireGuard.frame.midY)
        captureLayout("local-vpn-method-picker", app.screenshot())
        row.tap()
        let local = app.navigationBars["LocalDevVPN"]
        XCTAssertTrue(local.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["localvpn.open"].exists)
        revealLayoutElement(app.buttons["Need LocalDevVPN?"]).tap()
        XCTAssertTrue(revealLayoutElement(app.descendants(matching: .any)["localvpn.download"].firstMatch).isHittable)
        captureLayout("local-vpn-instructions", app.screenshot())
        let check = app.buttons["connection.setupCheck"]
        XCTAssertTrue(check.isHittable && check.isEnabled)
        check.tap()
        XCTAssertTrue(local.waitForNonExistence(timeout: 12))
        XCTAssertTrue(method.waitForExistence(timeout: 5))
        XCTAssertEqual(phone.value as? String, "Verified")
        captureLayout("local-vpn-02-verified", app.screenshot())
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testCellularHandoffCancellationVerificationAndRestore() {
        launch("home-local-vpn-no-url", narrow: false, cellularHandoff: true, guidedCapture: true)
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        let cellular = app.buttons["connection.cellular"]
        XCTAssertTrue(cellular.waitForExistence(timeout: 8))
        captureLayout("cellular-01-connection", app.screenshot())
        revealLayoutElement(cellular).tap()
        func tap(_ name: String) {
            let button = app.buttons["cellular." + name]
            XCTAssertTrue(button.waitForExistence(timeout: 6), name)
            revealLayoutElement(button).tap()
        }
        let next = app.buttons["cellular.next"]
        let acknowledge = app.buttons["cellular.checked-data"]
        let noWrite = XCTDarwinNotificationExpectation(notificationName: "com.n3mostudio.elsepin.validation.cellular-write-1")
        noWrite.isInverted = true
        XCTAssertTrue(app.buttons["cellular.connect"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["cellular.teleport"].exists)
        XCTAssertFalse(acknowledge.exists)
        captureLayout("cellular-02-methods", app.screenshot())
        tap("instructions")
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for step in 1...6 {
            XCTAssertTrue(app.staticTexts["Step \(step) of 6"].waitForExistence(timeout: 5))
            captureLayout("cellular-03-guide-\(step)", app.screenshot())
            if step == 2 {
                XCTAssertTrue(app.buttons["cellular.create"].exists)
                XCTAssertTrue(app.staticTexts["Elsepin Cellular Connect"].exists)
                tap("copy.name")
                tap("later")
                XCTAssertTrue(app.buttons["cellular.instructions"].waitForExistence(timeout: 5))
                tap("instructions")
                XCTAssertTrue(app.staticTexts["Step 2 of 6"].waitForExistence(timeout: 5))
            } else if step == 3 {
                XCTAssertTrue(app.staticTexts["phase1"].exists)
                tap("copy.phase")
            } else if step == 4 {
                XCTAssertTrue(app.staticTexts["localdevvpn://enable?scheme=shortcuts"].exists)
                tap("copy.address")
            }
            XCTAssertFalse(app.staticTexts["localdevvpn://disable?scheme=shortcuts"].exists)
            tap("next")
        }
        func request(_ action: String = "Connect", capture: String? = nil) {
            tap("connect")
            let alert = app.alerts["Connect over cellular?"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            XCTAssertTrue(alert.buttons["Cancel"].isHittable)
            if let capture { captureLayout(capture, app.screenshot()) }
            alert.buttons[action].tap()
        }
        func probe(_ attempt: Int) -> XCTDarwinNotificationExpectation {
            XCTDarwinNotificationExpectation(notificationName: "com.n3mostudio.elsepin.validation.cellular-probe-\(attempt)")
        }
        let cancelledProbe = probe(1)
        cancelledProbe.isInverted = true
        request("Cancel", capture: "cellular-04-confirm")
        XCTAssertFalse(acknowledge.exists)
        request() // The first fixture callback cancels.
        XCTAssertTrue(acknowledge.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["cellular.data-only"].exists)
        XCTAssertFalse(app.buttons["cellular.teleport"].exists)
        captureLayout("cellular-05-interrupted", app.screenshot())
        tap("data-only")
        let recovery = app.alerts["Turn On Cellular Data?"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 5))
        recovery.buttons["Cancel"].tap()
        tap("checked-data")
        XCTAssertTrue(acknowledge.waitForNonExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [cancelledProbe], timeout: 0.3), .completed)
        // Inspect the ordered adapter trace instead of relying on delivery
        // order of three Darwin notifications from two successive checks.
        request()
        XCTAssertTrue(app.buttons["cellular.teleport"].waitForExistence(timeout: 12))
        let status = app.staticTexts["cellular.status"].firstMatch
        XCTAssertEqual(status.label, "Connected")
        XCTAssertEqual(status.value as? String, "prepare-unavailable,prepare-ok,fresh-ok")
        let service = app.descendants(matching: .any)["cellular.service"].firstMatch
        XCTAssertEqual(service.value as? String, "Verified")
        XCTAssertFalse(acknowledge.exists)
        captureLayout("cellular-06-verified", app.screenshot())
        let extra = probe(4)
        extra.isInverted = true
        tap("done")
        XCTAssertTrue(cellular.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertEqual(XCTWaiter.wait(for: [extra, noWrite], timeout: 0.5), .completed)
    }

    func testDirectCellularPinRequiresConfirmationAndStopsRefreshing() {
        launch("home-local-vpn-no-url", narrow: false, cellularHandoff: true, guidedCapture: true)
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        XCTAssertTrue(app.buttons["connection.doctor"].waitForExistence(timeout: 8))
        revealLayoutElement(app.buttons["connection.cellular"]).tap()
        func tap(_ name: String) {
            let button = app.buttons["cellular." + name]
            XCTAssertTrue(button.waitForExistence(timeout: 8), name)
            revealLayoutElement(button).tap()
        }
        let forbidden = XCTDarwinNotificationExpectation(notificationName: "com.n3mostudio.elsepin.validation.cellular-write-1")
        forbidden.isInverted = true
        tap("airplane")
        XCTAssertTrue(app.buttons["cellular.open"].waitForExistence(timeout: 5))
        captureLayout("cellular-07-airplane", app.screenshot())
        tap("open")
        XCTAssertTrue(app.buttons["cellular.airplane-on"].waitForExistence(timeout: 5))
        captureLayout("cellular-08-airplane-on", app.screenshot())
        tap("airplane-on")
        XCTAssertTrue(app.buttons["cellular.finish"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["cellular.teleport"].exists)
        captureLayout("cellular-09-airplane-off", app.screenshot())
        tap("finish")
        tap("teleport")
        let alert = app.alerts["Teleport here once?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Test garden entrance'")).firstMatch.exists)
        captureLayout("cellular-10-confirm-pin", app.screenshot())
        alert.buttons["Cancel"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [forbidden], timeout: 0.5), .completed)
        let first = XCTDarwinNotificationExpectation(notificationName: "com.n3mostudio.elsepin.validation.cellular-write-1")
        let second = XCTDarwinNotificationExpectation(notificationName: "com.n3mostudio.elsepin.validation.cellular-write-2")
        second.isInverted = true
        tap("teleport")
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Teleport"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 10), .completed)
        let accepted = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@",
            "cellular.status", "Pin accepted")).firstMatch
        XCTAssertTrue(accepted.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["cellular.teleport"].exists)
        XCTAssertTrue(app.buttons["cellular.stop"].isEnabled)
        XCTAssertFalse(app.buttons["cellular.retryConnection"].exists)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 2), allow.isHittable { allow.tap() }
        captureLayout("cellular-11-pin-returned", app.screenshot())
        // Observe the first real 10 s refresh deadline plus adapter latency.
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 12), .completed)
        let stop = app.buttons["cellular.stop"]
        stop.tap()
        let confirm = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        captureLayout("cellular-12-stop-confirm", app.screenshot())
        confirm.buttons["Stop spoofing"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 6))
        XCTAssertTrue(film.waitForNonExistence(timeout: 22))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.buttons["cellular.retryClear"].exists)
        XCTAssertFalse(accepted.exists)
    }

    func testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress() {
        launch("home-local-vpn-no-url", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["localDevVPN.openOrInstall"].exists)
        let actions = app.buttons.matching(identifier: "connection.setup")
        let setup = revealLayoutElement(actions.firstMatch)
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(setup.label, "Set up LocalDevVPN")
        XCTAssertTrue(app.descendants(matching: .any)["connection.transport"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["connection.phoneCheck"].firstMatch.exists)
        setup.tap()
        XCTAssertTrue(app.navigationBars["LocalDevVPN"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["developmentTunnel.checkService"].exists)
        revealLayoutElement(app.buttons["Advanced"]).tap()
        let ip = revealLayoutElement(app.textFields["developmentTunnel.ip"])
        XCTAssertEqual(ip.value as? String, "10.7.0.1")
        XCTAssertTrue(ip.isEnabled)
        XCTAssertTrue(app.buttons["connection.setupCheck"].isEnabled)
    }

    func testBookmarkSavesFixedPinAndReopensWithoutRenaming() {
        launch("home-solid-pin-layout", narrow: false)
        app.buttons["Select short address"].tap()
        let bookmark = app.buttons["simple.save"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 10))
        bookmark.tap()
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let pinName = app.textFields["Pin name"]
        XCTAssertEqual(pinName.value as? String, "Oak entrance")
        verifyFixedPinEditorWithKeyboard(editor, evidence: "bookmark-fixed-pin-keyboard")
        pinName.typeText(" edited")
        XCTAssertTrue((pinName.value as? String)?.contains("edited") == true)
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        bookmark.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(pinName.value as? String, "Oak entrance", "Cancelling must preserve the original name")
        let favorite = app.buttons["pin.favorite"]
        expectFavoriteValue("0", on: favorite)
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        bookmark.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(pinName.value as? String, "Oak entrance")
        expectFavoriteValue("0", on: favorite)
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        verifySingleLibraryPin(named: "Oak entrance", favorite: false)
    }

    func testRecentPinSavesFixedLocationWithKeyboardVisible() {
        launch("home-solid", narrow: false)
        let search = app.buttons["map.whereTo"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let query = app.textFields["route.searchField"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap()
        query.typeText("cafe\n")
        let name = "Test cafe result for cafe"
        let result = app.staticTexts[name]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        let show = app.buttons["Show pin"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        show.tap()
        XCTAssertTrue(app.buttons["Teleport"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        search.tap()
        XCTAssertTrue(app.staticTexts["Recent pins"].waitForExistence(timeout: 5))
        // The recent list exposes a single button for its name and address.
        let recent = app.buttons.matching(identifier: "placeSearch.recentPin")
            .matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        revealLayoutElement(recent).tap()
        XCTAssertTrue(app.navigationBars["Where to?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Teleport"].isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        search.tap()
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        revealLayoutElement(recent).press(forDuration: 1)
        let savePin = app.buttons["Save pin"].firstMatch
        XCTAssertTrue(savePin.waitForExistence(timeout: 5))
        savePin.tap()

        // Fixed-coordinate Save pin is a native compact naming card with stable
        // identifiers, not a navigation-bar editor. The search sheet closes
        // first so the map is visible above the sheet.
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Where to?"].waitForNonExistence(timeout: 5),
                      "The full-height search sheet must not stay behind Save pin")
        let pinName = app.textFields["Pin name"]
        XCTAssertEqual(pinName.value as? String, name)
        expectFavoriteValue("0", on: app.buttons["pin.favorite"])
        verifyFixedPinEditorWithKeyboard(editor, evidence: "recent-fixed-pin-keyboard")
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["map.follow"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)

        app.buttons["simple.save"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(pinName.value as? String, name)
        app.buttons["pin.favorite"].tap()
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        verifySingleLibraryPin(named: name, favorite: true)
    }

    private func expectFavoriteValue(_ expected: String, on element: XCUIElement,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "exists == true AND hittable == true AND value == %@", expected)
        let reached = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter.wait(for: [reached], timeout: 5)
        XCTAssertEqual(result, .completed,
                       "Expected reachable favorite control to report \(expected), got \(String(describing: element.exists ? element.value : nil))",
                       file: file, line: line)
    }

    private func verifySingleLibraryPin(named name: String, favorite: Bool) {
        openLibrary()
        let pins = app.buttons["library.category.pins"]
        XCTAssertTrue(pins.waitForExistence(timeout: 5))
        if !pins.isSelected { pins.tap() }
        let toggle = app.buttons[name]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, favorite ? "Favorite" : "Saved", "The pin's saved favorite state must match the map")
        XCTAssertEqual(app.buttons.matching(identifier: "Options for \(name)").count, 1,
                       "Repeated star toggles must retain a single saved identity")
    }

    private func verifyFixedPinEditorWithKeyboard(_ editor: XCUIElement, evidence: String) {
        XCTAssertFalse(app.buttons["Search for a location"].exists)
        XCTAssertFalse(app.buttons["Expand map"].exists)
        XCTAssertFalse(app.buttons["Remove name"].exists)
        XCTAssertFalse(app.staticTexts["pin.coordinates"].exists)
        XCTAssertTrue(app.buttons["pin.favorite"].isHittable)
        let pinName = app.textFields["Pin name"]
        XCTAssertTrue(pinName.isHittable)
        pinName.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(pinName.isHittable)
        XCTAssertTrue(editor.buttons["Save"].isHittable && editor.buttons["Save"].isEnabled)
        XCTAssertTrue(editor.buttons["Cancel"].isHittable)
        captureLayout(evidence, app.screenshot())
    }

    func testFreshCellularTeleportExplainsWiFiBeforeStarting() {
        launch("held-location", narrow: false, freshCellular: true)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Connect to teleport"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.staticTexts["Holding location"].exists)
        capture("simulated-cellular-fresh-teleport-rejected")
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        XCTAssertTrue(teleport.isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["map.heldLocationMarker"].exists)
    }

    func testUndoTeleportRequiresConfirmationAndDoesNotChain() {
        // Two taps and a cancel can take over five seconds on a loaded simulator.
        // Use the supported 30-second option for this journey. The Settings
        // check verifies the real default and TripFeaturesTests covers expiry.
        launch("home-solid-pin-layout", narrow: false, cellular: false, extendedUndo: true)
        let short = app.buttons["Select short address"]
        XCTAssertTrue(short.waitForExistence(timeout: 12))
        short.tap()
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 8))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        let held = app.staticTexts["validation.banner"]
        XCTAssertEqual(held.value as? String, "Holding first pin")
        let undo = app.buttons["map.undoTeleport"]
        XCTAssertFalse(undo.exists)
        app.buttons["Select long address"].tap()
        XCTAssertTrue(teleport.waitForExistence(timeout: 8))
        teleport.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertEqual(held.value as? String, "Holding second pin")
        capture("two-teleports-undo")
        undo.tap()
        let review = app.alerts["Teleport back?"]
        XCTAssertTrue(review.waitForExistence(timeout: 3))
        review.buttons["Cancel"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertEqual(held.value as? String, "Holding second pin")
        capture("two-teleports-cancel")
        undo.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 3))
        review.buttons["Teleport back"].tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 8))
        XCTAssertFalse(undo.exists)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Holding first pin"),
                                                  object: held)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        capture("two-teleports-restored")
        app.buttons["map.follow"].tap()
        let marker = app.descendants(matching: .any)["map.heldLocationMarker"].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        XCTAssertTrue(marker.isHittable)
        XCTAssertGreaterThan(marker.frame.minY, app.buttons["map.follow"].frame.maxY)
        XCTAssertLessThan(marker.frame.maxY, app.buttons["session.stop"].frame.minY)
        XCTAssertEqual(held.value as? String, "Holding first pin")
        capture("two-teleports-follow")
        confirmStop()
    }

    func testSettingsEnabledRowsAndDividers() { checkSettingsRows(dark: false) }
    func testSettingsEnabledRowsInDarkMode() { checkSettingsRows(dark: true) }

    private func checkSettingsRows(dark: Bool) {
        launch("home-glass", dark: dark, narrow: false, guidedCapture: true)
        let tab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let safety = revealLayoutElement(app.buttons["settings.sessionSafety"])
        let connection = app.buttons["settings.connection"]
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        XCTAssertTrue(safety.isEnabled)
        XCTAssertTrue(connection.isEnabled)
        XCTAssertLessThan(safety.frame.midY, connection.frame.midY)
        XCTAssertEqual(safety.frame.minX, connection.frame.minX, accuracy: 2)
        XCTAssertGreaterThanOrEqual(safety.frame.height, 44)
        XCTAssertFalse(app.buttons["settings.teleportUndo"].exists)
        let prefix = dark ? "settings-dark-" : "settings-light-"
        captureLayout(prefix + "01-directory", app.screenshot())
        safety.tap()
        let limits = app.navigationBars["Session safety"]
        XCTAssertTrue(limits.waitForExistence(timeout: 8))
        let rows = app.descendants(matching: .any)
        let undo = revealLayoutElement(rows["settings.teleportUndo"].firstMatch)
        let recovery = revealLayoutElement(rows["safety.recovery"].firstMatch)
        XCTAssertLessThan(undo.frame.midY, recovery.frame.midY)
        let notice = revealLayoutElement(rows["safety.notice"].firstMatch)
        XCTAssertLessThan(recovery.frame.midY, notice.frame.midY)
        captureLayout(prefix + "02-safety", app.screenshot())
        limits.buttons.firstMatch.tap()

        let speeds = revealLayoutElement(app.buttons["settings.speeds"])
        XCTAssertTrue(speeds.isEnabled)
        speeds.tap()
        let usual = app.navigationBars["Route defaults"]
        XCTAssertTrue(usual.waitForExistence(timeout: 8))
        captureLayout(prefix + "03-defaults-at-entry", app.screenshot())
        let modes = ["Walk", "Run", "Cycle", "E-bike", "Drive"]
        func readPresets() -> [String] {
            modes.map { name in
                let slider = app.sliders["\(name) speed in miles per hour"]
                XCTAssertTrue(slider.exists && slider.isEnabled)
                XCTAssertGreaterThanOrEqual(slider.frame.height, 44)
                return slider.value as? String ?? ""
            }
        }
        let presets = readPresets()
        XCTAssertEqual(presets, ["3.0 mph", "6.0 mph", "12.0 mph", "15.0 mph", "25.0 mph"])
        let restore = revealLayoutElement(app.buttons["speeds.restore"])
        XCTAssertTrue(restore.isEnabled)
        if restore.frame.maxY > app.tabBars.firstMatch.frame.minY {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(restore.isHittable)
        XCTAssertLessThan(restore.frame.maxY, app.tabBars.firstMatch.frame.minY)
        XCTAssertEqual(readPresets(), presets)
        captureLayout(prefix + "03-presets", app.screenshot())
        restore.tap()
        let prompt = app.alerts["Restore path and speed defaults?"]
        let confirm = prompt.buttons["Restore presets"]
        let cancel = prompt.buttons["Cancel"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5) && confirm.isHittable)
        XCTAssertTrue(cancel.isHittable)
        captureLayout(prefix + "03-restore", app.screenshot())
        cancel.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertFalse(prompt.exists)
        XCTAssertTrue(restore.isHittable)
        XCTAssertEqual(readPresets(), presets)
        captureLayout(prefix + "03-cancel", app.screenshot())

        // Restoring already-default values cannot detect an accidental reset on Cancel.
        if !dark {
            app.sliders["Walk speed in miles per hour"].adjust(toNormalizedSliderPosition: 0.8)
            let custom = readPresets()
            XCTAssertNotEqual(custom[0], presets[0])
            XCTAssertEqual(custom.dropFirst(), presets.dropFirst())
            restore.tap()
            XCTAssertTrue(cancel.waitForExistence(timeout: 5) && cancel.isHittable)
            cancel.tap()
            XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
            XCTAssertEqual(readPresets(), custom)
            captureLayout(prefix + "03-custom-kept", app.screenshot())
            restore.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 5) && confirm.isHittable)
            confirm.tap()
            XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
            XCTAssertEqual(readPresets(), presets)
            captureLayout(prefix + "03-restored", app.screenshot())
        }
        usual.buttons.firstMatch.tap()

        let activities = revealLayoutElement(app.buttons["Live Activities"])
        XCTAssertTrue(activities.isEnabled)
        captureLayout(prefix + "04-movement", app.screenshot())
        activities.tap()
        let enabled = app.switches["activity.enabled"].firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 8))
        let original = enabled.value as? String
        let timer = app.switches["Show update timer"].firstMatch
        func switchActivity() {
            enabled.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        if original == "0" { switchActivity() }
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        for label in ["Show Find My iPhone status", "Show Life360 status"] {
            // SwiftUI only creates these rows when Service status scrolls into view.
            let status = revealLayoutElement(app.switches[label].firstMatch)
            XCTAssertEqual(status.value as? String, "0")
        }
        captureLayout(prefix + "05-activities", app.screenshot())
        _ = revealLayoutElement(enabled, towardTop: true)
        switchActivity()
        XCTAssertTrue(timer.waitForNonExistence(timeout: 5))
        captureLayout(prefix + "06-off", app.screenshot())
        if original == "1" { switchActivity() }
        XCTAssertEqual(enabled.value as? String, original)
        app.navigationBars["Live Activities"].buttons.firstMatch.tap()
        let replay = revealLayoutElement(app.buttons["settings.replayTour"])
        XCTAssertTrue(replay.isEnabled)
        captureLayout(prefix + "help", app.screenshot())
        _ = revealLayoutElement(connection, towardTop: true)
        captureLayout(prefix + "07-device", app.screenshot())
        connection.tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        let tunnel = revealLayoutElement(app.buttons["connection.method"])
        XCTAssertTrue(tunnel.isEnabled)
        XCTAssertFalse(app.buttons["Review setup checklist"].exists)
        XCTAssertTrue(app.buttons["connection.managePairing"].isEnabled)
        captureLayout(prefix + "08-connection", app.screenshot())
        tunnel.tap()
        XCTAssertTrue(app.navigationBars["Connection method"].waitForExistence(timeout: 8))
        let wireguard = revealLayoutElement(app.buttons["connection.method.WireGuard"])
        XCTAssertTrue(wireguard.isEnabled)
        XCTAssertTrue(app.buttons["connection.method.LocalDevVPN"].isEnabled)
        captureLayout(prefix + "09-tunnel", app.screenshot())
    }

    func testMapAndMovementShowsUndoAndPower() {
        launch("home-native-library", narrow: false)
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        revealLayoutElement(app.buttons["settings.sessionSafety"]).tap()
        let limits = app.navigationBars["Session safety"]
        XCTAssertTrue(limits.waitForExistence(timeout: 8))
        let undo = revealLayoutElement(app.descendants(matching: .any)["settings.teleportUndo"].firstMatch)
        XCTAssertTrue(undo.label.contains("5 seconds") || (undo.value as? String)?.contains("5 seconds") == true)
        capture("map-movement-power-and-undo")
        undo.tap()
        let option = app.buttons["30 seconds"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        // Menu pickers report the selected text in the label on iOS 26.2.
        let changed = app.buttons.matching(NSPredicate(format: "identifier == %@ AND (label CONTAINS %@ OR value CONTAINS %@)",
            "settings.teleportUndo", "30 seconds", "30 seconds")).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 5))
        capture("map-movement-thirty-seconds")
        limits.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let power = revealLayoutElement(app.switches["settings.lowPowerMode"].firstMatch)
        let original = power.value as? String
        XCTAssertTrue(power.isHittable)
        power.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let auto = app.buttons["settings.powerAuto"]
        XCTAssertTrue(auto.waitForExistence(timeout: 5))
        XCTAssertNotEqual(power.value as? String, original)
        capture("map-power-manual")
        auto.tap()
        XCTAssertTrue(auto.waitForNonExistence(timeout: 5))
        XCTAssertEqual(power.value as? String, original)
        capture("map-power-follow-phone")
    }

    func testUnconfirmedClearStopsLocallyAndOffersRetryWithoutRepeatAlert() {
        launch("hold-relaunch", narrow: false, cellular: false, failClear: true, prepareHold: true)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        app.buttons["map.follow"].tap()

        let annotations = app.descendants(matching: .any)
        let held = annotations["map.heldLocationMarker"].firstMatch
        let moving = annotations["map.movingLocationMarker"].firstMatch
        XCTAssertTrue(held.waitForExistence(timeout: 10))
        let stop = app.buttons["session.stop"]
        confirmStop(waitForFilm: false)
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["session.daisies"].firstMatch.exists)
        let note = app.staticTexts["Your location may still be simulated."]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertFalse(held.exists)
        XCTAssertFalse(moving.exists)
        capture("stopped-clear-unconfirmed")

        let status = app.buttons["map.connectionStatus"]
        XCTAssertEqual(status.label, "Location may still be simulated")
        XCTAssertTrue(app.staticTexts["Clear not confirmed"].exists)
        XCTAssertTrue(app.buttons["map.retryClear"].isHittable)
        app.buttons["map.clearDetails"].tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        let retry = revealLayoutElement(app.buttons["connection.retryClear"])
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        retry.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        details.buttons["Done"].tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let recurrence = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.app.alerts.firstMatch.exists || held.exists || moving.exists || stop.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [recurrence], timeout: 21), .timedOut)
        XCTAssertEqual(status.label, "Location may still be simulated")

        app.terminate()
        app.launchArguments.append("--preserve-everyday-test-data")
        app.launch()
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "Location may still be simulated")
        XCTAssertFalse(held.exists)
        XCTAssertFalse(moving.exists)
        XCTAssertFalse(stop.exists)

        // Relaunch must preserve the repair path without allowing a setup
        // probe to replace the unresolved clear.
        app.buttons["map.clearDetails"].tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(revealLayoutElement(app.buttons["connection.retryClear"]).isEnabled)
        revealLayoutElement(app.buttons["Connection settings"]).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Review setup checklist"].exists)
        XCTAssertFalse(app.buttons["settings.developmentTunnel"].exists)
        XCTAssertTrue(revealLayoutElement(app.buttons["connection.doctor"]).isEnabled)
        openManagePairing()
        let replace = app.buttons["Replace pairing"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        replace.tap()
        let importFile = app.buttons["connection.importPairing"]
        XCTAssertTrue(importFile.waitForExistence(timeout: 5))
        XCTAssertTrue(importFile.isHittable && importFile.isEnabled)
        XCTAssertFalse(app.buttons["Remove pairing"].exists)
        XCTAssertFalse(app.buttons["connection.checkPairing"].exists)
        closeManagePairing()
        XCTAssertTrue(revealLayoutElement(app.buttons["connection.retryClear"]).isEnabled)
    }

    func testSelectedCustomPinRefreshesItsSavedAndRecentAddresses() {
        launch("pin-address-refresh", narrow: false)
        let toggle = app.buttons["map.pinAddressToggle"]
        let address = app.staticTexts["12 Main Street, New York, NY 10019"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.label.contains("My saved destination"))
        XCTAssertTrue(toggle.isHittable)
        XCTAssertFalse(address.exists)
        capture("address-01-collapsed")
        toggle.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.label.contains("My saved destination"))
        capture("address-02-refreshed")
        app.buttons["Check saved address refresh"].tap()
        XCTAssertEqual(app.staticTexts["validation.pinAddressReport"].label, "Saved and recent addresses refreshed")

        toggle.tap()
        XCTAssertTrue(address.waitForNonExistence(timeout: 5))
        app.buttons["Edit pin from old snapshot"].tap()
        let save = app.navigationBars["Edit pin"].buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        capture("address-03-old-snapshot")
        save.tap()
        let check = app.buttons["Check saved address refresh"]
        let editorDismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [editorDismissed], timeout: 5), .completed)
        XCTAssertTrue(check.isHittable)
        check.tap()
        XCTAssertEqual(app.staticTexts["validation.pinAddressReport"].label, "Saved and recent addresses refreshed")
        XCTAssertTrue(toggle.label.contains("My saved destination"))
        toggle.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        capture("address-04-reopened")
    }
    func testIdleTraySitsAboveSolidNavigation() {
        checkIdleTray(solid: true)
    }
    func testIdleTraySitsAboveGlassNavigation() {
        checkIdleTray(solid: false)
    }
    private func checkIdleTray(solid: Bool) {
        launch(solid ? "home-solid" : "home-glass", narrow: false)
        XCTAssertTrue(app.staticTexts["Where to next?"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Saved"].exists)
        let joystick = app.buttons["Joystick"]
        XCTAssertTrue(joystick.isHittable)
        let navigation = app.tabBars.firstMatch
        XCTAssertTrue(navigation.exists)
        let gap = navigation.frame.minY - joystick.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 12, "Tray actions must clear navigation")
        XCTAssertLessThanOrEqual(gap, 60, "The compact idle tray must not float above navigation")
        capture(solid ? "16-idle-solid-tray-spacing" : "17-idle-glass-tray-spacing")
    }
    func testWidgetFromHomeScreenGallery() throws {
        try verifyWidgetInSystemGallery(.shortcuts)
    }
    func testMyWidgetFromHomeScreenGallery() throws {
        try verifyWidgetInSystemGallery(.custom)
    }
    func testSmallLocationNameOnlyFromHomeScreenGallery() throws {
        try verifyWidgetInSystemGallery(.location)
    }
    private enum GalleryWidget: String {
        case shortcuts = "LocusLibrary", custom = "ElsepinSavedWidget", location = "ShiftLocation"
        var title: String {
            switch self {
            case .shortcuts: return "Saved shortcuts"
            case .custom: return "My widget"
            case .location: return "Location shortcut"
            }
        }
    }

    private struct WidgetReading: Equatable {
        let count: Int
        let configurations: String
        let matches: [String]

        func confirms(_ selection: GalleryWidget, after stage: String, before: Int) -> Bool {
            guard count == before + 1 else { return false }
            return matches.contains { row in
                (stage != "Weekend" || row.hasSuffix("/preset-matched"))
                    && (selection != .location || row.contains("/small-location/"))
                    && (stage != "Route start" || row.hasSuffix("/small-location/route-name"))
            }
        }
    }

    // WidgetCenter may briefly return both old and new configurations while
    // the Home Screen shows one tile. Read every visible row and the details
    // from a single generation of the host. Never collapse duplicate IDs.
    private func widgetReading(_ kind: String) -> WidgetReading? {
        guard let screen = try? app.snapshot() else { return nil }
        var nodes = [screen]
        var details: String?
        var count = 0
        while let node = nodes.popLast() {
            if node.elementType == .staticText {
                if node.identifier == "validation.widgetInstall" {
                    guard details == nil, node.label == "Shared widget data ready",
                          let value = node.value as? String, !value.isEmpty, value != "pending" else { return nil }
                    details = value
                }
                if node.label == "Installed · " + kind { count += 1 }
            }
            nodes.append(contentsOf: node.children)
        }
        guard let details else { return nil }
        let rows = details == "none" ? [] : details.components(separatedBy: ", ")
        guard rows.allSatisfy({ $0.contains("/#") }) else { return nil }
        let matches = rows.filter { $0.hasPrefix(kind + "/") }
        guard matches.count == count else { return nil }
        return WidgetReading(count: count, configurations: details, matches: matches)
    }

    private func verifyWidgetInSystemGallery(_ selection: GalleryWidget) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ELSEPIN_HOME_WIDGET"] == "1")
        launch("widget-home-screen", narrow: false)
        let registration = app.staticTexts["validation.widgetInstall"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Shared widget data ready"),
                                              object: registration)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
        let kind = selection.rawValue
        let custom = selection == .custom
        let baseline = try XCTUnwrap(widgetReading(kind))
        let before = baseline.count
        if custom || selection == .location {
            XCTAssertEqual(before, 0, "An existing widget could satisfy the choice for a different tile")
        }
        if selection == .location {
            XCTAssertFalse(app.buttons["simple.route"].exists)
            XCTAssertFalse(app.staticTexts["River Landing"].exists)
        }
        print("WIDGET_BASELINE \(kind) before=\(before) configurations=\(baseline.configurations)")
        func verifyRegistration(_ stage: String) {
            var last: WidgetReading?
            let registered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let sample = self.widgetReading(kind)
                if sample != last {
                    print("WIDGET_SAMPLE \(stage) configurations=\(sample?.configurations ?? "pending")")
                    last = sample
                }
                return sample?.confirms(selection, after: stage, before: before) == true
            }, object: nil)
            let result = XCTWaiter.wait(for: [registered], timeout: 20)
            // Log before asserting, since this suite stops on its first failure.
            print("WIDGET_REGISTRATION \(kind) \(stage) before=\(before) after=\(last?.count ?? -1) configurations=\(last?.configurations ?? "pending")")
            if result != .completed && stage == "Route start" {
                // The same ID may have appeared with both its previous and new
                // configuration. Record a fresh process separately. This cannot
                // replace the live count, hide duplicates or change the verdict.
                capture("location-system-live-count")
                app.terminate()
                app.launch()
                let refreshed = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label == 'Shared widget data ready'"), object: registration)
                _ = XCTWaiter.wait(for: [refreshed], timeout: 6)
                let cold = widgetReading(kind)
                print("WIDGET_COLD_COUNT after=\(cold?.count ?? -1) configurations=\(cold?.configurations ?? "pending")")
                capture("location-system-cold-count")
            }
            XCTAssertEqual(result, .completed,
                           "WidgetCenter must confirm one new \(kind) widget after \(stage)")
            XCTAssertEqual(last?.count, before + 1)
            let confirmed = widgetReading(kind)
            XCTAssertEqual(confirmed?.count, before + 1)
            XCTAssertTrue(confirmed?.confirms(selection, after: stage, before: before) == true,
                          "Widget choice changed after \(stage): \(confirmed?.configurations ?? "pending")")
            XCTAssertFalse(app.buttons["session.stop"].exists)
        }
        capture("home-widget-00-library")
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func snapshot(_ name: String) {
            let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screen.name = name
            screen.lifetime = .keepAlways
            self.add(screen)
            let tree = XCTAttachment(string: spring.debugDescription)
            tree.name = name + "-tree"
            tree.lifetime = .keepAlways
            self.add(tree)
        }
        func control(_ label: String) -> XCUIElement {
            spring.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
        }
        XCUIDevice.shared.press(.home)
        let icons = spring.icons.matching(NSPredicate(format: "label ==[c] 'Elsepin' AND value != 'Widget'"))
        func visibleIcon() -> XCUIElement? {
            icons.allElementsBoundByIndex.first { $0.isHittable }
        }
        for _ in 0..<3 {
            if icons.firstMatch.waitForExistence(timeout: 4), visibleIcon() != nil { break }
            spring.swipeLeft()
        }
        snapshot("home-widget-01-home")
        guard visibleIcon() != nil else { return XCTFail("Missing Elsepin icon") }
        let widgets = spring.icons.matching(NSPredicate(format: "label == 'Elsepin' AND value == 'Widget'"))
        let homeCount = widgets.count
        // On the disposable simulator, long-press the blank wallpaper below
        // the two icon rows. This enters editing without an icon context menu.
        spring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.4)
        snapshot("home-widget-02-wallpaper")
        let editor = control("Edit")
        guard editor.waitForExistence(timeout: 7) else {
            snapshot("home-widget-03-edit-missing")
            return XCTFail("Home Screen editing controls unavailable")
        }
        editor.tap()
        let addWidget = control("Add Widget")
        _ = addWidget.waitForExistence(timeout: 5)
        snapshot("home-widget-03-add")
        guard addWidget.exists else { return XCTFail("No Add Widget in Home Screen editor") }
        addWidget.tap()
        let search = spring.searchFields.firstMatch
        _ = search.waitForExistence(timeout: 12)
        snapshot("home-widget-04-picker")
        guard search.exists else { return XCTFail("No widget search field") }
        search.tap()
        search.typeText("Elsepin")
        let result = spring.descendants(matching: .any).matching(NSPredicate(
            format: "(label ==[c] 'Elsepin' OR label ==[c] 'ElsepinValidation') AND elementType != %d AND elementType != %d",
            XCUIElement.ElementType.icon.rawValue, XCUIElement.ElementType.searchField.rawValue)).firstMatch
        _ = result.waitForExistence(timeout: 10)
        snapshot("home-widget-05-results")
        guard result.exists, result.isHittable else { return XCTFail("Elsepin missing from WidgetKit search") }
        result.tap()
        // On iOS 26 the plus glyph contributes a leading space to this label.
        let add = spring.buttons.matching(NSPredicate(format: "label ENDSWITH[c] 'Add Widget'")).firstMatch
        _ = add.waitForExistence(timeout: 12)
        snapshot("home-widget-06-detail")
        guard add.exists, add.isHittable else { return XCTFail("No Add Widget in gallery") }
        // Select the intended widget kind even if iOS reorders the gallery.
        let title = "Elsepin, " + selection.title
        let saved = selection == .location
            ? spring.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", title, "Widget, Small")).element
            : spring.buttons[title]
        // During a gallery swipe SpringBoard can expose the next button with
        // CGRect.null. Asking for its hit point then raises an XCTest error.
        let screen = selection == .location ? spring.frame : .zero
        func smallPreviewReady() -> Bool {
            guard saved.exists else { return false }
            guard let frame = try? saved.snapshot().frame, !frame.isEmpty,
                  frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite
            else { return false }
            return screen.contains(frame) && frame.minX < screen.midX && screen.midX < frame.maxX
        }
        for page in 1...7 {
            if selection == .location ? smallPreviewReady() : (saved.exists && saved.isHittable) { break }
            let start = spring.coordinate(withNormalizedOffset: CGVector(dx: 0.77, dy: 0.58))
            let end = spring.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.58))
            start.press(forDuration: 0.08, thenDragTo: end)
            let ready = selection == .location
                ? NSPredicate { _, _ in smallPreviewReady() }
                : NSPredicate(format: "exists == true AND hittable == true")
            let visible = XCTNSPredicateExpectation(predicate: ready, object: saved)
            _ = XCTWaiter.wait(for: [visible], timeout: 1.5)
            snapshot("home-widget-1\(page)-choice")
        }
        if selection == .location, !smallPreviewReady() { return XCTFail("Small preview never settled onscreen") }
        guard saved.exists, saved.isHittable else { return XCTFail("\(kind) missing in the system gallery") }
        if selection == .location {
            // The gallery exposes the actual square. The installed icon frame
            // also includes the app name. WidgetCenter verifies its family.
            XCTAssertEqual(saved.frame.width, saved.frame.height, accuracy: 4, "Choose the small widget")
            snapshot("location-system-00-small-preview")
        }
        if custom { snapshot("my-system-01-gallery") }
        add.tap()
        let done = control("Done")
        if done.waitForExistence(timeout: 7), done.isHittable { done.tap() }
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
        // A gallery preview is a button. Only the installed widget is an icon.
        let widget = widgets.firstMatch
        let onHomeScreen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"),
                                                     object: widget)
        let installedResult = XCTWaiter.wait(for: [onHomeScreen], timeout: 8)
        if installedResult != .completed {
            print("WIDGET_HOME_MISSED kind=\(kind) state=\(spring.state.rawValue)")
            snapshot("home-widget-install-missed")
        }
        XCTAssertEqual(installedResult, .completed)
        XCTAssertEqual(widgets.count, homeCount + 1)
        if custom {
            // An empty placeholder already counts as an icon. Require the
            // extension to render the unconfigured layout before leaving Home.
            let instruction = widget.staticTexts.matching(NSPredicate(format: "label == %@",
                "Hold this widget and choose Edit Widget to select a saved layout.")).firstMatch
            let loaded = instruction.waitForExistence(timeout: 22)
            if !loaded { snapshot("my-system-install-incomplete") }
            XCTAssertTrue(loaded, "The installed widget did not load its saved layout instructions")
        } else if selection == .location {
            XCTAssertLessThan(widget.frame.width, spring.frame.width / 2)
            let prompt = widget.staticTexts["Choose a location"]
            let loaded = prompt.waitForExistence(timeout: 22)
            snapshot("location-system-01-unconfigured")
            XCTAssertTrue(loaded)
            XCTAssertTrue(widget.staticTexts["Edit Widget"].exists)
        }
        snapshot("home-widget-07-installed")
        // A suspended validation host may have been reclaimed while editing Home.
        // Never replace the saved layout or its IDs during either registration check.
        app.launchArguments.append("--preserve-widget-test-data")
        app.activate()
        verifyRegistration("Add")
        capture("home-widget-08-registered")
        if custom || selection == .location {
            // Return to Home normally. Killing the host here can invalidate the
            // widget's remote accessibility tree while SpringBoard is editing.
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(spring.wait(for: .runningForeground, timeout: 8))
            XCTAssertTrue(widget.waitForExistence(timeout: 8) && widget.isHittable)
            XCTAssertEqual(widgets.count, homeCount + 1)
            widget.press(forDuration: 1.0)
            let editWidget = spring.buttons["Edit Widget"].firstMatch
            _ = editWidget.waitForExistence(timeout: 6)
            snapshot(custom ? "my-system-02-menu" : "location-system-02-menu")
            guard editWidget.exists && editWidget.isHittable else { return XCTFail("No Edit Widget action") }
            editWidget.tap()
            guard editWidget.waitForNonExistence(timeout: 8) else {
                snapshot(custom ? "my-system-edit-menu-still-open" : "location-system-edit-menu-still-open")
                return XCTFail("Edit Widget did not dismiss the Home Screen menu")
            }
            // SpringBoard exposes the label as inert text and the value as a separate button.
            let field = spring.buttons["Choose"].firstMatch
            _ = field.waitForExistence(timeout: 8)
            if selection == .location {
                snapshot("location-system-03-edit")
                let toggle = spring.switches["Name only"].firstMatch
                XCTAssertTrue(toggle.waitForExistence(timeout: 6) && toggle.isHittable)
                XCTAssertEqual(toggle.value as? String, "0")
                XCTAssertTrue(field.isHittable)
                field.tap()
                let route = spring.descendants(matching: .any).matching(NSPredicate(
                    format: "label CONTAINS[c] 'Riverside Walk'")).firstMatch
                XCTAssertTrue(route.waitForExistence(timeout: 15) && route.isHittable)
                snapshot("location-system-04-options")
                route.tap()
                let selected = spring.buttons["Riverside Walk"].firstMatch
                XCTAssertTrue(selected.waitForExistence(timeout: 6))
                XCTAssertEqual(toggle.value as? String, "0")
                // SpringBoard exposes the whole row as a switch on iOS 26.
                // Tap its visible trailing control once, or center a standalone switch.
                XCTAssertTrue(toggle.isHittable)
                let frame = toggle.frame
                let x: CGFloat = frame.width > 100 ? 0.9 : 0.5
                toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
                let value = toggle.value as? String
                print("WIDGET_NAME_ONLY frame=\(frame) tapX=\(x) value=\(value ?? "missing")")
                if value != "1" { snapshot("location-system-05-switch-missed") }
                XCTAssertEqual(value, "1")
                snapshot("location-system-05-chosen")
                spring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.81)).tap()
                let name = widget.staticTexts["Riverside Walk"]
                let loaded = name.waitForExistence(timeout: 22)
                snapshot("location-system-06-configured")
                if !loaded {
                    // Diagnose what iOS saved without reloading the tile or retrying the tap.
                    // This observation can never turn a missed Home Screen deadline green.
                    app.activate()
                    _ = registration.waitForExistence(timeout: 5)
                    let ready = XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == 'Shared widget data ready'"), object: registration)
                    _ = XCTWaiter.wait(for: [ready], timeout: 6)
                    print("WIDGET_MISSED_TILE configurations=\(widgetReading(kind)?.configurations ?? "pending")")
                    capture("location-system-missing-tile-registration")
                }
                XCTAssertTrue(loaded, "Home Screen missed the 22-second deadline for Riverside Walk")
                XCTAssertFalse(selected.exists)
                XCTAssertTrue(widget.isHittable)
                XCTAssertEqual(widgets.count, homeCount + 1)
                XCTAssertEqual(widget.staticTexts.count, 1)
                XCTAssertFalse(widget.staticTexts["Preview start pin"].exists)
                widget.tap()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
                XCTAssertTrue(app.buttons["simple.route"].waitForExistence(timeout: 10))
                XCTAssertTrue(app.staticTexts["River Landing"].waitForExistence(timeout: 6))
                XCTAssertFalse(app.buttons["session.stop"].exists)
                capture("location-system-07-preview")
                verifyRegistration("Route start")
                return
            }
            snapshot("my-system-03-edit")
            guard field.exists && field.isHittable else { return XCTFail("No Saved widget picker") }
            field.tap()
            let weekend = spring.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS[c] 'Weekend'")).firstMatch
            _ = weekend.waitForExistence(timeout: 15)
            snapshot("my-system-04-options")
            guard weekend.exists && weekend.isHittable else { return XCTFail("Missing saved Weekend layout") }
            weekend.tap()
            let chosen = spring.buttons["Weekend"].firstMatch
            XCTAssertTrue(chosen.waitForExistence(timeout: 6))
            snapshot("my-system-05-chosen")
            spring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.81)).tap()
            let cedar = widget.buttons["Preview pin, Cedar Point"]
            let loadedInTime = cedar.waitForExistence(timeout: 22)
            snapshot("my-system-06-configured")
            let stillVisible = cedar.exists
            let returnedToHome = !chosen.exists && widget.isHittable
            XCTAssertEqual(widgets.count, homeCount + 1)
            // Even a missing tile needs a second observation. Did WidgetKit
            // actually save a matching selection? Keep the original deadline.
            print("WIDGET_TILE inTime=\(loadedInTime) visible=\(stillVisible)")
            app.terminate()
            app.launch()
            verifyRegistration("Weekend")
            capture("my-system-07-registered")
            XCTAssertTrue(returnedToHome, "The editor must dismiss back to the installed widget")
            XCTAssertTrue(loadedInTime, "Home Screen missed the 22-second deadline for Cedar Point")
            XCTAssertTrue(stillVisible, "Home Screen has not loaded the selected layout")
        }
    }

    func testWidgetThemeAndLayoutAreIndependentOfTheApp() {
        launch("widget-settings", narrow: false)
        let picker = app.buttons["widgets.theme"]
        XCTAssertTrue(picker.waitForExistence(timeout: 12))
        let preview = app.descendants(matching: .any)["widgets.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 6))
        XCTAssertTrue((preview.value as? String)?.contains("Match app, List") == true)
        capture("widget-01-list")
        app.buttons["Grid"].tap()
        picker.tap()
        let dusk = app.buttons["widgets.theme.dusk"]
        XCTAssertTrue(dusk.waitForExistence(timeout: 6))
        dusk.tap()
        XCTAssertTrue(dusk.isSelected)
        capture("widget-02-colors")
        app.navigationBars["Widget theme"].buttons.firstMatch.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        XCTAssertEqual(preview.value as? String, "Dusk, Grid, Porcelain app")
        capture("widget-03-grid")
        app.buttons["Location"].tap()
        capture("widget-04-route")
        app.buttons["Favorite"].tap()
        capture("widget-05-favorite")
        picker.tap()
        app.buttons["widgets.theme.matchApp"].tap()
        app.navigationBars["Widget theme"].buttons.firstMatch.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        XCTAssertEqual(preview.value as? String, "Match app, Grid, Porcelain app")
    }

    func testWidgetStartingPinOpensWithoutSendingLocation() {
        launch("widget-gallery", narrow: false)
        let link = app.descendants(matching: .any)["widget.startPin"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 12))
        XCTAssertTrue(link.isHittable)
        XCTAssertGreaterThanOrEqual(link.frame.height, 44)
        capture("widget-06-independent")
        link.tap()
        XCTAssertTrue(app.buttons["simple.route"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertTrue(app.staticTexts["Oak Terrace"].waitForExistence(timeout: 6))
        _ = app.staticTexts["Pin ready. Your location hasn’t changed."].waitForNonExistence(timeout: 5)
        capture("widget-07-pin-handoff")
    }

    func testWidgetGridOpensTheSelectedPin() {
        launch("widget-gallery", narrow: false)
        let tile = app.widgetPreviewLinks["Preview pin, Cedar Point"]
        XCTAssertTrue(tile.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(tile.frame.height, 44)
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(app.buttons["simple.route"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Cedar Point"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("widget-09-grid-handoff")
    }

    func testWidgetReviewOpensPlannerWithoutStarting() {
        launch("widget-gallery", narrow: false)
        let link = app.descendants(matching: .any)["widget.reviewRoute"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 12))
        XCTAssertTrue(link.isHittable)
        XCTAssertGreaterThanOrEqual(link.frame.height, 44)
        link.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("widget-08-review-handoff")
    }

    func testNativeTabsPreserveDrillDownInLightAppearance() {
        checkNativeTabs(dark: false)
    }

    func testNativeTabsPreserveDrillDownWithDarkReducedMotion() {
        restoreAccessibility = true
        configureAccessibility(true)
        checkNativeTabs(dark: true)
    }

    func testSavedRouteConflictKeepsDraftAndRequiresExplicitSave() throws {
        launch("home-library-loading", narrow: false, savedRouteConflict: true)
        app.tabBars.firstMatch.buttons["Library"].tap()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        routes.tap()
        XCTAssertTrue(app.descendants(matching: .any)["library.loading"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["validation.finishLibraryLoad"].tap()
        let old = app.buttons["Options for Riverside walk"]
        let latest = app.buttons["Options for Newer walk"]
        XCTAssertTrue(old.waitForExistence(timeout: 10))

        func probe(_ expected: String) {
            app.buttons["validation.checkLibraryProtection"].tap()
            let result = app.staticTexts["validation.libraryProtection"]
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: result)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, result.label)
        }
        func rename(_ options: XCUIElement) -> XCUIElement {
            options.tap()
            let action = app.buttons["Rename"]
            XCTAssertTrue(action.waitForExistence(timeout: 5))
            action.tap()
            let field = app.alerts["Rename trip"].textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            return field
        }
        probe("second_owner_saved")
        let field = rename(old)
        field.tap()
        field.typeText("829")
        let draft = try XCTUnwrap(field.value as? String)
        XCTAssertTrue(draft.contains("829"))
        captureLayout("saved-route-conflict-01-draft", app.screenshot())
        app.alerts["Rename trip"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Saved routes changed. Your edit hasn’t been saved."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["library.add.routes"].isEnabled)
        probe("blocked_unchanged")
        captureLayout("saved-route-conflict-02-protected", app.screenshot())
        app.buttons["library.retry"].tap()
        XCTAssertTrue(latest.waitForExistence(timeout: 10))
        probe("reloaded_unchanged")
        captureLayout("saved-route-conflict-03-reloaded", app.screenshot())
        XCTAssertEqual(rename(latest).value as? String, draft)
        captureLayout("saved-route-conflict-04-recovered", app.screenshot())
        app.alerts["Rename trip"].buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Options for " + draft].waitForExistence(timeout: 5))
        probe("draft_and_history_saved")
        XCTAssertFalse(app.buttons["session.stop"].exists)
        captureLayout("saved-route-conflict-05-saved", app.screenshot())
    }

    func testDeferredLibraryLoadPreservesRoutesAndKeepsTabsUsable() {
        diagnosticJourney = "deferred_library"
        diagnosticStarted = ProcessInfo.processInfo.systemUptime
        launch("home-library-loading", narrow: false)
        let tabs = app.tabBars.firstMatch
        tabs.buttons["Library"].tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        routes.tap()
        XCTAssertTrue(app.descendants(matching: .any)["library.loading"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Create a route here, or save one from the map."].exists)
        XCTAssertFalse(app.staticTexts["No routes"].exists)
        XCTAssertFalse(app.buttons["library.add.routes"].isEnabled)
        XCTAssertFalse(app.buttons["library.importGPX"].isEnabled)
        diagnosticPhase("loading_visible")

        tabs.buttons["Map"].tap()
        XCTAssertTrue(app.staticTexts["Where to next?"].waitForExistence(timeout: 5))
        XCTAssertTrue(tabs.buttons["Map"].isSelected)
        diagnosticPhase("map_usable")
        tabs.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(tabs.buttons["Settings"].isSelected)
        diagnosticPhase("settings_usable")
        // The lower Settings sections are built lazily. Reveal the row before querying it.
        let widgets = revealLayoutElement(app.buttons["Home Screen widgets"])
        XCTAssertTrue(widgets.waitForExistence(timeout: 5))
        captureLayout("deferred-settings-widgets", app.screenshot())
        widgets.tap()
        XCTAssertTrue(app.navigationBars["Home Screen widgets"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["library.loading"].firstMatch.exists)
        XCTAssertFalse(app.switches["Riverside walk"].exists)
        app.buttons["validation.checkLibraryProtection"].tap()
        let protection = app.staticTexts["validation.libraryProtection"]
        XCTAssertTrue(protection.waitForExistence(timeout: 5))
        XCTAssertEqual(protection.label, "blocked_and_unchanged")
        captureLayout("deferred-widgets-protected", app.screenshot())
        diagnosticPhase("write_protected")

        tabs.buttons["Library"].tap()
        XCTAssertTrue(routes.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["library.loading"].firstMatch.exists)
        diagnosticPhase("release_requested")
        app.buttons["validation.finishLibraryLoad"].tap()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["library.loading"].firstMatch.exists)
        XCTAssertTrue(app.buttons["library.add.routes"].isEnabled)
        XCTAssertTrue(app.buttons["library.importGPX"].isEnabled)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Premature route")).firstMatch.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists, "Loading the library must not start movement")
        diagnosticPhase("route_loaded")
        tabs.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Home Screen widgets"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["widgets.mine"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["library.loading"].firstMatch.exists)
        app.buttons["validation.checkLibraryProtection"].tap()
        XCTAssertEqual(protection.label, "ready_and_unchanged")
    }

    func testNativeTabsStartupControl() {
        diagnosticJourney = "startup_control"
        diagnosticStarted = ProcessInfo.processInfo.systemUptime
        capturesFinalState = false
        launch("home-glass", narrow: false)
        let map = app.tabBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        diagnosticPhase("map_ready")
    }

    private func checkNativeTabs(dark: Bool) {
        diagnosticJourney = "native_tabs"
        diagnosticStarted = ProcessInfo.processInfo.systemUptime
        launch(dark ? "home-solid" : "home-glass", dark: dark, narrow: false, retainedLibraryItem: true)
        let bar = app.tabBars.firstMatch
        let map = bar.buttons["Map"]
        let library = bar.buttons["Library"]
        let settings = bar.buttons["Settings"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        diagnosticPhase("map_ready")

        diagnosticPhase("settings_requested")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(settings.isSelected)
        diagnosticPhase("settings_ready")
        diagnosticPhase("appearance_requested")
        revealLayoutElement(app.buttons["settings.appearance"]).tap()
        let appearance = app.navigationBars["Appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        diagnosticPhase("appearance_ready")

        diagnosticPhase("library_requested")
        library.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.isSelected)
        diagnosticPhase("library_ready")
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        diagnosticPhase("routes_requested")
        routes.tap()
        XCTAssertTrue(routes.isSelected)
        diagnosticPhase("routes_ready")
        diagnosticPhase("deleted_requested")
        revealLayoutElement(app.buttons["library.recentlyDeleted"]).tap()
        let deleted = app.navigationBars["Recently Deleted"]
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))
        diagnosticPhase("deleted_ready")

        diagnosticPhase("map_requested")
        map.tap()
        XCTAssertTrue(app.staticTexts["Where to next?"].waitForExistence(timeout: 5))
        XCTAssertTrue(map.isSelected)
        diagnosticPhase("map_returned")
        diagnosticPhase("restore_settings_requested")
        settings.tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        XCTAssertTrue(settings.isSelected)
        diagnosticPhase("restored_appearance")
        diagnosticPhase("restore_library_requested")
        library.tap()
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))
        XCTAssertTrue(library.isSelected)
        diagnosticPhase("restored_deleted")
        diagnosticPhase("back_requested")
        deleted.buttons.firstMatch.tap()
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        XCTAssertTrue(routes.isSelected)
        diagnosticPhase("routes_restored")
        diagnosticPhase("capture_begin")
        capture(dark ? "native-tabs-dark-reduced-motion" : "native-tabs-light")
        diagnosticPhase("capture_complete")
    }
    private func dismissProfilePicker(_ picker: XCUIElement) {
        // In a nested folder Files shows Back in place of Cancel. The separate
        // element named Cancel can belong to the sort menu. Dismiss the sheet
        // by its bar in that case, without saving even a synthetic profile.
        let cancel = picker.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            let bar = picker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94))
            bar.press(forDuration: 0.1, thenDragTo: bottom)
        }
    }

    private func cancelProfileExport(capture name: String, returningTo export: XCUIElement) {
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 90))
        XCTAssertTrue(picker.buttons["Save"].firstMatch.waitForExistence(timeout: 30))
        captureLayout(name, app.screenshot())
        dismissProfilePicker(picker)
        XCTAssertTrue(picker.waitForNonExistence(timeout: 25))
        let available = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true AND hittable == true"),
            object: export)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 12), .completed)
    }

    func testClashProfileCanBeCancelledWithoutChangingProvider() {
        capturesFinalState = false
        launch("empty", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        let provider = revealLayoutElement(app.buttons["connection.method"])
        let before = provider.label
        provider.tap()
        let bar = app.navigationBars["Connection method"]
        XCTAssertTrue(bar.waitForExistence(timeout: 7))
        revealLayoutElement(app.buttons["connection.method.Clash Mi"]).tap()
        let clash = app.navigationBars["Clash Mi"]
        XCTAssertTrue(clash.waitForExistence(timeout: 8))
        let export = app.buttons["clash.export"]
        XCTAssertTrue(export.isHittable)
        captureLayout("clash-local-profile", app.screenshot())
        export.tap()
        cancelProfileExport(capture: "clash-local-files", returningTo: export)
        XCTAssertTrue(clash.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["clash.open"].exists)
        clash.buttons.firstMatch.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 7))
        bar.buttons["Done"].tap()
        XCTAssertTrue(provider.waitForExistence(timeout: 7))
        XCTAssertEqual(provider.label, before)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testWireGuardProfileExport() {
        capturesFinalState = false
        launch("empty", dark: true, narrow: false, guidedCapture: true)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 8))
        let provider = revealLayoutElement(app.buttons["connection.method"])
        let before = provider.label
        provider.tap()
        let picker = app.navigationBars["Connection method"]
        XCTAssertTrue(picker.waitForExistence(timeout: 7))
        let open = app.buttons["connection.method.WireGuard"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        revealWelcomeElement(open).tap()
        let export = app.buttons["wireguard.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["wireguard.select"].exists)
        XCTAssertTrue(app.buttons["connection.setupCheck"].exists)
        captureLayout("wireguard-01-setup", app.screenshot())
        revealWelcomeElement(export).tap()

        // Exercise real profile generation, Keychain and the Files handoff.
        // The private test profile must never leave the disposable simulator.
        cancelProfileExport(capture: "W26-wireguard-files", returningTo: export)
        XCTAssertFalse(app.buttons["wireguard.openIn"].exists)
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        XCTAssertEqual(export.label, "Save Elsepin.conf")
        // Cancelling the file picker cannot reach the import stage or
        // select an unverified provider.
        XCTAssertTrue(app.staticTexts["Step 1 of 2"].exists)
        XCTAssertFalse(app.staticTexts["Step 2 of 2"].exists)
        app.navigationBars["WireGuard"].buttons.firstMatch.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        picker.buttons["Done"].tap()
        XCTAssertTrue(provider.waitForExistence(timeout: 7))
        XCTAssertEqual(provider.label, before)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testSessionSafetyWelcomeGallery() {
        capturesFinalState = false
        launch("first-launch", narrow: false, guidedCapture: true, welcomePairing: true,
               resetWelcomeInstallationLock: true)
        func snap(_ name: String) {
            Thread.sleep(forTimeInterval: 0.45)
            captureLayout(name, app.screenshot())
        }
        func readPolicy(_ page: String, first: String, last: String) {
            app.buttons["welcome." + page].tap()
            let title = app.staticTexts["welcome.legal." + page]
            XCTAssertTrue(title.waitForExistence(timeout: 8))
            snap(first)
            let row = page == "privacy" ? "documentation" : "website"
            let bottom = app.descendants(matching: .any)["welcome.legal." + page + "." + row].firstMatch
            revealWelcomeElement(bottom)
            if !title.isHittable { snap(last) }
            app.buttons["welcome.legal.done"].tap()
            XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        }

        assertWelcomePage("intro")
        snap("W01-welcome")
        readPolicy("privacy", first: "W02-privacy", last: "W03-privacy-links")
        readPolicy("terms", first: "W04-terms", last: "W05-license-links")
        app.buttons["welcome.begin"].tap()
        let next = app.buttons["welcome.continue"]
        assertWelcomePage("goal")
        revealWelcomeElement(app.buttons["welcome.goal.testing"]).tap()
        revealWelcomeElement(app.buttons["welcome.goal.fun"]).tap()
        snap("W06-purpose")
        XCTAssertTrue(next.isEnabled)
        next.tap()
        assertWelcomePage("priority")
        revealWelcomeElement(app.buttons["welcome.priority.ease"]).tap()
        revealWelcomeElement(app.buttons["welcome.priority.advanced"]).tap()
        snap("W07-priorities")
        next.tap()
        assertWelcomePage("map")
        XCTAssertFalse(next.isEnabled)
        XCTAssertTrue(app.staticTexts["welcome.map.hint"].exists)
        let advanced = app.buttons["welcome.map.advanced"]
        let simple = app.buttons["welcome.map.simple"]
        revealWelcomeElement(advanced).tap()
        XCTAssertTrue(advanced.isSelected)
        snap("W08-map-advanced")
        revealWelcomeElement(simple).tap()
        XCTAssertTrue(simple.isSelected)
        XCTAssertFalse(advanced.isSelected)
        snap("W09-map-simple")
        next.tap()
        assertWelcomePage("comparison")
        snap("W10-comparison")
        revealWelcomeElement(app.buttons["welcome.comparison.more"]).tap()
        revealWelcomeElement(comparisonElement("feature.elsepin.gpx"))
        snap("W11-comparison-features")
        revealWelcomeElement(comparisonElement("feature.vanish.support"))
        snap("W12-comparison-vanish")
        revealWelcomeElement(comparisonElement("feature.ghost.support"))
        snap("W13-comparison-ghost")
        let openComparison = app.buttons["welcome.open"]
        let prices = comparisonElement("prices")
        let lastLink = comparisonElement("plan.ghost")
        revealWelcomeElement(prices)
        if prices.frame.maxY > openComparison.frame.minY {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(lastLink.isHittable && prices.isHittable)
        XCTAssertLessThanOrEqual(lastLink.frame.maxY, prices.frame.minY)
        XCTAssertLessThanOrEqual(prices.frame.maxY, openComparison.frame.minY)
        XCTAssertTrue(openComparison.isEnabled && openComparison.isHittable)
        snap("W13b-last-plan-and-prices")
        openComparison.tap()

        let ack = app.buttons["safety.acknowledge"]
        let accept = app.buttons["safety.continue"]
        XCTAssertTrue(ack.waitForExistence(timeout: 10))
        XCTAssertFalse(ack.isSelected)
        XCTAssertFalse(accept.isEnabled)
        XCTAssertFalse(app.buttons["welcome.back"].exists)
        XCTAssertFalse(app.buttons["Set up later"].exists)
        snap("W14-safety-unchecked")
        app.buttons["safety.terms"].tap()
        let terms = app.staticTexts["welcome.legal.terms"]
        XCTAssertTrue(terms.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Emergency location"].exists)
        XCTAssertTrue(app.staticTexts["Limits of liability"].exists)
        app.buttons["welcome.legal.done"].tap()
        XCTAssertTrue(terms.waitForNonExistence(timeout: 5))
        XCTAssertFalse(accept.isEnabled)
        ack.tap()
        XCTAssertTrue(ack.isSelected)
        XCTAssertTrue(accept.isEnabled)
        snap("W15-safety-confirmed")
        ack.tap()
        XCTAssertFalse(accept.isEnabled)
        ack.tap()
        accept.tap()

        let later = app.buttons["Set up later"]
        XCTAssertTrue(later.waitForExistence(timeout: 10))
        let pair = app.buttons["Pair iPhone"]
        XCTAssertTrue(pair.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["setup.demo.label"].exists)
        snap("W16-connection-checklist")
        revealWelcomeElement(app.buttons["setup.wireguard"]).tap()
        let done = app.buttons["wireguard.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        snap("W16b-wireguard-setup")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        XCTAssertTrue(pair.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["setup.demo.label"].exists)
        let options = app.scrollViews.firstMatch.buttons["Pairing options"]
        revealWelcomeElement(options).tap()
        revealWelcomeElement(app.buttons["Paste pairing file"])
        app.scrollViews.firstMatch.swipeUp()
        snap("W17-pairing-options")
        let importer = app.scrollViews.firstMatch.buttons["Import pairing file"].firstMatch
        revealWelcomeElement(importer).tap()
        let cancel = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 25))
        snap("W18-file-picker")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        revealWelcomeElement(options).tap()

        pair.tap()
        let demo = app.buttons["setup.demo.next"]
        XCTAssertTrue(demo.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Cancel pairing"].exists)
        snap("W19-simulated-waiting")
        demo.tap()
        snap("W20-simulated-preparation")
        demo.tap()
        let prompt = app.staticTexts["Use this when Settings asks for a pairing code"]
        revealWelcomeElement(prompt)
        snap("W21-simulated-code")
        demo.tap()
        let check = app.buttons["Check connection"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        snap("W22-simulated-pairing-saved")
        check.tap()
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Cancel check"].exists)
        snap("W23-simulated-connection-check")
        demo.tap()
        let open = app.buttons["Open map"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Connection verified"].exists)
        XCTAssertTrue(app.buttons["setup.wireguard"].label.contains("Optional local tunnel"))
        snap("W24-simulated-setup-complete")
        open.tap()
        let skip = app.buttons["tour.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["tour.step.1"].exists)
        skip.tap()
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(ack.exists)
        snap("W25-simple-map")
    }

    func testNoAccountWelcomeOpensMapLibraryAndAppearance() {
        launch("first-launch", narrow: false, guidedCapture: true)
        assertWelcomePage("intro")
        let welcome = app.screenshot()
        assertCanvasBrightness(in: welcome, region: CGRect(x: 0.12, y: 0.83, width: 0.76, height: 0.07),
                             dark: true, screenName: "Welcome artwork")
        captureLayout("guided-01-welcome", welcome)

        let legalPages = [
            (id: "privacy", title: "Privacy Policy", capture: "guided-02-privacy", destinations: ["website", "documentation"]),
            (id: "terms", title: "Terms of Service", capture: "guided-16-terms", destinations: ["license", "website"])
        ]
        for page in legalPages {
            let link = app.buttons["welcome." + page.id]
            XCTAssertEqual(link.label, page.title)
            XCTAssertTrue(link.isHittable)
            XCTAssertGreaterThanOrEqual(link.frame.height, 44)
            link.tap()
            let heading = app.staticTexts["welcome.legal." + page.id]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            for destination in page.destinations {
                let identifier = "welcome.legal." + page.id + "." + destination
                revealWelcomeElement(app.descendants(matching: .any)[identifier].firstMatch)
            }
            captureLayout(page.capture, app.screenshot())
            if page.id == "terms" {
                revealWelcomeElement(app.buttons["welcome.legal.terms.license"]).tap()
                let licenses = app.navigationBars["Acknowledgments"]
                XCTAssertTrue(licenses.waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Built on open source"].exists)
                licenses.buttons.firstMatch.tap()
                XCTAssertTrue(heading.waitForExistence(timeout: 5))
            }
            app.buttons["welcome.legal.done"].tap()
            XCTAssertTrue(heading.waitForNonExistence(timeout: 5))
        }

        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        let next = app.buttons["welcome.continue"]
        XCTAssertFalse(next.isEnabled)
        let testing = revealWelcomeElement(app.buttons["welcome.goal.testing"])
        testing.tap()
        XCTAssertTrue(testing.isSelected)
        captureCanvas("guided-03-goal", dark: false)
        XCTAssertTrue(next.isEnabled)
        next.tap()

        assertWelcomePage("priority")
        XCTAssertFalse(next.isEnabled)
        let advanced = revealWelcomeElement(app.buttons["welcome.priority.advanced"])
        advanced.tap()
        XCTAssertTrue(advanced.isSelected)
        captureCanvas("guided-04-priority", dark: false)
        next.tap()
        assertWelcomePage("map")
        XCTAssertFalse(next.isEnabled)
        revealWelcomeElement(app.buttons["welcome.map.advanced"]).tap()
        next.tap()

        assertWelcomePage("comparison")
        XCTAssertTrue(app.staticTexts["welcome.comparison.result.advancedFeatures"].exists)
        let elsepin = comparisonElement("elsepin")
        let vanish = comparisonElement("vanish")
        let ghost = comparisonElement("ghost")
        XCTAssertTrue(revealWelcomeElement(elsepin).label.hasPrefix("Elsepin. Zero dollars"))
        XCTAssertGreaterThan(vanish.frame.minY, elsepin.frame.maxY)
        XCTAssertGreaterThan(ghost.frame.minY, vanish.frame.maxY)
        captureCanvas("guided-05-comparison", dark: false)

        let more = app.buttons["welcome.comparison.more"]
        let gpx = comparisonElement("feature.elsepin.gpx")
        XCTAssertFalse(gpx.exists)
        revealWelcomeElement(more).tap()
        XCTAssertTrue(revealWelcomeElement(gpx).label.localizedCaseInsensitiveContains("GPX"))
        captureLayout("guided-14-comparison-details", app.screenshot())
        XCTAssertTrue(revealWelcomeElement(vanish).label.hasPrefix("Vanish Mobile"))
        XCTAssertTrue(revealWelcomeElement(ghost).label.hasPrefix("Ghost Me"))
        let schedule = comparisonElement("feature.ghost.schedule")
        XCTAssertTrue(revealWelcomeElement(schedule).label.localizedCaseInsensitiveContains("schedul"))

        app.buttons["welcome.back"].tap()
        assertWelcomePage("map")
        XCTAssertTrue(app.buttons["welcome.map.advanced"].isSelected)
        app.buttons["welcome.back"].tap()
        assertWelcomePage("priority")
        XCTAssertTrue(advanced.isSelected)
        revealWelcomeElement(advanced).tap()
        revealWelcomeElement(app.buttons["welcome.priority.price"]).tap()
        next.tap()
        assertWelcomePage("map")
        XCTAssertTrue(app.buttons["welcome.map.advanced"].isSelected)
        next.tap()
        assertWelcomePage("comparison")
        XCTAssertTrue(app.staticTexts["welcome.comparison.result.pricing"].exists)
        XCTAssertFalse(app.staticTexts["welcome.comparison.result.advancedFeatures"].exists)
        XCTAssertFalse(app.buttons["welcome.comparison.sources"].exists)
        openMapFromComparison()

        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(app.staticTexts["Where to next?"].exists)
        XCTAssertFalse(app.buttons["map.planRoute"].exists)
        captureLayout("guided-06-map", app.screenshot())

        tabs.buttons["Library"].tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 10))
        assertEmptyFavorites()
        captureLayout("guided-07-library", app.screenshot())

        tabs.buttons["Settings"].tap()
        let card = app.buttons["settings.appearance"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["settings.welcomeGuide"].exists)
        captureCanvas("guided-08-settings", dark: false)
        revealLayoutElement(card).tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["appearance.previewTitle"].exists)
        captureCanvas("guided-09-appearance", dark: false)
        XCTAssertEqual(app.buttons["appearance.themes"].value as? String, "Porcelain")
        XCTAssertFalse(app.segmentedControls["appearance.material"].exists)
        expectStopPauseFinish("Solid")
        expectInterfaceScale("Ultra compact")
        captureCanvas("guided-17-appearance-defaults", dark: false)
    }

    func testComparisonCardsRemainReadableAtAccessibilityTextSize() {
        launch("first-launch", large: true, narrow: true, guidedCapture: true)
        answerWelcomeQuestions(goal: "fun", priority: "ease")
        XCTAssertTrue(app.staticTexts["welcome.comparison.result.easeOfUse"].exists)

        let heading = revealWelcomeElement(comparisonElement("elsepin"))
        let viewport = app.scrollViews.firstMatch.frame
        XCTAssertGreaterThanOrEqual(heading.frame.minX, viewport.minX - 1)
        XCTAssertLessThanOrEqual(heading.frame.maxX, viewport.maxX + 1)
        captureLayout("guided-15-comparison-large-text", app.screenshot())
        XCTAssertTrue(revealWelcomeElement(comparisonElement("vanish")).label.hasPrefix("Vanish Mobile"))
        XCTAssertTrue(revealWelcomeElement(comparisonElement("ghost")).label.hasPrefix("Ghost Me"))
        openMapFromComparison()
    }

    func testLegalRowsOpenSafariAndReturnToWelcome() {
        launch("first-launch", narrow: false, guidedCapture: true)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for (page, rows) in [("privacy", ["website", "documentation"]), ("terms", ["website"])] {
            app.buttons["welcome." + page].tap()
            let heading = app.staticTexts["welcome.legal." + page]
            XCTAssertTrue(heading.waitForExistence(timeout: 8))
            for row in rows {
                let link = app.descendants(matching: .any)["welcome.legal." + page + "." + row].firstMatch
                revealWelcomeElement(link).tap()
                if !safari.wait(for: .runningForeground, timeout: 5) {
                    let open = springboard.alerts.buttons["Open"].firstMatch
                    if open.exists { open.tap() }
                }
                XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15), link.identifier)
                app.activate()
                XCTAssertTrue(heading.waitForExistence(timeout: 8))
            }
            app.buttons["welcome.legal.done"].tap()
        }
        assertWelcomePage("intro")
    }

    func testRecordLockForSystemUninstall() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ELSEPIN_REAL_UNINSTALL"] == "1")
        launch("first-launch", narrow: false, guidedCapture: true)
        app.buttons["welcome.begin"].tap()
        revealWelcomeElement(app.buttons["welcome.goal.cheating"]).tap()
        let next = app.buttons["welcome.continue"]
        XCTAssertTrue(next.isEnabled)
        next.tap()
        assertLockedInstallation()
        captureLayout("locked-installation", app.screenshot())
        XCUIDevice.shared.press(.home)
        app.activate()
        assertLockedInstallation()
        app.terminate()
        launch("first-launch", narrow: false, guidedCapture: true)
        assertLockedInstallation()
        XCTAssertFalse(app.staticTexts["welcome.lock.countdown"].exists)
    }

    func testWelcomeLeftEdgeGoesBackWithoutLosingAnswers() {
        launch("first-launch", narrow: false, guidedCapture: true, resetWelcomeInstallationLock: true)
        func swipeBack(to page: String) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.006, dy: 0.48))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: 0.48))
            start.press(forDuration: 0.05, thenDragTo: end)
            assertWelcomePage(page)
        }

        assertWelcomePage("intro")
        captureLayout("welcome-route", app.screenshot())
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        let goal = revealWelcomeElement(app.buttons["welcome.goal.testing"])
        goal.tap()
        app.buttons["welcome.continue"].tap()
        assertWelcomePage("priority")
        let priority = revealWelcomeElement(app.buttons["welcome.priority.ease"])
        priority.tap()
        app.buttons["welcome.continue"].tap()
        assertWelcomePage("map")
        swipeBack(to: "priority")
        XCTAssertTrue(priority.isSelected)
        swipeBack(to: "goal")
        XCTAssertTrue(goal.isSelected)
        swipeBack(to: "intro")
        captureLayout("welcome-returned-to-intro", app.screenshot())
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        XCTAssertTrue(goal.isSelected)
    }

    func testWelcomePartialBackDragTracksBothPagesAndCancels() throws {
        launch("first-launch", narrow: false, guidedCapture: true, resetWelcomeInstallationLock: true)
        assertWelcomePage("intro")
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        revealWelcomeElement(app.buttons["welcome.goal.testing"]).tap()
        let next = app.buttons["welcome.continue"]
        next.tap()
        assertWelcomePage("priority")
        let ease = revealWelcomeElement(app.buttons["welcome.priority.ease"])
        ease.tap()
        next.tap()
        assertWelcomePage("map")
        let advanced = revealWelcomeElement(app.buttons["welcome.map.advanced"])
        advanced.tap()
        XCTAssertTrue(advanced.isSelected)
        let back = app.buttons["welcome.back"]
        let backFrame = back.frame
        let nextFrame = next.frame
        let title = app.staticTexts["welcome.map.title"]
        let origin = title.frame
        let width = app.frame.width
        captureLayout("welcome-back-before", app.screenshot())

        func drag(_ fraction: CGFloat, expecting page: String) throws {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.006, dy: 0.48))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.006 + fraction, dy: 0.48))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
            assertWelcomePage(page)
            // XCTest blocks through lift. Read the two page frames measured
            // by SwiftUI during the hold, before any settling animation.
            let evidence = try XCTUnwrap(back.value as? String)
            let offsets = evidence.split(separator: "|").compactMap { Double($0) }
            let outgoing = try XCTUnwrap(offsets.first)
            let revealed = try XCTUnwrap(offsets.last)
            XCTAssertEqual(offsets.count, 2)
            XCTAssertEqual(outgoing, Double(width * fraction), accuracy: 16)
            XCTAssertEqual(revealed, outgoing, accuracy: 2)
            print("WELCOME_BACK drag=\(width * fraction) shifted=\(outgoing) revealed=\(revealed) page=\(page)")
            XCTAssertEqual(back.frame, backFrame)
            XCTAssertEqual(next.frame, nextFrame)
        }

        try drag(0.20, expecting: "map")
        XCTAssertEqual(title.frame, origin)
        XCTAssertTrue(advanced.isSelected && next.isEnabled)
        captureLayout("welcome-back-cancelled", app.screenshot())
        try drag(0.65, expecting: "priority")
        XCTAssertTrue(ease.isSelected)
        captureLayout("welcome-back-committed", app.screenshot())
        next.tap()
        assertWelcomePage("map")
        XCTAssertTrue(advanced.isSelected)
        XCTAssertEqual(title.frame, origin)
        captureLayout("welcome-back-return", app.screenshot())
        next.tap()
        assertWelcomePage("comparison")
        captureLayout("welcome-comparison-before-back", app.screenshot())
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.006, dy: 0.48))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: 0.48))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertWelcomePage("map")
        XCTAssertTrue(advanced.isSelected)
        captureLayout("welcome-comparison-returned-map", app.screenshot())
    }

    func testFirstQuizAllowsMultipleSelectionsBeforeContinuing() {
        launch("first-launch", narrow: false, guidedCapture: true)
        let next = app.buttons["welcome.continue"]
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        XCTAssertFalse(next.isEnabled)
        let back = app.buttons["welcome.back"]
        let backFrame = back.frame
        let nextFrame = next.frame
        func assertFixedControls() {
            XCTAssertEqual(back.frame, backFrame)
            XCTAssertEqual(next.frame, nextFrame)
        }

        let restricted = revealWelcomeElement(app.buttons["welcome.goal.cheating"])
        restricted.tap()
        XCTAssertTrue(next.isEnabled)
        XCTAssertEqual(next.label, "Continue")
        XCTAssertTrue(restricted.isSelected)
        XCTAssertFalse(app.staticTexts["welcome.lock.title"].exists)

        let testing = revealWelcomeElement(app.buttons["welcome.goal.testing"])
        testing.tap()
        assertWelcomePage("goal")
        XCTAssertTrue(testing.isSelected)
        XCTAssertTrue(restricted.isSelected)
        captureLayout("welcome-two-answers", app.screenshot())
        revealWelcomeElement(restricted).tap()
        XCTAssertFalse(restricted.isSelected)
        XCTAssertTrue(testing.isSelected)
        XCTAssertTrue(next.isEnabled)
        next.tap()

        assertWelcomePage("priority")
        assertFixedControls()
        XCTAssertFalse(next.isEnabled)
        let ease = revealWelcomeElement(app.buttons["welcome.priority.ease"])
        let price = app.buttons["welcome.priority.price"]
        ease.tap()
        XCTAssertTrue(next.isEnabled)
        revealWelcomeElement(price).tap()
        assertWelcomePage("priority")
        XCTAssertTrue(ease.isSelected)
        XCTAssertTrue(price.isSelected)

        revealWelcomeElement(ease).tap()
        XCTAssertFalse(ease.isSelected)
        XCTAssertTrue(price.isSelected)
        XCTAssertTrue(next.isEnabled)
        revealWelcomeElement(price).tap()
        XCTAssertFalse(next.isEnabled)

        revealWelcomeElement(ease).tap()
        revealWelcomeElement(price).tap()
        next.tap()
        assertWelcomePage("map")
        assertFixedControls()
        let simple = revealWelcomeElement(app.buttons["welcome.map.simple"])
        simple.tap()
        back.tap()
        assertWelcomePage("priority")
        assertFixedControls()
        XCTAssertTrue(ease.isSelected)
        XCTAssertTrue(price.isSelected)
        captureLayout("welcome-priorities-retained", app.screenshot())
        back.tap()
        assertWelcomePage("goal")
        assertFixedControls()
        XCTAssertTrue(testing.isSelected)
        XCTAssertFalse(restricted.isSelected)
        next.tap()
        assertWelcomePage("priority")
        next.tap()
        assertWelcomePage("map")
        assertFixedControls()
        XCTAssertTrue(simple.isSelected)
    }

    func testFreshSystemInstallationOpensWelcome() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ELSEPIN_REAL_UNINSTALL"] == "1")
        launch("first-launch", narrow: false, guidedCapture: true)
        assertWelcomePage("intro")
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
    }

    func testFourthWelcomeAnswerLocksAcrossRelaunchUntilFreshInstallation() {
        clearsInstallationLockOnTearDown = true
        launch("first-launch", narrow: false, guidedCapture: true, resetWelcomeInstallationLock: true, seedLegacyWelcomeLock: true)
        assertWelcomePage("intro")
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        let testing = revealWelcomeElement(app.buttons["welcome.goal.testing"])
        testing.tap()
        let restricted = revealWelcomeElement(app.buttons["welcome.goal.cheating"])
        restricted.tap()
        assertWelcomePage("goal")
        XCTAssertTrue(testing.isSelected)
        XCTAssertTrue(restricted.isSelected)
        XCTAssertFalse(app.staticTexts["welcome.lock.title"].exists)
        let next = app.buttons["welcome.continue"]
        XCTAssertTrue(next.isEnabled)
        next.tap()
        assertLockedInstallation()
        captureCanvas("guided-21-installation-locked", dark: true)

        // A separate scenario normally bypasses the first-run guide.
        // The same installed app must remain blocked even in that case.
        app.terminate()
        launch("home-professional-demo", narrow: false, guidedCapture: true)
        assertLockedInstallation()

        app.terminate()
        launch("first-launch", narrow: false, guidedCapture: true, resetWelcomeInstallationLock: true)
        assertWelcomePage("intro")
        clearsInstallationLockOnTearDown = false
    }

    private func assertLockedInstallation() {
        let title = app.staticTexts["welcome.lock.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "NO")
        XCTAssertEqual(app.staticTexts["welcome.lock.reason"].label, "Elsepin does not support cheating.")
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        for id in ["welcome.back", "welcome.continue", "welcome.open", "welcome.begin"] {
            XCTAssertFalse(app.buttons[id].exists)
        }
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(title.isHittable)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    private func assertEmptyFavorites() {
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        XCTAssertFalse(app.textFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["Find a place"].exists)
        reachable("library.add.favorites")
    }

    private func comparisonElement(_ key: String) -> XCUIElement {
        app.descendants(matching: .any)["welcome.comparison." + key].firstMatch
    }

    @discardableResult
    private func revealWelcomeElement(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let page = app.scrollViews.firstMatch
        for _ in 0..<12 {
            if element.isHittable { return element }
            if element.exists && !element.frame.isEmpty && element.frame.midY < page.frame.midY {
                page.swipeDown()
            } else {
                page.swipeUp()
            }
        }
        XCTAssertTrue(element.isHittable, "Unreachable item on the onboarding page: " + element.description, file: file, line: line)
        return element
    }

    private func captureCanvas(_ name: String, dark: Bool) {
        let screenshot = app.screenshot()
        // The leading gutter stays clear of content and navigation controls.
        assertCanvasBrightness(in: screenshot, region: CGRect(x: 0.02, y: 0.32, width: 0.02, height: 0.50),
                             dark: dark, screenName: name)
        captureLayout(name, screenshot)
    }

    private func assertCanvasBrightness(in screenshot: XCUIScreenshot, region: CGRect, dark: Bool, screenName: String) {
        guard let screen = CIImage(image: screenshot.image) else {
            XCTFail("Could not read the screenshot for \(screenName).")
            return
        }
        let bounds = screen.extent
        let background = CGRect(x: bounds.minX + bounds.width * region.minX, y: bounds.minY + bounds.height * region.minY,
                                width: bounds.width * region.width, height: bounds.height * region.height)
        let average = screen.applyingFilter("CIAreaAverage", parameters: [
            kCIInputExtentKey: CIVector(cgRect: background)
        ])
        var sample = [UInt8](repeating: 0, count: 4)
        CIContext().render(average, toBitmap: &sample, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        if dark {
            XCTAssertLessThan(sample.prefix(3).max() ?? 255, 128, "\(screenName) should render a dark background.")
        } else {
            XCTAssertGreaterThan(sample.prefix(3).min() ?? 0, 128, "\(screenName) should render a light background.")
        }
    }

    private func assertWelcomePage(_ current: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["welcome." + current + ".title"].waitForExistence(timeout: 10),
                      "Expected onboarding page: " + current, file: file, line: line)
        for other in ["intro", "goal", "priority", "map", "comparison"] where other != current {
            XCTAssertFalse(app.staticTexts["welcome." + other + ".title"].exists,
                           "Two onboarding pages are visible", file: file, line: line)
        }
        XCTAssertFalse(app.buttons["welcome.explore"].exists, "First launch should require all three questions.", file: file, line: line)
        if let step = ["goal", "priority", "map"].firstIndex(of: current) {
            let progress = app.descendants(matching: .any)["Question \(step + 1) of 3"].firstMatch
            XCTAssertTrue(progress.exists, "The current question should expose quiz progress", file: file, line: line)
            let answers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "welcome." + current + "."))
            XCTAssertEqual(answers.count, 4 - step, "A quiz slide should contain only its own answers", file: file, line: line)
        }
        if current != "comparison" {
            let pairing = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "pairing"))
            XCTAssertFalse(pairing.firstMatch.exists, "Pairing appeared in onboarding", file: file, line: line)
        }
        XCTAssertFalse(app.buttons["welcome.setup"].exists, "Onboarding must not start device setup", file: file, line: line)
        XCTAssertFalse(app.buttons["Pairing options"].exists, file: file, line: line)
        XCTAssertFalse(app.buttons["Sign up"].exists, file: file, line: line)
        XCTAssertFalse(app.buttons["Sign in"].exists, file: file, line: line)
    }

    func testDemoIdleMapLibraryAndSettings() {
        launch("home-professional-demo", narrow: false, guidedCapture: true)
        let tabs = app.tabBars.firstMatch
        let map = tabs.buttons["Map"]
        let library = tabs.buttons["Library"]
        let settings = tabs.buttons["Settings"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        XCTAssertFalse(app.buttons["Saved"].exists)
        reachable("Joystick")
        capture("demo-map-idle-light")
        let search = app.buttons["map.whereTo"]
        let searchBar = app.navigationBars["Where to?"]
        let searchArea = app.buttons["placeSearch.area"]
        search.tap()
        XCTAssertTrue(app.textFields["route.searchField"].waitForExistence(timeout: 5))
        XCTAssertFalse(searchArea.exists)
        searchBar.buttons["Cancel"].tap()
        XCTAssertTrue(searchBar.waitForNonExistence(timeout: 5))

        library.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.isSelected)
        XCTAssertTrue(app.buttons["library.category.favorites"].isSelected)
        XCTAssertTrue(app.buttons["Riverside Park"].isHittable)
        let route = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        XCTAssertTrue(route.isHittable, "Favorites should show saved places and routes together")
        capture("demo-library-light", layoutEvidence: "guided-10-library-saved")

        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(settings.isSelected)
        let appearance = app.buttons["settings.appearance"]
        XCTAssertTrue(appearance.isHittable)
        XCTAssertEqual(appearance.label, "Appearance")
        XCTAssertEqual(appearance.value as? String, "Porcelain theme, Prism Jumpgate icon")
        capture("demo-settings-light")

        library.tap()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        routes.tap()
        revealLayoutElement(route).tap()
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        let show = app.buttons["Show route"]
        XCTAssertTrue(show.isEnabled)
        captureLayout("guided-12-planner", app.screenshot())
        revealLayoutElement(show).tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        captureLayout("guided-13-prepared-route", app.screenshot())
        search.tap()
        let query = app.textFields["route.searchField"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        XCTAssertFalse(searchArea.exists)
        query.tap()
        query.typeText("park")
        XCTAssertTrue(searchArea.waitForExistence(timeout: 5))
        searchArea.tap()
        XCTAssertTrue(app.navigationBars["Search area"].waitForExistence(timeout: 5))
    }

    func testAreaCornerHoldAndUndoInBothMaps() {
        launch("home-native-library", narrow: false)
        openLibrary()
        let areas = app.buttons["library.category.areas"]
        XCTAssertTrue(areas.waitForExistence(timeout: 5))
        areas.tap()
        let add = app.buttons["library.add.areas"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.navigationBars["Name an area"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Edit corners"].exists)

        func exerciseMap(expanded: Bool) {
            let canvas = app.descendants(matching: .any)["area.canvas"].firstMatch
            XCTAssertTrue(canvas.waitForExistence(timeout: 5))
            // Full-screen covers can retain the disabled controls behind
            // them. Pick the active toolbar below the current map.
            func control(_ title: String) -> XCUIElement {
                let matches = app.buttons.matching(NSPredicate(format: "label == %@", title))
                return matches.allElementsBoundByIndex.first { $0.frame.minY >= canvas.frame.maxY - 1 } ?? matches.firstMatch
            }
            let undo = control("Undo corner")
            let redo = control("Redo corner")
            XCTAssertTrue(control("Corner options").exists)
            XCTAssertFalse(undo.isEnabled)
            let first = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.32))
            first.tap()
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.32)).tap()
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.71)).tap()
            XCTAssertEqual(canvas.value as? String, "3 corners")
            capture(expanded ? "area-corners-full" : "area-corners-compact")
            first.press(forDuration: 0.5, thenDragTo: first.withOffset(CGVector(dx: -18, dy: 56)))
            XCTAssertEqual(canvas.value as? String, "3 corners")
            undo.tap()
            XCTAssertEqual(canvas.value as? String, "3 corners", "One Undo should reverse the drag")
            redo.tap()
            XCTAssertEqual(canvas.value as? String, "3 corners")
            undo.tap()
            undo.tap()
            XCTAssertEqual(canvas.value as? String, "2 corners")
            undo.tap()
            undo.tap()
            XCTAssertFalse(undo.isEnabled)
            canvas.pinch(withScale: 1.6, velocity: 1)
            XCTAssertEqual(canvas.value as? String, "0 corners")
        }

        exerciseMap(expanded: false)
        app.buttons["Expand area map"].tap()
        XCTAssertTrue(app.navigationBars["Draw area"].waitForExistence(timeout: 5))
        exerciseMap(expanded: true)
        app.navigationBars["Draw area"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Name an area"].waitForExistence(timeout: 5))
    }

    func testNarrowLibraryCategoryAndPinActionsHaveIndependentTargets() {
        launch("home-professional-demo")
        openLibrary()
        let categories = ["favorites", "pins", "routes", "areas"].map { app.buttons["library.category." + $0] }
        for button in categories {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        XCTAssertTrue(categories[0].isSelected)
        let pins = categories[1]
        pins.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(pins.isSelected)
        XCTAssertFalse(categories[0].isSelected)

        let name = "Riverside Park"
        let pin = revealLayoutElement(app.buttons[name])
        let options = app.buttons["Options for " + name]
        XCTAssertTrue(options.isHittable)
        XCTAssertGreaterThanOrEqual(options.frame.width, 44)
        XCTAssertGreaterThanOrEqual(options.frame.height, 44)
        XCTAssertFalse(options.frame.intersects(pin.frame))
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let edit = app.buttons["Edit pin"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Move to folder…"].exists)
        edit.tap()
        let editor = app.navigationBars["Edit pin"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        options.tap()
        app.buttons["Unfavorite"].tap()
        options.tap()
        XCTAssertTrue(app.buttons["Favorite"].waitForExistence(timeout: 5))
        app.buttons["Favorite"].tap()
        XCTAssertTrue(pins.isSelected)
        XCTAssertTrue(pin.isHittable)
        XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
    }

    private func openTripHistory() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        revealLayoutElement(app.buttons["Privacy & history"]).tap()
        XCTAssertTrue(app.navigationBars["Privacy & history"].waitForExistence(timeout: 5))
        revealLayoutElement(app.buttons["privacy.tripHistory"]).tap()
        XCTAssertTrue(app.navigationBars["Trip history"].waitForExistence(timeout: 5))
    }

    func testTripHistoryExcludesSavedRoutePreviews() {
        launch("home-native-library", narrow: false)
        openLibrary()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        routes.tap()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        let show = app.buttons["Show route"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.tap()
        XCTAssertTrue(app.buttons["Start route"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        openLibrary()
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        if !routes.isSelected { routes.tap() }
        XCTAssertFalse(app.buttons["Trip history"].exists)
        XCTAssertFalse(app.buttons["All reminders"].exists)
        openTripHistory()
        XCTAssertTrue(app.descendants(matching: .any)["tripHistory.empty"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Clear trip history"].exists)
    }

    private func openTravelPlanner(join: Bool) {
        launch("route-identity-travel", narrow: false, guidedCapture: true)
        openLibrary()
        let category = app.buttons["library.category.routes"]
        XCTAssertTrue(category.waitForExistence(timeout: 8))
        if !category.isSelected { category.tap() }
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bow Bridge walk")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let change = app.buttons["library.review.switch"]
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        change.tap()
        let action = app.buttons["library.review.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 6))
        if join {
            let option = app.buttons["library.review.join"]
            XCTAssertTrue(option.waitForExistence(timeout: 6))
            option.tap()
            XCTAssertTrue(option.isSelected)
            XCTAssertEqual(action.label, "Choose join point")
            captureLayout("travel-03-choices", app.screenshot())
            action.tap()
            let plan = app.buttons["travel.plan"]
            XCTAssertTrue(plan.waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["library.review.stop"].exists)
            let later = app.buttons["travel.later"]
            XCTAssertTrue(later.isEnabled)
            later.tap()
            app.buttons["travel.earlier"].tap()
            captureLayout("travel-05-select", app.screenshot())
            plan.tap()
        } else {
            XCTAssertEqual(action.label, "Plan travel route")
            action.tap()
        }
        XCTAssertTrue(app.buttons["travel.plan.show"].waitForExistence(timeout: 12))
    }

    func testTravelLegBackAndDone() {
        openTravelPlanner(join: true)
        let leg = app.buttons["travel.plan.leg"].firstMatch
        XCTAssertTrue(leg.waitForExistence(timeout: 8))
        let original = leg.label
        let mode = original.contains("Cycle") ? "Run" : "Cycle"
        let option = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", mode)).firstMatch
        leg.tap()
        XCTAssertTrue(option.waitForExistence(timeout: 6))
        option.tap()
        let bar = app.navigationBars["Leg movement"]
        let back = bar.buttons.matching(NSPredicate(format: "label != %@", "Done")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        captureLayout("travel-07-leg", app.screenshot())
        back.tap()
        XCTAssertTrue(leg.waitForExistence(timeout: 6))
        XCTAssertEqual(leg.label, original)
        leg.tap()
        XCTAssertTrue(option.waitForExistence(timeout: 6))
        option.tap()
        bar.buttons["Done"].tap()
        XCTAssertTrue(leg.waitForExistence(timeout: 6))
        XCTAssertTrue(leg.label.contains(mode))
        captureLayout("travel-07-leg-saved", app.screenshot())
    }

    func testTravelJoinPreviewAndReturn() {
        openTravelPlanner(join: true)
        captureLayout("travel-07-plan", app.screenshot())
        let leg = app.buttons["travel.plan.leg"].firstMatch
        leg.tap()
        let cycle = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Cycle")).firstMatch
        XCTAssertTrue(cycle.waitForExistence(timeout: 6))
        cycle.tap()
        captureLayout("travel-07-leg", app.screenshot())
        app.buttons["Done"].firstMatch.tap()
        let show = app.buttons["travel.plan.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 6))
        show.tap()
        let start = app.buttons["travel.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(start.isEnabled)
        captureLayout("travel-05-both", app.screenshot())
        app.buttons["travel.edit"].tap()
        let change = app.buttons["travel.plan.change"]
        XCTAssertTrue(change.waitForExistence(timeout: 6))
        change.tap()
        let later = app.buttons["travel.later"]
        XCTAssertTrue(later.waitForExistence(timeout: 6))
        for _ in 0..<5 { later.tap() }
        app.buttons["travel.plan"].tap()
        XCTAssertTrue(show.waitForExistence(timeout: 6))
        show.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertFalse(start.isEnabled)
        captureLayout("travel-06-skipped", app.screenshot())
        app.buttons["travel.close"].tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["travel.start"].exists)
    }

    func testTravelToStartAndCancel() {
        openTravelPlanner(join: false)
        captureLayout("travel-04-to-start", app.screenshot())
        XCTAssertFalse(app.buttons["travel.plan.change"].exists)
        app.buttons["travel.plan.back"].tap()
        XCTAssertTrue(app.buttons["library.review.switch"].waitForExistence(timeout: 6))
        app.buttons["library.review.return"].tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 8))
    }

    func testInspectAlternativeRouteEditAndReturn() throws {
        launch("route-identity-inspect", narrow: false, guidedCapture: true)
        openLibrary()
        let category = app.buttons["library.category.routes"]
        XCTAssertTrue(category.waitForExistence(timeout: 8))
        if !category.isSelected { category.tap() }
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bow Bridge walk")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        captureLayout("route-02-01-library", app.screenshot())
        row.tap()
        let change = app.buttons["library.review.switch"]
        let show = app.buttons["Show route"].firstMatch
        let back = app.buttons["library.review.return"]
        let edit = app.buttons["library.review.edit"]
        let options = app.buttons["library.review.choiceEdit"]
        let jump = app.buttons["library.review.jump"]
        let travel = app.buttons["library.review.travel"]
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["library.review.stop"].exists)
        XCTAssertFalse(app.buttons["Start route"].exists)
        XCTAssertTrue(edit.isHittable)
        for button in [back, edit, change] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        }
        captureLayout("route-02-02-inspect", app.screenshot())
        change.tap()
        XCTAssertTrue(options.waitForExistence(timeout: 6))
        XCTAssertTrue(travel.isSelected)
        let action = app.buttons["library.review.action"]
        XCTAssertTrue(action.exists)
        XCTAssertEqual(action.label, "Plan travel route")
        XCTAssertTrue(action.isEnabled)
        captureLayout("route-02-03-choices", app.screenshot())
        jump.tap()
        XCTAssertTrue(jump.isSelected)
        XCTAssertFalse(travel.isSelected)
        XCTAssertEqual(action.label, "Switch and travel")
        XCTAssertFalse(action.isEnabled)
        captureLayout("route-02-03b-jump", app.screenshot())
        options.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["library.review.editorStop"].exists)
        captureLayout("route-02-04-edit", app.screenshot())
        show.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        XCTAssertFalse(jump.exists)
        captureLayout("route-02-05-return", app.screenshot())
        change.tap()
        XCTAssertTrue(travel.waitForExistence(timeout: 6))
        XCTAssertTrue(travel.isSelected)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        change.tap()
        let heading = app.staticTexts["Switch route"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 6))
        // A fling within a small text element can end before the native
        // sheet's dismissal threshold. Drag its header toward the home bar.
        let top = heading.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
        top.press(forDuration: 0.06, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(heading.waitForNonExistence(timeout: 6))
        XCTAssertTrue(change.waitForExistence(timeout: 6))
        XCTAssertTrue(edit.isHittable)
        edit.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 8))
        let origin = app.buttons["Options for Columbus Circle"].firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        origin.tap()
        // The iOS 26 context menu can expose a visible row without a usable
        // accessibility activation point. Tap its reported centre, never fixed pixels.
        let rename = app.buttons["Label in this route"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 6))
        XCTAssertTrue(rename.isEnabled)
        let rowFrame = rename.frame
        XCTAssertFalse(rowFrame.isEmpty)
        XCTAssertTrue(app.frame.contains(rowFrame))
        tapCenter(of: rowFrame, in: app.frame)
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" W")
        app.alerts.buttons["Save"].tap()
        let edited = app.buttons["Options for Columbus Circle W"].firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        show.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        XCTAssertTrue(edited.waitForExistence(timeout: 6))
        captureLayout("route-02-06-reopen", app.screenshot())
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        back.tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 8))
        XCTAssertFalse(change.exists)
        let liveTitle = app.staticTexts["route.destinationName"].firstMatch
        XCTAssertTrue(liveTitle.waitForExistence(timeout: 6))
        XCTAssertEqual(liveTitle.label, "Park loop")
        captureLayout("route-02-07-live", app.screenshot())
    }

    private func placeTravelStops() -> (XCUIElement, XCUIElement, XCUIElement) {
        // The fixture runs east, south, then east. Derive two safe points
        // on those eastbound legs from the actual map's projected anchors.
        let elements = app.descendants(matching: .any)
        let start = elements["travel.stops.origin"].firstMatch
        let finish = elements["travel.stops.destination"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(finish.waitForExistence(timeout: 8))
        let dx = finish.frame.midX - start.frame.midX
        XCTAssertGreaterThan(dx, 100)
        let window = app.frame
        let base = app.coordinate(withNormalizedOffset: .zero)
        base.withOffset(CGVector(dx: start.frame.midX + 0.22 * dx - window.minX,
                                 dy: start.frame.midY - window.minY)).tap()
        let review = app.buttons["travel.stops.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 6))
        XCTAssertEqual(review.label, "Review stops · 1")
        base.withOffset(CGVector(dx: start.frame.midX + 0.73 * dx - window.minX,
                                 dy: finish.frame.midY - window.minY)).tap()
        let first = elements["travel.stops.pin.1"].firstMatch
        let second = elements["travel.stops.pin.2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertEqual(review.label, "Review stops · 2")
        return (first, second, review)
    }

    func testTravelTwoStopOverviewAndEdit() {
        openTravelPlanner(join: true)
        let add = app.buttons["travel.plan.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let choose = app.buttons["travel.stops.chooseMap"]
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        choose.tap()
        let (_, _, review) = placeTravelStops()
        review.tap()
        let wait = app.buttons["travel.plan.wait.2"]
        XCTAssertTrue(wait.waitForExistence(timeout: 8))
        let show = app.buttons["travel.plan.show"]
        show.tap()
        let start = app.buttons["travel.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(start.isEnabled)
        captureLayout("travel-13-overview", app.screenshot())
        // MapKit may group annotations under a single accessibility element.
        // Check their individual frames when exported and always capture the map.
        let nodes = app.descendants(matching: .any)
        let caption = nodes["travel.overview.approach"].firstMatch
        let pin = nodes["travel.overview.stop.1"].firstMatch
        if caption.exists && pin.exists {
            XCTAssertLessThan(caption.frame.midY, pin.frame.minY)
        }
        app.buttons["travel.edit"].tap()
        XCTAssertTrue(wait.waitForExistence(timeout: 8))
        XCTAssertTrue(wait.label.contains("1 min"))
        let back = app.buttons["travel.plan.back"]
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(start.isEnabled)
        app.buttons["travel.close"].tap()
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 8))
    }

    func testStudioWaitRendering() {
        launch("studio-waits", narrow: false, guidedCapture: true)
        verifyWaitCameraAndApplyAll(isolated: true)
    }

    func testTravelWaitCameraAndApplyAll() {
        openTravelPlanner(join: true)
        let add = app.buttons["travel.plan.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let choose = app.buttons["travel.stops.chooseMap"]
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        choose.tap()
        verifyWaitCameraAndApplyAll(isolated: false)
    }

    private func verifyWaitCameraAndApplyAll(isolated: Bool) {
        let (first, second, review) = placeTravelStops()
        let original = second.frame
        let wait = app.buttons["travel.stops.wait"].firstMatch
        XCTAssertTrue(wait.waitForExistence(timeout: 6))
        wait.tap()
        let custom = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                                     "travel.wait.custom", "Custom…")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 6))
        tapCenter(of: custom.frame, in: app.frame)
        let all = app.buttons["travel.wait.applyAll"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertEqual(app.pickerWheels.count, 3)
        captureLayout("travel-11-before-adjusting", app.screenshot())
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "15")
        XCTAssertEqual(app.staticTexts["travel.wait.value"].label, "15 min")
        captureLayout("travel-11-marker-15-min", app.screenshot())
        all.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 8))
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertEqual(first.value as? String, "15 min")
        XCTAssertEqual(second.value as? String, "15 min")
        XCTAssertTrue(second.isSelected)
        XCTAssertTrue(review.isHittable)
        XCTAssertEqual(original.midX, second.frame.midX, accuracy: 3)
        XCTAssertEqual(original.midY, second.frame.midY, accuracy: 3)
        captureLayout("travel-12-map-all", app.screenshot())

        wait.tap()
        let two = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                                  "travel.wait.preset.120", "Wait 2 min")).firstMatch
        XCTAssertTrue(two.waitForExistence(timeout: 6))
        tapCenter(of: two.frame, in: app.frame)
        XCTAssertTrue(custom.waitForNonExistence(timeout: 8))
        XCTAssertEqual(first.value as? String, "15 min")
        XCTAssertEqual(second.value as? String, "2 min")
        if isolated { return }
        review.tap()
        let firstWait = app.buttons["travel.plan.wait.1"]
        let secondWait = app.buttons["travel.plan.wait.2"]
        XCTAssertTrue(firstWait.waitForExistence(timeout: 8))
        XCTAssertTrue(firstWait.label.contains("15 min") && secondWait.label.contains("2 min"))
        captureLayout("travel-12-map-independent", app.screenshot())
        app.buttons["travel.plan.show"].tap()
        let startTravel = app.buttons["travel.start"]
        XCTAssertTrue(startTravel.waitForExistence(timeout: 8))
        XCTAssertFalse(startTravel.isEnabled)
        captureLayout("travel-13-combined", app.screenshot())
    }

    func testStudioStopSearchAndCustomDuration() {
        launch("studio-search", narrow: false, guidedCapture: true)
        _ = verifyStopSearchAndCustomDuration()
    }

    private func verifyStopSearchAndCustomDuration() -> XCUIElement {
        let search = app.textFields["route.searchField"].firstMatch
        let choose = app.buttons["travel.stops.chooseMap"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        XCTAssertTrue(choose.isHittable)
        let result = app.buttons["travel.stops.result.0"]
        XCTAssertFalse(result.exists)
        captureLayout("travel-09-empty-search", app.screenshot())
        search.tap()
        search.typeText("Coffee\n")
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        captureLayout("travel-09-search-result", app.screenshot())
        app.buttons["Clear search"].firstMatch.tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
        choose.tap()

        let (first, second, review) = placeTravelStops()
        let window = app.frame
        captureLayout("travel-10-two-stops", app.screenshot())
        let wait = app.buttons["travel.stops.wait"].firstMatch
        wait.tap()
        let custom = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "travel.wait.custom", "Custom…")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        captureLayout("travel-11-menu", app.screenshot())
        tapCenter(of: custom.frame, in: window)
        let done = app.buttons["travel.wait.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["travel.wait.applyAll"].exists)
        XCTAssertEqual(app.pickerWheels.count, 3)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "0")
        app.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "30")
        XCTAssertEqual(app.staticTexts["travel.wait.value"].label, "30 sec")
        captureLayout("travel-11-custom-30-sec", app.screenshot())
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 6))
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertEqual(second.value as? String, "30 sec")
        XCTAssertEqual(first.value as? String, "1 min")
        captureLayout("travel-12-applied", app.screenshot())
        return review
    }

    func testTravelStopMapAndWait() throws {
        openTravelPlanner(join: true)
        let add = app.buttons["travel.plan.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let review = verifyStopSearchAndCustomDuration()
        let done = app.buttons["travel.wait.done"]
        review.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 6))
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        captureLayout("travel-13-reviewed-stops", app.screenshot())

        // The duration row should edit its own stop directly. One snapshot
        // applies to all existing stops, then individual waits can differ.
        let firstWait = app.buttons["travel.plan.wait.1"]
        let secondWait = app.buttons["travel.plan.wait.2"]
        XCTAssertTrue(firstWait.waitForExistence(timeout: 6))
        XCTAssertTrue(firstWait.label.contains("1 min"))
        XCTAssertTrue(secondWait.label.contains("30 sec"))
        firstWait.tap()
        let all = app.buttons["travel.wait.applyAll"]
        XCTAssertTrue(all.waitForExistence(timeout: 6))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "15")
        all.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 6))
        XCTAssertTrue(firstWait.label.contains("15 min") && secondWait.label.contains("15 min"))
        secondWait.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "2")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 6))
        XCTAssertTrue(firstWait.label.contains("15 min") && secondWait.label.contains("2 min"))
        captureLayout("travel-12-independent", app.screenshot())
        app.buttons["travel.plan.show"].tap()
        let startTravel = app.buttons["travel.start"]
        XCTAssertTrue(startTravel.waitForExistence(timeout: 8))
        XCTAssertFalse(startTravel.isEnabled)
        captureLayout("travel-13-combined", app.screenshot())
    }

    func testLibraryCategoriesScrollWithSavedRoutes() {
        launch("route-identity-full", narrow: false)
        openLibrary()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 8))
        routes.tap()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertTrue(routes.isSelected)
        XCTAssertTrue(app.buttons["library.importGPX"].exists)
        XCTAssertTrue(app.buttons["library.importGPX"].isEnabled, "Import should allow an isolated preview")
        let reason = app.descendants(matching: .any)["library.routeAvailability"].firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Untouched route 1")).firstMatch
        XCTAssertTrue(saved.exists)
        XCTAssertTrue(saved.isEnabled)
        XCTAssertTrue(app.buttons["Options for Untouched route 1"].isHittable)
        XCTAssertLessThanOrEqual(reason.frame.maxY, saved.frame.minY)
        captureLayout("library-active-route-availability", app.screenshot())
        saved.tap()
        let close = app.buttons["library.review.return"]
        XCTAssertTrue(app.buttons["library.review.return"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["library.review.stop"].exists)
        XCTAssertFalse(app.buttons["Start route"].exists)
        XCTAssertFalse(app.buttons["library.review.save"].exists)
        captureLayout("library-while-moving-preview", app.screenshot())
        close.tap()
        XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
        openLibrary()
        if !routes.isSelected { routes.tap() }
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertTrue(saved.isEnabled)
        list.swipeUp()
        XCTAssertFalse(routes.exists && routes.isHittable, "Category selector stayed fixed above the rows")
        for _ in 0..<8 {
            if routes.exists && routes.isHittable { break }
            list.swipeDown()
        }
        XCTAssertTrue(routes.isHittable && routes.isSelected)
    }

    func testLibraryFoldersAndCategorySelection() {
        launch("home-native-library", narrow: false, guidedCapture: true)
        openLibrary()
        let favorites = app.buttons["library.category.favorites"]
        let pins = app.buttons["library.category.pins"]
        let routes = app.buttons["library.category.routes"]
        let areas = app.buttons["library.category.areas"]
        let categories = [favorites, pins, routes, areas]
        let pin = app.buttons["Riverside Park"]
        let folder = app.buttons["library.pinFolder.Weekend"]
        let route = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch

        func assertCategory(_ category: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(category.isSelected, category.label, file: file, line: line)
            XCTAssertEqual(categories.filter(\.isSelected).count, 1, file: file, line: line)
            XCTAssertFalse(app.searchFields.firstMatch.exists, category.label, file: file, line: line)
            XCTAssertFalse(app.textFields.firstMatch.exists, category.label, file: file, line: line)
        }

        for category in categories { XCTAssertTrue(category.waitForExistence(timeout: 5)) }
        for (left, right) in zip(categories, categories.dropFirst()) {
            XCTAssertLessThan(left.frame.midX, right.frame.midX)
        }
        assertCategory(favorites)
        XCTAssertTrue(pin.isHittable)
        XCTAssertTrue(route.isHittable)
        pins.tap()
        assertCategory(pins)
        XCTAssertTrue(pin.isHittable)
        XCTAssertFalse(folder.exists)
        XCTAssertTrue(app.buttons["Hudson Greenway"].exists)
        captureLayout("guided-19-library-flat-pins", app.screenshot())
        routes.tap()
        assertCategory(routes)
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No routes"].exists)
        XCTAssertTrue(app.buttons["library.importGPX"].isHittable)
        captureLayout("build-119-library-routes", app.screenshot())
        areas.tap()
        assertCategory(areas)
        let empty = app.staticTexts["No areas"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        app.collectionViews.firstMatch.swipeDown()
        XCTAssertTrue(areas.isSelected && areas.isHittable)
        XCTAssertLessThanOrEqual(areas.frame.maxY, empty.frame.minY)
        XCTAssertFalse(app.buttons["library.importGPX"].exists)
        captureLayout("build-119-library-areas", app.screenshot())
        favorites.tap()
        assertCategory(favorites)
        XCTAssertTrue(pin.isHittable)
        XCTAssertTrue(route.isHittable)
        captureLayout("build-119-library-favorites", app.screenshot())
    }

    func testRecentlyDeletedSelectAllCancelAndDeselectPreserveEveryItem() throws {
        launch("home-native-library", narrow: false, guidedCapture: true, retainedLibraryItem: true)
        openLibrary()
        revealLayoutElement(app.buttons["library.recentlyDeleted"]).tap()
        let select = app.buttons["recentlyDeleted.select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        let all = app.buttons["recentlyDeleted.selectAll"]
        let delete = app.buttons["recentlyDeleted.deleteSelected"]
        let restore = app.buttons["recentlyDeleted.restoreSelected"]
        let names = ["Old pin", "Old route", "Old area"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        XCTAssertEqual(all.label, "Select All")
        XCTAssertTrue(restore.exists && delete.exists)
        XCTAssertFalse(restore.isEnabled || delete.isEnabled)
        all.tap()
        XCTAssertTrue(app.staticTexts["3 selected"].waitForExistence(timeout: 5))
        XCTAssertEqual(all.label, "Deselect All")
        XCTAssertTrue(restore.isEnabled && restore.isHittable && delete.isEnabled && delete.isHittable)
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44)
        XCTAssertFalse(restore.frame.intersects(delete.frame))
        let active = capture("all-library-items-selected")
        delete.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Permanently delete"].isHittable)
        capture("cancel-permanent-deletion")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        for name in names { XCTAssertTrue(app.buttons["recentlyDeleted.row." + name].isSelected) }
        all.tap()
        XCTAssertEqual(all.label, "Select All")
        for name in names {
            let item = app.buttons["recentlyDeleted.row." + name]
            XCTAssertTrue(item.exists && !item.isSelected)
        }
        XCTAssertFalse(restore.isEnabled || delete.isEnabled)
        let inactive = capture("all-library-items-deselected")
        // Both controls used to look identical after Deselect All despite
        // reporting Disabled. Compare the same labels in the two captures.
        for button in [restore, delete] {
            let frame = button.frame
            XCTAssertGreaterThanOrEqual(frame.height, 44)
            try assertActionDims(frame, in: app.frame, active: active, inactive: inactive)
        }
        select.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 5))
    }

    func testRecentlyDeletedSelectionSpansLibraryCategories() {
        launch("home-native-library", narrow: false, guidedCapture: true, retainedLibraryItem: true)
        openLibrary()
        let entry = app.buttons["library.recentlyDeleted"]
        revealLayoutElement(entry).tap()
        let page = app.navigationBars["Recently Deleted"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let select = app.buttons["recentlyDeleted.select"]
        select.tap()
        for name in ["pins", "routes", "areas"] {
            XCTAssertTrue(app.descendants(matching: .any)["recentlyDeleted.section." + name].firstMatch.exists)
        }

        let pin = app.buttons["recentlyDeleted.row.Old pin"]
        let route = app.buttons["recentlyDeleted.row.Old route"]
        let area = app.buttons["recentlyDeleted.row.Old area"]
        XCTAssertTrue(pin.isHittable)
        XCTAssertTrue(route.isHittable)
        let start = pin.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 42, dy: 0))
        let end = route.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 42, dy: 0))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5))
        XCTAssertTrue(pin.isSelected)
        XCTAssertTrue(route.isSelected)
        XCTAssertFalse(area.isSelected)
        let restore = app.buttons["recentlyDeleted.restoreSelected"]
        XCTAssertTrue(restore.isHittable)
        captureLayout("guided-20-recently-deleted-selection", app.screenshot())
        restore.tap()
        XCTAssertTrue(pin.waitForNonExistence(timeout: 5))
        XCTAssertTrue(route.waitForNonExistence(timeout: 5))

        if select.label == "Select" { select.tap() }
        let selectedArea = revealLayoutElement(area, towardTop: true)
        selectedArea.tap()
        app.buttons["recentlyDeleted.deleteSelected"].tap()
        let confirmation = app.alerts.firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        captureLayout("library-delete-area-confirmation", app.screenshot())
        confirmation.buttons["Permanently delete"].tap()
        XCTAssertTrue(area.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Nothing recently deleted"].exists)
        page.buttons.matching(NSPredicate(format: "identifier != %@", "recentlyDeleted.select")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertFalse(entry.exists, "The Recently Deleted link should disappear when it is empty")

        app.buttons["library.category.pins"].tap()
        XCTAssertTrue(revealLayoutElement(app.buttons["Old pin"], towardTop: true).isHittable)
        app.buttons["library.category.routes"].tap()
        let restoredRoute = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Old route")).firstMatch
        XCTAssertTrue(revealLayoutElement(restoredRoute, towardTop: true).isHittable)
    }

    func testDemoActiveTurnInDarkAppearance() throws {
        launch("route-directions-demo", dark: true, narrow: false, guidedCapture: true)
        let instruction = app.buttons["map.routeInstruction"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        XCTAssertEqual(instruction.label, "Turn left onto Riverside Walk")
        XCTAssertTrue((instruction.value as? String ?? "").hasSuffix("left in this step"))
        XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
        XCTAssertFalse(app.buttons["map.openRouteSearch"].exists)
        let tray = app.descendants(matching: .any)["route.controlTray"].firstMatch
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(instruction.frame.maxY, tray.frame.minY + 1)
        captureRouteDemo("demo-route-active-dark")
        captureLayout("guided-11-active-route", app.screenshot())

        reachable("route.actions")
        let applicationFrame = app.frame
        app.buttons["route.actions"].tap()
        let movement = app.buttons["Mode & speed"]
        XCTAssertTrue(movement.waitForExistence(timeout: 5))
        let menu = app.descendants(matching: .menu).firstMatch
        if menu.exists {
            XCTAssertEqual(menu.buttons.firstMatch.label, "Mode & speed")
        }
        captureLayout("guided-18-route-actions", app.screenshot())
        // The native menu can expose the row before UIKit publishes a usable rectangle.
        var measuredRow: CGRect?
        let visibleRow = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            measuredRow = try? self.app.movementMenuRow(in: applicationFrame)
            return measuredRow != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visibleRow], timeout: 10), .completed)
        let row = try XCTUnwrap(measuredRow)
        XCTAssertTrue(!row.isEmpty && !row.isInfinite && applicationFrame.contains(row))
        // A visible native menu row can still report an invalid AX activation point on iOS 27.2.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: row.midX - applicationFrame.minX, dy: row.midY - applicationFrame.minY)).tap()
        let sheet = app.navigationBars["Mode & speed"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["movement.targetSpeed"].exists)
        captureLayout("active-route-mode-and-speed-dark", app.screenshot())
        sheet.buttons["Done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        reachable("session.pause")
        reachable("session.stop")
    }

    private func openMarkerSettings() {
        app.tabBars.buttons["Settings"].tap()
        if !app.navigationBars["Appearance"].exists {
            revealLayoutElement(app.buttons["settings.appearance"], towardTop: true).tap()
        }
        revealLayoutElement(app.buttons["appearance.marker"]).tap()
        XCTAssertTrue(app.navigationBars["Location marker"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func checkMarkerUsagePicker(initiallyMoving: Bool) async -> Bool {
        diagnosticPhase("map_options_requested")
        openMarkerSettings()
        diagnosticPhase("map_options_returned")

        // Resolve the actual UIKit control directly. A descendant predicate
        // repeatedly traversed the moving screen during a single segment lookup.
        let usagePicker = app.segmentedControls["Location icon"]
        let stopped = (button: usagePicker.buttons["When stopped"], caption: "Held location marker", phase: "marker_held")
        let moving = (button: usagePicker.buttons["While moving"], caption: "Route or joystick marker", phase: "marker_moving")
        let initial = initiallyMoving ? moving : stopped
        let alternate = initiallyMoving ? stopped : moving
        // Inspect the initial selection and preview together, just like
        // the state after each tap. Several serial queries while travelling
        // can leave each assertion looking at a different map update.
        lastMarkerSnapshot = nil
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = self.markerSnapshot(target: initiallyMoving ? "moving" : "held"),
                  state.hasUniqueSelection, state.previewCount == 1 else { return false }
            return initiallyMoving ? state.previewMoving && !state.previewHeld
                                   : state.previewHeld && !state.previewMoving
        }, object: initial.button)
        let initialResult = await XCTWaiter.fulfillment(of: [ready], timeout: 5)
        if initialResult != .completed {
            recordMarkerAXFailure(target: initiallyMoving ? "moving" : "held")
            XCTAssertEqual(initialResult, .completed, "Expected one selected segment and its matching preview")
            return false
        }

        for usage in [alternate, initial] {
            // XCTest can hit the native segment directly. Its container is an
            // accessibility group and need not expose its own separate hit point.
            let segment = usage.button
            XCTAssertTrue(segment.waitForExistence(timeout: 5))
            XCTAssertTrue(segment.isHittable)
            diagnosticPhase("\(usage.phase)_tap_requested")
            segment.tap()
            diagnosticPhase("\(usage.phase)_tap_returned")
            lastMarkerSnapshot = nil
            let observation = MarkerPredicateObservation()
            let matchingState = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    let token = observation.begin()
                    // One AX capture supplies both attributes coherently. The
                    // old serial remote reads could consume the entire deadline.
                    let state = self.markerSnapshot(target: usage.phase == "marker_held" ? "held" : "moving")
                    let selected = state?.hasUniqueSelection == true
                    // selection_ms now includes the full capture/walk; preview_ms
                    // is only local evaluation, not the former second remote read.
                    let selectedEnd = observation.milliseconds()
                    let matches = selected && state?.previewCount == 1
                        && (usage.phase == "marker_held"
                            ? state?.previewHeld == true && state?.previewMoving == false
                            : state?.previewMoving == true && state?.previewHeld == false)
                    let end = selected ? observation.milliseconds() : selectedEnd
                    observation.finish(token, selectedEnd: selectedEnd, end: end,
                                       selected: selected, previewMatches: matches)
                    return matches
                }, object: usage.button
            )
            let waitStart = observation.milliseconds()
            let originalResult = await XCTWaiter.fulfillment(of: [matchingState], timeout: 5)
            let waitEnd = observation.milliseconds()
            observation.emit(journey: diagnosticJourney,
                             target: usage.phase == "marker_held" ? "held" : "moving",
                             result: originalResult, waitStart: waitStart, waitEnd: waitEnd)
            if originalResult != .completed {
                recordMarkerAXFailure(target: usage.phase == "marker_held" ? "held" : "moving")
            }
            XCTAssertEqual(originalResult, .completed,
                           "The selected segment and preview should match \(usage.caption)")
            guard originalResult == .completed else { return false }
            diagnosticPhase("\(usage.phase)_ready")
        }
        return true
    }

    private struct MarkerSnapshotState {
        let pickerCount: Int
        let targetCount: Int
        let otherCount: Int
        let targetSelected: Bool
        let otherSelected: Bool
        let previewCount: Int
        let visibleBelowTitle: Bool
        let previewHeld: Bool
        let previewMoving: Bool
        var hasUniqueSelection: Bool {
            pickerCount == 1 && targetCount == 1 && otherCount == 1 && targetSelected && !otherSelected && visibleBelowTitle
        }
    }

    @MainActor private var lastMarkerSnapshot: MarkerSnapshotState?

    @MainActor
    private func markerSnapshot(target: String) -> MarkerSnapshotState? {
        guard let snapshot = try? app.snapshot() else { return nil }
        func descendants(_ root: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
            var pending = [root], result: [any XCUIElementSnapshot] = []
            while let node = pending.popLast() {
                result.append(node)
                pending.append(contentsOf: node.children)
            }
            return result
        }
        let elements = descendants(snapshot)
        let pickers = elements.filter { node in
            node.elementType == .segmentedControl && descendants(node).contains {
                $0.elementType == .button && $0.label == "While moving"
            }
        }
        let buttons = pickers.first.map(descendants)?.filter { $0.elementType == .button } ?? []
        let targetLabel = target == "held" ? "When stopped" : "While moving"
        let otherLabel = target == "held" ? "While moving" : "When stopped"
        let targets = buttons.filter { $0.label == targetLabel }
        let others = buttons.filter { $0.label == otherLabel }
        let previews = elements.filter { $0.identifier == "map.iconPreview" }
        let caption = previews.first?.label ?? ""
        let title = elements.first { $0.elementType == .navigationBar && $0.identifier == "Location marker" }
        let visible = pickers.first.map { picker in
            !picker.frame.isEmpty && snapshot.frame.contains(picker.frame)
                && picker.frame.minY >= (title?.frame.maxY ?? .infinity)
        } ?? false
        let state = MarkerSnapshotState(pickerCount: pickers.count, targetCount: targets.count,
            otherCount: others.count, targetSelected: targets.first?.isSelected == true,
            otherSelected: others.first?.isSelected == true, previewCount: previews.count, visibleBelowTitle: visible,
            previewHeld: caption.contains("Held location marker"),
            previewMoving: caption.contains("Route or joystick marker"))
        lastMarkerSnapshot = state
        return state
    }

    /// Report the last actual predicate read, without another UI query during teardown.
    @MainActor
    private func recordMarkerAXFailure(target: String) {
        guard let journey = diagnosticJourney,
              ["marker_active", "marker_idle", "marker_paged"].contains(journey),
              ["held", "moving"].contains(target) else { return }
        let state = lastMarkerSnapshot
        let payload: [String: Any] = [
            "journey": journey, "target": target, "picker_count": min(state?.pickerCount ?? 0, 2),
            "target_exists": (state?.targetCount ?? 0) > 0, "target_selected": state?.targetSelected == true,
            "other_exists": (state?.otherCount ?? 0) > 0, "other_selected": state?.otherSelected == true,
            "preview_count": min(state?.previewCount ?? 0, 2), "preview_exists": (state?.previewCount ?? 0) > 0,
            "preview_has_held_caption": state?.previewHeld == true,
            "preview_has_moving_caption": state?.previewMoving == true
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        FileHandle.standardError.write(Data(("ELSEPIN_MARKER_AX " + json + "\n").utf8))
    }

    @MainActor
    func testMovingMarkerUsagePickerRoundTrip() async {
        diagnosticJourney = "marker_active"
        launch("moving", cellular: false)
        let pause = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "session.pause", "Pause"
        )).firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        guard await checkMarkerUsagePicker(initiallyMoving: true) else { return }
        closeMarkerUsagePicker()
        capturesFinalState = false
    }

    @MainActor
    func testIdleMarkerUsagePickerRoundTrip() async {
        diagnosticJourney = "marker_idle"
        launch("home-professional-demo")
        guard await checkMarkerUsagePicker(initiallyMoving: false) else { return }
        closeMarkerUsagePicker()
        capturesFinalState = false
    }

    func testMapOptionsPreservesStyleAndPresentation() {
        checkMapOptions(large: false)
    }

    func testMapOptionsLargeTextPreservesStyleAndPresentation() {
        checkMapOptions(large: true)
    }

    private func checkMapOptions(large: Bool) {
        launch("home-professional-demo", large: large)
        openMarkerSettings()
        XCTAssertTrue(app.segmentedControls["Location icon"].waitForExistence(timeout: 5))
        captureLayout("marker-before-changing-usage", app.screenshot())
        app.buttons["While moving"].tap()
        revealLayoutElement(app.buttons["map.icon.car"]).tap()
        XCTAssertTrue(app.navigationBars["Location marker"].exists)
        let preview = app.descendants(matching: .any)["map.iconPreview"].firstMatch
        XCTAssertTrue(revealLayoutElement(preview, towardTop: true).label.contains("Car"))
        captureLayout("marker-while-moving-car", app.screenshot())
        closeMarkerUsagePicker()

        let options = app.buttons["Map options"]
        options.tap()
        let satellite = app.buttons["Satellite + names"]
        XCTAssertTrue(satellite.waitForExistence(timeout: 5))
        satellite.tap()
        XCTAssertTrue(app.buttons["Map options"].isHittable)
        XCTAssertEqual(options.value as? String, "Satellite + names")
        captureLayout("map-style-satellite", app.screenshot())
        app.terminate()
        app.launchArguments.append("--preserve-performance-fixture")
        app.launch()
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        XCTAssertEqual(options.value as? String, "Satellite + names")
        options.tap()
        XCTAssertTrue(app.buttons["Satellite + names"].waitForExistence(timeout: 5))
        captureLayout("map-style-restored-checkmark", app.screenshot())
        app.buttons["Standard"].tap()
        XCTAssertTrue(options.isHittable)
        XCTAssertEqual(options.value as? String, "Standard")
    }

    private func closeMarkerUsagePicker() {
        diagnosticPhase("map_options_done_requested")
        app.tabBars.buttons["Map"].tap()
        diagnosticPhase("map_options_done_returned")
    }

    private func assertDirectionsOnly() {
        XCTAssertTrue(app.buttons["map.routeInstruction"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["map.routeSearch"].exists)
        XCTAssertFalse(app.buttons["map.openRouteSearch"].exists)
        XCTAssertFalse(app.scrollViews["map.routePages"].exists)
    }

    func testDistanceFirstInBothMapViews() {
        launch("route-directions-step", dark: true, narrow: false, cellular: false)
        let instruction = app.buttons["map.routeInstruction"]
        assertDirectionsOnly()
        XCTAssertEqual(instruction.label, "Turn left onto Riverside Walk")
        captureLayout("advanced-distance-first", app.screenshot())
        app.buttons["session.pause"].tap()
        openInterfaceScale()
        let picker = revealLayoutElement(app.segmentedControls["appearance.mapView"], towardTop: true)
        picker.buttons["Simple"].tap()
        app.tabBars.buttons["Map"].tap()
        assertDirectionsOnly()
        captureLayout("simple-distance-first", app.screenshot())
        instruction.tap()
        XCTAssertTrue(app.navigationBars["Directions"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["map.fullRouteInstruction"].label, "Turn left onto Riverside Walk")
        captureLayout("current-directions-sheet", app.screenshot())
        app.buttons["map.closeRouteInstruction"].tap()
        confirmStop()
    }

    @MainActor
    func testMovingPauseResumeAndStop() async {
        diagnosticJourney = "marker_paged"
        launch("moving", cellular: false)
        let backend = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "rust"),
                                               object: app.staticTexts["validation.banner"])
        let backendResult = await XCTWaiter.fulfillment(of: [backend], timeout: 10)
        XCTAssertEqual(backendResult, .completed,
                       "The active route must reuse and query the production Rust index")
        reachable("session.pause"); reachable("session.stop")
        assertDirectionsOnly(); reachable("map.follow")
        reachable("route.actions")
        XCTAssertFalse(app.buttons["map.follow"].frame.intersects(app.buttons["route.actions"].frame))
        let hint = app.staticTexts["map.routeJumpHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertFalse(hint.frame.intersects(app.buttons["map.follow"].frame))
        XCTAssertFalse(hint.frame.intersects(app.buttons["map.routeInstruction"].frame))
        captureRouteDemo("demo-route-active-light")
        assertDirectionsOnly()
        guard await checkMarkerUsagePicker(initiallyMoving: true) else { return }
        capture("map-icons-moving")
        let suv = app.buttons["map.icon.suv"]
        XCTAssertTrue(suv.waitForExistence(timeout: 5))
        XCTAssertTrue(revealLayoutElement(suv).isHittable)
        // Resolving the button again during tap took 13.5 seconds on a busy
        // simulator. Send a single touch at the measured tile center and
        // require both the selected trait and the live preview to change.
        let window = app.frame
        guard let tile = try? suv.snapshot(), tile.identifier == "map.icon.suv",
              tile.isEnabled, !tile.isSelected, !tile.frame.isEmpty, window.contains(tile.frame) else {
            return XCTFail("Expected an unselected SUV tile fully inside the window")
        }
        diagnosticPhase("suv_tap_requested")
        tapCenter(of: tile.frame, in: window)
        diagnosticPhase("suv_tap_returned")
        XCTAssertTrue(app.navigationBars["Location marker"].exists)
        XCTAssertTrue(suv.isSelected)
        let preview = app.descendants(matching: .any)["map.iconPreview"].firstMatch
        let title = revealLayoutElement(preview, towardTop: true).label
        XCTAssertTrue(title.contains("Route or joystick marker") && title.contains("SUV"), title)
        captureLayout("map-icons-moving-suv", app.screenshot())
        closeMarkerUsagePicker()
        let marker = app.descendants(matching: .any)["map.movingLocationMarker"].firstMatch
        // Ask AX for all three fields together on entry. Waiting for the
        // predicate waiter's first poll consumed a second of this budget.
        func suvMarker(_ label: String) async -> Bool {
            let start = ProcessInfo.processInfo.systemUptime
            let match = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier == %@ AND label == %@ AND value == %@",
                "map.movingLocationMarker", label, "SUV")).firstMatch
            var reads = 0
            repeat {
                reads += 1
                let found = match.exists
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                print("SUV_MARKER read=\(reads) matched=\(found) elapsed_s=\(elapsed)")
                if elapsed > 5 { return false }
                if found { return true }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
            } while ProcessInfo.processInfo.systemUptime - start < 5
            return false
        }
        guard await suvMarker("Moving location marker") else {
            return XCTFail("Expected the active map annotation within five seconds after choosing SUV")
        }
        XCTAssertEqual(marker.value as? String, "SUV")
        XCTAssertEqual(marker.label, "Moving location marker")
        XCTAssertEqual(app.buttons["session.stop"].label, "Stop spoofing")
        capture("01-moving-narrow-light")
        app.buttons["session.pause"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Resume'")).firstMatch.waitForExistence(timeout: 10))
        guard await suvMarker("Paused route location marker") else {
            return XCTFail("Expected the paused SUV annotation within five seconds")
        }
        XCTAssertEqual(marker.value as? String, "SUV")
        XCTAssertEqual(marker.label, "Paused route location marker")
        XCTAssertEqual(app.buttons["session.stop"].label, "Stop spoofing")
        capture("02-paused-narrow-light")
        app.buttons["session.pause"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Pause'")).firstMatch.waitForExistence(timeout: 10))
        guard await suvMarker("Moving location marker") else {
            return XCTFail("Expected the resumed SUV annotation within five seconds")
        }
        XCTAssertEqual(marker.value as? String, "SUV")
        XCTAssertEqual(marker.label, "Moving location marker")
        captureLayout("map-icons-resumed-suv", app.screenshot())
        confirmStop()
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(marker.exists)
        XCTAssertFalse(app.alerts["session.stopConfirmation"].exists)
        capture("03-cleared-test-session")
    }

    private struct SpeedSnapshot: Decodable, Equatable {
        struct Stop: Decodable, Equatable {
            let id: UUID
            let name: String
            let metres, waitSeconds: Double
        }
        struct Leg: Decodable, Equatable {
            let id: UUID
            let startMetres, endMetres: Double
            let mode: String
            var speedMPH: Double
        }
        let id: UUID
        let path: String
        let points: [[String: Double]]
        var stops: [Stop]
        var legs: [Leg]
        let mapID: UUID?
        let mapped: Double?
        let gap: Double?
        let laterMapped: Double?
        var manual: Double?
        var effectiveSpeeds: [Double]
        var appliedMapID: UUID?
    }

    private func speedSnapshot() throws -> SpeedSnapshot {
        let json = try XCTUnwrap(app.staticTexts["validation.banner"].value as? String)
        return try JSONDecoder().decode(SpeedSnapshot.self, from: Data(json.utf8))
    }

    private enum DriveRestorePlan: String { case street, legs, boundary }

    func testContinuousSpeedEditsHoldWhilePausedAndAdvanceAfterResume() throws {
        launch("paused", narrow: false, cellular: false, speedResetScope: true, restorePlan: .legs, liveSpeedSweep: true)
        let sweep = app.buttons["validation.speedSweep"]
        XCTAssertTrue(sweep.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: sweep)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let original = try speedSnapshot()
        capture("continuous-speed-paused")
        // The fixture retains the result. Read just that value, even if the
        // sweep finishes while XCTest is waiting for the tap to return.
        sweep.tap()
        let deadline = ProcessInfo.processInfo.systemUptime + 25
        var lastRead = 0.0
        let report = routeControlReadback(timeout: 25, read: {
            lastRead = ProcessInfo.processInfo.systemUptime
            return sweep.value as? String ?? ""
        }, until: { !["", "ready", "running"].contains($0) })
        let received = ProcessInfo.processInfo.systemUptime
        print("SPEED_SWEEP_TIMING deadline=\(deadline) last_read=\(lastRead) received=\(received) report=\(report)")
        XCTAssertLessThanOrEqual(received, deadline, "Last sweep report: \(report)")
        let parts = report.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let result = String(parts.first ?? "")
        XCTAssertFalse(["ready", "running"].contains(result))
        let advances = try XCTUnwrap(Int(result), result)
        XCTAssertEqual(parts.count, 2, "Missing in-app speed sweep timing")
        print("ELSEPIN_SPEED_SWEEP acknowledged_advances=\(advances)")
        XCTAssertGreaterThanOrEqual(advances, 2, "Repeated speed edits stalled route writes")
        var expected = original
        expected.manual = 57
        expected.effectiveSpeeds = [57, 57]
        XCTAssertEqual(try speedSnapshot(), expected)
        XCTAssertEqual(app.buttons["session.pause"].label, "Pause")
        capture("continuous-speed-moving")
        confirmStop()
    }

    // Verify the trip controls together, independently of the marker editor,
    // mapped limit, camera and settings tests. Use a real drag on the map.
    func testDriveSpeedPauseRestoreAndStop() throws {
        launch("paused", narrow: false, cellular: false, speedResetScope: true, restorePlan: .legs)
        let pause = app.buttons["session.pause"]
        let stop = app.buttons["session.stop"]
        let recent = app.staticTexts["route.recentSpeed"]
        let slider = app.sliders["movement.speedSlider"]
        let editor = app.navigationBars["Mode & speed"]
        func checkState(paused: Bool) {
            let control = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == %@ AND enabled == true", paused ? "Resume" : "Pause"),
                object: pause)
            XCTAssertEqual(XCTWaiter.wait(for: [control], timeout: 10), .completed)
            let zero = "Recent speed, " + 0.0.formatted(.number.precision(.fractionLength(1))) + " mph"
            let reading = paused ? NSPredicate(format: "label == %@", zero)
                : NSPredicate(format: "label BEGINSWITH 'Recent speed, ' AND label ENDSWITH ' mph' AND label != %@", zero)
            let measured = XCTNSPredicateExpectation(predicate: reading, object: recent)
            XCTAssertEqual(XCTWaiter.wait(for: [measured], timeout: 10), .completed)
            XCTAssertTrue(pause.isHittable && stop.isHittable)
        }
        func openSpeed() {
            app.buttons["Route controls and shortcuts"].tap()
            let speed = app.buttons["Mode & speed"]
            XCTAssertTrue(speed.waitForExistence(timeout: 8))
            speed.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            XCTAssertTrue(slider.isHittable)
        }
        func closeSpeed() {
            editor.buttons["Done"].tap()
            XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        }
        checkState(paused: true)
        let plan = try speedSnapshot()
        XCTAssertNil(plan.manual)
        XCTAssertEqual(plan.effectiveSpeeds, [42, 51])
        openSpeed()
        let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.5))
        thumb.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.21, dy: 0.5)))
        let selected = try XCTUnwrap(slider.value as? String)
        XCTAssertEqual(app.staticTexts["movement.targetSpeed"].label, selected)
        captureLayout("drive-check-1-selected", app.screenshot())
        closeSpeed()
        let edited = try speedSnapshot()
        let target = try XCTUnwrap(edited.manual)
        XCTAssertTrue(target > 1 && target < 42, "The drag must select an intermediate target")
        XCTAssertEqual(selected, target.formatted(.number.precision(.fractionLength(1))) + " mph")
        var expected = plan
        expected.manual = target
        expected.effectiveSpeeds = [target, target]
        XCTAssertEqual(edited, expected)
        pause.tap()
        checkState(paused: false)
        captureLayout("drive-check-2-moving", app.screenshot())
        pause.tap()
        checkState(paused: true)
        XCTAssertEqual(try speedSnapshot(), edited)
        captureLayout("drive-check-3-paused", app.screenshot())
        openSpeed()
        XCTAssertEqual(slider.value as? String, selected)
        let restore = app.buttons["Restore leg speeds"]
        XCTAssertTrue(restore.isHittable)
        restore.tap()
        XCTAssertTrue(restore.waitForNonExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "42.0 mph")
        captureLayout("drive-check-4-restored", app.screenshot())
        closeSpeed()
        XCTAssertEqual(try speedSnapshot(), plan)
        pause.tap()
        checkState(paused: false)
        confirmStop()
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(pause.exists || stop.exists || app.buttons["map.retryClear"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["map.movingLocationMarker"].firstMatch.exists)
        captureLayout("drive-check-5-cleared", app.screenshot())
    }

    func testLiveDriveRestoresStreetSpeedsAfterManualChanges() throws {
        try checkDriveRestoration(.street)
    }

    func testLiveDriveRestoresLegSpeedsAfterManualChanges() throws {
        try checkDriveRestoration(.legs)
    }

    func testLiveDriveRestoresLegSpeedsAfterAddingStopAtLimitChange() throws {
        launch("paused", narrow: false, cellular: false, speedResetScope: true, restorePlan: .boundary)
        let pause = app.buttons["session.pause"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Resume' AND enabled == true"),
                                              object: pause)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        var planned = try speedSnapshot()
        XCTAssertTrue(planned.stops.isEmpty)
        XCTAssertEqual(planned.legs.map(\.mode), ["drive"])
        XCTAssertEqual(planned.legs.map(\.speedMPH), [42])
        XCTAssertEqual(planned.effectiveSpeeds, [42])
        XCTAssertNil(planned.manual)
        XCTAssertNotNil(planned.mapID)
        XCTAssertEqual(planned.appliedMapID, planned.mapID)
        XCTAssertEqual(try XCTUnwrap(planned.mapped), 25 * 0.44704, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(planned.laterMapped), 35 * 0.44704, accuracy: 0.0001)

        let sheet = app.navigationBars["Mode & speed"]
        let slider = app.sliders["movement.speedSlider"]
        let follow = app.switches["movement.driveSpeedMode"].firstMatch
        func open() {
            app.buttons["route.actions"].tap()
            let movement = app.buttons["Mode & speed"]
            XCTAssertTrue(movement.waitForExistence(timeout: 8))
            movement.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
        }
        func close() {
            sheet.buttons["Done"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            XCTAssertEqual(pause.label, "Resume")
        }
        func verify(_ label: String, manual: Bool) {
            XCTAssertEqual(routeControlReadback(timeout: 5, read: { follow.label }, until: { $0 == label }), label)
            XCTAssertTrue(sheet.exists && follow.isEnabled && follow.isHittable)
            XCTAssertEqual(follow.value as? String, manual ? "0" : "1")
            let target = manual ? "43.0 mph" : "42.0 mph"
            XCTAssertEqual(app.staticTexts["movement.targetSpeed"].label, target)
            XCTAssertEqual(slider.value as? String, target)
        }
        open()
        app.buttons["Increase speed"].tap()
        verify("Restore street speeds", manual: true)
        capture("restore-boundary-01-street")

        // Only the user stop changes. Exercise the live task key before closing the sheet.
        let request = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.insert-boundary-stop" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), request, nil, nil, true)
        verify("Restore leg speeds", manual: true)
        capture("restore-boundary-02-leg")
        close()
        let edited = try speedSnapshot()
        let stop = try XCTUnwrap(edited.stops.first)
        XCTAssertEqual(stop.name, "Speed boundary")
        XCTAssertEqual(stop.waitSeconds, 0)
        XCTAssertEqual(stop.metres, try XCTUnwrap(planned.legs.first).endMetres / 2)
        planned.stops = [stop]
        var manual = planned
        manual.manual = 43
        manual.effectiveSpeeds = [43]
        manual.appliedMapID = nil
        XCTAssertEqual(edited, manual, "The stop must keep the exact path, explicit section, map and manual target")

        open()
        verify("Restore leg speeds", manual: true)
        follow.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        verify("Follow mapped limits", manual: false)
        XCTAssertEqual(app.staticTexts["movement.driveSpeedStatus"].label, "Limited to 25.0 mph here.")
        capture("restore-boundary-03-restored")
        close()
        XCTAssertEqual(try speedSnapshot(), planned, "Restore must retain the new stop and both original limits")
        confirmStop()
    }

    private func checkDriveRestoration(_ plan: DriveRestorePlan) throws {
        launch("paused", cellular: false, speedResetScope: true, restorePlan: plan)
        let paused = app.buttons["session.pause"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "Resume"),
                                              object: paused)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let original = try speedSnapshot()
        XCTAssertEqual(original.legs.map(\.mode), ["drive", "drive"])
        XCTAssertEqual(original.legs.map(\.speedMPH), [42, 51])
        XCTAssertEqual(original.effectiveSpeeds, [42, 51])
        XCTAssertEqual(original.stops.map(\.name), ["Intermediate stop"])
        XCTAssertNil(original.manual)
        XCTAssertEqual(original.appliedMapID, original.mapID)
        if plan == .street {
            XCTAssertNotNil(original.mapID)
            XCTAssertEqual(try XCTUnwrap(original.mapped), 25 * 0.44704, accuracy: 0.0001)
            XCTAssertEqual(try XCTUnwrap(original.laterMapped), 29 * 0.44704, accuracy: 0.0001)
            XCTAssertEqual(original.gap, 19)
        } else {
            XCTAssertNil(original.mapID)
            XCTAssertNil(original.mapped)
            XCTAssertNil(original.laterMapped)
            XCTAssertNil(original.gap)
        }

        let prefix = "restore-" + plan.rawValue
        let sheet = app.navigationBars["Mode & speed"]
        let target = app.staticTexts["movement.targetSpeed"]
        let slider = app.sliders["movement.speedSlider"]
        let follow = app.switches["movement.driveSpeedMode"].firstMatch
        let legRestore = app.buttons["Restore leg speeds"]
        func open() {
            app.buttons["Route controls and shortcuts"].tap()
            let movement = app.buttons["Mode & speed"]
            XCTAssertTrue(movement.waitForExistence(timeout: 8))
            movement.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            XCTAssertTrue(slider.isHittable)
        }
        func close() {
            sheet.buttons["Done"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            XCTAssertEqual(paused.label, "Resume")
            XCTAssertTrue(app.buttons["session.stop"].isHittable)
        }
        func verify(_ mph: Int, manual: Bool) {
            XCTAssertTrue(app.staticTexts["Driving speed"].exists)
            XCTAssertFalse(app.staticTexts["Speed for this leg"].exists)
            let scope = app.staticTexts["The slider and +/− set speed for all driving legs."]
            XCTAssertEqual(scope.exists, !manual)
            let reset = app.buttons["movement.resetSpeed"]
            XCTAssertTrue(reset.isHittable)
            XCTAssertEqual(reset.label, manual ? "Use usual speed" : "Use usual speed for this leg")
            let expected = "\(mph).0 mph"
            XCTAssertEqual(routeControlReadback(timeout: 5, read: { target.label }, until: { $0 == expected }), expected)
            XCTAssertEqual(slider.value as? String, expected)
            if plan == .street {
                let value = manual ? "0" : "1"
                XCTAssertTrue(follow.isHittable && follow.isEnabled)
                XCTAssertEqual(routeControlReadback(timeout: 6, read: { follow.value as? String ?? "" },
                                                    until: { $0 == value }), value)
                if manual { XCTAssertEqual(follow.label, "Restore street speeds") }
                else { XCTAssertEqual(app.staticTexts["movement.driveSpeedStatus"].label, "Limited to 25.0 mph here.") }
                XCTAssertFalse(legRestore.exists)
            } else {
                XCTAssertFalse(follow.exists)
                if manual {
                    XCTAssertTrue(legRestore.isHittable && legRestore.isEnabled)
                    XCTAssertGreaterThanOrEqual(legRestore.frame.height, 44)
                } else {
                    XCTAssertFalse(legRestore.exists)
                }
            }
        }
        func verifyDetails(first: Int, second: Int, state: String) {
            app.buttons["route.actions"].tap()
            tapRouteDetailsMenuItem()
            let details = app.navigationBars["Your route"]
            XCTAssertTrue(details.waitForExistence(timeout: 10))
            let firstLeg = routeControl(app.buttons["Movement to Intermediate stop"])
            XCTAssertTrue((firstLeg.value as? String)?.contains("Drive · \(first).0 mph") == true)
            capture(prefix + "-details-first-" + state)
            let finalLeg = routeControl(app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@ AND label != %@", "Movement to ", "Movement to Intermediate stop"
            )).firstMatch)
            XCTAssertTrue((finalLeg.value as? String)?.contains("Drive · \(second).0 mph") == true)
            capture(prefix + "-details-final-" + state)
            details.buttons["Done"].tap()
            XCTAssertTrue(details.waitForNonExistence(timeout: 5))
            XCTAssertEqual(paused.label, "Resume")
            XCTAssertTrue(app.buttons["session.stop"].isHittable)
        }
        func restore() {
            if plan == .street {
                follow.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
            } else {
                legRestore.tap()
            }
            verify(42, manual: false)
        }

        capture(prefix + "-01-parent")
        open()
        verify(42, manual: false)
        capture(prefix + "-02-planned")
        app.buttons["Increase speed"].tap()
        verify(43, manual: true)
        // Matching the planned target must not silently restore the other leg.
        app.buttons["Decrease speed"].tap()
        verify(42, manual: true)
        capture(prefix + "-03-manual")
        restore()
        capture(prefix + "-04-planned-again")

        // Drag the 42 mph thumb on a 1…90 mph track to the upper limit.
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        verify(90, manual: true)
        capture(prefix + "-05-drag")
        close()
        var fixed = original
        fixed.manual = 90
        fixed.effectiveSpeeds = [90, 90]
        fixed.appliedMapID = nil
        XCTAssertEqual(try speedSnapshot(), fixed, "Both driving legs must use the override and retain their plan")
        verifyDetails(first: 90, second: 90, state: "manual")
        open()
        verify(90, manual: true)
        capture(prefix + "-06-reopened")
        restore()
        capture(prefix + "-07-restored")
        close()
        XCTAssertEqual(try speedSnapshot(), original, "Restoring must retain the exact route, stops, limits and gap")
        verifyDetails(first: 42, second: 51, state: "restored")
        capture(prefix + "-08-return")
    }

    func testMovementSpeedResetRestoresModeDefault() throws {
        try checkSpeedReset(scopedDrive: false)
        app.terminate()
        try checkSpeedReset(scopedDrive: true)
    }

    private func checkSpeedReset(scopedDrive: Bool) throws {
        let prefix = scopedDrive ? "speed-reset-drive" : "speed-reset"
        launch("paused", cellular: false, speedResetScope: scopedDrive)
        let paused = app.buttons["session.pause"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "Resume"), object: paused)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let before = scopedDrive ? try speedSnapshot() : nil
        if let before {
            XCTAssertEqual(before.legs.map(\.speedMPH), [42, 51])
            XCTAssertEqual(before.effectiveSpeeds, [42, 51])
            XCTAssertEqual(before.appliedMapID, before.mapID)
            XCTAssertEqual(before.legs.map(\.mode), ["drive", "drive"])
            XCTAssertEqual(before.stops.map(\.name), ["Intermediate stop"])
            XCTAssertEqual(before.stops.first?.id, before.legs.first?.id)
            XCTAssertEqual(try XCTUnwrap(before.mapped), 25 * 0.44704, accuracy: 0.0001)
            XCTAssertEqual(before.laterMapped, before.mapped)
            XCTAssertEqual(before.gap, 19)
            XCTAssertNotNil(before.mapID)
            XCTAssertNil(before.manual)
            XCTAssertEqual(before.points.count, 3)
            XCTAssertEqual(before.path, "Drawn path")
        }
        capture(prefix + "-parent")
        let controls = app.buttons["Route controls and shortcuts"]
        XCTAssertTrue(controls.isHittable)
        controls.tap()
        let movement = app.buttons["Mode & speed"]
        XCTAssertTrue(movement.waitForExistence(timeout: 8))
        movement.tap()
        let slider = app.sliders["movement.speedSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(slider.frame.height, 44, "Native speed slider in the inset sheet")
        if scopedDrive {
            XCTAssertEqual(slider.value as? String, "42.0 mph")
            XCTAssertEqual(app.staticTexts["movement.targetSpeed"].label, "42.0 mph")
        } else if !app.buttons["movement.resetSpeed"].exists {
            app.buttons["Increase speed"].tap()
            if !app.buttons["movement.resetSpeed"].exists { app.buttons["Decrease speed"].tap() }
        }
        if !scopedDrive {
            // Measure before any reveal helper can scroll or enlarge the sheet.
            let bar = app.navigationBars["Mode & speed"]
            let smooth = app.switches["Smooth route movement"].firstMatch
            let recent = app.descendants(matching: .any)["movement.recentSpeed"].firstMatch
            let buttons = ["Decrease speed", "Increase speed", "movement.resetSpeed"].map { app.buttons[$0] }
            XCTAssertTrue(bar.buttons["Done"].isHittable && slider.isHittable && smooth.isHittable)
            XCTAssertTrue(recent.exists && !recent.frame.isEmpty)
            for button in buttons {
                XCTAssertTrue(button.isHittable)
                XCTAssertGreaterThanOrEqual(button.frame.height, 44)
                XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            }
            let window = app.frame
            let covered = window.maxY - bar.frame.minY
            XCTAssertLessThanOrEqual(covered, 350, "Walk controls should leave more map visible than the half sheet")
            XCTAssertGreaterThanOrEqual(recent.frame.minY, smooth.frame.maxY)
            XCTAssertLessThanOrEqual(recent.frame.maxY, window.maxY - 16)
            print("MOVEMENT_SHEET walkHeightFromBar=\(covered) buttons=\(buttons.map(\.frame)) recent=\(recent.frame)")
        }
        let reset = revealLayoutElement(app.buttons["movement.resetSpeed"])
        XCTAssertTrue(reset.isEnabled)
        XCTAssertGreaterThanOrEqual(reset.frame.height, 44, "Reset action bounds: \(reset.frame)")
        capture(prefix + "-compact")
        XCTAssertEqual(reset.label, scopedDrive ? "Use usual speed for this leg" : "Use usual speed")
        let target = try XCTUnwrap(reset.value as? String)
        XCTAssertFalse(target.isEmpty)
        XCTAssertEqual(target, scopedDrive ? "31.0 mph" : "3.0 mph")
        let currentSpeed = app.staticTexts["movement.targetSpeed"]
        XCTAssertTrue(currentSpeed.exists)

        XCTAssertNotEqual(currentSpeed.label, target, "The adjustment must change the speed before testing Reset")
        revealLayoutElement(reset).coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let restored = routeControlReadback(timeout: 5, read: { currentSpeed.label }, until: { $0 == target })
        XCTAssertEqual(restored, target, "One tap at the trailing edge should restore the usual speed")
        XCTAssertTrue(reset.waitForNonExistence(timeout: 4))
        XCTAssertEqual(currentSpeed.label, target, "The restored speed must persist after the row disappears")
        XCTAssertEqual(slider.value as? String, target)
        capture(prefix + "-restored")
        let sheet = app.navigationBars["Mode & speed"]
        sheet.buttons["Done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertEqual(paused.label, "Resume")
        XCTAssertTrue(app.buttons["session.stop"].isHittable)
        capture(prefix + "-paused")
        if var expected = before {
            expected.legs[0].speedMPH = 31
            expected.effectiveSpeeds[0] = 31
            XCTAssertEqual(try speedSnapshot(), expected, "Reset may only change the current leg target")
        }
        controls.tap()
        XCTAssertTrue(movement.waitForExistence(timeout: 8))
        movement.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, target)
        XCTAssertEqual(currentSpeed.label, target)
        XCTAssertFalse(reset.exists)
        capture(prefix + "-reopened")
    }

    func testFastMovementSpeedSweepPublishesIntermediateValuesInBothDirections() throws {
        launch("paused", narrow: false, cellular: false, traceSpeed: true)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "Resume"),
                                               object: app.buttons["session.pause"])
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let sheet = app.navigationBars["Mode & speed"]
        let slider = app.sliders["movement.speedSlider"]
        func openSlider() {
            let controls = app.buttons["route.actions"]
            XCTAssertEqual(controls.label, "Route controls and shortcuts")
            controls.tap()
            let movement = app.buttons["Mode & speed"]
            XCTAssertTrue(movement.waitForExistence(timeout: 8))
            movement.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(slider.frame.height, 44, "Native speed slider in the inset sheet")
        }
        openSlider()

        struct LateCallback: Decodable {
            let raw, restored, binding: Double
        }
        struct Sample: Decodable {
            let late: [LateCallback]
            let phase: String
            let thumb: Double
            let thumbX: Double
            let fingerX: Double?
            let requested: Double
            let binding: Double
        }
        func readTrace(_ name: String) throws -> [Sample] {
            sheet.buttons["Done"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            let read = app.buttons["validation.readSpeedSliderTrace"]
            XCTAssertTrue(read.isHittable)
            read.tap()
            let data = Data(app.staticTexts["validation.speedSliderTrace"].label.utf8)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            let samples = try JSONDecoder().decode([Sample].self, from: data)
            for sample in samples {
                for callback in sample.late {
                    XCTAssertTrue(callback.raw.isFinite)
                    XCTAssertEqual(callback.binding, sample.binding, accuracy: 0.0001)
                    XCTAssertEqual(callback.restored, sample.binding, accuracy: 0.0001)
                }
            }
            return samples
        }
        func sweep(from previous: Sample, to end: Double, name: String, increasing: Bool) throws -> Sample {
            XCTAssertTrue(slider.isHittable)
            let start = previous.thumbX
            XCTAssertTrue((0...1).contains(start))
            // The screen capture needs no extra AX lookup of the moving app
            // window. Keep the accessibility tree and actual finger trace.
            capture(name + "-start", screen: true)
            // Resolve the two endpoints from one frame. Repeatedly querying
            // a live slider during event synthesis interrupted a fast drag.
            let frame = slider.frame
            let window = app.frame
            let anchor = app.coordinate(withNormalizedOffset: .zero)
            func point(_ x: Double) -> XCUICoordinate {
                anchor.withOffset(CGVector(dx: frame.minX - window.minX + frame.width * x,
                                           dy: frame.midY - window.minY))
            }
            let origin = point(start)
            let destination = point(end)
            origin.press(forDuration: 0.03, thenDragTo: destination, withVelocity: .fast, thenHoldForDuration: 0)
            let displayed = try XCTUnwrap(Double((slider.value as? String ?? "").components(separatedBy: " ")[0]))
            let visible = app.staticTexts["movement.targetSpeed"].label
            XCTAssertEqual(slider.value as? String, visible)
            capture(name + "-released", screen: true)
            let trace = try readTrace(name)
            openSlider()
            capture(name + "-reopened", screen: true)
            let begin = try XCTUnwrap(trace.first)
            XCTAssertEqual(begin.phase, "begin")
            XCTAssertEqual(begin.thumbX, start, accuracy: 2 / Double(slider.frame.width))
            XCTAssertEqual(begin.binding, previous.binding, accuracy: 0.0001)
            XCTAssertFalse(trace.contains { $0.phase == "cancel" })
            XCTAssertEqual(trace.filter { $0.phase == "lift" }.count, 1)
            XCTAssertEqual(trace.filter { $0.phase == "end" }.count, 1)
            let lift = try XCTUnwrap(trace.firstIndex { $0.phase == "lift" })
            let changes = trace[..<lift].filter { $0.phase == "change" }
            XCTAssertGreaterThanOrEqual(Set(changes.map(\.requested)).count, 2,
                                        "The session must receive distinct speed values before touch-up")
            let sign = increasing ? 1.0 : -1.0
            var prior = begin
            for sample in changes {
                let finger = try XCTUnwrap(sample.fingerX)
                let previousX = try XCTUnwrap(prior.fingerX)
                XCTAssertGreaterThanOrEqual((finger - previousX) * sign, 0, "Unexpected change in test drag direction")
                XCTAssertGreaterThanOrEqual((sample.thumb - prior.thumb) * sign, 0, "Thumb reversed during the sweep")
                XCTAssertGreaterThanOrEqual((sample.binding - prior.binding) * sign, 0, "Accepted speed reversed during the sweep")
                prior = sample
            }
            let first = try XCTUnwrap(changes.first)
            let last = try XCTUnwrap(changes.last)
            XCTAssertGreaterThan((last.thumb - first.thumb) * (increasing ? 1 : -1), 0)
            for sample in trace where sample.phase == "change" || sample.phase == "lift" {
                XCTAssertEqual(sample.binding, sample.requested, accuracy: 0.0001)
                XCTAssertEqual(sample.thumb, sample.requested, accuracy: 0.51)
            }
            let release = try XCTUnwrap(trace.last)
            XCTAssertEqual(release.phase, "end")
            XCTAssertEqual(release.binding, release.requested, accuracy: 0.0001)
            XCTAssertEqual(displayed, release.binding, accuracy: 0.051)
            let lastInput = try XCTUnwrap(trace.dropLast().last)
            XCTAssertEqual(release.binding, lastInput.requested, accuracy: 0.0001)
            XCTAssertEqual(release.thumb, release.binding, accuracy: 0.0001)
            XCTAssertEqual(slider.value as? String, visible)
            XCTAssertEqual(app.staticTexts["movement.targetSpeed"].label, visible)
            return release
        }
        slider.adjust(toNormalizedSliderPosition: 0.5)
        let setup = try readTrace("speed-slider-initial-position")
        let initial = try XCTUnwrap(setup.last)
        let lifted = try XCTUnwrap(setup.first { $0.phase == "lift" })
        XCTAssertEqual(initial.phase, "end")
        XCTAssertEqual(initial.binding, lifted.binding, accuracy: 0.0001)
        XCTAssertFalse(setup.contains { $0.phase == "cancel" })
        openSlider()
        let forward = try sweep(from: initial, to: 0.99, name: "speed-slider-fast-forward", increasing: true)
        let upper = slider.value as? String
        let reverse = try sweep(from: forward, to: 0.01, name: "speed-slider-fast-reverse", increasing: false)
        XCTAssertEqual(reverse.binding, 1, accuracy: 0.0001)
        XCTAssertEqual(slider.value as? String, "1.0 mph")
        let upperBounds = ["Walk": "6.0", "Run": "15.0", "Cycle": "35.0", "E-bike": "35.0", "Drive": "90.0"]
        let mode = try XCTUnwrap(upperBounds.keys.first { slider.label.hasPrefix($0 + " ") })
        XCTAssertEqual(upper, upperBounds[mode].map { $0 + " mph" })
        XCTAssertEqual(forward.binding, try XCTUnwrap(upperBounds[mode].flatMap(Double.init)), accuracy: 0.0001)
    }

    private struct ConfirmedPlaybackWrite: Decodable {
        let latitude: Double
        let longitude: Double
        let startedAt: TimeInterval
        let confirmedAt: TimeInterval
        let requestedLatencyMillis: Int
        let dispatchAt: TimeInterval?
        let departureWaitedAt: TimeInterval?
        let departureCancelledAt: TimeInterval?

        func distance(to other: Self) -> Double {
            CLLocation(latitude: latitude, longitude: longitude)
                .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
        }
    }

    private func readPlaybackTrace(attachmentName: String? = nil) throws -> [ConfirmedPlaybackWrite] {
        app.buttons["validation.readPlaybackTrace"].tap()
        let trace = app.staticTexts["validation.playbackTrace"].label
        if let attachmentName {
            let attachment = XCTAttachment(string: trace)
            attachment.name = attachmentName
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        return try JSONDecoder().decode([ConfirmedPlaybackWrite].self, from: Data(trace.utf8))
    }

    // Read only after the timing-sensitive action. These fixtures start with
    // either a four-second or 45-second stop, long enough for a full interval.
    private func assertForegroundWait(expectedRefresh: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let sample = app.staticTexts["validation.playbackTrace"].value as? String ?? "missing"
        print("STOP_WAIT_FIRST_INTERVAL " + sample)
        XCTAssertTrue(["foreground/1.0", "foreground/2.0"].contains(sample),
                      "Expected foreground cadence, received \(sample)", file: file, line: line)
        if let expectedRefresh {
            let writer = app.staticTexts["validation.dwellClockTrace"].value as? String
            XCTAssertEqual(writer, expectedRefresh, "Expected the stationary writer at \(expectedRefresh)", file: file, line: line)
        }
    }

    private func observePlayback(for seconds: TimeInterval) {
        let elapsed = expectation(description: "Observe adapter confirmations for \(seconds) seconds")
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { elapsed.fulfill() }
        XCTAssertEqual(XCTWaiter.wait(for: [elapsed], timeout: seconds + 5), .completed)
    }

    private func waitForPlaybackAction(_ title: String) -> XCUIElement {
        let control = app.buttons.matching(NSPredicate(
            format: "identifier == 'session.pause' AND label == %@", title)).firstMatch
        // XCTest can report a null frame for the whole window while it
        // refreshes. Asking for a hit point at that instant raises an error.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let button = try? control.snapshot(), button.isEnabled,
                  !button.frame.isNull, !button.frame.isEmpty, !button.frame.isInfinite else { return false }
            return control.isHittable
        }, object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                       "Expected a visible, enabled \(title) button during the route")
        return control
    }

    // The prepared route uses native MapKit markers. Read their rendered
    // frames in the same window coordinates as the search bar and tray.
    // MapKit can include the same annotation twice in one AX tree. Distinct
    // frames for either label are ambiguous, even if one happens to fit.
    private func previewMarkerFrames() -> (origin: CGRect, destination: CGRect)? {
        guard let snapshot = try? app.snapshot() else { return nil }
        var pending: [any XCUIElementSnapshot] = [snapshot]
        var frames: [String: CGRect] = [:]
        while let node = pending.popLast() {
            pending.append(contentsOf: node.children)
            guard node.elementType == .other, node.identifier != "VKPointFeature",
                  node.label == "Route start" || node.label == "Riverside Park" else { continue }
            let frame = node.frame
            guard !frame.isEmpty, !frame.isInfinite, frame.minX.isFinite, frame.minY.isFinite,
                  frame.maxX.isFinite, frame.maxY.isFinite else { return nil }
            if let prior = frames[node.label], prior != frame { return nil }
            frames[node.label] = frame
        }
        guard let start = frames["Route start"], let end = frames["Riverside Park"] else { return nil }
        return (start, end)
    }

    private func openSimpleDrivePreview(direction: String) -> XCUIElement {
        launch("route-pace-steady", narrow: false, cellular: false, simpleDrive: true,
               previewDirection: direction)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        let name = app.buttons["route.preparedName"]
        XCTAssertTrue(name.isHittable)
        XCTAssertGreaterThanOrEqual(name.frame.height, 44)
        XCTAssertFalse(name.frame.intersects(start.frame))
        let upper = app.buttons["map.whereTo"]
        let tray = app.descendants(matching: .any)["simple.routePreview"].firstMatch
        XCTAssertTrue(upper.isHittable && tray.exists)
        let bounds = app.frame
        // The marker extends above its coordinate and its title below it.
        let top = upper.frame.maxY + 44
        let bottom = tray.frame.minY - 24
        let safe = CGRect(x: bounds.minX + 22, y: top, width: bounds.width - 44, height: bottom - top)
        XCTAssertGreaterThan(bottom, top)
        let markers = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.previewMarkerFrames() != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [markers], timeout: 10), .completed, "Both route markers must appear")
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let pair = self.previewMarkerFrames(),
                  safe.contains(pair.origin), safe.contains(pair.destination) else { return false }
            // Require the entire markers inside the original margins and
            // the original directional span even between their nearest edges.
            print("PREVIEW_FIT direction=\(direction) safe=\(safe) start=\(pair.origin) end=\(pair.destination)")
            switch direction {
            case "north": return pair.origin.minY - pair.destination.maxY > safe.height * 0.5
            case "south": return pair.destination.minY - pair.origin.maxY > safe.height * 0.5
            case "east": return pair.destination.minX - pair.origin.maxX > safe.width * 0.5
            default: return false
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertTrue(start.isHittable && start.isEnabled)
        return start
    }

    func testPreparedRoutesFitAboveTrayAfterReversingAndTurningEast() {
        for direction in ["south", "east"] {
            let start = openSimpleDrivePreview(direction: direction)
            capture("prepared-route-" + direction)
            app.buttons["Discard route preview"].tap()
            XCTAssertTrue(start.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.buttons["session.stop"].exists)
            capture("discarded-preview-" + direction)
            if direction == "south" { app.terminate() }
        }
    }

    func testSimpleUnmappedDriveLetsYouSetSpeedFromTheMap() throws {
        let start = openSimpleDrivePreview(direction: "north")
        captureLayout("road-speed-simple-ready", app.screenshot())
        start.tap()
        let gap = app.staticTexts["route.activeStatus"]
        XCTAssertTrue(gap.waitForExistence(timeout: 10))
        capture("road-speed-03-simple")
        gap.tap()
        XCTAssertFalse(app.navigationBars["Mode & speed"].waitForExistence(timeout: 1))
        app.buttons["route.actions"].tap()
        let movement = app.buttons["Mode & speed"].firstMatch
        XCTAssertTrue(movement.waitForExistence(timeout: 5))
        captureLayout("road-speed-simple-menu", app.screenshot())
        // Resolve the visible menu once. Asking XCTest to scroll this item
        // while the map moves behind it can lose the row's hit point.
        let window = app.frame
        let row = try XCTUnwrap(app.movementMenuRow(in: window), "Expected an enabled, visible Mode & speed row")
        XCTAssertTrue(!row.isEmpty && window.contains(row))
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: row.midX - window.minX, dy: row.midY - window.minY)).tap()
        let speed = app.staticTexts["movement.targetSpeed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 6))
        let before = speed.label
        app.buttons["Increase speed"].tap()
        XCTAssertNotEqual(before, speed.label)
        capture("road-speed-04-adjust")
    }

    func testConfirmedRoutePlaybackTracksSelectedPaceAndResume() throws {
        launch("route-pace-steady", narrow: false, cellular: false)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        capture("90mph-saved-route-before-start")
        start.tap()

        let following = app.staticTexts["route.activeStatus"]
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        // Walking every map feature in app.debugDescription can occupy the
        // simulator for seconds during playback. Keep the screenshots and
        // adapter timestamps without taking full AX dumps in the timed window.
        captureLayout("road-speed-05-advanced", app.screenshot())
        observePlayback(for: 23)
        let moving = try readPlaybackTrace(attachmentName: "90mph-steady-adapter-confirmations")
        let initial = try XCTUnwrap(moving.first)
        let steady = moving.filter { $0.confirmedAt >= initial.confirmedAt + 2 }
        let first = try XCTUnwrap(steady.first)
        let last = try XCTUnwrap(steady.last)
        let elapsed = last.confirmedAt - first.confirmedAt
        let metres = first.distance(to: last)
        let measuredMPH = metres / elapsed / 0.44704
        let latencyLow = steady.filter { $0.requestedLatencyMillis == 20 }.map { $0.confirmedAt - $0.startedAt }
        let latencyHigh = steady.filter { $0.requestedLatencyMillis == 145 }.map { $0.confirmedAt - $0.startedAt }
        // Retain the measured pace even when a later UI interaction fails.
        print("PLAYBACK_CHECK steady_mph=\(measuredMPH) duration=\(elapsed) confirmations=\(steady.count)")
        let queued = steady.compactMap { write in write.dispatchAt.map { write.startedAt - $0 } }
        let confirmed = steady.compactMap { write in write.dispatchAt.map { write.confirmedAt - $0 } }
        print("PLAYBACK_CHECK traced=\(queued.count) maxBeforeWrite=\(queued.max() ?? -1) maxThroughAck=\(confirmed.max() ?? -1) overHalfSecond=\(confirmed.filter { $0 > 0.5 }.count)")
        XCTAssertGreaterThan(queued.count, 10, "Missing dispatch times on accepted route points")
        XCTAssertTrue(queued.allSatisfy { $0 >= 0 })
        let pause = waitForPlaybackAction("Pause")
        XCTAssertTrue(following.exists, "The route must still be moving when Pause is tapped")
        pause.tap()
        let resume = waitForPlaybackAction("Resume")
        let paused = try readPlaybackTrace()
        let pauseObservedAt = ProcessInfo.processInfo.systemUptime
        observePlayback(for: 4)
        let held = try readPlaybackTrace(attachmentName: "90mph-paused-adapter-confirmations")
        let observedPause = ProcessInfo.processInfo.systemUptime - pauseObservedAt
        captureLayout("90mph-route-paused", app.screenshot())
        resume.tap()
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        observePlayback(for: 3)
        let resumed = try readPlaybackTrace(attachmentName: "90mph-resumed-adapter-confirmations")
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))

        let pausedPoint = try XCTUnwrap(paused.last)
        let heldPoint = try XCTUnwrap(held.last)
        let pauseMovement = held.dropFirst(paused.count).map { pausedPoint.distance(to: $0) }.max() ?? 0
        let firstResumed = try XCTUnwrap(resumed.dropFirst(held.count).first { heldPoint.distance(to: $0) > 0.01 })
        let resumeStep = heldPoint.distance(to: firstResumed)
        // Retain aggregate timing even when the runner cannot upload its bundle.
        let longestWrite = steady.map { $0.confirmedAt - $0.startedAt }.max() ?? 0
        let gaps = zip(steady, steady.dropFirst()).map { earlier, later in later.confirmedAt - earlier.confirmedAt }
        print("PLAYBACK_CHECK mph=\(measuredMPH) writes=\(steady.count) longestWrite=\(longestWrite) maxGap=\(gaps.max() ?? 0) pausedMetres=\(pauseMovement) resumeMetres=\(resumeStep)")
        let report = XCTAttachment(string: """
            Pace from adapter-confirmed coordinates and monotonic timestamps: \(measuredMPH) mph
            Distance: \(metres) m. Steady observation time: \(elapsed) s. Confirmed writes: \(steady.count).
            Mean latency at 20 ms request: \(latencyLow.reduce(0, +) / Double(latencyLow.count)) s.
            Mean latency at 145 ms request: \(latencyHigh.reduce(0, +) / Double(latencyHigh.count)) s.
            Largest movement over \(observedPause) seconds of settled pause: \(pauseMovement) m.
            First movement after resume: \(resumeStep) m.
            """)
        report.name = "90mph-independent-playback-measurement"
        report.lifetime = .keepAlways
        add(report)
        XCTAssertGreaterThanOrEqual(elapsed, 18)
        XCTAssertGreaterThan(latencyLow.count, 10)
        XCTAssertGreaterThan(latencyHigh.count, 10)
        XCTAssertEqual(measuredMPH, 90, accuracy: 6)
        XCTAssertEqual(pauseMovement, 0, accuracy: 0.01)
        XCTAssertLessThanOrEqual(resumeStep, 90 * 0.44704 * 0.85)
    }

    func testClosedRouteReturnExplainsArrivalAndRepeatWaitsForStart() throws {
        launch("route-pace-loop", narrow: false, cellular: false)
        openLibrary()
        let loop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Museum loop")).firstMatch
        XCTAssertTrue(loop.waitForExistence(timeout: 10))
        loop.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 8))
        routeControl(app.buttons["At destination, Stay here"]).tap()
        app.buttons["Plan a return trip"].tap()
        XCTAssertTrue(app.buttons["At destination, Plan a return trip"].waitForExistence(timeout: 6))
        captureLayout("loop-01-return-requested", app.screenshot())
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        let beforeStart = ProcessInfo.processInfo.systemUptime
        start.tap()
        let arrived = app.staticTexts["Arrived"]
        XCTAssertTrue(arrived.waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["session.pause"].exists)
        let preview = app.buttons["Preview return trip"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let hint = app.staticTexts["route.arrivalHint"]
        XCTAssertEqual(hint.label, "Your iPhone may still use this location. Tap Stop to clear it.")
        XCTAssertTrue(hint.isHittable && app.buttons["session.stop"].isHittable)
        captureLayout("loop-02-arrived", app.screenshot())
        preview.tap()
        let alreadyHome = app.staticTexts["You're already at the start of this route. Choose Stay here or Repeat instead."]
        XCTAssertTrue(alreadyHome.waitForExistence(timeout: 5))
        XCTAssertTrue(arrived.exists)
        XCTAssertFalse(start.exists)
        XCTAssertTrue(alreadyHome.isHittable && app.buttons["session.stop"].isHittable)
        XCTAssertLessThanOrEqual(alreadyHome.frame.maxY, app.buttons["session.stop"].frame.minY)
        captureLayout("loop-03-already-at-start", app.screenshot())
        let outbound = try readPlaybackTrace(attachmentName: "loop-outbound")
        let first = try XCTUnwrap(outbound.first)
        XCTAssertGreaterThanOrEqual(first.startedAt, beforeStart)
        XCTAssertEqual(first.latitude, 40.7700, accuracy: 0.000001)
        XCTAssertEqual(first.longitude, -73.981, accuracy: 0.000001)
        XCTAssertTrue(outbound.contains { first.distance(to: $0) > 40 })
        XCTAssertLessThan(first.distance(to: try XCTUnwrap(outbound.last)), 0.1)

        let next = app.buttons["route.arrivalNext"]
        XCTAssertTrue(next.isHittable)
        next.tap()
        app.buttons["Repeat this route"].tap()
        let repeatPreview = app.buttons["Preview repeat trip"]
        XCTAssertTrue(repeatPreview.waitForExistence(timeout: 5))
        XCTAssertTrue(alreadyHome.waitForNonExistence(timeout: 5))
        XCTAssertFalse(preview.exists)
        XCTAssertFalse(start.exists)
        captureLayout("loop-04-repeat-selected", app.screenshot())
        repeatPreview.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.isEnabled && start.isHittable)
        XCTAssertTrue(app.staticTexts["Repeats this route once from here."].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        captureLayout("loop-05-repeat-preview", app.screenshot())
        let discard = app.buttons["Discard route preview"]
        XCTAssertTrue(discard.isHittable)
        discard.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["session.stop"].waitForExistence(timeout: 6))
        captureLayout("loop-06-still-holding", app.screenshot())
        let held = try readPlaybackTrace(attachmentName: "loop-after-discard")
        XCTAssertGreaterThanOrEqual(held.count, outbound.count)
        XCTAssertTrue(held.dropFirst(outbound.count).allSatisfy { first.distance(to: $0) < 0.1 },
                      "Previewing or dismissing a repeat must leave the phone at the start")
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    func testNextRouteStartsOnArrivalAndMovesBackToOrigin() throws {
        try checkReturnToStart(delayed: false)
    }

    func testNextRouteWaitsFifteenSecondsBeforeMovingBack() throws {
        try checkReturnToStart(delayed: true)
    }

    private enum ReturnDeparture: String {
        case manual = "Manually", onArrival = "On arrival", delayed = "After a delay"
    }

    private func startOutbound(name: String, departureChoice: ReturnDeparture, repeatAtDestination: Bool = false, holdRefresh: Bool = false) -> TimeInterval {
        let delayed = departureChoice == .delayed
        launch(holdRefresh ? "route-pace-next-overlap" : "route-pace-next", narrow: false, cellular: false)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        let next = routeControl(app.buttons["route.next"])
        XCTAssertEqual(next.value as? String, "None")
        next.tap()
        let editor = app.navigationBars["Next route"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let save = editor.buttons["Save"]
        XCTAssertTrue(save.exists)
        XCTAssertFalse(save.isEnabled)
        app.buttons["Return to start"].tap()
        let use = app.buttons["Use this route"]
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        XCTAssertTrue(use.isEnabled)
        let returnPlanner = app.navigationBars["Plan next route"]
        XCTAssertTrue(returnPlanner.waitForExistence(timeout: 5))
        let pace = routeControl(app.buttons["Movement to Museum Mile"])
        XCTAssertTrue(pace.isHittable)
        XCTAssertEqual(pace.value as? String, "Run · 6.0 mph")
        let arrivalMenu = app.buttons["nextRoute.arrival"]
        if repeatAtDestination {
            let arrival = routeControl(arrivalMenu)
            XCTAssertEqual(arrival.label, "At destination, Stay here")
            XCTAssertGreaterThanOrEqual(arrival.frame.height, 44)
            XCTAssertGreaterThanOrEqual(arrival.frame.minY, app.buttons["Destination, Museum Mile"].frame.maxY)
            arrival.tap()
            let repeatTrip = app.buttons["Repeat this route"]
            XCTAssertTrue(repeatTrip.waitForExistence(timeout: 5))
            captureLayout("\(name)-01a-arrival-choices", app.screenshot())
            repeatTrip.tap()
            // Sample immediately. A stalled accessibility query can return the
            // right label too late, even on the first read.
            let expected = "At destination, Repeat this route"
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            let label = routeControlReadback(timeout: 5, read: { arrivalMenu.label }, until: { $0 == expected })
            XCTAssertLessThanOrEqual(ProcessInfo.processInfo.systemUptime, deadline,
                                     "Arrival menu missed five seconds. Last label was \(label)")
            XCTAssertEqual(label, expected)
        }
        captureLayout("\(name)-01-return-plan", app.screenshot())
        use.tap()
        XCTAssertTrue(use.waitForNonExistence(timeout: 5))
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)
        app.buttons["nextRoute.start"].tap()
        app.buttons[departureChoice.rawValue].tap()
        if delayed {
            XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
            let preset = app.buttons["Wait 15 sec"]
            if !preset.isHittable { app.swipeUp() }
            XCTAssertTrue(preset.isHittable)
            preset.tap()
            XCTAssertTrue(preset.isSelected)
            XCTAssertTrue(app.staticTexts["Wait: 15 sec"].exists)
        } else {
            XCTAssertFalse(app.pickerWheels.firstMatch.exists)
        }
        captureLayout("\(name)-02-departure", app.screenshot())
        save.tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 5))
        let departure = delayed ? "After 15 sec" : departureChoice.rawValue
        XCTAssertEqual(routeControl(next).value as? String, "Museum Mile · \(departure)")
        captureLayout("\(name)-03-saved", app.screenshot())
        if repeatAtDestination || (departureChoice == .manual && !holdRefresh) {
            next.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            let edit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Edit next route")).firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            edit.tap()
            XCTAssertTrue(use.waitForExistence(timeout: 5))
            if repeatAtDestination {
                XCTAssertTrue(routeControl(arrivalMenu).isHittable)
                XCTAssertEqual(arrivalMenu.label, "At destination, Repeat this route")
                captureLayout("\(name)-03a-reopened-arrival", app.screenshot())
                returnPlanner.buttons["Cancel"].tap()
            } else {
                XCTAssertEqual(routeControl(pace).value as? String, "Run · 6.0 mph")
                XCTAssertTrue(routeControl(app.buttons["Save route"]).isEnabled)
                captureLayout("\(name)-03a-reopened-unsaved", app.screenshot())
                use.tap()
            }
            XCTAssertTrue(use.waitForNonExistence(timeout: 5))
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            editor.buttons[repeatAtDestination ? "Cancel" : "Save"].tap()
            XCTAssertTrue(planner.waitForExistence(timeout: 5))
            XCTAssertEqual(routeControl(next).value as? String, "Museum Mile · \(departure)")
        }
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        let nextPreview = app.staticTexts["route.nextPreview"]
        XCTAssertTrue(nextPreview.isHittable && start.isHittable && start.isEnabled)
        XCTAssertEqual(nextPreview.label, "Next: Museum Mile · \(departure)")
        captureLayout("\(name)-03b-before-start", app.screenshot())
        let beforeStart = ProcessInfo.processInfo.systemUptime
        start.tap()

        let destination = app.staticTexts["route.destinationName"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        XCTAssertEqual(destination.label, "Riverside Park")
        captureLayout("\(name)-04-outbound", app.screenshot())
        return beforeStart
    }

    private func checkReturnToStart(delayed: Bool) throws {
        let name = delayed ? "chain-delayed" : "chain-immediate"
        let beforeStart = startOutbound(name: name, departureChoice: delayed ? .delayed : .onArrival, repeatAtDestination: delayed)
        let destination = app.staticTexts["route.destinationName"]
        if delayed {
            XCTAssertTrue(app.staticTexts["Starts in"].waitForExistence(timeout: 20))
            XCTAssertEqual(destination.label, "Riverside Park")
            XCTAssertTrue(app.buttons["Cancel next route"].exists)
            XCTAssertFalse(app.buttons["Start next route"].exists)
            captureLayout("\(name)-05-countdown", app.screenshot())
        }
        let returning = app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "route.destinationName", "Museum Mile")).firstMatch
        XCTAssertTrue(returning.waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["Cancel next route"].exists)
        XCTAssertFalse(app.staticTexts["Starts in"].exists)
        captureLayout("\(name)-06-returning", app.screenshot())
        XCTAssertTrue(app.staticTexts["Arrived"].waitForExistence(timeout: 60))
        XCTAssertEqual(destination.label, "Museum Mile")
        captureLayout("\(name)-07-arrived", app.screenshot())
        let writes = try readPlaybackTrace(attachmentName: "\(name)-adapter-confirmations")
        assertForegroundWait()
        let origin = try XCTUnwrap(writes.first)
        XCTAssertGreaterThanOrEqual(origin.startedAt, beforeStart, "Preview must never dispatch a location")
        XCTAssertEqual(origin.latitude, 40.7700, accuracy: 0.000001)
        XCTAssertEqual(origin.longitude, -73.981, accuracy: 0.000001)
        let stop = try XCTUnwrap(writes.firstIndex {
            abs($0.latitude - 40.7705) < 0.000001 && abs($0.longitude + 73.981) < 0.000001
        })
        let exit = try XCTUnwrap(writes.dropFirst(stop + 1).first { writes[stop].distance(to: $0) > 0.01 })
        XCTAssertGreaterThanOrEqual(exit.startedAt - writes[stop].confirmedAt, 4)

        // Time the two waits separately from confirmed positions. Stationary
        // heartbeats and the return's initial write may repeat the endpoint.
        let arrival = try XCTUnwrap(writes.indices.dropFirst(stop + 1).first {
            abs(writes[$0].latitude - 40.7705) < 0.000001 && abs(writes[$0].longitude + 73.9802) < 0.000001
        })
        let turn = writes[arrival]
        let moving = try XCTUnwrap(writes.indices.dropFirst(arrival + 1).first {
            turn.distance(to: writes[$0]) > 0.01
        })
        let seconds = writes[moving].startedAt - turn.confirmedAt
        let expected: TimeInterval = delayed ? 15 : 0
        let lastAtOrigin = writes[moving - 1]
        print("ROUTE_CHAIN_ORIGIN \(name) stationaryUpdates=\(moving - arrival - 1) " +
              "lastStart=\(lastAtOrigin.startedAt - turn.confirmedAt) lastReceipt=\(lastAtOrigin.confirmedAt - turn.confirmedAt)")
        print("ROUTE_CHAIN \(name) planned=\(expected) firstMovement=\(seconds) returnWrites=\(writes.count - moving)")
        XCTAssertGreaterThanOrEqual(seconds, expected, "Movement started before the selected delay expired")
        XCTAssertLessThan(seconds, expected + 5, "The next route should move promptly after its deadline")
        XCTAssertGreaterThan(writes.count - moving, 10, "The return must follow its own Run pace")
        let returned = try XCTUnwrap(writes.last)
        XCTAssertLessThan(origin.distance(to: returned), 0.1)
        let returnPace = writes[moving].distance(to: returned) / (returned.startedAt - writes[moving].startedAt)
        // The independent planner shows the usual Run target verified above.
        // TravelMode.baseSpeed is a routing estimate, not this trip's speed.
        let plannedMetresPerSecond = 6.0 * 0.44704
        XCTAssertEqual(returnPace, plannedMetresPerSecond, accuracy: 0.2,
                       "The return must match the Run speed shown before departure")
        print("ROUTE_CHAIN \(name) stopWait=\(exit.startedAt - writes[stop].confirmedAt) measuredMPS=\(returnPace)")
        for (previous, current) in zip(writes, writes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(previous.confirmedAt, previous.startedAt)
            XCTAssertGreaterThanOrEqual(current.startedAt, previous.confirmedAt)
        }
        XCTAssertGreaterThanOrEqual(returned.confirmedAt, returned.startedAt)
        for (from, to) in zip(writes[(moving - 1)...], writes[moving...]) {
            XCTAssertLessThanOrEqual(origin.distance(to: to), origin.distance(to: from) + 0.01)
            // Playback caps elapsed time at 1.5 s. Neither wait can turn
            // into a jump, even on the very first step of the return.
            let interval = min(1.5, to.startedAt - from.startedAt)
            XCTAssertLessThanOrEqual(from.distance(to: to), plannedMetresPerSecond * interval + 1)
        }
        // Inspect the final arrival only after saving and checking both trips.
        // Do not touch a movement control or change the held location.
        app.buttons["route.actions"].tap()
        XCTAssertTrue(app.buttons["Route details"].waitForExistence(timeout: 5))
        captureLayout("\(name)-08-arrived-menu", app.screenshot())
        let movement = app.buttons["Mode & speed"]
        if movement.exists && movement.isEnabled {
            movement.tap()
            let sheet = app.navigationBars["Mode & speed"]
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            captureLayout("\(name)-09-arrived-speed", app.screenshot())
            sheet.buttons["Done"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
            XCTAssertTrue(app.buttons["Route details"].waitForNonExistence(timeout: 5))
        }
        if delayed {
            let preview = app.buttons["Preview repeat trip"]
            XCTAssertTrue(preview.waitForExistence(timeout: 5))
            XCTAssertTrue(preview.isEnabled)
            XCTAssertFalse(app.buttons["Start next route"].exists)
            XCTAssertFalse(app.buttons["Start route"].exists)
            XCTAssertFalse(app.buttons["session.pause"].exists)
            captureLayout("\(name)-10-repeat-preview-offered", app.screenshot())
            let held = try readPlaybackTrace(attachmentName: "\(name)-after-second-arrival")
            XCTAssertGreaterThanOrEqual(held.count, writes.count)
            XCTAssertTrue(held.dropFirst(writes.count).allSatisfy { returned.distance(to: $0) < 0.01 },
                          "The arrival choice may offer a preview but must never start another trip")
        }
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    private func checkHeldAtRiverside(_ writes: [ConfirmedPlaybackWrite], after start: TimeInterval) throws -> ConfirmedPlaybackWrite {
        let origin = try XCTUnwrap(writes.first)
        XCTAssertGreaterThanOrEqual(origin.startedAt, start, "Preview must never dispatch a location")
        XCTAssertEqual(origin.latitude, 40.7700, accuracy: 0.000001)
        XCTAssertEqual(origin.longitude, -73.981, accuracy: 0.000001)
        let arrival = try XCTUnwrap(writes.firstIndex {
            abs($0.latitude - 40.7705) < 0.00000001 && abs($0.longitude + 73.9802) < 0.00000001
        })
        let turn = writes[arrival]
        XCTAssertTrue(writes[arrival...].allSatisfy { turn.distance(to: $0) < 0.01 },
                      "A queued trip must not move the held location without permission")
        return turn
    }

    func testNextRouteManualStartHoldsUntilExplicitDeparture() throws {
        try checkManualDeparture(holdRefresh: false)
    }

    // The arrival heartbeat has only seven seconds of evidence left.
    // Arm after setup and keep slow trace/screenshot work outside that window.
    private func armDeparture(cancel: Bool) {
        let event = cancel ? "com.n3mostudio.elsepin.validation.arm-cancel" : "com.n3mostudio.elsepin.validation.arm-departure"
        let name = CFNotificationName(rawValue: event as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }

    func testManualDepartureDuringHeldRefresh() throws {
        try checkManualDeparture(holdRefresh: true)
    }

    private func checkManualDeparture(holdRefresh: Bool) throws {
        let name = holdRefresh ? "chain-manual-refresh" : "chain-manual"
        let beforeStart = startOutbound(name: name, departureChoice: .manual, holdRefresh: holdRefresh)
        let start = app.buttons["Start next route"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Arrived"].exists)
        XCTAssertEqual(app.staticTexts["route.destinationName"].label, "Riverside Park")
        XCTAssertTrue(app.buttons["Cancel next route"].isHittable)
        XCTAssertFalse(app.staticTexts["Starts in"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        captureLayout("\(name)-05-waiting", app.screenshot())
        observePlayback(for: 4)
        let held = try readPlaybackTrace(attachmentName: "\(name)-before-explicit-start")
        let turn = try checkHeldAtRiverside(held, after: beforeStart)
        let origin = try XCTUnwrap(held.first)
        XCTAssertTrue(start.isEnabled && start.isHittable)
        let release = app.buttons["validation.releaseRouteSeekWrite"]
        if holdRefresh {
            armDeparture(cancel: false)
            XCTAssertTrue(release.waitForExistence(timeout: 15))
        }
        let tappedAt = ProcessInfo.processInfo.systemUptime
        start.tap()
        let returning = app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "route.destinationName", "Museum Mile")).firstMatch
        XCTAssertTrue(returning.waitForExistence(timeout: 10))
        XCTAssertFalse(start.exists)
        XCTAssertFalse(app.buttons["Cancel next route"].exists)
        XCTAssertFalse(app.staticTexts["Arrived"].exists)
        XCTAssertTrue(waitForPlaybackAction("Pause").isHittable)
        captureLayout("\(name)-06-returning", app.screenshot())
        observePlayback(for: 3)
        let writes = try readPlaybackTrace(attachmentName: "\(name)-after-explicit-start")
        assertForegroundWait()
        let moving = writes.dropFirst(held.count).filter { turn.distance(to: $0) > 0.01 }
        let first = try XCTUnwrap(moving.first)
        let last = try XCTUnwrap(moving.last)
        if holdRefresh {
            let refresh = try XCTUnwrap(writes.first { $0.startedAt < tappedAt && $0.confirmedAt > tappedAt })
            let waited = try XCTUnwrap(refresh.departureWaitedAt)
            XCTAssertGreaterThanOrEqual(waited, tappedAt)
            XCTAssertLessThan(waited, refresh.confirmedAt)
            XCTAssertNil(refresh.departureCancelledAt)
            XCTAssertLessThan(refresh.distance(to: turn), 0.01)
            XCTAssertGreaterThanOrEqual(first.startedAt, refresh.confirmedAt)
            // The return first confirms the same origin. Time that write from
            // the actual departure handler, excluding XCTest's tap latency.
            let restart = try XCTUnwrap(writes.last {
                $0.startedAt >= refresh.confirmedAt && $0.confirmedAt <= first.startedAt
            })
            XCTAssertLessThan(restart.distance(to: turn), 0.01)
            XCTAssertLessThan(restart.confirmedAt - waited, 30, "Late confirmation of the return origin")
        }
        XCTAssertGreaterThanOrEqual(tappedAt - turn.confirmedAt, 4)
        XCTAssertGreaterThanOrEqual(first.startedAt, tappedAt, "Return movement preceded Start next route")
        XCTAssertGreaterThan(moving.count, 3, "The return should progress through confirmed points")
        XCTAssertLessThan(origin.distance(to: last), origin.distance(to: turn) - 3)
        print("ROUTE_CHAIN \(name) held=\(tappedAt - turn.confirmedAt) departure=\(first.startedAt - tappedAt) returnWrites=\(moving.count)")
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    func testCancelPendingManualDepartureDuringHeldRefresh() throws {
        let name = "chain-cancel-during-refresh"
        let beforeStart = startOutbound(name: name, departureChoice: .manual, holdRefresh: true)
        let start = app.buttons["Start next route"]
        let cancel = app.buttons["Cancel next route"]
        let release = app.buttons["validation.releaseRouteSeekWrite"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        XCTAssertTrue(start.isEnabled && start.isHittable)
        XCTAssertTrue(cancel.isEnabled && cancel.isHittable)
        // Resolve both buttons before intercepting a refresh. Scanning the
        // entire map for each control can cost more than the 17 s lifetime.
        let window = app.frame, startRow = start.frame, cancelRow = cancel.frame
        XCTAssertTrue(window.contains(startRow) && window.contains(cancelRow))
        XCTAssertFalse(startRow.isEmpty || cancelRow.isEmpty || startRow.intersects(cancelRow))
        let held = XCTDarwinNotificationExpectation(
            notificationName: "com.n3mostudio.elsepin.validation.departure-held")
        let armedAt = ProcessInfo.processInfo.systemUptime
        armDeparture(cancel: true)
        XCTAssertEqual(XCTWaiter.wait(for: [held], timeout: 18), .completed)
        let appeared = ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(release.exists && release.isHittable)
        XCTAssertLessThanOrEqual(ProcessInfo.processInfo.systemUptime - armedAt, 18)
        let requested = ProcessInfo.processInfo.systemUptime
        tapCenter(of: startRow, in: window)
        let beforeCancel = ProcessInfo.processInfo.systemUptime
        tapCenter(of: cancelRow, in: window)
        let afterCancel = ProcessInfo.processInfo.systemUptime
        print("HELD_CANCEL check_s=\(requested - appeared) taps_s=\(afterCancel - requested)")
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(start.exists)
        captureLayout("\(name)-05-cancelled", app.screenshot())
        observePlayback(for: 17)
        let writes = try readPlaybackTrace(attachmentName: "\(name)-after-next-refresh")
        assertForegroundWait()
        let turn = try checkHeldAtRiverside(writes, after: beforeStart)
        // Timestamp the actual Cancel handler. XCTest can return from tap()
        // seconds after the control has already cancelled the departure.
        let cancelled = try XCTUnwrap(writes.compactMap { $0.departureCancelledAt }.first)
        XCTAssertGreaterThanOrEqual(cancelled, beforeCancel)
        XCTAssertLessThanOrEqual(cancelled, afterCancel)
        let delayed = try XCTUnwrap(writes.first { $0.startedAt < requested && $0.confirmedAt > cancelled })
        let waited = try XCTUnwrap(delayed.departureWaitedAt)
        XCTAssertGreaterThanOrEqual(waited, requested)
        XCTAssertLessThan(waited, cancelled)
        XCTAssertEqual(delayed.departureCancelledAt, cancelled)
        XCTAssertLessThan(delayed.distance(to: turn), 0.01)
        XCTAssertTrue(writes.contains { $0.startedAt > delayed.confirmedAt }, "Require a later accepted refresh")
        XCTAssertTrue(app.staticTexts["Arrived"].exists)
        XCTAssertEqual(app.staticTexts["route.destinationName"].label, "Riverside Park")
        XCTAssertFalse(start.exists || cancel.exists || app.buttons["session.pause"].exists)
        XCTAssertTrue(app.buttons["session.stop"].isHittable)
        captureLayout("\(name)-06-still-held", app.screenshot())
        let stopRequested = ProcessInfo.processInfo.systemUptime
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
        let stages = try XCTUnwrap(app.buttons["validation.readPlaybackTrace"].value as? String)
        print("ARRIVAL_STOP duration_s=\(ProcessInfo.processInfo.systemUptime - stopRequested) stages=\(stages)")
        XCTAssertTrue(stages.contains("/tap visible=true active=true pending=false target=true/requested/presented"))
        XCTAssertEqual(stages.components(separatedBy: "/requested").count, 2, "Exactly one Stop request")
        XCTAssertFalse(stages.contains("/invalidated"))
    }

    func testCancelNextRouteDuringCountdownHoldsPastDeadline() throws {
        let name = "chain-cancel"
        let beforeStart = startOutbound(name: name, departureChoice: .delayed)
        let countdown = app.staticTexts["Starts in"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 20))
        let observedAt = ProcessInfo.processInfo.systemUptime
        let cancel = app.buttons["Cancel next route"]
        XCTAssertTrue(cancel.isHittable)
        XCTAssertFalse(app.buttons["Start next route"].exists)
        captureLayout("\(name)-05-countdown", app.screenshot())
        // The adapter retains every confirmation on the same monotonic clock.
        // Keep trace collection out of the 15-second window for the real tap.
        let beforeCancel = ProcessInfo.processInfo.systemUptime
        cancel.tap()
        XCTAssertTrue(countdown.waitForNonExistence(timeout: 5))
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        let dismissedAt = ProcessInfo.processInfo.systemUptime
        let trace = try readPlaybackTrace(attachmentName: "\(name)-through-cancel")
        let held = Array(trace.prefix { $0.confirmedAt <= beforeCancel })
        let turn = try checkHeldAtRiverside(held, after: beforeStart)
        XCTAssertLessThan(dismissedAt - turn.confirmedAt, 15,
                          "Cancel must take effect before the countdown could expire")
        captureLayout("\(name)-06-cancelled", app.screenshot())

        // Countdown observation is later than the real start. Wait a full
        // refresh interval beyond this upper bound to require fresh evidence.
        let latestDeadline = observedAt + 15
        observePlayback(for: max(0, latestDeadline + 17 - ProcessInfo.processInfo.systemUptime))
        let writes = try readPlaybackTrace(attachmentName: "\(name)-past-deadline")
        assertForegroundWait()
        let stillHeld = try checkHeldAtRiverside(writes, after: beforeStart)
        XCTAssertEqual(stillHeld.confirmedAt, turn.confirmedAt)
        let refreshed = try XCTUnwrap(writes.last)
        XCTAssertGreaterThan(refreshed.startedAt, latestDeadline, "Missing confirmation after the cancelled departure")
        XCTAssertTrue(app.staticTexts["Arrived"].exists)
        XCTAssertEqual(app.staticTexts["route.destinationName"].label, "Riverside Park")
        XCTAssertFalse(countdown.exists)
        XCTAssertFalse(cancel.exists)
        XCTAssertFalse(app.buttons["Start next route"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        XCTAssertTrue(app.buttons["session.stop"].isHittable)
        captureLayout("\(name)-07-held-past-deadline", app.screenshot())
        print("ROUTE_CHAIN \(name) held=\(refreshed.confirmedAt - turn.confirmedAt) confirmedPastDeadline=\(refreshed.startedAt - latestDeadline)")
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    private struct DwellDeparture: Decodable {
        let clockResetAt: TimeInterval
        let dispatchAt: TimeInterval
        let fromMetres: Double
        let targetMetres: Double
    }

    func testRouteRestartsMovementClockAfterTimedStop() throws {
        launch("route-pace-dwell", narrow: false, cellular: false)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()

        let waiting = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
            "left · Test four-second stop")).firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 10))
        let arrivalDeadline = ProcessInfo.processInfo.systemUptime + 12
        // Leave the normal four-second stop and the next movement ticks
        // undisturbed by accessibility polling. Keep the same arrival deadline.
        observePlayback(for: 5)
        let arrivalBudget = arrivalDeadline - ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(arrivalBudget > 0 && app.staticTexts["Arrived"].waitForExistence(timeout: arrivalBudget),
                      "The route did not visibly arrive within 12 seconds of the timed-stop state")
        let writes = try readPlaybackTrace(attachmentName: "90mph-timed-stop-and-turn-adapter-confirmations")
        assertForegroundWait(expectedRefresh: "timed,arrived")
        let arrivalIndex = try XCTUnwrap(writes.firstIndex {
            abs($0.latitude - 40.7705) < 0.000001 && abs($0.longitude + 73.981) < 0.000001
        })
        let arrival = writes[arrivalIndex]
        let departureIndex = try XCTUnwrap(writes.indices.dropFirst(arrivalIndex + 1).first { arrival.distance(to: writes[$0]) > 0.01 })
        let departure = writes[departureIndex]
        let clockTrace = app.staticTexts["validation.dwellClockTrace"].label
        let evidence = XCTAttachment(string: clockTrace)
        evidence.name = "90mph-dwell-clock-reset-and-dispatch"
        evidence.lifetime = .keepAlways
        add(evidence)
        let clock = try JSONDecoder().decode(DwellDeparture.self, from: Data(clockTrace.utf8))

        let completed = try XCTUnwrap(writes.last)
        let elapsedSinceReset = clock.dispatchAt - clock.clockResetAt
        let speed = 90 * 0.44704
        // The real clock integrates normal scheduler latency. A long stall
        // allows one nominal tick, and the final step is bounded by the route.
        let budget = speed * (elapsedSinceReset > 1.5 ? 0.5 : elapsedSinceReset)
        let expectedDistance = min(arrival.distance(to: completed), budget)
        XCTAssertGreaterThanOrEqual(clock.clockResetAt - arrival.confirmedAt, 3.95)
        XCTAssertGreaterThanOrEqual(elapsedSinceReset, 0.49)
        XCTAssertLessThanOrEqual(clock.dispatchAt, departure.startedAt)
        XCTAssertGreaterThanOrEqual(departure.startedAt - arrival.confirmedAt, 4.45)
        XCTAssertTrue(writes[(arrivalIndex + 1)..<departureIndex].allSatisfy { arrival.distance(to: $0) <= 0.01 })
        XCTAssertEqual(clock.targetMetres - clock.fromMetres, expectedDistance, accuracy: 1)
        XCTAssertEqual(arrival.distance(to: departure), expectedDistance, accuracy: 1)
        for write in writes.dropFirst(arrivalIndex + 1) {
            XCTAssertEqual(write.latitude, 40.7705, accuracy: 0.000001)
            XCTAssertLessThanOrEqual(write.longitude, -73.9802 + 0.000001)
        }
        XCTAssertEqual(completed.longitude, -73.9802, accuracy: 0.000001)
        // The 67 m exit leg needs several 20 m ticks. Bound each actual
        // dispatch by its own elapsed time, including the last partial tick.
        let exit = writes.dropFirst(departureIndex)
        for (from, to) in zip(exit, exit.dropFirst()) {
            let elapsed = to.startedAt - from.startedAt
            XCTAssertGreaterThan(elapsed, 0)
            XCTAssertGreaterThanOrEqual(to.longitude, from.longitude)
            XCTAssertLessThanOrEqual(from.distance(to: to), speed * elapsed + 1.0)
        }
        XCTAssertEqual(arrival.distance(to: departure) + departure.distance(to: completed),
                       arrival.distance(to: completed), accuracy: 0.1)
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
        openTripHistory()
        let clear = app.buttons["Clear trip history"]
        XCTAssertTrue(clear.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["tripHistory.empty"].firstMatch.exists)
        capture("history-completed-with-stop")
        clear.tap()
        let confirm = app.alerts["Delete trip summary?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.buttons["Delete"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["tripHistory.empty"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(clear.exists)
        app.navigationBars["Trip history"].buttons.firstMatch.tap()
        openLibrary()
        XCTAssertTrue(trip.waitForExistence(timeout: 8), "Deleting a summary must preserve the saved route.")
    }

    func testDriveSpeedChangesRollThroughZeroWaitAndRestartAfterTimedStop() throws {
        // Wake on the transition so repeated AX snapshots cannot stall the
        // drive. Require the visible status within the same total deadline.
        func sawStatus(_ phase: String, after event: XCTDarwinNotificationExpectation, timeout: TimeInterval,
                       matching predicate: NSPredicate) -> Bool {
            let start = ProcessInfo.processInfo.systemUptime
            let deadline = start + timeout
            let wake = XCTWaiter.wait(for: [event], timeout: timeout)
            let received = ProcessInfo.processInfo.systemUptime
            var visible = false
            defer {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                print("DRIVE_STATUS \(phase) wake=\(wake) after=\(received - start) visible=\(visible) total=\(elapsed)")
            }
            guard wake == .completed, received < deadline else { return false }
            let status = app.staticTexts.matching(predicate).firstMatch
            if !status.exists {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining > 0, status.waitForExistence(timeout: remaining) else { return false }
            }
            visible = true
            return ProcessInfo.processInfo.systemUptime <= deadline
        }
        let waiting = XCTDarwinNotificationExpectation(
            notificationName: "com.n3mostudio.elsepin.validation.speed-waiting")
        let arrivalNotice = XCTDarwinNotificationExpectation(
            notificationName: "com.n3mostudio.elsepin.validation.speed-arrived")
        startSavedDrive("route-pace-speed-changes")
        XCTAssertTrue(app.staticTexts["route.activeStatus"].waitForExistence(timeout: 10))
        captureLayout("speed-changes-01-driving", app.screenshot())

        // Keep AX traversal out of the three pass-through windows. Arrival at
        // the timed stop is about 50 seconds into this straight drive.
        observePlayback(for: 40)
        let sawWait = sawStatus("waiting", after: waiting, timeout: 28, matching: NSPredicate(
            format: "identifier == 'route.activeStatus' AND label CONTAINS %@", "left · Test four-second stop"))
        captureLayout("speed-changes-02-timed-stop", app.screenshot())
        let arrived = sawStatus("arrival", after: arrivalNotice, timeout: 36, matching: NSPredicate(
            format: "identifier == 'route.activeStatus' AND label == 'Arrived'"))
        captureLayout("speed-changes-03-arrival", app.screenshot())
        let writes = try readPlaybackTrace(attachmentName: "speed-changes-adapter-confirmations")
        let trace = app.staticTexts["validation.dwellClockTrace"].label
        let evidence = XCTAttachment(string: trace)
        evidence.name = "speed-changes-dwell-clock"
        evidence.lifetime = .keepAlways
        add(evidence)
        XCTAssertTrue(sawWait)
        XCTAssertTrue(arrived)
        assertForegroundWait(expectedRefresh: "timed,arrived")
        let clock = try JSONDecoder().decode(DwellDeparture.self, from: Data(trace.utf8))
        let first = try XCTUnwrap(writes.first)
        let last = try XCTUnwrap(writes.last)
        XCTAssertEqual(first.latitude, 40.7700, accuracy: 0.000001)
        XCTAssertEqual(last.latitude, 40.7778, accuracy: 0.000001)
        XCTAssertTrue(writes.allSatisfy { abs($0.longitude + 73.981) < 0.000001 })
        XCTAssertEqual(Set(writes.map(\.requestedLatencyMillis)), Set([20, 145]))

        // The adapter alternates latencies. Use actual dispatch intervals for
        // velocity, while retaining every accepted point and its reply time.
        struct Tick { let from, to, mph, seconds: Double }
        func distance(_ latitude: Double) -> Double { (latitude - 40.7700) * .pi / 180 * 6_371_000 }
        let stop = distance(40.7760)
        let finish = distance(40.7778)
        var ticks: [Tick] = []
        var previous = first
        for write in writes.dropFirst() {
            let from = distance(previous.latitude), to = distance(write.latitude)
            XCTAssertGreaterThanOrEqual(write.startedAt, previous.confirmedAt)
            XCTAssertGreaterThan(write.confirmedAt, write.startedAt)
            XCTAssertGreaterThanOrEqual(to, from)
            if to == from {
                XCTAssertTrue(abs(to - stop) < 0.01 || abs(to - finish) < 0.01, "Unexpected held location at \(to) m")
            } else {
                let dispatch = try XCTUnwrap(write.dispatchAt)
                XCTAssertLessThanOrEqual(dispatch, write.startedAt)
                if let prior = previous.dispatchAt {
                    let elapsed = dispatch - prior
                    XCTAssertGreaterThan(elapsed, 0)
                    ticks.append(Tick(from: from, to: to, mph: (to - from) / elapsed / 0.44704, seconds: elapsed))
                }
            }
            previous = write
        }

        for (latitude, before, after) in [(40.7715, 35.0, 45.0), (40.7735, 45.0, 25.0), (40.7745, 25.0, 35.0)] {
            let edge = distance(latitude)
            let nearby = ticks.filter { $0.to > edge - 32 && $0.from < edge + 32 }
            let slowest = try XCTUnwrap(nearby.map(\.mph).min())
            let longest = try XCTUnwrap(nearby.map(\.seconds).max())
            print("DRIVE_THROUGH before=\(before) after=\(after) min_mph=\(slowest) longest_dispatch_s=\(longest)")
            XCTAssertTrue(nearby.contains { $0.from < edge && $0.to >= edge })
            XCTAssertGreaterThanOrEqual(slowest, min(before, after) - 1)
            XCTAssertLessThanOrEqual(longest, 1.5, "Stalled crossing. Inspect the dispatch and confirmation trace.")
            // Require both cruises and an intermediate pace on the correct
            // side of the boundary. An instant speed jump must also fail.
            let approach = ticks.filter { $0.from >= edge - 95 && $0.to <= edge }
            let exit = ticks.filter { $0.from >= edge && $0.to <= edge + 95 }
            XCTAssertTrue(approach.contains { abs($0.mph - before) < 0.5 })
            XCTAssertTrue(exit.contains { abs($0.mph - after) < 0.5 })
            let ramp = before > after ? approach : exit
            XCTAssertTrue(ramp.contains { $0.mph > min(before, after) + 1 && $0.mph < max(before, after) - 1 })
        }

        // The worker admits a stop within 1 cm. Pin the observation to the
        // actual accepted position from which the movement clock restarted.
        XCTAssertEqual(clock.fromMetres, stop, accuracy: 0.01)
        let index = try XCTUnwrap(writes.firstIndex { abs(distance($0.latitude) - clock.fromMetres) < 0.00001 })
        let arrival = writes[index]
        let departure = try XCTUnwrap(writes.dropFirst(index + 1).first { arrival.distance(to: $0) > 0.01 })
        XCTAssertGreaterThanOrEqual(clock.clockResetAt - arrival.confirmedAt, 3.95)
        XCTAssertLessThan(clock.clockResetAt - arrival.confirmedAt, 8, "One four-second dwell must not repeat")
        XCTAssertEqual(try XCTUnwrap(departure.dispatchAt), clock.dispatchAt, accuracy: 0.000001)
        let elapsed = clock.dispatchAt - clock.clockResetAt
        XCTAssertGreaterThanOrEqual(elapsed, 0.49)
        XCTAssertLessThanOrEqual(elapsed, 1.5)
        // Smooth drive accelerates from rest at 2.2 m/s² after a real wait.
        XCTAssertEqual(clock.targetMetres - clock.fromMetres, 1.1 * elapsed * elapsed, accuracy: 0.01)
        XCTAssertEqual(arrival.distance(to: departure), clock.targetMetres - clock.fromMetres, accuracy: 0.02)
        XCTAssertTrue(ticks.contains { $0.from > stop && abs($0.mph - 45) < 0.5 })
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    private func startSavedDrive(_ scenario: String) {
        launch(scenario, narrow: false, cellular: false)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
    }

    private func endRouteAndHold() {
        let routeMenu = app.buttons["Route controls and shortcuts"]
        XCTAssertTrue(routeMenu.waitForExistence(timeout: 10))
        routeMenu.tap()
        let endRoute = app.buttons["End route and hold location"]
        XCTAssertTrue(endRoute.waitForExistence(timeout: 5))
        endRoute.tap()
        XCTAssertTrue(routeMenu.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["session.stop"].exists)
    }

    func testEndingPausedRouteKeepsConfirmingTheSamePoint() throws {
        startSavedDrive("route-pace-held")
        mapTiming("pause")
        guard let pause = app.routeButtonCenter("Pause", identifier: "session.pause", timeout: 10) else { return }
        mapTiming("pause-ready")
        pause.tap()
        guard app.routeButtonCenter("Resume", identifier: "session.pause", timeout: 10) != nil else { return }
        // Allow the paused worker to confirm the held point before handing
        // responsibility back to the session monitor.
        observePlayback(for: 12)
        let paused = try readPlaybackTrace()
        let point = try XCTUnwrap(paused.last)
        XCTAssertLessThan(try XCTUnwrap(paused.dropLast().last).distance(to: point), 0.01)
        captureLayout("paused-before-end", app.screenshot())
        endRouteAndHold()
        let holding = app.staticTexts["Holding location"]
        XCTAssertTrue(holding.waitForExistence(timeout: 10))
        let ended = ProcessInfo.processInfo.systemUptime
        // The ten-second cadence starts before End route. Observe three
        // intervals to span the full 17-second evidence lifetime at any phase.
        observePlayback(for: 30)
        let writes = try readPlaybackTrace(attachmentName: "paused-to-held-confirmations")
        let held = writes.filter { $0.startedAt > ended }
        XCTAssertGreaterThanOrEqual(held.count, 2)
        XCTAssertTrue(writes.dropFirst(paused.count).allSatisfy { point.distance(to: $0) < 0.01 })
        let last = try XCTUnwrap(held.last)
        XCTAssertGreaterThan(last.confirmedAt - ended, 17)
        let sequence = [point] + writes.dropFirst(paused.count)
        let gaps = zip(sequence, sequence.dropFirst()).map { $1.confirmedAt - $0.confirmedAt }
        XCTAssertLessThan(try XCTUnwrap(gaps.max()), 17)
        print("HELD_REFRESH count=\(held.count) elapsed=\(last.confirmedAt - ended) gaps=\(gaps)")
        XCTAssertTrue(holding.exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        captureLayout("still-holding-after-end", app.screenshot())
        // The full-width Stop replaces two side-by-side buttons. Resolve
        // its current frame once, then send a single touch inside that row.
        let stop = app.buttons["session.stop"]
        XCTAssertTrue(stop.isHittable)
        let window = app.frame
        let row = try stop.snapshot()
        XCTAssertEqual(row.identifier, "session.stop")
        XCTAssertTrue(row.isEnabled && window.contains(row.frame))
        XCTAssertGreaterThanOrEqual(row.frame.height, 44)
        tapCenter(of: row.frame, in: window)
        acceptStopConfirmation(waitForFilm: true)
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    func testEndingSavedRouteReleasesLibraryDelete() {
        startSavedDrive("route-pace")
        endRouteAndHold()

        openLibrary()
        let options = app.buttons["Options for Test straight drive"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        let deleteRoute = app.buttons["Delete route"]
        XCTAssertTrue(deleteRoute.waitForExistence(timeout: 5))
        XCTAssertTrue(deleteRoute.isEnabled)
    }

    private func checkStopAlertLayout(_ alert: XCUIElement) {
        XCTAssertTrue(alert.staticTexts["Stop spoofing?"].exists)
        let cancel = alert.buttons["Cancel"]
        let stop = alert.buttons["Stop spoofing"]
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(stop.isHittable)
        XCTAssertEqual(alert.buttons.count, 2)
        XCTAssertLessThanOrEqual(stop.frame.maxX, cancel.frame.minX)
        XCTAssertEqual(cancel.frame.midY, stop.frame.midY, accuracy: 2)
        XCTAssertEqual(cancel.frame.width, stop.frame.width, accuracy: 2)
        XCTAssertGreaterThanOrEqual(min(cancel.frame.height, stop.frame.height), 44)
    }

    func testStopConfirmationOnWiFiCancelsWithoutStoppingRoute() {
        launch("moving", narrow: false, cellular: false)
        let active = app.staticTexts["Following route"]
        XCTAssertTrue(active.waitForExistence(timeout: 10))
        let stop = app.buttons["session.stop"]
        stop.tap()
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts["Elsepin will stop movement and ask your iPhone to clear the simulated location."].exists)
        capture("stop-confirmation-wifi")
        checkStopAlertLayout(confirmation)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(active.exists)
        XCTAssertTrue(stop.isHittable)
    }

    func testCellularStopFromMovingRouteKeepsThenClearsSession() {
        launch("moving", narrow: false, cellular: true)
        keepThenStopCellularSession(activeStatus: "Following route")
    }

    func testCellularStopFromHeldPinKeepsThenClearsSession() {
        launch("held-location", narrow: false, cellular: true)
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        keepThenStopCellularSession(activeStatus: "Holding location")
    }

    private func keepThenStopCellularSession(activeStatus: String) {
        let active = app.staticTexts[activeStatus]
        XCTAssertTrue(active.waitForExistence(timeout: 10))
        let stop = app.buttons["session.stop"]
        XCTAssertTrue(stop.isHittable)
        stop.tap()

        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        let warning = "Elsepin will ask your iPhone to clear the simulated location. You’re on cellular, so you may need Wi-Fi or a hotspot to start again."
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label == %@", warning)).firstMatch.exists)
        XCTAssertEqual(confirmation.frame.midX, app.frame.midX, accuracy: app.frame.width * 0.1)
        XCTAssertEqual(confirmation.frame.midY, app.frame.midY, accuracy: app.frame.height * 0.1)
        capture("cellular-stop-confirmation-" + activeStatus)
        checkStopAlertLayout(confirmation)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(active.exists)
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["session.daisies"].firstMatch.exists)

        stop.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Stop spoofing"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
        XCTAssertFalse(active.exists)
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 6))
        XCTAssertTrue(film.waitForNonExistence(timeout: 22))
        capture("cellular-session-stopped-" + activeStatus)
    }

    func testStopConfirmationSurvivesConnectionLoss() {
        launch("route-stop-loss", narrow: false, cellular: false)
        let following = app.staticTexts["Following route"]
        let stop = app.buttons["session.stop"]
        let confirmation = app.alerts["session.stopConfirmation"]
        let retry = app.buttons["Retry connection"]
        let pause = app.buttons["session.pause"]

        func interruptWithStopOpen() {
            XCTAssertTrue(following.waitForExistence(timeout: 10))
            XCTAssertTrue(stop.isHittable)
            stop.tap()
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            // The modal hides the map from accessibility. Require the real
            // evidence check to drop the session before testing either choice.
            let dropped = XCTDarwinNotificationExpectation(
                notificationName: "com.n3mostudio.elsepin.validation.route-expired")
            let expire = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.expire-route" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), expire, nil, nil, true)
            XCTAssertEqual(XCTWaiter.wait(for: [dropped], timeout: 5), .completed)
            XCTAssertTrue(confirmation.exists)
            checkStopAlertLayout(confirmation)
        }

        interruptWithStopOpen()
        capture("stop-still-open-on-connection-loss")
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["map.connectionStatus"].label, "Connection lost")
        XCTAssertTrue(stop.isHittable && retry.isHittable)
        XCTAssertFalse(pause.exists)
        capture("stop-cancel-retains-disconnected-trip")

        retry.tap()
        let review = app.alerts["Reconnect here?"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.buttons["Send location"].tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "exists == true AND enabled == true AND label == 'Resume'"), object: pause)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        XCTAssertFalse(confirmation.exists || retry.exists)
        XCTAssertFalse(following.exists)
        pause.tap()

        interruptWithStopOpen()
        acceptStopConfirmation(waitForFilm: true)
        let accepted = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "map.connectionStatus", "Clear request accepted"))
        XCTAssertTrue(accepted.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(stop.exists || retry.exists || pause.exists)
        XCTAssertFalse(app.buttons["map.retryClear"].exists)
        capture("stop-cleared-after-connection-loss")
    }

    func testCellularStopConfirmationDoesNotFollowReplacementRoute() {
        launch("route-search-replacement", narrow: false, cellular: true)
        let following = app.staticTexts["Following route"]
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        let stop = app.buttons["session.stop"]
        stop.tap()
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))

        let request = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.replace-route" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), request, nil, nil, true)

        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Test replacement destination"].waitForExistence(timeout: 10))
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        XCTAssertTrue(stop.isHittable)
        capture("cellular-replacement-route-still-active")
    }

    func testSavedRouteStartsFromPreviewAndReconnectsPaused() {
        launch("route-reconnect", narrow: false)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test park loop")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        XCTAssertTrue(trip.isHittable)
        trip.tap()

        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        let showRoute = app.buttons["Show route"]
        XCTAssertTrue(showRoute.waitForExistence(timeout: 10))
        showRoute.tap()

        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable && start.isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        let name = app.buttons["route.preparedName"]
        XCTAssertTrue(name.isHittable)
        XCTAssertGreaterThanOrEqual(name.frame.height, 44)
        XCTAssertFalse(name.frame.intersects(start.frame))
        let fullName = "Test park loop"
        XCTAssertEqual(name.label, fullName)
        capture("saved-route-preview-before-start")
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)).tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        let destinationRow = app.buttons.matching(NSPredicate(format: "label == %@",
            "Destination, Test botanical garden walking route beside the riverside observatory and community orchard")).firstMatch
        XCTAssertTrue(routeControl(destinationRow).isHittable)
        captureLayout("saved-route-full-name", app.screenshot())
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 8))
        XCTAssertTrue(start.isHittable && start.isEnabled)
        XCTAssertEqual(name.label, fullName)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        start.tap()

        let status = app.buttons["map.connectionStatus"]
        // Wait for the recovery UI to exist before querying the live map.
        // Early label queries can block on a cold MapKit accessibility snapshot.
        let retry = app.buttons["Retry connection"]
        XCTAssertTrue(retry.waitForExistence(timeout: 35))
        XCTAssertTrue(status.exists)
        XCTAssertEqual(status.label, "Connection lost")
        XCTAssertFalse(app.alerts["Session needs attention"].exists)
        reachable("session.stop")
        let destination = app.staticTexts["map.reconnect.destination"]
        let remaining = app.staticTexts["map.reconnect.remaining"]
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertFalse(destination.label.isEmpty)
        XCTAssertTrue(remaining.label.contains("left"))
        let distanceBeforeRetry = remaining.label
        let cue = app.staticTexts["Reconnecting keeps the trip paused."]
        XCTAssertTrue(cue.exists)
        let hintFrame = cue.frame
        XCTAssertFalse(hintFrame.isEmpty)
        XCTAssertTrue(app.frame.contains(hintFrame))
        XCTAssertLessThanOrEqual(hintFrame.maxY, retry.frame.minY)
        capture("saved-route-connection-lost")
        retry.tap()
        let review = app.alerts["Reconnect here?"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        capture("saved-route-review-before-send")
        review.buttons["Cancel"].tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertEqual(remaining.label, distanceBeforeRetry)
        XCTAssertEqual(status.label, "Connection lost")
        retry.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.buttons["Send location"].tap()

        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label == 'Resume'")).firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: resume)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        let following = app.staticTexts["Following route"]
        XCTAssertFalse(following.exists)
        XCTAssertFalse(retry.exists)
        capture("saved-route-reconnected-and-paused")

        resume.tap()
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        confirmStop()
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.pause"].exists)
        capture("saved-route-stopped-after-reconnect")
    }

    func testDrawnRouteAndCustomLegSurviveRelaunch() throws {
        launch("drawn-route", narrow: false)
        let draw = app.buttons["Draw a route"]
        XCTAssertTrue(draw.waitForExistence(timeout: 10))
        draw.tap()
        XCTAssertTrue(app.staticTexts["Tap for exact points. Two fingers move or zoom the map."].waitForExistence(timeout: 15))
        let review = app.buttons["Review route"]
        XCTAssertFalse(review.isEnabled)
        for point in [CGVector(dx: 0.35, dy: 0.35), CGVector(dx: 0.55, dy: 0.44), CGVector(dx: 0.65, dy: 0.53)] {
            app.coordinate(withNormalizedOffset: point).tap()
        }
        XCTAssertTrue(review.isEnabled)
        capture("new-route-map-drawing")
        review.tap()

        let planner = app.navigationBars["Plan a route"]
        let movement = app.buttons["Movement to Path end"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        routeControl(movement).tap()
        app.buttons["Drive"].tap()
        XCTAssertTrue(routeControl(app.buttons["Keep path"]).isSelected)
        routeControl(app.buttons["Keep path"]).tap()
        setDriveSpeedToMaximum()
        app.buttons["Done"].tap()

        routeControl(app.buttons["Save route"]).tap()
        let save = app.alerts["Save trip"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 10))
        capture("new-drawn-route-saved")
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 10))

        relaunchWithEverydayData()
        openLibrary()
        let favorites = app.buttons["Favorites"].firstMatch
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        favorites.tap()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Path start → Path end")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertTrue(saved.isHittable)
        capture("new-drawn-route-favorites-mode")
        XCTAssertTrue(saved.label.contains("Drive route"), saved.label)
        XCTAssertFalse(saved.label.contains("Walk route"))
        saved.tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        routeControl(movement).tap()
        let driveSpeed = routeControl(app.sliders["Drive speed in miles per hour"])
        let value = try XCTUnwrap(driveSpeed.value as? String)
        let persistedSpeed = try XCTUnwrap(Double(value.components(separatedBy: " ")[0]))
        XCTAssertEqual(persistedSpeed, 90)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("new-route-custom-leg-after-relaunch")
    }

    func testRouteCameraStartsAtTheRouteAndRestoresDetailAfterFit() throws {
        launch("route-camera", narrow: false)
        let startRoute = app.buttons["validation.startCameraRoute"]
        XCTAssertTrue(startRoute.waitForExistence(timeout: 10))
        let camera = app.staticTexts["validation.routeCamera"]
        func cameraValues(_ reading: String) -> [Double] { reading.split(separator: ",").compactMap { Double($0) } }
        func northAligned(_ heading: Double) -> Bool {
            let wrapped = (heading + 180).truncatingRemainder(dividingBy: 360)
            return abs((wrapped < 0 ? wrapped + 360 : wrapped) - 180) < 1
        }
        func waitForCamera(_ checkpoint: String, _ predicate: @escaping (Double, Double, Double) -> Bool) {
            func matches(_ reading: String) -> Bool {
                let values = cameraValues(reading)
                return values.count == 3 && predicate(values[0], values[1], values[2])
            }
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                matches(camera.label)
            }, object: camera)
            let result = XCTWaiter.wait(for: [expectation], timeout: 12)
            guard result != .completed else { return }
            // The settled camera can reach accessibility between the final
            // predicate poll and the diagnostic snapshot.
            let reading = camera.label
            XCTAssertTrue(result == .timedOut && matches(reading),
                          "\(checkpoint): \(result), observed offset, distance, heading: \(reading)")
        }

        let follow = app.buttons["map.follow"]
        let feedback = app.staticTexts["map.orientationFeedback"]
        let feedbackHistory = app.staticTexts["validation.routeCameraFeedback"]
        func waitForFeedback(_ title: String, sequence: Int) throws {
            // The fixture records the actual overlay when it disappears.
            let history = routeControlReadback(timeout: 10, read: { feedbackHistory.label },
                                               until: { $0.contains("\(title)@") })
            let events = history.split(separator: ";")
            XCTAssertEqual(events.count, sequence, "Expected \(title) as event \(sequence), saw \(history)")
            let event = try XCTUnwrap(events.last).split(separator: "@")
            XCTAssertEqual(event.count, 2)
            XCTAssertEqual(event.first.map(String.init), title)
            let duration = try XCTUnwrap(event.last.flatMap { Double($0) })
            XCTAssertGreaterThanOrEqual(duration, 1.5, "\(title) disappeared before it could be read")
            XCTAssertLessThan(duration, 6, "\(title) should disappear automatically")
            XCTAssertTrue(feedback.waitForNonExistence(timeout: 4), "\(title) should be removed from the live accessibility tree")
        }
        follow.tap()
        waitForCamera("Follow the previously held location") { offset, _, _ in offset > 1_000_000 }
        startRoute.tap()
        // Capture every pre-acceptance property in a single accessibility
        // snapshot. Serial calls can outlive the real 12-second write limit.
        let location = app.staticTexts["validation.routeCameraLocation"]
        var initial: [String: String] = [:]
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        let reading = routeControlReadback(timeout: 12, read: {
            guard let snapshot = try? self.app.snapshot() else { return "" }
            var stack: [any XCUIElementSnapshot] = [snapshot]
            initial.removeAll(keepingCapacity: true)
            while let node = stack.popLast() {
                stack.append(contentsOf: node.children)
                if node.identifier.hasPrefix("validation.routeCamera") ||
                    node.identifier == "map.follow" || node.identifier == "map.orientationFeedback" {
                    initial[node.identifier] = node.label
                }
            }
            return initial["validation.routeCamera"] ?? ""
        }, until: { value in
            let values = cameraValues(value)
            return values.count == 3 && values[0] < 250
        })
        XCTAssertLessThanOrEqual(ProcessInfo.processInfo.systemUptime, deadline)
        let initialCamera = cameraValues(reading)
        guard initialCamera.count == 3 else { return XCTFail("Incomplete camera report") }
        XCTAssertLessThan(initialCamera[0], 250, "Center on the route before its first write")
        XCTAssertEqual(initial["validation.routeCameraLocation"], "Previous location held")
        let detailDistance = initialCamera[1]
        XCTAssertTrue(northAligned(initialCamera[2]), "Route starts north-up: \(initialCamera[2])")
        XCTAssertNil(initial["map.orientationFeedback"], "Starting a route should not announce an explicit orientation change")
        XCTAssertEqual(initial["validation.routeCameraFeedback"], "No orientation feedback")
        XCTAssertEqual(initial["map.follow"], "Face direction of travel")

        let releaseWrite = app.buttons["validation.releaseRouteCameraWrite"]
        XCTAssertTrue(releaseWrite.waitForExistence(timeout: 5))
        releaseWrite.tap()
        let accepted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Route location accepted"),
                                                 object: location)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 5), .completed)
        follow.tap()
        try waitForFeedback("Facing travel", sequence: 1)
        XCTAssertEqual(follow.label, "Face north")
        waitForCamera("Rotate to face the route direction") { offset, _, heading in
            offset < 250 && heading > 20 && heading < 85
        }
        follow.tap()
        try waitForFeedback("North up", sequence: 2)
        XCTAssertEqual(follow.label, "Face direction of travel")
        waitForCamera("Rotate back to face north") { offset, _, heading in offset < 250 && northAligned(heading) }

        let overview = app.buttons["Route overview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        reachable("Route overview")
        reachable("map.follow")
        XCTAssertGreaterThanOrEqual(overview.frame.width, 44)
        XCTAssertGreaterThanOrEqual(follow.frame.width, 44)
        XCTAssertEqual(overview.frame.midY, follow.frame.midY, accuracy: 1)
        XCTAssertEqual(overview.frame.maxX, follow.frame.minX, accuracy: 1)
        overview.tap()
        let returnToDetail = app.buttons["Return to route detail"]
        XCTAssertTrue(returnToDetail.waitForExistence(timeout: 5))
        waitForCamera("Fit the full route in the overview") { offset, distance, _ in
            offset > 400 && distance > detailDistance
        }
        returnToDetail.tap()
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        waitForCamera("Restore the route detail camera") { offset, distance, _ in
            offset < 250 && abs(distance - detailDistance) < detailDistance * 0.1
        }
        capture("route-camera-fit-round-trip")
    }

    func testRouteSearchUpdatesSavedIdentityAndMetadata() throws {
        try exerciseRouteSearchSave(scenario: "route-identity-saved", expectedCount: 1, saved: true)
    }

    func testRouteSearchUpdatesSavedIdentityAtLibraryLimit() throws {
        try exerciseRouteSearchSave(scenario: "route-identity-full", expectedCount: 50, saved: true)
    }

    func testRouteSearchKeepsUnstarredRouteOutOfFavorites() throws {
        try exerciseRouteSearchSave(scenario: "route-identity-unstarred", expectedCount: 1, saved: true)
    }

    func testRouteSearchSavesUnsavedRouteAsOneNewTrip() throws {
        try exerciseRouteSearchSave(scenario: "route-identity-unsaved", expectedCount: 1, saved: false)
    }

    func testDisconnectedStopKeepsWarningClearAndRestoresRoute() throws {
        launch("route-identity-disconnected", narrow: false, routeBrowserFixture: true)
        XCTAssertTrue(app.buttons["session.pause"].waitForExistence(timeout: 15))
        let before = try routeLibrarySnapshot()
        capture("disconnected-01-active")
        let confirm = openAddStopConfirmation()
        capture("disconnected-02-add")
        confirm.tap()
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 20))
        let warning = app.descendants(matching: .any)["planner.directionsError"].firstMatch
        let stop = app.buttons["Stop 1, Dropped pin"]
        let wait = app.buttons["Wait at Dropped pin, 1 min"]
        let restore = app.buttons["Restore previous route"]
        let retry = app.buttons["Retry directions"]
        XCTAssertTrue(restore.waitForExistence(timeout: 20))
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("Directions do not join at Dropped pin"))
        XCTAssertTrue(stop.isHittable && wait.isHittable && restore.isHittable && retry.isHittable)
        XCTAssertFalse(warning.frame.isEmpty)
        XCTAssertGreaterThanOrEqual(warning.frame.minY, planner.frame.maxY)
        XCTAssertLessThanOrEqual(warning.frame.maxY, stop.frame.minY)
        XCTAssertLessThanOrEqual(stop.frame.maxY, wait.frame.minY)
        XCTAssertLessThanOrEqual(wait.frame.maxY, restore.frame.minY)
        XCTAssertFalse(app.buttons["Show route"].exists)
        capture("disconnected-03-warning")
        stop.tap()
        let change = app.navigationBars["Change stop"]
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        let drop = app.buttons["placeSearch.dropPin"]
        XCTAssertTrue(drop.isHittable)
        capture("disconnected-change-location")
        change.buttons.firstMatch.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 8))
        XCTAssertTrue(stop.isHittable && wait.isHittable && restore.isHittable)
        stop.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        drop.tap()
        let use = app.buttons["origin.usePin"]
        XCTAssertTrue(use.waitForExistence(timeout: 8))
        XCTAssertFalse(use.isEnabled)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.45)).tap()
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND label == 'Use this pin'"), object: use)
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 6), .completed)
        capture("disconnected-new-pin")
        use.tap()
        // The fixture rejects even the new point. The original path must
        // still be recoverable after editing, with no extra stop inserted.
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        XCTAssertTrue(warning.waitForExistence(timeout: 10))
        XCTAssertTrue(warning.label.contains("Directions do not join at Dropped pin"))
        XCTAssertTrue(stop.isHittable && wait.isHittable && restore.isHittable && retry.isHittable)
        XCTAssertFalse(app.buttons["Stop 2, Dropped pin"].exists)
        XCTAssertFalse(app.buttons["Show route"].exists)
        capture("disconnected-edited-warning")
        restore.tap()
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 5))
        XCTAssertFalse(warning.exists || retry.exists || restore.exists)
        XCTAssertFalse(stop.exists || wait.exists)
        capture("disconnected-04-restored")
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["validation.readRouteLibrary"].waitForExistence(timeout: 10))
        let after = try routeLibrarySnapshot()
        XCTAssertTrue(NSArray(array: before).isEqual(to: after))
        XCTAssertFalse(app.buttons["session.pause"].exists)
        capture("disconnected-05-return")
    }

    private func routeLibrarySnapshot() throws -> [[String: Any]] {
        app.buttons["validation.readRouteLibrary"].tap()
        return try readRouteSnapshot()
    }

    private func readRouteSnapshot() throws -> [[String: Any]] {
        // The readback view can mount before its first payload arrives.
        let snapshot = app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label != ''", "validation.routeLibrarySnapshot")).firstMatch
        XCTAssertTrue(snapshot.waitForExistence(timeout: 10))
        let text = snapshot.label
        XCTAssertFalse(text.isEmpty)
        let data: Data
        if text.hasPrefix("lzfse:") {
            let bytes = try XCTUnwrap(Data(base64Encoded: String(text.dropFirst("lzfse:".count))))
            data = try (bytes as NSData).decompressed(using: .lzfse) as Data
        } else {
            data = Data(text.utf8)
        }
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    }

    private func openAddStopConfirmation() -> XCUIElement {
        app.buttons["validation.routeBrowser"].tap()
        let expand = app.buttons["routeSearch.fullMap"]
        XCTAssertTrue(expand.waitForExistence(timeout: 10)); expand.tap()
        let center = app.buttons["Map center"]
        XCTAssertTrue(center.waitForExistence(timeout: 10)); center.tap()
        app.buttons["Choose action"].tap()
        let add = app.buttons["routeSearch.addStop"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10)); add.tap()
        // The map and the outgoing picker can both be in the hierarchy.
        // Scope the query to the alert. Verify the escape action as well.
        let alert = app.alerts["Hold location and edit this route?"]
        let confirm = alert.buttons["Hold location and add stop"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(confirm.isEnabled && confirm.isHittable)
        XCTAssertTrue(alert.buttons["Cancel"].isHittable)
        return confirm
    }

    private func exerciseRouteSearchSave(scenario: String, expectedCount: Int, saved: Bool) throws {
        launch(scenario, narrow: false, routeBrowserFixture: true)
        XCTAssertTrue(app.buttons["session.pause"].waitForExistence(timeout: 15))
        let before = try routeLibrarySnapshot()
        XCTAssertEqual(before.count, expectedCount)
        let original = try XCTUnwrap(before.first { ($0["folder"] as? String) == "Route QA" })
        let originalID = try XCTUnwrap(original["id"] as? String)
        let favorite = scenario != "route-identity-unstarred"
        XCTAssertEqual(original["favorite"] as? Bool, favorite)
        XCTAssertNotEqual(original["name"] as? String, original["destinationName"] as? String)
        capture(scenario + "-01-active")
        let confirm = openAddStopConfirmation()
        capture(scenario + "-02-confirm-stop")
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Dropped pin"].waitForExistence(timeout: 20))
        let action = routeControl(app.buttons[saved ? "Save changes" : "Save route"])
        capture(scenario + "-03-planner")
        action.tap()
        let alert = app.alerts["Save trip"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let originalName = try XCTUnwrap(original["name"] as? String)
        let suggestedName = saved ? originalName : "Test garden entran → Test botanical gard"
        func checkName() {
            let field = alert.textFields.firstMatch
            if saved { XCTAssertEqual(field.value as? String, suggestedName) }
            else { XCTAssertEqual(field.placeholderValue, suggestedName) }
        }
        checkName()
        capture(scenario + "-04-save")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(action.isHittable)
        action.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        checkName()
        alert.buttons["Save"].tap()
        let notice = app.staticTexts["Trip saved with its place names and stops."]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        let footer = app.buttons["Show route"]
        XCTAssertTrue(footer.isHittable)
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = notice.frame
            return !frame.isEmpty && frame.minY >= self.app.navigationBars["Plan a route"].frame.maxY
                && frame.maxY <= footer.frame.minY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 5), .completed,
                       "The confirmation must be visible without scrolling past Show route")
        capture("40-" + scenario + "-saved")
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["validation.readRouteLibrary"].waitForExistence(timeout: 10))
        let after = try routeLibrarySnapshot() // Fresh TripLibrary reads the persisted file.
        XCTAssertEqual(after.count, expectedCount + (saved ? 0 : 1))
        for previous in before {
            let id = try XCTUnwrap(previous["id"] as? String)
            let current = try XCTUnwrap(after.first { $0["id"] as? String == id })
            if saved && id == originalID {
                XCTAssertEqual(current["favorite"] as? Bool, favorite)
                XCTAssertEqual(current["folder"] as? String, "Route QA")
                let savedSpeed = try XCTUnwrap(original["speedMPH"] as? Double)
                XCTAssertEqual(savedSpeed, 1.4, accuracy: 0.0001)
                XCTAssertEqual(try XCTUnwrap(current["speedMPH"] as? Double), savedSpeed, accuracy: 0.0001)
                for key in ["mode", "arrival"] {
                    XCTAssertEqual(current[key] as? String, try XCTUnwrap(original[key] as? String), key)
                }
                XCTAssertEqual(current["smoothMovement"] as? Bool, try XCTUnwrap(original["smoothMovement"] as? Bool))
                XCTAssertEqual(current["name"] as? String, original["name"] as? String)
                XCTAssertEqual(current["destinationName"] as? String, original["destinationName"] as? String)
                let stops = try XCTUnwrap(current["stops"] as? [[String: Any]])
                XCTAssertEqual(stops.count, 1, "The original saved record must contain the added stop")
                XCTAssertEqual(stops.first?["name"] as? String, "Dropped pin")
            } else {
                XCTAssertTrue(NSDictionary(dictionary: previous).isEqual(to: current),
                              "Unrelated saved trips must remain unchanged")
            }
        }
        if !saved {
            let newTrips = after.filter { current in !before.contains { $0["id"] as? String == current["id"] as? String } }
            XCTAssertEqual(newTrips.count, 1)
            XCTAssertEqual(newTrips.first?["name"] as? String, suggestedName)
            XCTAssertEqual((newTrips.first?["stops"] as? [[String: Any]])?.count, 1)
            XCTAssertEqual((newTrips.first?["stops"] as? [[String: Any]])?.first?["name"] as? String, "Dropped pin")
        }
        XCTAssertFalse(app.buttons["session.pause"].exists, "Saving must not restart travel")
        capture(scenario + "-06-return")
        app.terminate()
        app.launchArguments.append("--read-saved-routes")
        app.launch()
        let reopened = try readRouteSnapshot()
        XCTAssertTrue(NSArray(array: after).isEqual(to: reopened), "The whole library must survive relaunch")
    }

    func testRouteSearchDismissesAddStopAfterRouteReplacement() {
        launch("route-search-replacement", narrow: false, routeBrowserFixture: true)
        let following = app.staticTexts["Following route"]
        XCTAssertTrue(following.waitForExistence(timeout: 15))
        let confirm = openAddStopConfirmation()

        let request = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.replace-route" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), request, nil, nil, true)

        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10), "The original route's confirmation must be dismissed")
        XCTAssertTrue(app.staticTexts["Test replacement destination"].waitForExistence(timeout: 10))
        XCTAssertTrue(following.waitForExistence(timeout: 10), "The replacement route must keep moving")
        XCTAssertTrue(app.buttons["session.pause"].exists)
        XCTAssertFalse(app.navigationBars["Plan a route"].exists)
        capture("41-route-search-replacement-stays-active")
    }

    func testRouteSearchCoversStartMiddleAndDestination() {
        launch("route-search-coverage", narrow: false, routeBrowserFixture: true)
        // Hold the progress cursor so a second search submits identical required regions.
        let pause = app.buttons["session.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Resume'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let search = app.buttons["validation.routeBrowser"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let category = app.buttons["Coffee"]
        XCTAssertTrue(category.waitForExistence(timeout: 10))
        category.tap()

        let rows = app.buttons.matching(identifier: "routeSearch.result")
        let count = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 3"), object: rows)
        XCTAssertEqual(XCTWaiter.wait(for: [count], timeout: 10), .completed, app.debugDescription)
        XCTAssertTrue(app.staticTexts["Searching places…"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["routeSearch.resultsHeader"].exists)
        let labels = rows.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.count, 3, "Off-route and duplicate provider results must be excluded")
        for (label, name) in zip(labels, ["Start cafe", "Middle cafe", "Destination cafe"]) {
            XCTAssertTrue(label.contains(name), "Expected \(name) in itinerary order, found \(label)")
        }
        capture("route-search-start-middle-destination")

        let field = app.textFields["route.searchField"]
        let empty = app.staticTexts["routeSearch.empty"]
        func probe() -> [String] {
            app.buttons["Clear search"].tap()
            field.tap()
            field.typeText("cache probe\n")
            let first = rows.matching(NSPredicate(format: "label CONTAINS 'Cache probe provider call'")).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Cancel"].waitForNonExistence(timeout: 10))
            XCTAssertTrue(app.navigationBars["Along your route"].exists, "The route browser closed while searching")
            XCTAssertFalse(app.buttons["Reconnect"].exists, "The active trip lost its connection")
            let labels = rows.allElementsBoundByIndex.map(\.label)
            XCTAssertTrue(app.navigationBars["Along your route"].exists, "The route browser closed during readback")
            capture("route-search-cache-answers")
            return labels
        }
        let initial = probe()
        XCTAssertGreaterThan(initial.count, 1, "The provider was asked about several route windows")
        XCTAssertEqual(probe(), initial, "Every repeated window must reuse its original provider response")
        print("ROUTE_SEARCH_CACHE reused provider ordinals: \(initial)")
        app.buttons["Clear search"].tap()
        field.tap()
        field.typeText("Parks\n")
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertTrue(["No matches along the remaining route", "No matches along the route"].contains(empty.label))
        XCTAssertFalse(app.buttons["Search everywhere"].exists)
        XCTAssertFalse(app.buttons["Choose map area"].exists)
        XCTAssertEqual(field.value as? String, "Parks")

        app.buttons["Clear search"].tap()
        field.tap()
        field.typeText("Many places\n")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Searching places…"].waitForNonExistence(timeout: 10))
        let more = app.buttons["routeSearch.moreResults"]
        for _ in 0..<12 where !more.isHittable {
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.84))
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.32))
            bottom.press(forDuration: 0.05, thenDragTo: top)
        }
        XCTAssertTrue(more.isHittable, app.debugDescription)
        more.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5), "The remaining markets fit on the second page")

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["session.pause"].waitForExistence(timeout: 5), "Browsing places must keep the route active")
    }

    func testRouteSearchSeparatesAddStopFromSavePin() {
        launch("moving", routeBrowserFixture: true)
        let search = app.buttons["validation.routeBrowser"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let expand = app.buttons["routeSearch.fullMap"]
        XCTAssertTrue(expand.waitForExistence(timeout: 10))
        XCTAssertEqual(expand.label, "Choose stop on full-screen map")
        expand.tap()
        let center = app.buttons["Map center"]
        XCTAssertTrue(center.waitForExistence(timeout: 10))
        center.tap()
        app.buttons["Choose action"].tap()
        XCTAssertTrue(app.buttons["routeSearch.addStop"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["routeSearch.savePin"].exists)
        capture("38-route-search-place-actions")
        app.buttons["Close place actions"].tap()
        XCTAssertTrue(app.buttons["routeSearch.addStop"].waitForNonExistence(timeout: 5),
                      "Closing the place actions must cancel its pending choice")
        XCTAssertTrue(app.navigationBars["Along your route"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["session.stop"].exists, "Cancelling the place action must keep the active route")

        expand.tap()
        XCTAssertTrue(center.waitForExistence(timeout: 10))
        center.tap()
        app.buttons["Choose action"].tap()
        app.buttons["routeSearch.addStop"].firstMatch.tap()
        let confirm = app.buttons["Hold location and add stop"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["session.stop"].exists, "The live route must remain active until explicit confirmation")
        // Dismiss the final confirmation too, then open and close a fresh search.
        // The abandoned stop must not make the old confirmation appear again.
        let cancel = app.alerts["Hold location and edit this route?"].buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(cancel.isEnabled && cancel.isHittable)
        XCTAssertFalse(cancel.frame.intersects(confirm.frame))
        capture("route-search-cancel-hold")
        cancel.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["session.pause"].exists)
        search.tap()
        XCTAssertTrue(app.navigationBars["Along your route"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Along your route"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(confirm.waitForExistence(timeout: 2), "A new search must not reuse the cancelled stop")
        XCTAssertTrue(app.buttons["session.pause"].exists)
        search.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 10))
        expand.tap()
        XCTAssertTrue(center.waitForExistence(timeout: 10))
        center.tap()
        app.buttons["Choose action"].tap()
        app.buttons["routeSearch.addStop"].firstMatch.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Dropped pin"].waitForExistence(timeout: 20),
                      "The confirmed place must appear in the planner draft")
        capture("39-route-search-added-stop")
        XCTAssertFalse(app.buttons["session.pause"].exists, "Opening the planner must not automatically resume movement")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.pause"].exists, "Cancelling the planner must leave movement stopped")
    }
    func testLargestTextRouteJumpWithoutMapGesture() {
        launch("paused", large: true)
        let choose = app.buttons["map.chooseRouteJump"]
        let position = app.sliders["map.routeJumpPosition"]
        let confirm = app.buttons["map.confirmRouteJump"]
        let undo = app.buttons["Undo last route jump"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        XCTAssertTrue(choose.isHittable)
        choose.tap()
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "Position along route")
        let initialDistance = position.value as? String
        position.adjust(toNormalizedSliderPosition: 0.5)
        XCTAssertNotEqual(position.value as? String, initialDistance)
        app.buttons["map.cancelRouteJump"].tap()
        XCTAssertTrue(position.waitForNonExistence(timeout: 5))
        XCTAssertFalse(undo.exists, "Choosing and cancelling must not move the route")

        choose.tap()
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        position.adjust(toNormalizedSliderPosition: 0.5)
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(position.waitForNonExistence(timeout: 5))
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The existing movement path should confirm the jump")
        reachable("session.stop")
    }

    func testRouteJumpHintDismissesAfterPlacingMarker() throws {
        launch("paused", narrow: false, readRoutePoints: true)
        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Resume'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let hint = app.staticTexts["map.routeJumpHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        let location = app.descendants(matching: .any)["map.movingLocationMarker"].firstMatch
        XCTAssertTrue(location.waitForExistence(timeout: 10))
        let trayHeader = app.buttons["Collapse route details"]
        XCTAssertTrue(trayHeader.waitForExistence(timeout: 5))
        let projection = app.staticTexts["validation.routeHoldPoints"]
        XCTAssertTrue(projection.waitForExistence(timeout: 10), "Wait for the route camera to settle")
        func visibleRoutePoint() -> CGPoint? {
            // Re-read the exposed area while the camera and tray finish settling.
            let window = app.windows.firstMatch.frame.insetBy(dx: 24, dy: 24)
            let top = hint.frame.maxY + 12
            let bottom = trayHeader.frame.minY - 20
            guard bottom > top else { return nil }
            let visibleMap = CGRect(x: window.minX, y: top, width: window.width, height: bottom - top)
            let annotation = location.frame.insetBy(dx: -16, dy: -16)
            return projection.label.split(separator: ";").compactMap { entry -> CGPoint? in
                let values = entry.split(separator: ",").compactMap { Double($0) }
                guard values.count == 2 else { return nil }
                return CGPoint(x: values[0], y: values[1])
            }.first { visibleMap.contains($0) && !annotation.contains($0) }
        }
        var selectedPoint: CGPoint?
        let projectedTarget = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            selectedPoint = visibleRoutePoint()
            return selectedPoint != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [projectedTarget], timeout: 20), .completed,
                       "Expected a clear route point after camera settling. Points: \(projection.label); annotation: \(location.frame)")
        let point = try XCTUnwrap(selectedPoint)
        let target = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - app.frame.minX, dy: point.y - app.frame.minY))
        let teleport = app.buttons["Teleport to selected route point"]
        let undo = app.buttons["Undo last route jump"]
        XCTAssertFalse(teleport.exists, "A jump requires selecting a point first")
        target.press(forDuration: 0.8)
        XCTAssertTrue(teleport.waitForExistence(timeout: 5), "Holding the visible route line at \(point) should offer the jump")
        XCTAssertFalse(hint.exists)
        XCTAssertFalse(undo.exists, "Holding the route line should only prepare the jump")
        teleport.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertTrue(teleport.waitForNonExistence(timeout: 5))
        XCTAssertFalse(hint.exists, "The tip should stay out of the way after a successful jump")
        reachable("session.stop")
        capture("route-jump-after-native-hold")
    }

    func testLargestTextLongRouteAndWrappedControls() {
        launch("moving", large: true)
        reachable("session.pause"); reachable("session.stop")
        assertDirectionsOnly(); reachable("map.follow")
        let instruction = app.buttons["map.routeInstruction"]
        XCTAssertTrue(instruction.isHittable)
        _ = visibleRouteRemainingDistance()
        capture("04-largest-text-long-route")
        let destination = "Test botanical garden walking route beside the riverside observatory and community orchard"
        XCTAssertEqual(instruction.label, destination)
        let destinationLabel = NSPredicate(format: "label == %@", destination)
        XCTAssertEqual(app.staticTexts["route.destinationName"].label, destination)
        XCTAssertEqual(app.staticTexts.matching(destinationLabel).count,
                       instruction.staticTexts.matching(destinationLabel).count + 1,
                       "The tray has one passive destination outside the instruction header")
        XCTAssertFalse(app.staticTexts["map.routeJumpHint"].exists,
                       "There is a dedicated route jump control at this text size")
        instruction.tap()
        XCTAssertTrue(app.navigationBars["Route details"].waitForExistence(timeout: 5),
                      "A route without an instruction should open a clearly labeled summary")
        let fullText = app.staticTexts["map.fullRouteInstruction"]
        XCTAssertTrue(fullText.waitForExistence(timeout: 5))
        XCTAssertEqual(fullText.label, destination)
        let summaryDistance = app.staticTexts["map.fullRouteInstructionDistance"]
        XCTAssertTrue(summaryDistance.exists)
        XCTAssertTrue(summaryDistance.label.hasSuffix("remaining"), summaryDistance.label)
        XCTAssertFalse(summaryDistance.label.contains("this step"), summaryDistance.label)
        capture("full-directions-large-text")
        app.buttons["map.closeRouteInstruction"].tap()
        XCTAssertTrue(instruction.waitForExistence(timeout: 5))
        let details = app.scrollViews["route.detailsScroll"]
        if details.exists {
            XCTAssertGreaterThanOrEqual(details.frame.height, 44, "Route details need a usable scrolling viewport")
            details.swipeUp()
        }
        reachable("session.pause"); reachable("session.stop")
        _ = visibleRouteRemainingDistance()
        capture("04b-largest-text-details-scrolled")
        app.buttons["session.pause"].tap()
        reachable("session.stop")
        capture("05-largest-text-paused")
    }
    func testTurnByTurnPreviewAndStepDistanceAtLargestText() {
        launch("route-directions-step", large: true)
        let instruction = app.buttons["map.routeInstruction"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        XCTAssertTrue(instruction.isHittable)
        XCTAssertEqual(instruction.label, "Turn left onto Riverside Walk")
        captureRouteDemo("demo-route-turn-largest-text")
        reachable("session.pause"); reachable("session.stop")
        let routeDistance = visibleRouteRemainingDistance()
        assertDirectionsOnly(); reachable("map.follow"); reachable("map.chooseRouteJump")
        let stepDistance = instruction.value as? String ?? ""
        XCTAssertTrue(stepDistance.hasSuffix("left in this step"), stepDistance)
        XCTAssertNotEqual(stepDistance.replacingOccurrences(of: " left in this step", with: ""),
                          routeDistance.replacingOccurrences(of: " remaining", with: ""))

        instruction.tap()
        XCTAssertTrue(app.navigationBars["Directions"].waitForExistence(timeout: 5))
        capture("demo-route-instruction-largest-text")
        let fullInstruction = app.staticTexts["map.fullRouteInstruction"]
        XCTAssertEqual(fullInstruction.label, "Turn left onto Riverside Walk")
        XCTAssertGreaterThanOrEqual(fullInstruction.frame.height, 60, "The reading sheet should use the map's accessibility text size")
        let fullDistance = app.staticTexts["map.fullRouteInstructionDistance"]
        XCTAssertTrue(fullDistance.exists)
        XCTAssertTrue(fullDistance.label.hasSuffix("left in this step"), fullDistance.label)
        app.buttons["map.closeRouteInstruction"].tap()
        reachable("session.pause"); reachable("session.stop")
        captureLayout("turn-by-turn-step-largest-text", app.screenshot())
    }
    func testReviewAndJumpBeforeUpcomingTurn() {
        launch("route-directions-step", narrow: false)
        let instruction = app.buttons["map.routeInstruction"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        app.buttons["session.pause"].tap()
        instruction.tap()
        let future = app.buttons["directions.step.2"]
        XCTAssertTrue(future.waitForExistence(timeout: 5))
        captureLayout("turn-list", app.screenshot())
        let next = app.buttons["directions.step.1"]
        next.tap()
        let picker = app.segmentedControls["directions.approach"]
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        XCTAssertTrue(picker.buttons["Auto"].isSelected)
        captureLayout("turn-auto", app.screenshot())
        picker.buttons["Closer"].tap()
        XCTAssertTrue(picker.buttons["Closer"].isSelected)
        captureLayout("turn-closer", app.screenshot())
        picker.buttons["Farther back"].tap()
        XCTAssertTrue(picker.buttons["Farther back"].isSelected)
        captureLayout("turn-farther", app.screenshot())
        // A floating iOS sheet starts inside the screen. Start inside its
        // navigation controller, away from the segmented control and the map.
        let bar = app.navigationBars["Review turn"]
        let edge = bar.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 5, dy: picker.frame.minY - bar.frame.minY - 60))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: bar.frame.width * 0.8, dy: 0)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(future.waitForExistence(timeout: 5))
        XCTAssertFalse(picker.exists)
        future.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.buttons["Auto"].isSelected)
        let confirm = app.buttons["directions.confirmJump"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        XCTAssertEqual(confirm.label, "Jump before arrival")
        confirm.tap()
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Undo last route jump"].waitForExistence(timeout: 8))
        XCTAssertEqual(instruction.label, "Turn right onto Observatory Path")
        instruction.tap()
        let earlier = app.buttons["map.fullRouteInstruction"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        XCTAssertEqual(earlier.label, "Turn right onto Observatory Path")
        captureLayout("turn-list-after-jump", app.screenshot())
        earlier.tap()
        XCTAssertTrue(app.staticTexts["Earlier on the route"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["directions.jumpPosition"].exists)
        app.navigationBars["Review turn"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        XCTAssertEqual(earlier.label, "Turn right onto Observatory Path")
        earlier.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [
            XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)
        ], timeout: 5), .completed)
        confirm.tap()
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        XCTAssertEqual(instruction.label, "Turn left onto Riverside Walk")
    }

    func testDarkAccessibilityFallbackPaused() {
        checkDarkAccessibilityFallback(large: false)
    }

    func testDarkAccessibilityFallbackPausedAtLargestText() {
        checkDarkAccessibilityFallback(large: true)
    }

    private func checkDarkAccessibilityFallback(large: Bool) {
        restoreAccessibility = true
        configureAccessibility(true)
        launch("paused", large: large, dark: true, fallback: true)
        reachable("session.stop"); reachable("session.pause")
        reachable("Route overview")
        reachable("map.follow")
        XCTAssertTrue(app.tabBars.buttons["Library"].isHittable, "Native navigation should remain reachable")
        XCTAssertLessThan(app.buttons["session.pause"].frame.height, 85, "Resume should fit on one line")
        captureLayout("route-dark-accessibility-overrides", app.screenshot())
    }
    private func configureAccessibility(_ enabled: Bool) {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        func backButton() -> XCUIElement {
            let explicit = settings.buttons["BackButton"]
            return explicit.exists ? explicit : settings.navigationBars.buttons.firstMatch
        }
        for _ in 0..<6 {
            if settings.navigationBars["Settings"].exists { break }
            let back = backButton()
            if back.exists { back.tap() } else { break }
        }
        func open(_ label: String) {
            let text = settings.staticTexts.matching(identifier: label).firstMatch
            for _ in 0..<7 {
                if text.exists && text.isHittable { break }
                settings.swipeUp()
            }
            XCTAssertTrue(text.waitForExistence(timeout: 5), "Settings: \(label)")
            text.tap()
        }
        func setSwitch(_ label: String, on page: String) {
            let control = settings.switches.matching(identifier: label).firstMatch
            func state() -> Bool? {
                guard control.exists else { return nil }
                switch control.value {
                case let value as String where ["1", "On"].contains(value): return true
                case let value as String where ["0", "Off"].contains(value): return false
                case let value as NSNumber where value.doubleValue == 1 || value.doubleValue == 0:
                    return value.boolValue
                default: return nil
                }
            }

            for attempt in 0..<2 {
                for _ in 0..<4 {
                    if control.exists && control.isHittable { break }
                    settings.swipeUp()
                }
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    control.exists && control.isHittable && control.isEnabled && state() != nil
                }, object: nil)
                guard XCTWaiter.wait(for: [ready], timeout: 6) == .completed, let current = state() else {
                    XCTFail("Settings: \(label) switch was unavailable or did not report a readable state")
                    return
                }
                if current == enabled { return }

                // Preferences can expose the native switch or its entire row.
                let width = control.frame.width
                if width > 100 && attempt == 0 {
                    control.coordinate(withNormalizedOffset: CGVector(dx: (width - 26) / width, dy: 0.5)).tap()
                } else {
                    control.tap()
                }
                let applied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    state() == enabled
                }, object: nil)
                if XCTWaiter.wait(for: [applied], timeout: 7) == .completed { return }
                if attempt == 0 {
                    // Re-read the setting on a freshly opened page before any
                    // retry. A delayed first tap must not be toggled back off.
                    backButton().tap()
                    open(page)
                }
            }
            XCTAssertEqual(state(), enabled, "Settings: \(label) did not reach the requested state")
        }
        open("Accessibility")
        let display = "Display & Text Size"
        open(display)
        setSwitch("Reduce Transparency", on: display)
        setSwitch("Increase Contrast", on: display)
        backButton().tap()
        open("Motion")
        setSwitch("Reduce Motion", on: "Motion")
        let shot = XCTAttachment(screenshot: settings.screenshot())
        shot.name = enabled ? "accessibility-settings-enabled" : "accessibility-settings-reset"
        shot.lifetime = .keepAlways; add(shot)
        settings.terminate()
    }
    func testConnectingIsNotPresentedAsMoving() {
        launch("connecting")
        XCTAssertTrue(app.staticTexts["Starting route…"].waitForExistence(timeout: 10))
        capture("07-connecting-test-only")
        reachable("session.stop")
    }
    func testFailedStateOffersRecovery() {
        launch("failed", cellular: true)
        if app.alerts.firstMatch.waitForExistence(timeout: 5) { app.alerts.buttons["OK"].tap() }
        XCTAssertTrue(app.buttons["Retry connection"].waitForExistence(timeout: 10))
        reachable("session.stop")
        capture("08-failed-test-only")
        let connection = app.buttons["map.connectionStatus"]
        XCTAssertEqual(connection.label, "Connection lost")
        connection.tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        let status = app.descendants(matching: .any)["connection.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue([status.label, status.value as? String ?? ""].joined(separator: " ").contains("Connection lost"))
        XCTAssertFalse(app.descendants(matching: .any)["connection.lastUpdate"].firstMatch.exists)
        capture("simulated-connection-loss-details")
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        let clear = app.buttons["session.stop"]
        XCTAssertEqual(clear.label, "Stop spoofing")
        confirmStop()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.alerts["session.stopConfirmation"].exists)
    }

    func testPairFromBlockedRouteSurvivesHomeAndKeepsPreview() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("On-device pairing requires iOS 27.") }
        checkBlockedRoutePairing(fixture: false)
    }

    func testSimulatedPairFromBlockedRouteSurvivesHomeAndKeepsPreview() {
        checkBlockedRoutePairing(fixture: true)
    }

    private func openManagePairing() {
        let button = app.buttons["connection.managePairing"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        revealLayoutElement(button).tap()
        XCTAssertTrue(app.navigationBars["Manage pairing"].waitForExistence(timeout: 6))
    }

    private func closeManagePairing() {
        let bar = app.navigationBars["Manage pairing"]
        XCTAssertTrue(bar.waitForExistence(timeout: 6))
        bar.buttons["Done"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    }

    private func checkBlockedRoutePairing(fixture: Bool) {
        launch("route-pace-steady", narrow: false, cellular: false, missingPairing: true, pairingUIFixture: fixture)
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let bar = app.navigationBars["Connection details"]
        XCTAssertTrue(bar.waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["Connect to start your route"].waitForExistence(timeout: 5))
        openManagePairing()
        let pair = app.buttons["connection.pairOnDevice"]
        XCTAssertTrue(pair.waitForExistence(timeout: 8))
        pair.tap()
        let pairing = app.navigationBars["Pair on this iPhone"]
        XCTAssertTrue(pairing.waitForExistence(timeout: 5))
        app.buttons["Start pairing"].firstMatch.tap()
        let stop = app.buttons["Stop pairing"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(stop.waitForExistence(timeout: 7))
        capture("pair-active-after-foreground")
        stop.tap()
        XCTAssertTrue(app.buttons["Start pairing"].firstMatch.waitForExistence(timeout: 6))
        pairing.buttons.firstMatch.tap()
        closeManagePairing()
        XCTAssertTrue(bar.waitForExistence(timeout: 6))
        bar.buttons["Done"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testPairingStaysOpenFromSettingsAndDoctor() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("On-device pairing requires iOS 27.") }
        checkPairingNavigation(fixture: false)
    }

    func testSimulatedPairingStaysOpenFromSettingsAndDoctor() {
        checkPairingNavigation(fixture: true)
    }

    private func checkPairingNavigation(fixture: Bool) {
        launch("first-launch", large: false, narrow: false, cellular: false, missingPairing: true, pairingUIFixture: fixture)
        answerWelcomeQuestions(goal: "strictParents", priority: "ease")
        openMapFromComparison()
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.connection"]).tap()
        for fromDoctor in [false, true] {
            if fromDoctor {
                revealLayoutElement(app.buttons["connection.doctor"], towardTop: true).tap()
                XCTAssertTrue(app.navigationBars["Connection Doctor"].waitForExistence(timeout: 8))
            }
            openManagePairing()
            let pair = app.buttons["connection.pairOnDevice"]
            XCTAssertTrue(pair.waitForExistence(timeout: 6))
            XCTAssertTrue(pair.isEnabled && pair.isHittable)
            XCTAssertGreaterThanOrEqual(pair.frame.height, 44)
            XCTAssertLessThanOrEqual(pair.frame.maxY, app.frame.maxY)
            XCTAssertGreaterThanOrEqual(pair.frame.minY, app.navigationBars["Manage pairing"].frame.maxY)
            captureLayout(fromDoctor ? "doctor-pairing-entry" : "connection-pairing-entry", app.screenshot())
            pair.tap()
            let bar = app.navigationBars["Pair on this iPhone"]
            XCTAssertTrue(bar.waitForExistence(timeout: 6))
            let start = app.buttons["Start pairing"].firstMatch
            XCTAssertTrue(start.waitForExistence(timeout: 6))
            XCTAssertFalse(bar.waitForNonExistence(timeout: 2))
            XCUIDevice.shared.press(.home)
            app.activate()
            XCTAssertTrue(bar.waitForExistence(timeout: 8))
            XCTAssertTrue(start.isHittable)
            capture(fromDoctor ? "pair-from-doctor" : "pair-from-connection")
            bar.buttons.firstMatch.tap()
            closeManagePairing()
            XCTAssertTrue(app.navigationBars[fromDoctor ? "Connection Doctor" : "Connection"].waitForExistence(timeout: 6))
        }
    }

    func testFirstLaunchCanDeferSetupAndSaveASearchedPin() {
        exerciseFirstLaunchAndPinSearch(large: false)
    }

    func testFirstLaunchCanDeferSetupAndSaveASearchedPinAtLargestText() {
        exerciseFirstLaunchAndPinSearch(large: true)
    }

    private func exerciseFirstLaunchAndPinSearch(large: Bool) {
        launch("first-launch", large: large, narrow: false)
        answerWelcomeQuestions(goal: "strictParents", priority: "ease")
        openMapFromComparison(resumeSetup: !large)
        openMapSearch()
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        field.typeText("cafe\n")

        let name = "Test cafe result for cafe"
        let result = app.staticTexts[name]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.isHittable)
        result.tap()
        let savePin = app.buttons["Save pin"].firstMatch
        XCTAssertTrue(savePin.waitForExistence(timeout: 10))
        savePin.tap()

        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["Pin name"].value as? String, name)
        XCTAssertFalse(app.buttons["Search for a location"].exists)
        XCTAssertFalse(app.buttons["Expand map"].exists)
        let favorite = app.buttons["pin.favorite"]
        XCTAssertTrue(favorite.isHittable)
        favorite.tap()
        XCTAssertEqual(favorite.value as? String, "1")
        capture("first-launch-save-searched-pin")
        editor.buttons["Save"].tap()

        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        // Search now closes before showing the compact pin editor. Saving
        // should return to the map without requiring another dismissal.
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Where to?"].exists)
        XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        openLibrary()
        let savedFavorite = app.buttons[name]
        XCTAssertTrue(savedFavorite.waitForExistence(timeout: 10))
        XCTAssertEqual(savedFavorite.value as? String, "Favorite")
        capture("first-launch-saved-pin-in-library")
        app.buttons[name].tap()
        XCTAssertTrue(app.buttons["Teleport"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)

        relaunchWithEverydayData()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["welcome.begin"].exists)
        openLibrary()
        XCTAssertTrue(savedFavorite.waitForExistence(timeout: 10))
        XCTAssertEqual(savedFavorite.value as? String, "Favorite")
        capture("first-launch-saved-pin-after-relaunch")
        if !large {
            app.tabBars.buttons["Settings"].tap()
            let connection = revealLayoutElement(app.buttons["settings.connection"])
            XCTAssertTrue(connection.isEnabled)
            XCTAssertGreaterThanOrEqual(connection.frame.height, 44)
            XCTAssertTrue(connection.label.contains("Pair your iPhone"))
            capture("first-launch-connection-before-tap")
            connection.tap()
            XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Review setup checklist"].exists)
            openManagePairing()
            let onDevice = app.buttons["connection.pairOnDevice"]
            if #available(iOS 27, *) {
                XCTAssertTrue(onDevice.waitForExistence(timeout: 5))
                XCTAssertTrue(onDevice.isEnabled || app.staticTexts["Connect to Wi-Fi first"].exists)
            } else {
                XCTAssertFalse(onDevice.exists)
            }
            let importButton = app.buttons["connection.importPairing"]
            XCTAssertTrue(importButton.isHittable && importButton.isEnabled)
            XCTAssertTrue(app.buttons["Paste pairing file"].isHittable)
            XCTAssertFalse(app.buttons["welcome.begin"].exists)
            capture("first-launch-deferred-pairing-settings")
            inspectInitialPairingOptions()
            closeManagePairing()
            XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 10))
        }
    }

    private func answerWelcomeQuestions(goal: String, priority: String) {
        let next = app.buttons["welcome.continue"]
        func choose(_ identifier: String) {
            let row = app.buttons[identifier]
            let page = app.scrollViews.firstMatch
            for _ in 0..<5 {
                if row.isHittable && row.frame.midY < next.frame.minY { break }
                page.swipeUp()
            }
            row.tap()
            XCTAssertTrue(row.isSelected)
            XCTAssertTrue(next.isEnabled)
            next.tap()
        }
        assertWelcomePage("intro")
        app.buttons["welcome.begin"].tap()
        assertWelcomePage("goal")
        choose("welcome.goal." + goal)
        assertWelcomePage("priority")
        choose("welcome.priority." + priority)
        assertWelcomePage("map")
        choose("welcome.map.advanced")
        assertWelcomePage("comparison")
    }

    private func openMapFromComparison(resumeSetup: Bool = false) {
        let setup = app.buttons["welcome.open"]
        XCTAssertEqual(setup.label, "Continue")
        XCTAssertTrue(setup.isHittable)
        setup.tap()
        let accept = app.buttons["safety.continue"]
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        XCTAssertFalse(accept.isEnabled)
        app.buttons["safety.acknowledge"].tap()
        XCTAssertTrue(accept.isEnabled)
        accept.tap()
        let later = app.buttons["Set up later"]
        XCTAssertTrue(later.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Connect your iPhone"].exists)
        XCTAssertFalse(app.tabBars.buttons["Map"].exists)
        if resumeSetup {
            relaunchWithEverydayData()
            XCTAssertTrue(later.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["welcome.begin"].exists)
        }
        XCTAssertTrue(later.isHittable)
        captureLayout("first-launch-iphone-setup", app.screenshot())
        later.tap()
        let map = app.tabBars.buttons["Map"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(map.isSelected)
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    private func openMapSearch() {
        app.tabBars.buttons["Map"].tap()
        let search = app.buttons["map.whereTo"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
    }

    private func inspectInitialPairingOptions() {
        // The provider and pairing actions now have their own destinations.
        // Cancel must preserve the unpaired sheet without rerunning setup.
        let heading = app.descendants(matching: .any)["connection.pairingStatus"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 6))
        XCTAssertTrue(heading.label.contains("Pair this iPhone"))
        let importPairing = app.buttons["connection.importPairing"]
        XCTAssertTrue(app.buttons["Paste pairing file"].waitForExistence(timeout: 10))
        XCTAssertTrue(importPairing.isHittable)
        capture("first-launch-pairing-options")
        importPairing.tap()

        let fileBar = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(fileBar.waitForExistence(timeout: 30))
        capture("first-launch-pairing-file-picker")
        dismissProfilePicker(fileBar)
        XCTAssertTrue(fileBar.waitForNonExistence(timeout: 25))
        XCTAssertTrue(importPairing.waitForExistence(timeout: 10))
        XCTAssertTrue(heading.label.contains("Pair this iPhone"))
        XCTAssertFalse(app.buttons["connection.checkPairing"].exists)
        XCTAssertFalse(app.buttons["Remove pairing"].exists)
        XCTAssertFalse(app.buttons["Open map"].exists)
    }

    private func relaunchWithEverydayData() {
        app.terminate()
        app.launchArguments.append("--preserve-everyday-test-data")
        app.launch()
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
    }

    func testSearchSubmitFailureAndRetry() {
        launch("search")
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("retry\n")
        XCTAssertTrue(app.staticTexts["You’re offline. Reconnect to search the map."].waitForExistence(timeout: 10))
        capture("09-search-failed")
        let submit = app.buttons["Search for “retry”"]
        XCTAssertTrue(submit.isHittable)
        submit.tap()
        XCTAssertTrue(app.staticTexts["Test cafe result for retry"].waitForExistence(timeout: 10))
        XCTAssertTrue(submit.waitForNonExistence(timeout: 5))
        capture("10-search-retried")
        field.tap()
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(app.staticTexts["Test cafe result for retry"].exists)
        capture("11-search-refocused")
    }

    func testRestaurantNoteOnlyAppearsWithAcceptedFallbackResults() {
        launch("search-cache", narrow: false)
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("food")
        let suggestion = app.buttons["placeSearch.suggestion"].firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        XCTAssertTrue(suggestion.label.contains("Suggested food bank"))
        suggestion.tap()

        let rows = app.buttons.matching(identifier: "placeSearch.result")
        let note = app.staticTexts["Showing nearby restaurants."]
        let offline = app.staticTexts["You’re offline. Reconnect to search the map."]
        let submit = app.buttons["Search for “food”"]
        func expectBankRows() {
            XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 5))
            XCTAssertTrue(rows.element(boundBy: 0).label.contains("Food Bank East"))
            XCTAssertTrue(rows.element(boundBy: 1).label.contains("Food Bank West"))
            XCTAssertFalse(note.exists)
            XCTAssertTrue(submit.isHittable && submit.isEnabled)
        }
        expectBankRows()
        capture("restaurant-01-suggestion")
        submit.tap()
        XCTAssertTrue(offline.waitForExistence(timeout: 5))
        expectBankRows()
        capture("restaurant-02-offline")
        submit.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("Test restaurant"))
        XCTAssertFalse(offline.exists || submit.exists || app.buttons["session.stop"].exists)
        capture("restaurant-03-retry")
    }

    func testRepeatedPlaceSearchReusesProviderResponse() {
        launch("search-cache", narrow: false)
        let field = app.textFields["route.searchField"]
        func enter(_ text: String) {
            if app.buttons["Clear search"].exists { app.buttons["Clear search"].tap() }
            field.tap()
            field.typeText(text)
        }
        func expectResult(_ call: Int) {
            let result = app.buttons["placeSearch.result"].firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 10))
            XCTAssertTrue(result.label.contains("Cache probe provider call \(call)"), result.label)
        }
        enter("cache probe\n")
        expectResult(1)
        enter("different\n")
        XCTAssertTrue(app.staticTexts["Test cafe result for different"].waitForExistence(timeout: 10))
        enter("CACHE PROBE\n")
        expectResult(1)

        for _ in 0..<2 {
            enter("cache hint")
            let suggestion = app.buttons["placeSearch.suggestion"].firstMatch
            XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
            suggestion.tap()
            let close = app.buttons["Close place actions"]
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            let title = app.staticTexts["Cache probe provider call 2"]
            XCTAssertTrue(title.exists, app.debugDescription)
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        }
        app.buttons["Read search count"].tap()
        let calls = app.staticTexts["validation.searchProviderCount"]
        XCTAssertEqual(calls.label, "2", app.debugDescription)
        print("PLACE_SEARCH_CACHE counted_provider_starts=\(calls.label) submitted_selections=2 suggestion_selections=2")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testSuggestionResolutionKeepsRowsInPlace() {
        launch("first-launch", narrow: false)
        answerWelcomeQuestions(goal: "strictParents", priority: "ease")
        openMapFromComparison()
        openMapSearch()
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("suggested")
        let rows = app.buttons.matching(identifier: "placeSearch.suggestion")
        let slow = rows.element(boundBy: 0)
        let cafe = rows.element(boundBy: 1)
        XCTAssertTrue(cafe.waitForExistence(timeout: 5))
        XCTAssertTrue(cafe.label.contains("Suggested cafe"))
        let before = cafe.frame
        capture("suggestion-01-before")
        slow.tap()
        XCTAssertTrue(app.buttons["Cancel search"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Cancel search"].isHittable)
        XCTAssertTrue(app.buttons["Clear search"].isHittable)
        XCTAssertTrue(app.navigationBars["Where to?"].buttons["Cancel"].isHittable)
        XCTAssertEqual(cafe.frame.midY, before.midY, accuracy: 2)
        XCTAssertTrue(cafe.isHittable)
        capture("suggestion-02-pending")
        cafe.tap()
        XCTAssertTrue(app.buttons["placeSearch.showPin"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["placeSearch.planRoute"].exists)
        XCTAssertTrue(app.buttons["placeSearch.savePin"].exists)
        XCTAssertTrue(app.staticTexts["Test cafe result for cafe"].exists)
        XCTAssertFalse(app.staticTexts["OBSOLETE TEST RESULT"].exists)
        capture("suggestion-03-replaced")
        app.buttons["placeSearch.showPin"].tap()
        XCTAssertTrue(app.buttons["Teleport"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["OBSOLETE TEST RESULT"].exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("suggestion-04-preview")
    }
    func testSearchCancellationRejectsLateResults() {
        launch("search")
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("slow\n")
        XCTAssertTrue(app.buttons["Cancel search"].waitForExistence(timeout: 5))
        app.buttons["Cancel search"].tap()
        app.buttons["Clear search"].tap(); field.tap(); field.typeText("cafe\n")
        XCTAssertTrue(app.staticTexts["Test cafe result for cafe"].waitForExistence(timeout: 10))
        let obsolete = app.staticTexts["OBSOLETE TEST RESULT"]
        XCTAssertFalse(obsolete.waitForExistence(timeout: 4))
        capture("11-search-cancelled-late-response-discarded")
    }
    func testSearchDismissalAndForegroundInterruption() {
        launch("search")
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("slow\n")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(field.exists)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["OBSOLETE TEST RESULT"].waitForExistence(timeout: 4))
        capture("12-search-dismissed-and-resumed")
    }
    func testSearchInterruptedWhilePendingThenReplaced() {
        launch("search")
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("slow\n")
        XCTAssertTrue(app.buttons["Cancel search"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        app.buttons["Clear search"].tap(); field.tap(); field.typeText("cafe\n")
        XCTAssertTrue(app.staticTexts["Test cafe result for cafe"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["OBSOLETE TEST RESULT"].waitForExistence(timeout: 4))
        capture("15-search-background-interruption-replaced")
    }
    func testLibraryCreatesAndMovesPinBeforeSaving() {
        launch("empty", narrow: false)
        openLibrary()
        app.buttons["library.category.pins"].tap()
        app.buttons["library.add.pins"].tap()
        let editor = app.navigationBars["Save pin"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        XCTAssertFalse(editor.buttons["Save"].isEnabled)
        app.buttons["Expand map"].tap()
        let map = app.navigationBars["Place pin"]
        XCTAssertTrue(map.waitForExistence(timeout: 8))
        let pin = app.descendants(matching: .any)["pin.editorSelection"].firstMatch
        XCTAssertFalse(pin.exists)
        for offset in [CGVector(dx: 0.38, dy: 0.41), CGVector(dx: 0.62, dy: 0.56)] {
            let tap = app.coordinate(withNormalizedOffset: offset)
            tap.tap()
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertEqual(pin.frame.midX, tap.screenPoint.x, accuracy: 6)
            XCTAssertEqual(pin.frame.midY, tap.screenPoint.y, accuracy: 6)
        }
        capture("library-pin-position")
        map.buttons["Done"].tap()
        let field = app.textFields["Pin name"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Corner cafe")
        XCTAssertTrue(editor.buttons["Save"].isEnabled)
        editor.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Corner cafe"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testLibraryEmptyState() {
        launch("empty")
        openLibrary()
        assertEmptyFavorites()
        capture("13-library-empty")

        let add = app.buttons["library.add.favorites"]
        add.tap()
        let addPin = app.buttons["Add favorite pin"]
        XCTAssertTrue(addPin.waitForExistence(timeout: 5))
        addPin.tap()
        let pinEditor = app.navigationBars["Save pin"]
        XCTAssertTrue(pinEditor.waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches["Add to Favorites"].value as? String, "1")
        pinEditor.buttons["Cancel"].tap()
        XCTAssertTrue(pinEditor.waitForNonExistence(timeout: 5))

        add.tap()
        app.buttons["Create a route"].tap()
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 5))
        openLibrary()
        for (category, empty) in [("pins", "No pins"), ("routes", "No routes"), ("areas", "No areas"), ("favorites", "No favorites yet")] {
            let selector = app.buttons["library.category." + category]
            XCTAssertTrue(selector.waitForExistence(timeout: 5))
            selector.tap()
            XCTAssertTrue(app.staticTexts[empty].waitForExistence(timeout: 5))
            let action = app.buttons["library.add." + category]
            XCTAssertTrue(action.isEnabled && action.isHittable)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            XCTAssertGreaterThanOrEqual(action.frame.width, 44)
            XCTAssertFalse(app.buttons["All reminders"].exists)
            XCTAssertFalse(app.buttons["Trip history"].exists)
        }
    }
    func testLibraryLongNamesLargeDark() {
        launch("idle", large: true, dark: true, fallback: true)
        openLibrary()
        let longItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test botanical garden'")).firstMatch
        XCTAssertTrue(longItem.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(longItem.frame.width, 180)
        capture("14-library-long-names-largest-text")
        app.descendants(matching: .any).matching(identifier: "library.category").firstMatch.tap()
        app.buttons["Routes"].tap()
        XCTAssertTrue(longItem.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(longItem.frame.width, 180)
        // Bring the saved route itself into view before accepting its screenshot.
        for _ in 0..<4 {
            if longItem.isHittable && longItem.frame.minY < 300 { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(longItem.isHittable)
        capture("14b-library-long-route-largest-text")
    }
    private func openLibrary() {
        app.tabBars.buttons["Library"].tap()
    }
}

extension ElsepinFlowUITests {
    func testMinimizeSwitchComesBeforePresetAndAppearanceCardOpensAtOuterEdge() {
        launch("home-solid-pin-layout", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        let card = revealLayoutElement(app.buttons["settings.appearance"], towardTop: true)
        let appearance = app.navigationBars["Appearance"]
        XCTAssertGreaterThanOrEqual(card.frame.height, 44)
        XCTAssertFalse(app.buttons["settings.minimize.toggle"].exists)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        appearance.buttons.firstMatch.tap()

        let row = revealLayoutElement(app.buttons["settings.minimize"])
        XCTAssertEqual(row.value as? String, "Off")
        let enabled = openMinimizeSettings()
        let preset = app.buttons["mapInterface.preset"]
        XCTAssertTrue(preset.isHittable)
        XCTAssertLessThanOrEqual(enabled.frame.maxY, preset.frame.minY + 1)
        setMinimizeEnabled(true, using: enabled)
        app.navigationBars["Minimize UI"].buttons.firstMatch.tap()
        XCTAssertEqual(revealLayoutElement(row).value as? String, "On")

        setMinimizeEnabled(false, using: openMinimizeSettings())
        app.navigationBars["Minimize UI"].buttons.firstMatch.tap()
        XCTAssertEqual(revealLayoutElement(row).value as? String, "Off")
    }

    func testPanelShortcutsReorderAndRemoveWithoutPersistentDeleteButtons() {
        launch("home-solid", narrow: false, guidedCapture: true)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["Panel shortcuts"]).tap()
        let navigation = app.navigationBars["Panel shortcuts"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))

        XCTAssertFalse(app.descendants(matching: .any)["panelShortcuts.current.saved"].firstMatch.exists)
        captureLayout("settings-shortcuts-available", app.screenshot())
        app.buttons["Speed"].tap()
        // The decorative icon inherits the identifier too. The text owns the
        // full-width row hit area and is the surface that receives swipe actions.
        let speed = app.staticTexts["panelShortcuts.current.speed"].firstMatch
        let joystick = app.staticTexts["panelShortcuts.current.joystick"].firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(speed.frame.width, app.frame.width * 0.75)
        func assertNoDeleteControls() {
            let deletes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
                                                            "Delete", "Remove"))
            XCTAssertFalse(deletes.firstMatch.exists)
        }
        XCTAssertTrue(speed.isHittable)
        XCTAssertTrue(joystick.isHittable)
        XCTAssertLessThan(joystick.frame.midY, speed.frame.midY)
        captureLayout("settings-shortcuts-added", app.screenshot())
        assertNoDeleteControls()
        app.buttons["Pause / Continue"].tap()
        let pause = app.staticTexts["panelShortcuts.current.pause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pause / Continue"].exists)
        captureLayout("settings-shortcuts-full", app.screenshot())
        pause.swipeLeft()
        let removePause = app.buttons["Remove"]
        if removePause.exists { removePause.tap() }
        XCTAssertTrue(pause.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pause / Continue"].waitForExistence(timeout: 5))

        navigation.buttons["Edit"].tap()
        XCTAssertTrue(navigation.buttons["Done"].waitForExistence(timeout: 5))
        assertNoDeleteControls()
        let reorder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ AND label CONTAINS[c] %@",
                                                        "Reorder", "Joystick")).firstMatch
        XCTAssertTrue(reorder.waitForExistence(timeout: 5))
        let destination = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ AND label CONTAINS[c] %@",
                                                            "Reorder", "Speed")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertTrue(reorder.isHittable && destination.isHittable)
        captureLayout("settings-shortcuts-edit", app.screenshot())
        // Stay in the drag handle column and cross the destination row's midpoint.
        let belowSpeed = destination.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        reorder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.3, thenDragTo: belowSpeed, withVelocity: .slow, thenHoldForDuration: 0)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            speed.exists && joystick.exists && speed.frame.midY < joystick.frame.midY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed)
        navigation.buttons["Done"].tap()
        XCTAssertTrue(navigation.buttons["Edit"].waitForExistence(timeout: 5))
        XCTAssertLessThan(speed.frame.midY, joystick.frame.midY)
        assertNoDeleteControls()
        captureLayout("settings-shortcuts-reordered", app.screenshot())

        app.terminate()
        app.launchArguments.append("--preserve-panel-shortcuts")
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        revealLayoutElement(app.buttons["Panel shortcuts"]).tap()
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
        XCTAssertTrue(speed.isHittable && joystick.isHittable)
        XCTAssertLessThan(speed.frame.midY, joystick.frame.midY)
        assertNoDeleteControls()
        captureLayout("settings-shortcuts-reopened", app.screenshot())

        speed.swipeLeft()
        let remove = app.buttons["Remove"]
        if remove.exists { remove.tap() }
        XCTAssertTrue(speed.waitForNonExistence(timeout: 5))
        joystick.swipeLeft()
        XCTAssertFalse(remove.exists)
        XCTAssertTrue(joystick.isHittable)
    }

    @discardableResult
    private func openMinimizeSettings() -> XCUIElement {
        let navigation = app.navigationBars["Minimize UI"]
        if !navigation.exists { revealLayoutElement(app.buttons["settings.minimize"]).tap() }
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))
        let row = revealLayoutElement(app.switches["mapInterface.enabled"].firstMatch, towardTop: true)
        return nativeSwitch(in: row)
    }

    private func nativeSwitch(in row: XCUIElement) -> XCUIElement {
        let child = row.descendants(matching: .switch).firstMatch
        return child.exists ? child : row
    }

    private func setMinimizeEnabled(_ enabled: Bool, using toggle: XCUIElement) {
        let control = nativeSwitch(in: toggle)
        let value = enabled ? "1" : "0"
        XCTAssertTrue(control.isHittable && control.isEnabled)
        if control.value as? String != value {
            XCTAssertEqual(control.value as? String, enabled ? "0" : "1")
            // Resolve the switch once. On a native switch drag the thumb
            // to the other end. A stationary press can end without toggling.
            let bounds = app.frame
            let frame = control.frame
            guard !frame.isEmpty, bounds.contains(frame) else {
                XCTFail("Minimize switch is outside the visible app: \(frame)")
                return
            }
            // Some runtimes expose only the full row, with the switch at its trailing edge.
            let fraction: CGFloat = frame.width > 100 ? 0.9 : (enabled ? 0.25 : 0.75)
            let x = frame.minX + fraction * frame.width
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let thumb = origin.withOffset(CGVector(dx: x - bounds.minX, dy: frame.midY - bounds.minY))
            if frame.width > 100 {
                thumb.tap()
            } else {
                let opposite = origin.withOffset(CGVector(dx: frame.maxX - fraction * frame.width - bounds.minX,
                                                          dy: frame.midY - bounds.minY))
                thumb.press(forDuration: 0.1, thenDragTo: opposite)
            }
            // Read immediately. Waiting for XCTest's first poll before querying a
            // rebuilding list can spend the entire budget on a single snapshot.
            let deadline = ProcessInfo.processInfo.systemUptime + 6
            let observed = control.value as? String
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            print("MINIMIZE_SWITCH target=\(value) first=\(observed ?? "nil") readSeconds=\(6 - remaining)")
            guard remaining > 0 else {
                XCTFail("Switch read exceeded six seconds. Expected \(value), observed \(observed ?? "nil")")
                return
            }
            if observed != value {
                let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: control)
                XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: remaining), .completed)
            }
        }
        XCTAssertEqual(control.value as? String, value)
    }

    func testMinimalMapRetainsActiveRouteStatusPauseAndStopAndRestoresTools() {
        launch("moving", narrow: false, cellular: false)
        let map = app.tabBars.buttons["Map"]
        let following = app.staticTexts["Following route"]
        let directions = app.buttons["map.routeInstruction"]
        let options = app.buttons["Map options"]
        let follow = app.buttons["map.follow"]
        let status = app.descendants(matching: .any).matching(identifier: "map.connectionStatus").firstMatch
        XCTAssertTrue(following.waitForExistence(timeout: 10))
        XCTAssertTrue(directions.isHittable)
        XCTAssertTrue(options.isHittable)
        XCTAssertTrue(follow.isHittable)

        app.tabBars.buttons["Settings"].tap()
        let initial = openMinimizeSettings()
        XCTAssertEqual(initial.value as? String, "0")
        captureLayout("minimal-map-settings-off", app.screenshot())
        setMinimizeEnabled(true, using: initial)
        captureLayout("minimal-map-settings-on", app.screenshot())
        map.tap()
        XCTAssertTrue(directions.waitForNonExistence(timeout: 5))
        XCTAssertFalse(options.exists)
        XCTAssertFalse(follow.exists)
        let connected = NSPredicate(format: "label == %@", "Location update sent")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: connected, object: status)],
                                      timeout: 5), .completed)
        XCTAssertTrue(status.isHittable)
        reachable("session.pause")
        reachable("session.stop")
        capture("minimal-map-active-route")

        app.buttons["session.pause"].tap()
        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Resume'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        resume.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Pause'"))
            .firstMatch.waitForExistence(timeout: 10))

        app.tabBars.buttons["Settings"].tap()
        let enabled = openMinimizeSettings()
        XCTAssertEqual(enabled.value as? String, "1")
        setMinimizeEnabled(false, using: enabled)
        map.tap()
        XCTAssertTrue(directions.waitForExistence(timeout: 5))
        XCTAssertTrue(options.isHittable)
        XCTAssertTrue(follow.isHittable)

        app.tabBars.buttons["Settings"].tap()
        let restored = openMinimizeSettings()
        XCTAssertEqual(restored.value as? String, "0")
        setMinimizeEnabled(true, using: restored)
        map.tap()
        XCTAssertTrue(directions.waitForNonExistence(timeout: 5))
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    func testSimpleMapPreviewDismissAndAdvancedToolsStayOutOfTheWay() {
        launch("home-solid-pin-layout", narrow: true)
        openInterfaceScale()
        let viewPicker = app.segmentedControls["appearance.mapView"]
        XCTAssertTrue(revealLayoutElement(viewPicker, towardTop: true).waitForExistence(timeout: 5))
        XCTAssertTrue(viewPicker.buttons["Advanced"].isSelected, "Advanced stays the conservative default")
        viewPicker.buttons["Simple"].tap()
        XCTAssertTrue(viewPicker.buttons["Simple"].isSelected)
        captureLayout("simple-map-appearance-picker", app.screenshot())

        let map = app.tabBars.buttons["Map"]
        map.tap()
        XCTAssertTrue(app.staticTexts["Tap the map to choose a place."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["map.whereTo"].isHittable)
        XCTAssertTrue(app.buttons["map.follow"].isHittable)
        XCTAssertFalse(app.buttons["Map options"].exists, "Simple must not expose the advanced tool rail")
        XCTAssertFalse(app.buttons["map.favorite"].exists)
        captureLayout("simple-map-idle", app.screenshot())

        // This validation control uses the same explicit pin-selection path as
        // a map tap. Selection must preview only: no movement command.
        app.buttons["Select short address"].tap()
        let card = app.descendants(matching: .any)["simple.placeCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["simple.teleport"].isHittable)
        XCTAssertTrue(app.buttons["simple.route"].isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.buttons["Teleport"].exists, "The advanced tray action must not duplicate the card")
        XCTAssertFalse(app.staticTexts["simple.coordinates"].exists)
        XCTAssertLessThan(app.buttons["simple.route"].frame.midX, app.buttons["simple.teleport"].frame.midX)
        captureLayout("simple-map-place-card", app.screenshot())

        app.buttons["simple.dismiss"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Tap the map to choose a place."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.stop"].exists)

        // Search reaches the same card, not the advanced action panel. The
        // validation banner covers the button's center, so tap its lower edge.
        let searchButton = app.buttons["map.whereTo"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 5))
        searchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        let query = app.textFields["route.searchField"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap()
        query.typeText("cafe\n")
        let result = app.staticTexts["Test cafe result for cafe"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Show pin"].exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertTrue(query.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["simple.save"].isHittable)
        captureLayout("simple-map-search-card", app.screenshot())

        // Save pin opens the compact naming card without losing the preview.
        app.buttons["simple.save"].tap()
        let quickEditor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(quickEditor.waitForExistence(timeout: 5))
        XCTAssertTrue((app.textFields["Pin name"].value as? String)?.isEmpty == false)
        XCTAssertTrue(app.buttons["pin.save"].isEnabled)
        captureLayout("simple-map-pin-editor", app.screenshot())
        app.buttons["pin.cancel"].tap()
        XCTAssertTrue(quickEditor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Cancel keeps the selected place")

        // This fixture has no device fix or held origin. A silent return is a failure.
        app.buttons["simple.route"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["simple.routePreview"].firstMatch.exists)
        captureLayout("simple-map-missing-origin", app.screenshot())
        XCTAssertFalse(app.buttons["session.stop"].exists, "Route here must not start movement")

        // The view choice persists. Existing saved presets stay untouched
        // (covered by the portable preference tests).
        app.terminate()
        app.launchArguments.append("--preserve-map-interface")
        app.launch()
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Tap the map to choose a place."].waitForExistence(timeout: 10))
        openInterfaceScale()
        XCTAssertTrue(app.segmentedControls["appearance.mapView"].buttons["Simple"].isSelected)
        // Leave the shared simulator in the default Advanced view for later tests.
        app.segmentedControls["appearance.mapView"].buttons["Advanced"].tap()
    }

    private func selectSimpleView() {
        openInterfaceScale()
        let picker = revealLayoutElement(app.segmentedControls["appearance.mapView"], towardTop: true)
        picker.buttons["Simple"].tap()
        app.tabBars.buttons["Map"].tap()
        XCTAssertTrue(app.staticTexts["Tap the map to choose a place."].waitForExistence(timeout: 5))
    }

    func testSimplePreviewRejectsLateDirectionsAndKeepsStop() {
        launch("home-simple-preview", dark: true, narrow: false, cellular: false)
        selectSimpleView()
        app.buttons["Origin"].tap()
        app.buttons["simple.teleport"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let holding = app.descendants(matching: .any)["simple.holdingCard"].firstMatch
        XCTAssertTrue(holding.waitForExistence(timeout: 10))
        let preview = app.descendants(matching: .any)["simple.routePreview"].firstMatch
        let route = app.buttons["simple.route"]
        let finish = app.buttons["Return route"]
        func begin() {
            app.buttons["Point A"].tap()
            XCTAssertTrue(route.waitForExistence(timeout: 5))
            route.tap()
            XCTAssertTrue(finish.waitForExistence(timeout: 5))
        }
        begin()
        app.buttons["simple.dismiss"].tap()
        finish.tap()
        XCTAssertTrue(holding.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)

        begin()
        app.buttons["Point B"].tap()
        app.buttons["Fail route"].tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
        XCTAssertTrue(route.isHittable)
        XCTAssertFalse(app.navigationBars["Plan a route"].exists)

        route.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["route.preparedName"].label, "Point B")
        XCTAssertTrue(app.buttons["Start route"].isHittable)
        XCTAssertTrue(app.buttons["Discard route preview"].isHittable)
        reachable("session.stop")
        XCTAssertFalse(app.buttons["session.pause"].exists)
        captureLayout("simple-map-held-route-preview", app.screenshot())
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    private func saveAndReadPin(_ name: String, coordinates: String, evidence: String) {
        // Query the editor container directly while the result sheet closes.
        let editor = app.otherElements.matching(identifier: "pin.quickEditor").firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["Pin name"].value as? String, name)
        XCTAssertFalse(app.staticTexts[coordinates].exists)
        XCTAssertFalse(app.staticTexts["name.limit"].exists)
        captureLayout(evidence, app.screenshot())
        app.buttons["pin.save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
    }

    private func verifyPinOnDisk(_ expected: String) {
        app.terminate()
        app.launchArguments.append("--read-saved-pins")
        app.launch()
        let stored = app.staticTexts["validation.storedPins"]
        XCTAssertTrue(stored.waitForExistence(timeout: 10))
        XCTAssertEqual(stored.label, expected)
    }

    func testCoordinatesRequireExplicitOptIn() {
        launch("home-solid-pin-layout", narrow: false)
        openInterfaceScale()
        let picker = revealLayoutElement(app.segmentedControls["appearance.mapView"], towardTop: true)
        picker.buttons["Simple"].tap()
        let toggle = revealLayoutElement(app.switches["appearance.showCoordinates"])
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        app.tabBars.buttons["Map"].tap()
        app.buttons["Select short address"].tap()
        XCTAssertTrue(app.staticTexts["simple.coordinates"].waitForExistence(timeout: 5))
        app.buttons["simple.save"].tap()
        XCTAssertTrue(app.staticTexts["pin.coordinates"].waitForExistence(timeout: 5))
        captureLayout("pin-opt-in-coordinates", app.screenshot())
        app.buttons["pin.cancel"].tap()
    }

    func testSimpleMapSavesPinAtSelectedLocation() {
        launch("home-solid-pin-layout", narrow: false)
        selectSimpleView()
        app.buttons["Select short address"].tap()
        app.buttons["simple.save"].tap()
        saveAndReadPin("Oak entrance", coordinates: "40.76800, -73.98100", evidence: "simple-save-pin")
        XCTAssertFalse(app.buttons["session.stop"].exists)
        verifyPinOnDisk("Oak entrance 40.76800, -73.98100")
    }

    func testAlongRouteSavePinPreservesRouteAndLocation() {
        launch("route-search-coverage", narrow: false, routeBrowserFixture: true)
        let pause = app.buttons["session.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        app.buttons["validation.routeBrowser"].tap()
        app.buttons["Coffee"].tap()
        let result = app.buttons.matching(identifier: "routeSearch.result")
            .matching(NSPredicate(format: "label CONTAINS 'Middle cafe'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        let save = app.buttons["routeSearch.savePin"].firstMatch
        XCTAssertTrue(save.isEnabled && save.isHittable)
        captureLayout("along-route-pin-actions", app.screenshot())
        let opened = ProcessInfo.processInfo.systemUptime
        save.tap()
        saveAndReadPin("Middle cafe", coordinates: "40.76200, -73.79100", evidence: "along-route-save-pin")
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertTrue(pause.label.contains("Resume"))
        XCTAssertTrue(pause.isHittable && app.buttons["session.stop"].isHittable)
        print("ALONG_ROUTE_PIN_ROUND_TRIP seconds=\(ProcessInfo.processInfo.systemUptime - opened)")
        captureLayout("along-route-saved-still-paused", app.screenshot())
        XCTAssertFalse(app.buttons["Hold location and add stop"].exists)
        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
        verifyPinOnDisk("Middle cafe 40.76200, -73.79100")
    }

    func testCompactPhoneSavePinKeepsFieldsAndActionsAboveKeyboard() {
        launch("home-solid-pin-layout", narrow: true)
        app.buttons["Select short address"].tap()
        let star = app.buttons["simple.save"]
        XCTAssertTrue(star.waitForExistence(timeout: 10))
        expectFavoriteValue("Not favorited", on: star)
        captureLayout("compact-save-pin-preview", app.screenshot())
        star.tap()
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let card = app.descendants(matching: .any)["pin.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Save pin must present a compact card")
        XCTAssertLessThanOrEqual(card.frame.height, window.frame.height * 0.35,
            "Save pin must stay about a quarter of the screen")
        XCTAssertGreaterThan(card.frame.minY, window.frame.height * 0.2,
            "The map must remain visible above the card")
        XCTAssertTrue(app.buttons["pin.save"].isHittable)
        XCTAssertTrue(app.buttons["pin.cancel"].isHittable)
        let pinName = app.textFields["Pin name"]
        XCTAssertEqual(pinName.value as? String, "Oak entrance")
        pinName.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        let keyboardTop = keyboard.frame.minY
        XCTAssertTrue(pinName.isHittable)
        XCTAssertLessThanOrEqual(pinName.frame.maxY, keyboardTop)
        for id in ["pin.favorite", "pin.save", "pin.cancel"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable, id)
            let frame = button.frame
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44, id)
            XCTAssertLessThanOrEqual(frame.maxY, keyboardTop, id)
        }
        XCTAssertTrue(app.buttons["pin.save"].isEnabled)
        captureLayout("compact-save-pin-keyboard", app.screenshot())
        let favorite = app.buttons["pin.favorite"]
        expectFavoriteValue("0", on: favorite)
        favorite.tap()
        expectFavoriteValue("1", on: favorite)
        app.buttons["pin.cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(star.isHittable)
        expectFavoriteValue("Not favorited", on: star)
        XCTAssertEqual(star.label, "Save pin")
        captureLayout("compact-save-pin-cancelled", app.screenshot())
        star.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        expectFavoriteValue("0", on: favorite)
        captureLayout("compact-save-pin-reopened", app.screenshot())
        let handle = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
        let partial = handle.withOffset(CGVector(dx: 0, dy: card.frame.height * 0.28))
        handle.press(forDuration: 0.15, thenDragTo: partial, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(editor.exists)
        XCTAssertEqual(pinName.value as? String, "Oak entrance")
        handle.press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        expectFavoriteValue("Not favorited", on: star)
        XCTAssertEqual(star.label, "Save pin")
        star.tap()
        expectFavoriteValue("0", on: favorite)
        favorite.tap()
        app.buttons["pin.save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        expectFavoriteValue("Favorited", on: star)
        XCTAssertEqual(star.label, "Edit pin")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testSimpleMapKeepsPausedRoutePauseAndStopThroughViewSwitches() {
        launch("paused", narrow: false, cellular: false)
        openInterfaceScale()
        let viewPicker = revealLayoutElement(app.segmentedControls["appearance.mapView"], towardTop: true)
        viewPicker.buttons["Simple"].tap()
        let map = app.tabBars.buttons["Map"]
        map.tap()

        let pause = app.buttons["session.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        reachable("session.pause")
        reachable("session.stop")
        assertDirectionsOnly()
        XCTAssertFalse(app.buttons["route.targetSpeed"].exists)
        reachable("route.actions")
        XCTAssertTrue(app.staticTexts["route.destinationName"].exists)
        XCTAssertFalse(app.buttons["route.destinationName"].exists)
        captureLayout("simple-map-active-route", app.screenshot())

        // Switch to Advanced and back without ending the route.
        openInterfaceScale()
        app.segmentedControls["appearance.mapView"].buttons["Advanced"].tap()
        map.tap()
        XCTAssertTrue(app.buttons["map.follow"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["route.recentSpeed"].exists)
        XCTAssertFalse(app.buttons["route.targetSpeed"].exists)
        reachable("route.actions")
        reachable("session.pause")
        reachable("session.stop")
        XCTAssertFalse(app.descendants(matching: .any)["simple.placeCard"].firstMatch.exists)

        openInterfaceScale()
        app.segmentedControls["appearance.mapView"].buttons["Simple"].tap()
        map.tap()
        reachable("session.pause")
        reachable("session.stop")

        confirmStop()
        XCTAssertTrue(app.buttons["session.stop"].waitForNonExistence(timeout: 10))
    }

    private func tapRouteDetailsMenuItem() {
        // The map has a second "Route details" action. Restrict the target to the
        // presented menu and tap the rendered cell center. UIKit can report an
        // invalid activation point while its menu is tracking the moving card.
        let details = app.collectionViews.buttons["Route details"].firstMatch
        guard details.waitForExistence(timeout: 15) else {
            XCTFail("Route menu did not open")
            return
        }
        let cell = details.frame
        let bounds = app.frame
        guard !cell.isEmpty, bounds.contains(cell), details.isEnabled else {
            XCTFail("Route details is not visible and enabled")
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: cell.midX - bounds.minX, dy: cell.midY - bounds.minY)).tap()
    }

    func testPausedRouteCanAddAStopAheadAndChangeItsWait() {
        launch("moving", narrow: false, cellular: false)
        let pause = app.buttons["session.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        pause.tap()
        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label CONTAINS 'Resume'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        app.buttons["route.actions"].tap()
        tapRouteDetailsMenuItem()
        let trip = app.navigationBars["Your route"]
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        let ahead = routeControl(app.buttons["Add stop ahead"])
        XCTAssertLessThan(ahead.frame.maxY, app.buttons["End route"].frame.minY)
        captureLayout("live-add-ahead-button", app.screenshot())
        XCTAssertTrue(ahead.isEnabled, "A connected paused route must allow a stop ahead")
        ahead.tap()
        let add = app.navigationBars["Add stop ahead"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Hold location and edit"].exists)
        let position = app.sliders["Stop position along route"]
        XCTAssertTrue(position.isHittable && position.isEnabled)
        XCTAssertTrue(app.buttons["Choose pause on full-screen map"].isHittable)
        XCTAssertTrue(app.staticTexts["Wait: 1 min"].exists)
        captureLayout("live-add-ahead", app.screenshot())
        add.buttons["Add"].tap()
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        // The new row is above Add stop ahead. A pushed editor can return
        // to the same scroll offset, with that row just outside the list.
        let wait = routeControl(app.buttons["Wait at Stop 1, 1 min"], towardTopWhenMissing: true)
        XCTAssertTrue(wait.isEnabled)
        XCTAssertTrue(app.buttons["Continue route"].isEnabled, "Adding a stop must leave travel paused")
        captureLayout("live-added-stop-paused", app.screenshot())
        wait.tap()
        let editor = app.navigationBars["Wait at stop"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        app.buttons["Pass through without waiting"].tap()
        editor.buttons["Done"].tap()
        let changed = app.buttons["Wait at Stop 1, Pass through"]
        XCTAssertTrue(changed.waitForExistence(timeout: 8))
        _ = routeControl(changed)
        XCTAssertFalse(wait.exists, "Changing the wait should replace the one-minute value")
        XCTAssertTrue(app.buttons["Continue route"].isEnabled, "Changing a wait must leave travel paused")
        captureLayout("live-wait-updated", app.screenshot())
        trip.buttons["Done"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["session.stop"].isHittable)
    }

    func testCompactRouteDestinationIsPassiveAndMenuOpensDetails() {
        launch("moving", narrow: false, cellular: false)
        let name = app.staticTexts["route.destinationName"]
        XCTAssertTrue(name.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["route.destinationName"].exists)
        let full = name.label
        XCTAssertFalse(full.isEmpty)
        XCTAssertLessThanOrEqual(name.frame.height, 30,
            "A compact destination label keeps the card's usual one-line height")
        XCTAssertGreaterThan(name.frame.width, 60, "The label keeps its neighboring buttons")
        XCTAssertTrue(app.buttons["session.pause"].exists)
        XCTAssertTrue(app.buttons["session.stop"].exists)
        XCTAssertTrue(app.staticTexts["route.activeStatus"].exists)
        XCTAssertFalse(app.buttons["route.gapSpeed"].exists)
        XCTAssertFalse(app.buttons["route.targetSpeed"].exists)
        captureLayout("compact-route-name-one-line", app.screenshot())

        name.tap()
        XCTAssertFalse(app.navigationBars["Your route"].waitForExistence(timeout: 1))
        XCTAssertTrue(app.buttons["session.pause"].isHittable)
        XCTAssertTrue(app.buttons["session.stop"].isHittable)
        app.buttons["route.actions"].tap()
        tapRouteDetailsMenuItem()
        XCTAssertTrue(app.navigationBars["Your route"].waitForExistence(timeout: 10),
                      "Only Route details opens the planner from the active card")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", full)).firstMatch.exists,
                      "The full unabridged name remains available in details")
        let end = app.buttons["End route"]
        let pause = app.buttons["Pause route"]
        XCTAssertTrue(end.waitForExistence(timeout: 4))
        XCTAssertTrue(pause.waitForExistence(timeout: 4))
        XCTAssertLessThan(end.frame.midX, pause.frame.midX)
        XCTAssertGreaterThan(pause.frame.width, end.frame.width)
        XCTAssertFalse(app.buttons["Mode & speed"].exists)
        captureLayout("compact-route-name-details", app.screenshot())
        let leg = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Movement to ")).firstMatch
        routeControl(leg).tap()
        let edit = app.alerts["Edit this route?"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(edit.buttons["Hold location and edit"].isHittable)
        captureLayout("active-route-edit-confirmation", app.screenshot())
        edit.buttons["Cancel"].tap()
        XCTAssertTrue(edit.waitForNonExistence(timeout: 4))
        XCTAssertTrue(pause.isHittable)
        XCTAssertTrue(end.isHittable)
    }

    func testCustomMinimizedMapPresetRetainsSelectedMapOptionsAfterRelaunch() {
        launch("home-solid-pin-layout", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.minimize"]).tap()
        let name = "Map options only"
        revealLayoutElement(app.buttons["mapInterface.newPreset"], towardTop: true).tap()
        let alert = app.alerts["New preset"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertEqual(alert.textFields.count, 1)
        let nameField = alert.textFields.firstMatch
        XCTAssertTrue(nameField.isHittable)
        nameField.tap()
        nameField.typeText(name)
        alert.buttons["Create"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        let group = app.descendants(matching: .any).matching(identifier: "mapInterface.group.tools").firstMatch
        revealLayoutElement(group).tap()
        let layers = revealLayoutElement(app.switches["mapInterface.option.layers"])
        XCTAssertEqual(layers.value as? String, "0")
        layers.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(layers.value as? String, "1")
        let enabled = revealLayoutElement(app.switches["mapInterface.enabled"], towardTop: true)
        XCTAssertEqual(enabled.value as? String, "0")
        enabled.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()

        let map = app.tabBars.buttons["Map"]
        func assertOnlyMapOptions() {
            XCTAssertTrue(map.waitForExistence(timeout: 10))
            if !map.isSelected { map.tap() }
            reachable("Map options")
            XCTAssertFalse(app.buttons["map.follow"].exists)
            XCTAssertFalse(app.buttons["map.whereTo"].exists)
            app.buttons["Map options"].tap()
            let standard = app.buttons["Standard"]
            XCTAssertTrue(standard.waitForExistence(timeout: 5))
            standard.tap()
            XCTAssertTrue(app.buttons["Map options"].isHittable)
        }
        assertOnlyMapOptions()

        app.terminate()
        app.launchArguments.append("--preserve-map-interface")
        app.launch()
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
        assertOnlyMapOptions()
        app.tabBars.buttons["Settings"].tap()
        revealLayoutElement(app.buttons["settings.minimize"]).tap()
        let preset = revealLayoutElement(app.buttons["mapInterface.preset"], towardTop: true)
        XCTAssertTrue(preset.label.contains(name) || (preset.value as? String) == name)
    }

    func testMinimizeHelpIsSeparateAndOverviewOnlyWorksOnPreparedRoute() {
        launch("route-reconnect", narrow: false)
        app.tabBars.buttons["Settings"].tap()
        setMinimizeEnabled(true, using: openMinimizeSettings())
        let camera = app.descendants(matching: .any)["mapInterface.group.camera"].firstMatch
        revealLayoutElement(camera).tap()
        let overview = revealLayoutElement(app.switches["mapInterface.option.overview"])
        let overviewHelp = revealLayoutElement(app.buttons["mapInterface.help.overview"])
        XCTAssertEqual(overview.value as? String, "0")
        XCTAssertGreaterThanOrEqual(overviewHelp.frame.width, 44)
        XCTAssertGreaterThanOrEqual(overviewHelp.frame.height, 44)
        XCTAssertFalse(overviewHelp.frame.intersects(overview.frame))
        overviewHelp.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let explanation = app.alerts["Route overview"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        explanation.buttons["OK"].tap()
        XCTAssertEqual(overview.value as? String, "0")
        overview.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(overview.value as? String, "1")

        let jumps = app.descendants(matching: .any)["mapInterface.group.jumps"].firstMatch
        revealLayoutElement(jumps).tap()
        let jump = revealLayoutElement(app.switches["mapInterface.option.jump"])
        revealLayoutElement(app.buttons["mapInterface.help.jump"]).tap()
        let jumpHelp = app.alerts["Jump and undo"]
        XCTAssertTrue(jumpHelp.waitForExistence(timeout: 5))
        let window = jumpHelp.staticTexts.matching(NSPredicate(
            format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "10 seconds", "ten seconds"
        )).firstMatch
        XCTAssertTrue(window.exists)
        jumpHelp.buttons["OK"].tap()
        XCTAssertEqual(jump.value as? String, "0")

        XCTAssertFalse(app.buttons["mapInterface.previewState"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["mapInterface.preview"].firstMatch.exists)

        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test park loop")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        let show = app.buttons["Show route"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["map.follow"].exists)
        let liveOverview = app.buttons["Route overview"]
        let detail = app.buttons["Return to route detail"]
        let overviewReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (liveOverview.exists && liveOverview.isHittable && liveOverview.isEnabled)
                || (detail.exists && detail.isHittable && detail.isEnabled)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [overviewReady], timeout: 10), .completed)
        if detail.exists { detail.tap() }
        XCTAssertTrue(liveOverview.waitForExistence(timeout: 5))
        liveOverview.tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        detail.tap()
        XCTAssertTrue(liveOverview.waitForExistence(timeout: 5))
        XCTAssertTrue(start.exists)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testWhereToSearchTextFollowsInterfaceSize() throws {
        launch("home-solid", narrow: false)

        func searchResultHeight(_ size: String) throws -> Double {
            let search = app.buttons["map.whereTo"]
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            XCTAssertGreaterThanOrEqual(search.frame.height, 44)
            search.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            let bar = app.navigationBars["Where to?"]
            let field = app.textFields["route.searchField"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText("cafe\n")
            let result = app.buttons.matching(identifier: "placeSearch.result").firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 10))
            XCTAssertTrue(result.label.contains("Test cafe result for cafe"))
            let measured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (Double(result.value as? String ?? "") ?? 0) > 0
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [measured], timeout: 5), .completed)
            let height = try XCTUnwrap(Double(result.value as? String ?? ""))
            XCTAssertGreaterThanOrEqual(result.frame.height, 44)
            XCTAssertTrue(bar.buttons["Cancel"].isHittable)
            capture("where-to-" + size + "-01-results")
            result.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            let close = app.buttons["Close place actions"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertTrue(close.isHittable)
            XCTAssertGreaterThanOrEqual(close.frame.width, 44)
            XCTAssertGreaterThanOrEqual(close.frame.height, 44)
            XCTAssertTrue(app.staticTexts["Test cafe result for cafe"].exists)
            for (id, label) in [("showPin", "Show pin"), ("planRoute", "Plan route"), ("savePin", "Save pin")] {
                let action = app.buttons["placeSearch." + id]
                XCTAssertTrue(action.exists)
                XCTAssertEqual(action.label, label)
                XCTAssertTrue(action.isHittable)
                print("PLACE_ACTION \(size) \(id) \(action.frame)")
                XCTAssertGreaterThanOrEqual(action.frame.width, 44)
                XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            }
            capture("where-to-" + size + "-02-actions")
            XCTAssertFalse(app.buttons["session.stop"].exists)
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            XCTAssertTrue(result.isHittable)
            capture("where-to-" + size + "-03-results-return")
            bar.buttons["Cancel"].tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
            XCTAssertTrue(search.isHittable)
            capture("where-to-" + size + "-04-map")
            return height
        }

        openInterfaceScale()
        resetInterfaceScaleToStandard()
        app.tabBars.buttons["Map"].tap()
        let standard = try searchResultHeight("standard")
        openInterfaceScale()
        selectSmallInterfaceScale(towardTop: true)
        app.tabBars.buttons["Map"].tap()
        let small = try searchResultHeight("small")
        print("SEARCH_TEXT_HEIGHT small=\(small) standard=\(standard)")
        XCTAssertLessThan(small, standard, "Search result text heights: Small \(small) pt, Standard \(standard) pt")
    }

    func testExtraAndUltraCompactReducePreviewSpacing() {
        launch("home-professional-demo", narrow: false)
        openInterfaceScale()
        let decrease = app.buttons["Decrease interface size"]
        let title = app.staticTexts["appearance.previewTitle"]
        let detail = app.staticTexts["appearance.previewDetail"]
        func previewGap() -> CGFloat {
            let titleBottom = revealLayoutElement(title, towardTop: true).frame.maxY
            return detail.frame.minY - titleBottom
        }

        resetInterfaceScaleToStandard()
        revealLayoutElement(decrease, towardTop: true).tap()
        expectInterfaceScale("Small", towardTop: true)
        revealLayoutElement(decrease, towardTop: true).tap()
        expectInterfaceScale("Compact", towardTop: true)
        // Reading the preview scrolls to the top. Its size controls are
        // farther down the list, sometimes underneath the floating tab bar.
        let compactGap = previewGap()
        revealLayoutElement(decrease).tap()
        expectInterfaceScale("Extra compact", towardTop: true)
        let extraGap = previewGap()
        revealLayoutElement(decrease).tap()
        expectInterfaceScale("Ultra compact", towardTop: true)
        XCTAssertLessThan(extraGap, compactGap)
        XCTAssertLessThan(previewGap(), extraGap)
        _ = revealLayoutElement(decrease)
        XCTAssertFalse(decrease.isEnabled)
        XCTAssertGreaterThanOrEqual(decrease.frame.height, 44)
    }

    func testInterfaceScaleUpdatesLayoutAcrossTabsAndPersists() {
        launch("home-professional-demo", narrow: false, retainedLibraryItem: true)
        let map = app.tabBars.buttons["Map"]
        let library = app.tabBars.buttons["Library"]
        let settings = app.tabBars.buttons["Settings"]
        let mapTitle = app.staticTexts["Where to next?"]
        openInterfaceScale()
        resetInterfaceScaleToStandard()
        map.tap()
        XCTAssertTrue(mapTitle.waitForExistence(timeout: 5))
        let standardMapHeight = mapTitle.frame.height

        library.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Riverside Park"].isHittable)
        revealLayoutElement(app.buttons["library.recentlyDeleted"]).tap()
        let deleted = app.navigationBars["Recently Deleted"]
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))

        openInterfaceScale()
        expectInterfaceScale("Standard", towardTop: true)
        let previewTitle = app.staticTexts["appearance.previewTitle"]
        let previewDetail = app.staticTexts["appearance.previewDetail"]
        _ = revealLayoutElement(previewTitle, towardTop: true)
        XCTAssertTrue(previewDetail.isHittable)
        let standardPreviewHeight = previewTitle.frame.height
        let standardGap = previewDetail.frame.minY - previewTitle.frame.maxY

        selectSmallInterfaceScale()
        XCTAssertTrue(settings.isSelected)
        XCTAssertTrue(app.navigationBars["Appearance"].exists)
        XCTAssertLessThan(revealLayoutElement(previewTitle, towardTop: true).frame.height, standardPreviewHeight)
        XCTAssertGreaterThan(previewDetail.frame.minY - previewTitle.frame.maxY, standardGap)
        capture("interface-scale-small-preview")

        map.tap()
        XCTAssertTrue(mapTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(map.isSelected)
        XCTAssertLessThan(mapTitle.frame.height, standardMapHeight)
        XCTAssertFalse(app.buttons["Saved"].exists)
        reachable("Joystick")

        library.tap()
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))
        XCTAssertTrue(library.isSelected)
        deleted.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        _ = revealLayoutElement(app.buttons["Riverside Park"], towardTop: true)

        settings.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        expectInterfaceScale("Small")
        app.terminate()
        app.launchArguments.append("--preserve-interface-scale")
        app.launch()

        openInterfaceScale()
        expectInterfaceScale("Small")
        XCTAssertLessThan(revealLayoutElement(previewTitle, towardTop: true).frame.height, standardPreviewHeight)
        revealLayoutElement(app.buttons["appearance.resetScale"]).tap()
        expectInterfaceScale("Standard", towardTop: true)
        XCTAssertEqual(revealLayoutElement(previewTitle, towardTop: true).frame.height, standardPreviewHeight, accuracy: 1)
    }

    func testInterfaceScalePreservesAccessibilityTextAndControls() {
        launch("home-appearance-accessibility", large: true, narrow: false)
        let currentSize = app.staticTexts["appearance.scaleTitle"]
        resetInterfaceScaleToStandard()
        let title = app.staticTexts["appearance.previewTitle"]
        let detail = app.staticTexts["appearance.previewDetail"]
        let originalHeight = revealLayoutElement(title, towardTop: true).frame.height
        let originalGap = detail.frame.minY - title.frame.maxY
        XCTAssertGreaterThanOrEqual(originalHeight, 44, "The preview should use the largest accessibility text size")

        let decrease = revealLayoutElement(app.buttons["Decrease interface size"])
        XCTAssertGreaterThanOrEqual(decrease.frame.height, 44)
        decrease.tap()
        XCTAssertEqual(revealLayoutElement(currentSize, towardTop: true).label, "Small")
        let smallHeight = revealLayoutElement(title).frame.height
        XCTAssertEqual(smallHeight, originalHeight, accuracy: 1)
        XCTAssertGreaterThan(detail.frame.minY - title.frame.maxY, originalGap)

        let reset = revealLayoutElement(app.buttons["appearance.resetScale"])
        XCTAssertTrue(reset.isEnabled)
        XCTAssertGreaterThanOrEqual(reset.frame.height, 44)
        reset.tap()
        XCTAssertEqual(revealLayoutElement(currentSize, towardTop: true).label, "Standard")
        XCTAssertEqual(revealLayoutElement(title, towardTop: true).frame.height, originalHeight, accuracy: 1)
    }

    @discardableResult
    private func expectStopPauseFinish(_ title: String) -> XCUIElement {
        let row = revealLayoutElement(app.buttons["appearance.stopPauseFinish"])
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", title), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed,
                       "Expected the Stop & Pause buttons menu to show \(title)")
        return row
    }

    private func selectStopPauseFinish(_ title: String, menuCapture: String? = nil) {
        let solid = app.buttons["Solid"].firstMatch
        let glass = app.buttons["Liquid Glass"].firstMatch
        XCTAssertTrue(solid.waitForExistence(timeout: 5))
        XCTAssertTrue(glass.waitForExistence(timeout: 5))
        if let menuCapture { captureLayout(menuCapture, app.screenshot()) }
        let choice = title == "Solid" ? solid : glass
        choice.tap()
        XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
        expectStopPauseFinish(title)
    }

    func testTravelGlassControlsAtLaunch() {
        launch("route-identity-glass", narrow: false, cellular: false, guidedCapture: true)
        let pause = waitForPlaybackAction("Pause")
        let stop = app.buttons["session.stop"]
        XCTAssertTrue(stop.isHittable)
        XCTAssertLessThan(stop.frame.maxX, pause.frame.minX)
        XCTAssertEqual(stop.frame.width / (stop.frame.width + pause.frame.width), 0.42, accuracy: 0.02)
        captureLayout("route-14-04-glass", app.screenshot())
        pause.tap()
        let resume = waitForPlaybackAction("Resume")
        XCTAssertTrue(resume.isHittable && stop.isHittable)
        captureLayout("route-14-03-glass-paused", app.screenshot())
        resume.tap()
        XCTAssertTrue(waitForPlaybackAction("Pause").isHittable)
        stop.tap()
        let alert = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        captureLayout("route-14-05-stop-confirmation", app.screenshot())
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 6))
        XCTAssertTrue(waitForPlaybackAction("Pause").isHittable)
    }

    func testTravelAppearanceAndLiveControls() {
        launch("route-identity-inspect", narrow: false, cellular: false, guidedCapture: true)
        let stop = app.buttons["session.stop"]
        @discardableResult
        func record(_ action: String, _ name: String) -> XCUIElement {
            let playback = waitForPlaybackAction(action)
            reachable("session.stop")
            let left = stop.frame
            let right = playback.frame
            XCTAssertLessThan(left.maxX, right.minX)
            XCTAssertEqual(left.midY, right.midY, accuracy: 2)
            XCTAssertEqual(left.width / (left.width + right.width), 0.42, accuracy: 0.02)
            XCTAssertGreaterThanOrEqual(min(left.height, right.height), 44)
            captureLayout(name, app.screenshot())
            return playback
        }

        record("Pause", "route-14-01-solid").tap()
        record("Resume", "route-14-02-solid-paused")
        openInterfaceScale()
        let finish = expectStopPauseFinish("Solid")
        XCTAssertFalse(app.segmentedControls["appearance.material"].exists)
        let icon = app.descendants(matching: .any)["appearance.appIcon"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        XCTAssertLessThan(icon.frame.midY, finish.frame.midY)
        XCTAssertLessThan(finish.frame.midY, app.segmentedControls["appearance.mapView"].frame.midY)
        captureLayout("route-15-01-appearance", app.screenshot())
        finish.tap()
        selectStopPauseFinish("Liquid Glass", menuCapture: "route-16-01-choices")
        captureLayout("route-16-02-glass-selected", app.screenshot())

        app.tabBars.buttons["Map"].tap()
        // A slow simulator can lose the paused session during the trip to
        // Settings. Exercise the actual recovery UI, never fake verification.
        let retry = app.buttons["Retry connection"]
        if retry.waitForExistence(timeout: 3) {
            XCTAssertTrue(app.staticTexts["Reconnecting keeps the trip paused."].exists)
            captureLayout("route-14-recovery", app.screenshot())
            retry.tap()
            let reconnect = app.alerts["Reconnect here?"]
            XCTAssertTrue(reconnect.waitForExistence(timeout: 6))
            reconnect.buttons["Send location"].tap()
        }
        record("Resume", "route-14-03-glass-paused").tap()
        record("Pause", "route-14-04-glass")
        stop.tap()
        let alert = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        captureLayout("route-14-05-stop-confirmation", app.screenshot())
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        record("Pause", "route-14-06-cancelled")
        openInterfaceScale()
        expectStopPauseFinish("Liquid Glass")
    }

    // Retain the test identifier used by the closeout workflow.
    func testSolidAndGlassChangeRenderedMapControlPreview() {
        launch("home-solid-pin-layout", narrow: false)
        openInterfaceScale()
        XCTAssertFalse(app.buttons["appearance.surfacePicker"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["appearance.surfacePreview"].exists)
        XCTAssertFalse(app.segmentedControls["appearance.material"].exists)
        expectStopPauseFinish("Solid").tap()
        selectStopPauseFinish("Liquid Glass")
        app.tabBars.buttons["Map"].tap()
        XCTAssertTrue(app.buttons["map.follow"].waitForExistence(timeout: 10))
        captureLayout("home-map-frosted", app.screenshot())
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        expectStopPauseFinish("Liquid Glass").tap()
        selectStopPauseFinish("Solid")
        capturePinVisibilitySettingsIfVisible()
        app.tabBars.buttons["Map"].tap()
        XCTAssertTrue(app.buttons["map.follow"].waitForExistence(timeout: 10))
        captureLayout("home-map-legacy-appearance", app.screenshot())
    }

    private func capturePinVisibilitySettingsIfVisible() {
        let range = app.sliders["Map pin size"]
        let list = app.collectionViews.firstMatch
        guard list.exists, list.isHittable else { return }
        for _ in 0..<2 where !range.isHittable {
            list.swipeUp()
        }
        if range.isHittable {
            captureLayout("saved-pin-visibility-settings", app.screenshot())
        }
    }

    private func openInterfaceScale() {
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        if !settings.isSelected { settings.tap() }
        let appearance = app.navigationBars["Appearance"]
        if !appearance.exists {
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            revealLayoutElement(app.buttons["settings.appearance"]).tap()
        }
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
    }

    private func expectInterfaceScale(_ title: String, towardTop: Bool = false) {
        // Resizing can move the title across the screen. A fixed swipe
        // direction can leave it under the floating tabs on every attempt.
        let currentSize = app.staticTexts["appearance.scaleTitle"]
        for _ in 0..<4 {
            if currentSize.exists && currentSize.isHittable { break }
            let scrollToTop = currentSize.exists && !currentSize.frame.isEmpty
                ? currentSize.frame.midY < app.frame.midY : towardTop
            let list = app.collectionViews.firstMatch
            if scrollToTop { list.swipeDown(velocity: .slow) }
            else { list.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(currentSize.exists && currentSize.isHittable, "Interface size is obscured")
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", title), object: currentSize)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed,
                       "Expected \(title), Interface size shows \(currentSize.label)")
    }

    private func resetInterfaceScaleToStandard() {
        let reset = revealLayoutElement(app.buttons["appearance.resetScale"])
        XCTAssertTrue(reset.isEnabled)
        reset.tap()
        expectInterfaceScale("Standard", towardTop: true)
    }

    private func selectSmallInterfaceScale(towardTop: Bool = false) {
        let decrease = revealLayoutElement(app.buttons["Decrease interface size"], towardTop: towardTop)
        XCTAssertTrue(decrease.isEnabled)
        decrease.tap()
        expectInterfaceScale("Small", towardTop: towardTop)
    }

    private func revealLayoutElement(_ element: XCUIElement, towardTop: Bool = false) -> XCUIElement {
        for _ in 0..<4 {
            if element.exists && element.isHittable { return element }
            let list = app.collectionViews.firstMatch
            if towardTop { list.swipeDown() } else { list.swipeUp() }
        }
        XCTAssertTrue(element.exists && element.isHittable, "Unreachable layout element: \(element)")
        return element
    }

    func testDroppedPinAddressSpacingAtStandardTextSize() {
        launch("home-solid-pin-layout", narrow: true)
        let toggle = app.buttons["map.pinAddressToggle"]
        let teleport = app.buttons["Teleport"]
        let card = app.descendants(matching: .any)["simple.placeCard"].firstMatch
        var collapsedHeight: CGFloat?
        for size in ["short", "long"] {
            app.buttons["Select " + size + " address"].tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 10))
            XCTAssertTrue(toggle.isHittable)
            let frame = toggle.frame
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44)
            let address = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
                size == "short" ? "12 Oak Street" : "1842 North Observatory")).firstMatch
            XCTAssertFalse(address.exists)
            if let collapsedHeight { XCTAssertEqual(card.frame.height, collapsedHeight, accuracy: 2) }
            else { collapsedHeight = card.frame.height }
            toggle.tap()
            XCTAssertTrue(address.waitForExistence(timeout: 5))
            XCTAssertTrue(teleport.isHittable)
            XCTAssertTrue(app.buttons["simple.route"].isHittable)
            XCTAssertLessThanOrEqual(address.frame.maxY, teleport.frame.minY)
            capture("dropped-pin-\(size)-address-expanded")
            toggle.tap()
            XCTAssertTrue(address.waitForNonExistence(timeout: 5))
        }
    }

    func testDroppedPinAddressSpacingAtLargestTextSize() {
        checkDroppedPinAddressSpacing(large: true)
        checkAddressOnlyPinScrolls()
    }

    private func checkDroppedPinAddressSpacing(large: Bool) {
        launch("home-solid-pin-layout", large: large, narrow: !large)
        let title = app.staticTexts["Oak entrance"]
        let teleport = app.buttons["Teleport"]
        let mapTab = app.tabBars.buttons["Map"]
        let shortAddress = app.staticTexts["12 Oak Street"]
        let longLabel = "1842 North Observatory Promenade, Riverside Botanical Garden, West Conservatory Entrance, Lower Hudson River Waterfront, New York, NY 10019"
        let longAddress = app.staticTexts.matching(NSPredicate(format: "label == %@", longLabel)).firstMatch

        app.buttons["Select short address"].tap()
        XCTAssertTrue(shortAddress.waitForExistence(timeout: 10))
        XCTAssertTrue(title.exists)
        let shortGap = shortAddress.frame.minY - title.frame.maxY
        let oneLineHeight = shortAddress.frame.height
        XCTAssertLessThanOrEqual(shortGap, 4)
        XCTAssertGreaterThan(oneLineHeight, 0)
        XCTAssertTrue(teleport.isHittable)
        let shortActionGap = teleport.frame.minY - shortAddress.frame.maxY
        capture("dropped-pin-short-address")

        app.buttons["Select long address"].tap()
        XCTAssertTrue(longAddress.waitForExistence(timeout: 10))
        let addressFrame = longAddress.frame
        XCTAssertGreaterThan(addressFrame.minY - title.frame.maxY, shortGap + 2)
        XCTAssertGreaterThan(addressFrame.height, oneLineHeight * (large ? 4 : 2))
        XCTAssertGreaterThanOrEqual(addressFrame.minY, app.frame.minY)
        XCTAssertTrue(teleport.isHittable)
        if large {
            let viewport = app.scrollViews["map.pinAddressDetails"]
            XCTAssertTrue(viewport.exists)
            verifyAddressBottomReachable(longAddress, in: viewport, above: teleport)
        } else {
            XCTAssertGreaterThanOrEqual(teleport.frame.minY - addressFrame.maxY, shortActionGap + 8)
        }
        XCTAssertTrue(mapTab.isHittable)
        XCTAssertLessThan(teleport.frame.maxY, mapTab.frame.minY)
        capture("dropped-pin-wrapped-address")
    }

    private func checkAddressOnlyPinScrolls() {
        let address = "940 North Observatory Promenade, Riverside Botanical Garden, Lower Hudson Waterfront, Reservoir Service Trail, North Arboretum Conservatory, Garden Education Annex, North River Research Campus, Manhattan Waterfront District, New York, NY 10019, Wren Gate"
        let details = app.scrollViews["map.pinAddressDetails"]
        let exactAddress = NSPredicate(format: "label == %@", address)
        let title = details.staticTexts.matching(exactAddress).firstMatch
        let teleport = app.buttons["Teleport"]

        app.buttons["Select address only"].tap()
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(exactAddress).count, 1)
        let initialBottom = title.frame.maxY
        XCTAssertGreaterThan(initialBottom, details.frame.maxY + 12, "Wren Gate should start below the viewport")
        XCTAssertTrue(teleport.isHittable)
        capture("dropped-pin-address-only-top")

        verifyAddressBottomReachable(title, in: details, above: teleport)
        XCTAssertLessThan(title.frame.maxY, initialBottom - 12)
        capture("dropped-pin-address-only-wren-gate")
    }

    private func verifyAddressBottomReachable(_ text: XCUIElement, in viewport: XCUIElement, above action: XCUIElement) {
        let viewportFrame = viewport.frame
        XCTAssertLessThanOrEqual(viewportFrame.maxY, action.frame.minY)
        let swipes = Int(ceil(text.frame.height / max(1, viewportFrame.height * 0.5))) + 2
        for _ in 0..<min(50, swipes) {
            if text.frame.maxY <= viewportFrame.maxY + 1 { break }
            viewport.swipeUp(velocity: .fast)
            XCTAssertTrue(action.isHittable)
        }
        XCTAssertLessThanOrEqual(text.frame.maxY, viewportFrame.maxY + 1, "The last line must scroll into view")
        XCTAssertGreaterThan(text.frame.maxY, viewportFrame.minY)
    }
}

extension ElsepinFlowUITests {
    func testPausedStopSkipsWaitOnlyAndArrivedDriveKeepsItsPlan() throws {
        launch("route-paused-stop", narrow: false, cellular: false)
        let stop = app.buttons["session.stop"]
        func record(_ stage: String) { captureLayout("paused-stop-" + stage, app.screenshot()) }
        func savedPlan() throws -> Data {
            let trips = try routeLibrarySnapshot()
            XCTAssertEqual(trips.count, 1)
            XCTAssertEqual(trips.first?["speedMPH"] as? Double, 90)
            let stops = try XCTUnwrap(trips.first?["stops"] as? [[String: Any]])
            XCTAssertEqual(stops.first?["waitSeconds"] as? Double, 45)
            return try JSONSerialization.data(withJSONObject: trips, options: [.sortedKeys])
        }
        let saved = try savedPlan()
        openLibrary()
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        app.buttons["Show route"].tap()
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        record("01-preview")
        start.tap()

        let proceed = app.buttons["Continue now"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 12))
        XCTAssertTrue(proceed.isHittable && proceed.isEnabled)
        record("02-waiting")
        waitForPlaybackAction("Pause").tap()
        let resume = waitForPlaybackAction("Resume")
        let skip = app.buttons["Skip wait"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        XCTAssertTrue(skip.isEnabled && skip.isHittable && stop.isHittable)
        XCTAssertFalse(proceed.exists)
        let paused = try readPlaybackTrace()
        let museum = try XCTUnwrap(paused.last)
        XCTAssertEqual(museum.latitude, 40.7705, accuracy: 0.000001)
        XCTAssertEqual(museum.longitude, -73.981, accuracy: 0.000001)
        record("03-paused")
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))
        XCTAssertFalse(proceed.exists)
        XCTAssertTrue(resume.isHittable && resume.isEnabled && stop.isHittable)
        record("04-wait-skipped")

        // Include a real held-location refresh at the default ten-second interval.
        observePlayback(for: 11)
        let held = try readPlaybackTrace(attachmentName: "paused-stop-held-confirmations")
        assertForegroundWait(expectedRefresh: "timed,paused")
        XCTAssertGreaterThan(held.count, paused.count)
        XCTAssertTrue(held.dropFirst(paused.count).allSatisfy { museum.distance(to: $0) < 0.01 })
        XCTAssertTrue(resume.isHittable && resume.isEnabled)
        let resumedAt = ProcessInfo.processInfo.systemUptime
        resume.tap()
        let arrived = app.staticTexts["Arrived"]
        XCTAssertTrue(arrived.waitForExistence(timeout: 12))
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        let completed = try readPlaybackTrace(attachmentName: "paused-stop-resumed-confirmations")
        let departure = try XCTUnwrap(completed.dropFirst(paused.count).first { museum.distance(to: $0) > 0.01 })
        XCTAssertGreaterThanOrEqual(departure.startedAt, resumedAt)
        let destination = try XCTUnwrap(completed.last)
        let heldThrough = ProcessInfo.processInfo.systemUptime + 11
        XCTAssertEqual(destination.latitude, 40.7705, accuracy: 0.000001)
        XCTAssertEqual(destination.longitude, -73.9802, accuracy: 0.000001)
        let plan = try speedSnapshot()
        XCTAssertNil(plan.manual)
        XCTAssertEqual(plan.stops.first?.waitSeconds, 45)
        record("05-arrived")

        let slider = app.sliders["movement.speedSlider"]
        let target = app.staticTexts["movement.targetSpeed"]
        let sheet = app.navigationBars["Mode & speed"]
        func openSpeed() {
            app.buttons["route.actions"].tap()
            let movement = app.buttons["Mode & speed"]
            XCTAssertTrue(movement.waitForExistence(timeout: 5))
            XCTAssertTrue(movement.isEnabled && movement.isHittable)
            movement.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            XCTAssertTrue(slider.isEnabled && slider.isHittable)
        }
        func verifySpeed(_ text: String) {
            XCTAssertEqual(routeControlReadback(timeout: 5, read: { target.label }, until: { $0 == text }), text)
            XCTAssertEqual(slider.value as? String, text)
        }
        func closeSpeed() {
            sheet.buttons["Done"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            XCTAssertTrue(arrived.exists && stop.isHittable)
            XCTAssertFalse(app.buttons["session.pause"].exists)
        }
        openSpeed()
        verifySpeed("90.0 mph")
        record("06-held-drive")
        let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        thumb.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)))
        verifySpeed("1.0 mph")
        record("07-manual")
        closeSpeed()
        var manual = plan
        manual.manual = 1
        manual.effectiveSpeeds = plan.legs.map { $0.mode == "drive" ? 1 : $0.speedMPH }
        XCTAssertEqual(try speedSnapshot(), manual)
        XCTAssertEqual(try savedPlan(), saved)

        openSpeed()
        verifySpeed("1.0 mph")
        let restore = app.buttons["Restore leg speeds"]
        XCTAssertTrue(restore.isEnabled && restore.isHittable)
        record("08-reopened")
        restore.tap()
        verifySpeed("90.0 mph")
        XCTAssertFalse(restore.exists)
        record("09-restored")
        closeSpeed()
        XCTAssertEqual(try speedSnapshot(), plan)
        XCTAssertEqual(try savedPlan(), saved)
        // Require a real destination refresh even if the control checks finished quickly.
        let remaining = heldThrough - ProcessInfo.processInfo.systemUptime
        if remaining > 0 { observePlayback(for: remaining) }
        let after = try readPlaybackTrace(attachmentName: "paused-stop-arrived-drive-confirmations")
        assertForegroundWait(expectedRefresh: "timed,arrived")
        XCTAssertGreaterThan(after.count, completed.count)
        XCTAssertTrue(after.dropFirst(completed.count).allSatisfy { destination.distance(to: $0) < 0.01 })
        XCTAssertTrue(arrived.exists && stop.isHittable)
        record("10-still-arrived")
        // A deliberate Save changes must preserve the original 90 mph even
        // when a temporary target is active and the plan has no explicit legs.
        XCTAssertTrue(plan.legs.isEmpty)
        let previous = try XCTUnwrap(routeLibrarySnapshot().first)
        openSpeed()
        thumb.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)))
        verifySpeed("1.0 mph")
        closeSpeed()
        app.buttons["route.actions"].tap()
        tapRouteDetailsMenuItem()
        let details = app.navigationBars["Your route"]
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        routeControl(app.buttons["Save changes"]).tap()
        let alert = app.alerts["Save trip"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["Saves the route, stops, travel modes and planned speeds. Manual speed is for this trip only."].exists)
        record("10a-save-while-manual")
        alert.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 10))
        record("10b-saved-while-manual")
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        let updated = try routeLibrarySnapshot()
        XCTAssertEqual(updated.count, 1)
        XCTAssertEqual(updated.first?["id"] as? String, previous["id"] as? String)
        XCTAssertNotEqual(updated.first?["savedAt"] as? Double, previous["savedAt"] as? Double)
        XCTAssertEqual(updated.first?["speedMPH"] as? Double, 90)
        XCTAssertEqual(try speedSnapshot(), manual)
        confirmStop()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
        XCTAssertFalse(arrived.exists)
        record("11-stopped")
    }
}
