import CoreGraphics
import Foundation
import XCTest

final class ElsepinRouteSeekUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app?.terminate() }

    private func launch(_ scenario: String, environment: [String: String], fixedCamera: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        if fixedCamera { app.launchArguments.append("--fixed-camera") }
        app.launchEnvironment = environment
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Watch for any of the same system prompts while waiting for the
        // app's actual permission callback. Warm launches need no delay.
        let titles = ["Allow", "Allow While Using App", "Allow Once"]
        let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", titles as NSArray)).firstMatch
        if allow.exists && allow.isHittable { allow.tap() }
        let start = app.buttons["validation.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        requireValidationStart(start, timeout: 10, allowButton: allow)
        start.tap()
    }

    private enum CameraCheckpoint: String {
        case baseline, pending, forward, backward, failed, overviewFitted, overviewAccepted, overviewReturned
        case panned, panPreserved
    }

    private struct CameraReading {
        let revision: Int
        let startOffset: Double
        let acceptedOffset: Double
        let zoom: Double
        let acceptedStartOffset: Double
        let panOffset: Double

        init?(_ label: String) {
            let parts = label.split(separator: "|")
            guard parts.count == 6, let revision = Int(parts[0]), revision >= 0,
                  let start = Double(parts[1]), let accepted = Double(parts[2]), let zoom = Double(parts[3]),
                  let travelled = Double(parts[4]), let pan = Double(parts[5]),
                  [start, accepted, zoom, travelled, pan].allSatisfy({ $0.isFinite }) else { return nil }
            self.revision = revision
            startOffset = start
            acceptedOffset = accepted
            self.zoom = zoom
            acceptedStartOffset = travelled
            panOffset = pan
        }

        var diagnostic: String {
            ([String(revision)] + [startOffset, acceptedOffset, zoom, acceptedStartOffset, panOffset].map {
                String(Int(min(50_000_000, max(0, $0.rounded()))))
            }).joined(separator: ",")
        }
    }

    private func waitForCamera(_ checkpoint: CameraCheckpoint,
                               _ condition: @escaping (CameraReading) -> Bool) throws -> CameraReading {
        // Each live accessibility lookup can take seconds on a busy simulator.
        // Use a single snapshot. For the pan, read what the map recorded just
        // before the simulated receiver acknowledged the jump.
        let application = try XCTUnwrap(app)
        var settled: CameraReading?
        var current: CameraReading?
        let predicate = NSPredicate { _, _ in
            guard let screen = try? application.snapshot() else { return false }
            var nodes: [any XCUIElementSnapshot] = [screen]
            settled = nil
            current = nil
            while let node = nodes.popLast() {
                if node.elementType == .staticText {
                    switch node.identifier {
                    case "validation.seekViewport" where checkpoint != .panned: settled = CameraReading(node.label)
                    case "validation.seekViewportPendingPan" where checkpoint == .panned: settled = CameraReading(node.label)
                    case "validation.seekViewportLatest": current = CameraReading(node.label)
                    default: break
                    }
                }
                if settled != nil && current != nil { break }
                nodes.append(contentsOf: node.children)
            }
            guard let settled, condition(settled) else { return false }
            if checkpoint == .panPreserved {
                guard let current, condition(current) else { return false }
            }
            return true
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        let observation = routeControlReadback(timeout: 10, read: {
            predicate.evaluate(with: application) ? "settled" : "moving"
        }, until: { $0 == "settled" })
        let passed = observation == "settled" && ProcessInfo.processInfo.systemUptime <= deadline
        let message = "ELSEPIN_UI_SEEK_CAMERA checkpoint=\(checkpoint.rawValue) outcome=\(passed ? "pass" : "fail")"
            + " settled=\(settled?.diagnostic ?? "unavailable") latest=\(current?.diagnostic ?? "unavailable")"
        FileHandle.standardError.write(Data((message + "\n").utf8))
        XCTAssertTrue(passed, message)
        return try XCTUnwrap(settled, message)
    }

    private func baselineCamera() throws -> CameraReading {
        try waitForCamera(.baseline) { $0.startOffset < 150 && $0.acceptedOffset < 150
            && $0.acceptedStartOffset < 150 && (700...1500).contains($0.zoom) }
    }

    private func openPausedRoute(outcome: String, liveEdits: Bool = false) {
        var environment = ["ELSEPIN_TEST_SEEK_RESULT": outcome]
        if liveEdits { environment["ELSEPIN_TEST_UNDO_LIVE_EDITS"] = "1" }
        launch("route-directions-step", environment: environment)
        let pause = app.buttons["session.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        // Read both properties from one live observation. Separate AX
        // lookups can span different map updates or exhaust the timeout.
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = try? pause.snapshot() else { return false }
            return state.label == "Resume" && state.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 10), .completed)
        // Begin each jump at the app’s route-detail zoom after the initial map animation.
        let follow = app.buttons["map.follow"]
        XCTAssertTrue(follow.isHittable)
        follow.tap()
    }

    private func awaitPanBaseline(_ confirm: XCUIElement) {
        // The paused receiver refreshes every 10s. A held write cannot refresh
        // it and can otherwise begin with only 7s of evidence left. Start the
        // deliberate hold just after a real receipt, before the tap. The live
        // connection monitor and the command's 12s limit stay in force.
        let start = ProcessInfo.processInfo.systemUptime
        var age: TimeInterval?
        let fresh = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = try? confirm.snapshot(), state.isEnabled,
                  let value = state.value as? String, let stamp = Double(value), stamp > 0 else { return false }
            let elapsed = Date.timeIntervalSinceReferenceDate - stamp
            age = elapsed
            return (0...3).contains(elapsed)
        }, object: nil)
        let result = XCTWaiter.wait(for: [fresh], timeout: 12)
        let waited = ProcessInfo.processInfo.systemUptime - start
        let log = "SEEK_PAN_BASELINE waited=\(waited) receipt_age=\(age ?? -1)\n"
        FileHandle.standardError.write(Data(log.utf8))
        XCTAssertEqual(result, .completed, "Expected a recent paused acknowledgement before holding the jump")
    }

    private func submitDistantJump(checkPendingStatus: Bool = false) -> XCUIElement {
        let directions = app.buttons["map.routeInstruction"]
        XCTAssertTrue(directions.waitForExistence(timeout: 10))
        directions.tap()
        let origin = app.staticTexts["map.fullRouteInstruction"]
        XCTAssertTrue(origin.exists)
        XCTAssertTrue((origin.value as? String ?? "").contains("Start of route"))
        app.buttons["directions.step.2"].tap()
        let confirm = app.buttons["directions.confirmJump"]
        let ready = NSPredicate(format: "exists == true AND enabled == true AND hittable == true")
        let enabled = XCTNSPredicateExpectation(predicate: ready, object: confirm)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        XCTAssertEqual(confirm.label, "Jump before arrival")
        if app.launchEnvironment["ELSEPIN_TEST_SEEK_RESULT"] == "accept-after-pan" {
            awaitPanBaseline(confirm)
        }
        confirm.tap()
        let release = app.buttons["validation.releaseRouteSeekWrite"]
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        let pending = routeControlReadback(timeout: 10, read: {
            if checkPendingStatus {
                guard let screen = try? app.snapshot() else { return "waiting" }
                var nodes: [any XCUIElementSnapshot] = [screen]
                var jumpLabels = 0
                var enabled = false
                while let node = nodes.popLast() {
                    if node.label == "Moving to selected point…",
                       node.elementType == .staticText || node.elementType == .progressIndicator { jumpLabels += 1 }
                    if node.identifier == "validation.releaseRouteSeekWrite", node.elementType == .button {
                        enabled = node.isEnabled
                    }
                    nodes.append(contentsOf: node.children)
                }
                guard enabled, release.isHittable else { return "waiting" }
                XCTAssertEqual(jumpLabels, 1, "Announce the pending jump exactly once")
            } else {
                guard let state = try? release.snapshot(), state.isEnabled, release.isHittable else { return "waiting" }
            }
            return "pending"
        }, until: { $0 == "pending" })
        XCTAssertTrue(pending == "pending" && ProcessInfo.processInfo.systemUptime <= deadline,
                      "The jump must remain pending with a reachable release button after review closes")
        return release
    }

    func testMovingBackwardJumpWithEarlierWriteInFlight() throws {
        launch("moving", environment: ["ELSEPIN_MOVING_SEEK_BASELINE": "1"])
        let report = app.staticTexts["validation.movingSeekReport"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "complete"), object: report)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 55), .completed)
        let value = try XCTUnwrap(report.value as? String)
        FileHandle.standardError.write(Data(("MOVING_SEEK_BASELINE " + value + "\n").utf8))
        let rows = try JSONDecoder().decode([[Double]].self, from: Data(value.utf8))
        guard rows.count == 5, rows.allSatisfy({ $0.count == 5 }) else { return XCTFail("Missing observations") }
        XCTAssertGreaterThan(rows[0][1], 30)
        XCTAssertEqual(rows[0][1], rows[1][1], accuracy: 0.001, "Moved before any acknowledgement")
        XCTAssertEqual(rows[0][2], rows[2][2], accuracy: 0.05, "The confirmed marker moved before the seek was acknowledged")
        XCTAssertEqual(rows[1][3], 1)
        XCTAssertEqual(rows[2][3], 1)
        XCTAssertEqual(rows[3][1], 0, accuracy: 0.01)
        XCTAssertEqual(rows[3][2], 0, accuracy: 0.05)
        XCTAssertEqual(rows[3][3], 0)
        XCTAssertEqual(rows[3][4], 0)
        XCTAssertGreaterThan(rows[4][1], rows[3][1], "Failed to resume automatically")
        XCTAssertEqual(rows[0][1], rows[2][1], accuracy: 0.05, "An older acknowledgement moved progress while the backward jump was pending")
    }

    func testPausedJumpWaitsForAcknowledgementAndKeepsDetailZoom() throws {
        openPausedRoute(outcome: "accept")
        let start = try baselineCamera()
        let release = submitDistantJump()
        let pending = try waitForCamera(.pending) { abs($0.startOffset - start.startOffset) < 25
            && abs($0.zoom - start.zoom) < 25 && abs($0.acceptedStartOffset - start.acceptedStartOffset) < 25 }
        release.tap()
        _ = try waitForCamera(.forward) { $0.revision > pending.revision && $0.acceptedStartOffset > 700
            && $0.startOffset > 700 && $0.acceptedOffset < 80 && abs($0.zoom - start.zoom) < 50 }
        XCTAssertTrue(app.buttons["Undo last route jump"].exists)
    }

    func testBackwardJumpRefreshesChangedLeadAndRevealsEarlierPoint() throws {
        openPausedRoute(outcome: "accept")
        let start = try baselineCamera()
        submitDistantJump().tap()
        let later = try waitForCamera(.forward) { $0.revision > start.revision && $0.acceptedStartOffset > 700
            && $0.startOffset > 700 && $0.acceptedOffset < 80 }
        submitEarlierJump()
        _ = try waitForCamera(.backward) { $0.revision > later.revision
            && later.acceptedStartOffset - $0.acceptedStartOffset > 400
            && later.startOffset - $0.startOffset > 400 && $0.acceptedOffset < 80 && abs($0.zoom - later.zoom) < 50 }
    }

    private func submitEarlierJump() {
        let directions = app.buttons["map.routeInstruction"]
        directions.tap()
        let earlier = app.buttons["map.fullRouteInstruction"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        earlier.tap()
        XCTAssertTrue(app.staticTexts["Earlier on the route"].waitForExistence(timeout: 5))
        let picker = app.segmentedControls["directions.approach"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.buttons["Auto"].isSelected)
        picker.buttons["Farther back"].tap()
        XCTAssertTrue(picker.buttons["Farther back"].isSelected)
        let confirm = app.buttons["directions.confirmJump"]
        let refreshed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true",
            "Jump before turn"), object: confirm)
        XCTAssertEqual(XCTWaiter.wait(for: [refreshed], timeout: 5), .completed)
        confirm.tap()
    }

    private func capture(_ name: String) {
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = name
        frame.lifetime = .keepAlways
        add(frame)
    }

    private struct UndoState: Decodable {
        struct Stop: Decodable, Equatable {
            let id: UUID
            let metres, waitSeconds: Double
        }
        let metres, markerError, mph: Double
        let state: String
        let paused, canUndo: Bool
        let stops: [Stop]
        let completed: Set<UUID>
        let current, next: UUID?
    }

    private func undoState(_ ready: (UndoState) -> Bool) throws -> UndoState {
        let report = app.staticTexts["validation.undoState"]
        var sample: UndoState?
        let last = routeControlReadback(timeout: 10, read: { report.value as? String ?? "" }, until: { value in
            sample = try? JSONDecoder().decode(UndoState.self, from: Data(value.utf8))
            return value.hasPrefix("Error:") || sample.map(ready) == true
        })
        let accepted = try XCTUnwrap(sample, last)
        XCTAssertTrue(ready(accepted), last)
        XCTAssertLessThanOrEqual(accepted.markerError, 0.05, "Accepted marker must agree with journey progress")
        return accepted
    }

    private func stopAndVerifyCleared() {
        app.buttons["session.stop"].tap()
        let confirmation = app.alerts["session.stopConfirmation"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Stop spoofing"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        if film.waitForExistence(timeout: 2) { XCTAssertTrue(film.waitForNonExistence(timeout: 24)) }
        let report = app.staticTexts["validation.undoState"]
        let cleared = routeControlReadback(timeout: 10, read: { report.value as? String ?? "" }, until: { $0 == "Stopped" })
        XCTAssertEqual(cleared, "Stopped", "No pending receiver write, route, Undo or simulated marker may survive Stop")
        XCTAssertFalse(app.buttons["Undo last route jump"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        capture("undo-stop-cleared")
    }

    func testPausedSpeedEditBackwardJumpUndoKeepsOnlyTheUpcomingWait() throws {
        openPausedRoute(outcome: "accept-after-pan", liveEdits: true)
        let start = try baselineCamera()
        let initial = try undoState { $0.paused && $0.state == "paused" }
        app.buttons["route.actions"].tap()
        let movement = app.buttons["Mode & speed"]
        XCTAssertTrue(movement.waitForExistence(timeout: 8))
        movement.tap()
        let increase = app.buttons["Increase speed"]
        XCTAssertTrue(increase.waitForExistence(timeout: 5))
        increase.tap()
        capture("undo-01-speed-while-paused")
        let sheet = app.navigationBars["Mode & speed"]
        sheet.buttons["Done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let edited = try undoState { $0.paused && $0.state == "paused" && $0.mph == initial.mph + 1 }
        XCTAssertEqual(edited.metres, initial.metres, accuracy: 0.001)

        let pan = prepareMapPan()
        _ = submitDistantJump(checkPendingStatus: true)
        // The receiver releases only after the pan settles. Check its stored
        // pre-acknowledgement reading, even when XCTest runs slowly.
        pan()
        let browsed = try waitForCamera(.panned) { $0.revision > start.revision && abs($0.startOffset - start.startOffset) > 50
            && abs($0.acceptedStartOffset - start.acceptedStartOffset) < 0.05 }
        _ = try waitForCamera(.panPreserved) { $0.acceptedStartOffset > 700 && $0.acceptedOffset > 400
            && abs($0.startOffset - browsed.startOffset) < 25 && abs($0.zoom - browsed.zoom) < 50
            && (0..<25).contains($0.panOffset) }
        let original = try undoState { $0.paused && $0.state == "paused" && $0.stops.count == 1 }
        let later = try XCTUnwrap(original.stops.first)
        XCTAssertGreaterThan(later.metres, original.metres)
        XCTAssertEqual(original.next, later.id)
        XCTAssertEqual(original.mph, edited.mph)

        capture("undo-02-after-pan")
        submitEarlierJump()
        let backward = try undoState { $0.canUndo && $0.paused && $0.state == "paused" && $0.stops.count == 2 }
        // Tap immediately after the one snapshot before inspecting it further.
        app.buttons["Undo last route jump"].tap()
        let earlier = try XCTUnwrap(backward.stops.first)
        XCTAssertGreaterThan(original.metres - backward.metres, 400)
        XCTAssertGreaterThan(earlier.metres, backward.metres)
        XCTAssertLessThan(earlier.metres, original.metres)
        XCTAssertEqual(earlier.waitSeconds, 90)
        XCTAssertEqual(backward.next, earlier.id)
        XCTAssertEqual(backward.stops.last, later)
        let restored = try undoState { $0.paused && $0.state == "paused" && !$0.canUndo
            && abs($0.metres - original.metres) < 0.001 }
        XCTAssertEqual(restored.stops, backward.stops)
        XCTAssertEqual(restored.completed, [earlier.id])
        XCTAssertNil(restored.current)
        XCTAssertEqual(restored.next, later.id)
        XCTAssertEqual(restored.mph, edited.mph)
        capture("undo-03-restored")
        let resume = app.buttons["session.pause"]
        XCTAssertEqual(resume.label, "Resume")
        resume.tap()
        let waiting = try undoState { $0.state == "waiting" }
        XCTAssertFalse(waiting.paused)
        XCTAssertEqual(waiting.current, later.id)
        XCTAssertEqual(waiting.metres, later.metres, accuracy: 0.01)
        XCTAssertEqual(waiting.mph, edited.mph)
        capture("undo-04-later-wait")
        stopAndVerifyCleared()
    }

    func testStopCancelsHeldPausedJumpWithoutRestoringTheRoute() throws {
        openPausedRoute(outcome: "accept", liveEdits: true)
        let original = try undoState { $0.paused && $0.state == "paused" }
        _ = submitDistantJump(checkPendingStatus: true)
        let pending = try undoState { $0.state == "seeking" }
        XCTAssertTrue(pending.paused)
        XCTAssertFalse(pending.canUndo)
        XCTAssertEqual(original.metres, pending.metres, accuracy: 0.001)
        // Leave the receiver blocked. Stop must cancel the held command.
        stopAndVerifyCleared()
    }

    func testFailedJumpLeavesTheCameraWhereItWas() throws {
        openPausedRoute(outcome: "fail")
        let start = try baselineCamera()
        let release = submitDistantJump()
        release.tap()
        XCTAssertTrue(release.waitForNonExistence(timeout: 10))
        if app.alerts.buttons["OK"].waitForExistence(timeout: 3) { app.alerts.buttons["OK"].tap() }
        _ = try waitForCamera(.failed) { abs($0.startOffset - start.startOffset) < 25
            && abs($0.zoom - start.zoom) < 25 && abs($0.acceptedStartOffset - start.acceptedStartOffset) < 25 }
        XCTAssertFalse(app.buttons["Undo last route jump"].exists)
    }

    func testJumpInOverviewKeepsFitAndReturnsToAcknowledgedPoint() throws {
        openPausedRoute(outcome: "accept")
        let detail = try baselineCamera()
        let overview = app.buttons["Route overview"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: overview)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        overview.tap()
        let fit = try waitForCamera(.overviewFitted) { $0.revision > detail.revision && $0.zoom > detail.zoom * 1.2 }
        submitDistantJump().tap()
        XCTAssertTrue(app.buttons["Undo last route jump"].waitForExistence(timeout: 10))
        _ = try waitForCamera(.overviewAccepted) { $0.acceptedStartOffset > 700
            && abs($0.startOffset - fit.startOffset) < 50 && abs($0.zoom - fit.zoom) < 50 }
        app.buttons["Return to route detail"].tap()
        _ = try waitForCamera(.overviewReturned) { $0.revision > fit.revision && $0.startOffset > 700
            && $0.acceptedOffset < 80 && abs($0.zoom - detail.zoom) < 50 }
    }

    // Resolve the width before a delayed write begins. Each fresh query
    // during the drag competes with the app's real connection deadline.
    private func prepareMapPan() -> () -> Void {
        let width = app.frame.width
        XCTAssertGreaterThan(width, 0)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: 0.43))
        let end = start.withOffset(CGVector(dx: (0.27 - 0.74) * width, dy: 0))
        return { start.press(forDuration: 0.05, thenDragTo: end) }
    }

    func testNewMapPanWinsOverAcknowledgedJump() throws {
        openPausedRoute(outcome: "accept-after-pan")
        let start = try baselineCamera()
        capture("seek-01-paused")
        let pan = prepareMapPan()
        _ = submitDistantJump(checkPendingStatus: true)
        // Capture the pending UI without an extra app query. The simulator
        // releases only when the map settles after the real drag below.
        let pendingFrame = XCUIScreen.main.screenshot()
        pan()
        let frame = XCTAttachment(screenshot: pendingFrame)
        frame.name = "seek-02-pending-before-pan"
        frame.lifetime = .keepAlways
        add(frame)
        let browsed = try waitForCamera(.panned) { $0.revision > start.revision && abs($0.startOffset - start.startOffset) > 50
            && abs($0.acceptedStartOffset - start.acceptedStartOffset) < 25 }
        XCTAssertTrue(app.buttons["Undo last route jump"].waitForExistence(timeout: 10))
        _ = try waitForCamera(.panPreserved) { $0.acceptedStartOffset > 700 && $0.acceptedOffset > 400
            && abs($0.startOffset - browsed.startOffset) < 25 && abs($0.zoom - browsed.zoom) < 50
            && (0..<25).contains($0.panOffset) }
        capture("seek-03-pan-after-acknowledgement")
    }

    func testTightTurnFixtureRecordsLowerSpeedReference() throws {
        try exerciseTightTurns([(25, "close", true), (85, "close", true)])
    }

    func testTightTurnsAt45MPHWithFixedAndFollowingCamera() throws {
        try exerciseTightTurns(tightTurnCameraCases(mph: 45))
    }

    func testTightTurnsAt90MPHWithFixedAndFollowingCamera() throws {
        try exerciseTightTurns(tightTurnCameraCases(mph: 90))
    }

    // The progress trace projects a newly accepted location *before* Follow
    // reacts. Record actual simulator pixels as independent evidence. At 170 m
    // a normal 20 m update spans about as much screen as 35 m at 300 m.
    func testTightTurnsAt90MPHRecordFollowRim() throws {
        try exerciseTightTurns([(90, "close", false), (90, "detail", false)])
    }

    private func tightTurnCameraCases(mph: Int) -> [(mph: Int, zoom: String, fixed: Bool)] {
        [(mph, "close", true), (mph, "close", false), (mph, "wide", true), (mph, "wide", false)]
    }

    private func exerciseTightTurns(_ fixtures: [(mph: Int, zoom: String, fixed: Bool)]) throws {
        struct Write: Decodable {
            let latitude: Double
            let longitude: Double
            let startedAt: Double
            let confirmedAt: Double
        }
        for fixture in fixtures {
            let published = XCTDarwinNotificationExpectation(
                notificationName: "com.n3mostudio.elsepin.validation.turn-captured")
            launch("route-tight-turns", environment: ["ELSEPIN_TEST_TIGHT_TURN_MPH": String(fixture.mph),
                "ELSEPIN_TEST_TIGHT_TURN_CAMERA": fixture.zoom], fixedCamera: fixture.fixed)
            let cameraMode = fixture.fixed ? "fixed" : "follow"
            let captureName = "tight-turns-\(fixture.mph)-\(fixture.zoom)-\(cameraMode)"
            // Leave the original 12-second window free of automation traffic.
            // Read count, decisions, pages and bounds from one observation. A
            // second live label query alone has blocked the simulator for 32 s.
            let application = try XCTUnwrap(app)
            let began = ProcessInfo.processInfo.systemUptime
            let readyAt = began + 12
            let deadline = began + 30
            // A busy simulator can take longer to publish the completed
            // export. Don't keep requesting full MapKit trees while it writes.
            // This wait and all reads must fit the original 30 seconds.
            let result = XCTWaiter.wait(for: [published], timeout: 30)
            let notified = ProcessInfo.processInfo.systemUptime
            print("ROUTE_CAPTURE \(captureName) signal_s=\(notified - began) state=\(result.rawValue)")
            guard result == .completed, notified < deadline else {
                return XCTFail("\(captureName) did not publish a capture within 30 seconds")
            }
            var captured: [any XCUIElementSnapshot] = []
            let recorded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard ProcessInfo.processInfo.systemUptime >= readyAt,
                      let screen = try? application.snapshot(),
                      !screen.frame.isEmpty, !screen.frame.isInfinite else { return false }
                var nodes: [any XCUIElementSnapshot] = [screen]
                var index = 0
                while index < nodes.count {
                    let children = nodes[index].children
                    nodes.append(contentsOf: children)
                    index += 1
                }
                guard let state = nodes.first(where: { $0.identifier == "validation.turnCapture" }),
                      state.label.hasPrefix("Failed: ") || (Int(state.label) ?? 0) > 0 else { return false }
                captured = nodes
                return true
            }, object: nil)
            let remaining = max(0, deadline - ProcessInfo.processInfo.systemUptime)
            XCTAssertEqual(XCTWaiter.wait(for: [recorded], timeout: remaining), .completed)
            let finished = ProcessInfo.processInfo.systemUptime
            print("ROUTE_CAPTURE \(captureName) elapsed_s=\(finished - began)")
            XCTAssertLessThanOrEqual(finished, deadline, "\(captureName) late snapshot")
            let screen = try XCTUnwrap(captured.first)
            XCTAssertFalse(screen.frame.isEmpty)
            XCTAssertFalse(screen.frame.isInfinite)
            let fields = captured.filter { $0.elementType == .staticText }
            let capture = try XCTUnwrap(fields.first { $0.identifier == "validation.turnCapture" })
            if capture.label.hasPrefix("Failed: ") {
                return XCTFail("\(captureName) \(capture.label)")
            }
            let pageCount = try XCTUnwrap(Int(capture.label))
            if let decisions = capture.value as? String, !decisions.isEmpty,
               decisions.count <= 840, decisions.allSatisfy({ "0123456789,har".contains($0) }) {
                let line = "ROUTE_CAMERA \(captureName) \(decisions)\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
            XCTAssertTrue((1...24).contains(pageCount))
            let pageNodes = fields.filter { $0.identifier.hasPrefix("validation.turnPage.") }
            XCTAssertEqual(pageNodes.count, pageCount)
            if let trace = pageNodes.first(where: { $0.identifier == "validation.turnPage.0" })?.value as? String,
               !trace.isEmpty, trace.count <= 2000, trace.allSatisfy({ "0123456789-,/agnpd".contains($0) }) {
                FileHandle.standardError.write(Data("ROUTE_GLYPH \(captureName) \(trace)\n".utf8))
            }
            let pages = try (0..<pageCount).map { index in
                try XCTUnwrap(pageNodes.first { $0.identifier == "validation.turnPage.\(index)" }).label
            }
            let samples = pages.joined(separator: "\n")
            let viewportTrace = XCTAttachment(string: samples)
            viewportTrace.name = captureName + "-viewport"
            viewportTrace.lifetime = .keepAlways
            add(viewportTrace)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = captureName + "-map"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            // A good projected point can still coincide with a clipped car.
            // Require the actual accessible badge in Follow at every zoom.
            // Only a fixed close view is intended to let the car leave.
            if fixture.zoom == "wide" || !fixture.fixed {
                let badges = captured.filter { $0.identifier == "map.movingLocationMarker" }
                XCTAssertEqual(badges.count, 1, captureName)
                let badge = try XCTUnwrap(badges.first)
                print("ROUTE_BADGE \(captureName) frame=\(badge.frame)")
                XCTAssertFalse(badge.frame.isEmpty, captureName)
                XCTAssertTrue(screen.frame.contains(badge.frame), captureName)
            }
            let read = app.buttons["validation.readPlaybackTrace"]
            let value = app.staticTexts["validation.playbackTrace"]
            XCTAssertTrue(read.waitForExistence(timeout: 10))
            var writes: [Write] = []
            var traceText = ""
            var movement = ""
            for _ in 0..<8 where writes.count < 8 {
                read.tap()
                let reading = try value.snapshot()
                traceText = reading.label
                movement = reading.value as? String ?? ""
                writes = (try? JSONDecoder().decode([Write].self, from: Data(traceText.utf8))) ?? []
                if writes.count < 8 { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
            }
            XCTAssertGreaterThanOrEqual(writes.count, 8)
            XCTAssertTrue(zip(writes, writes.dropFirst()).allSatisfy { pair in
                pair.0.confirmedAt <= pair.1.startedAt && pair.0.longitude <= pair.1.longitude + 0.00000001
            })
            guard let first = writes.first, let last = writes.last else { return XCTFail("Missing writes") }
            XCTAssertGreaterThan(last.longitude, first.longitude)
            let trace = XCTAttachment(string: traceText)
            trace.name = captureName + "-writes"
            trace.lifetime = .keepAlways
            add(trace)
            XCTAssertEqual(movement, "moving", "Tight-turn playback must stay active through readback")
            try attachTightTurnMeasurement(samples, mph: fixture.mph, zoom: fixture.zoom, camera: cameraMode,
                                          screenSize: screen.frame.size)
            app.terminate()
        }
    }

    private func attachTightTurnMeasurement(_ capture: String, mph: Int, zoom: String, camera: String,
                                            screenSize: CGSize) throws {
        let fixture = "\(mph)-\(zoom)-\(camera)"
        var writes: [[Int]] = [], viewports: [[Int]] = []
        for sample in capture.split(separator: "\n") {
            let fields = sample.split(separator: ",")
            guard let kind = fields.first else { return XCTFail("\(fixture): empty capture sample") }
            let numbers = fields.dropFirst().compactMap { Int($0) }
            switch kind {
            case "write" where fields.count == 12 && numbers.count == 11: writes.append(numbers)
            case "map" where fields.count == 9 && numbers.count == 8: viewports.append(numbers)
            default: return XCTFail("\(fixture): malformed capture sample")
            }
        }
        let writeBounds = [0...35_000, 0...5_000, 0...5_000, 0...5_000, 0...5_000,
                           0...64, 0...64, 0...1, 0...5_000, mph...mph, 0...0]
        let follow = camera == "follow" ? 1 : 0
        let mapBounds = [0...35_000, 0...5_000, -20_000...20_000, -20_000...20_000,
                         0...10_000, 0...10_000, -360...360, follow...follow]
        guard (5...120).contains(writes.count) else {
            return XCTFail("\(fixture): missing or excess acknowledged-write samples")
        }
        guard (2...120).contains(viewports.count) else {
            return XCTFail("\(fixture): missing or excess viewport samples")
        }
        XCTAssertTrue(writes.allSatisfy { row in zip(row, writeBounds).allSatisfy { $0.1.contains($0.0) } },
                      "\(fixture): write values outside fixture bounds")
        XCTAssertTrue(viewports.allSatisfy { row in zip(row, mapBounds).allSatisfy { $0.1.contains($0.0) } },
                      "\(fixture): viewport values outside fixture bounds")
        XCTAssertTrue(writes.allSatisfy { $0[1] <= $0[2] && $0[5] <= $0[6] },
                      "\(fixture): invalid acknowledged movement or turn counts")
        for rows in [writes, viewports] {
            XCTAssertTrue(zip(rows, rows.dropFirst()).allSatisfy { $0.0[0] <= $0.1[0] },
                          "\(fixture): samples out of time order")
        }
        let zooms = viewports.map { $0[5] }.sorted()
        let middle = zooms.count / 2
        let medianZoom = (Double(zooms[(zooms.count - 1) / 2]) + Double(zooms[middle])) / 2
        let zoomBounds: ClosedRange<Double> = zoom == "wide" ? 2_000...10_000 : 100...1_000
        XCTAssertTrue(zoomBounds.contains(medianZoom), "\(fixture): unexpected median camera zoom")
        // Omit locations, diagnostic and route IDs, labels, and screenshots.
        let evidence: [String: Any] = ["mph": mph, "zoom": zoom, "camera": camera,
                                      "write": writes, "map": viewports]
        let json = try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys])
        XCTAssertLessThanOrEqual(json.count, 16_384, "\(fixture): evidence exceeds the report limit")
        let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
        attachment.name = "tight-turn-measurement-\(fixture)"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Preserve the same sanitized record if the Xcode attachment manifest omits its title.
        let encoded = Array(json.base64EncodedString().utf8)
        let chunkSize = 720
        let chunks = (encoded.count + chunkSize - 1) / chunkSize
        for (index, offset) in stride(from: 0, to: encoded.count, by: chunkSize).enumerated() {
            let chunk = String(decoding: encoded[offset..<min(offset + chunkSize, encoded.count)], as: UTF8.self)
            FileHandle.standardError.write(Data("ELSEPIN_TIGHT_TURN_CHUNK \(fixture) \(index + 1)/\(chunks) \(chunk)\n".utf8))
        }
        guard mph == 45 || mph == 90 else { return }
        let screen = CGRect(origin: .zero, size: screenSize)
        let afterBends = viewports.filter { $0[1] > 28 }
        XCTAssertGreaterThanOrEqual(afterBends.count, 3, "\(fixture): missing post-turn measurements")
        let expectedZoom = zoom == "wide" ? 5_000 : (zoom == "detail" ? 170 : 300)
        XCTAssertTrue(afterBends.allSatisfy { abs($0[5] - expectedZoom) <= 5 && $0[6] % 360 == 0 },
                      "\(fixture): lost the selected zoom or north-up orientation")
        func outside(_ sample: [Int]) -> Bool {
            !screen.contains(CGPoint(x: sample[2], y: sample[3]))
        }
        let misses = viewports.filter(outside)
        print("ROUTE_FOLLOW \(fixture) samples=\(viewports.count) outside=\(misses.count)")
        guard camera == "follow" else {
            if zoom == "close" {
                XCTAssertFalse(misses.isEmpty, "\(fixture): fixed camera unexpectedly followed the drive")
            }
            return
        }
        XCTAssertFalse(zip(viewports, viewports.dropFirst()).contains { outside($0.0) && outside($0.1) },
                       "\(fixture): confirmed marker stayed outside the screen across samples")
        for sample in misses {
            // A slow reply can cover more than half a close viewport in one
            // step. Any additional offset means the camera was already behind.
            // Both progress and center offset are logged in rounded metres.
            let step = try XCTUnwrap(writes.last { $0[2] == sample[1] }, "\(fixture): unmatched off-screen sample")
            XCTAssertLessThanOrEqual(sample[4], step[2] - step[1] + 1,
                "\(fixture): camera lagged by more than one accepted step at \(sample[1]) m")
        }
    }
}
