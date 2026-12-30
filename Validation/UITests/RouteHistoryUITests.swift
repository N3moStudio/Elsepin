import CoreLocation
import XCTest

private extension XCUIElement {
    /// A ready control should not spend the first second of each wait
    /// waiting for a poll. Charge the immediate lookup to the same budget.
    func appears(within timeout: TimeInterval) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let present = exists
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return false }
        return present || waitForExistence(timeout: remaining)
    }
}

/// All edits use the normal drawing and Library controls in the disposable validation app.
final class RouteHistoryUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 360
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        if app.state == .runningForeground {
            if testRun?.hasSucceeded != true { capture("route-history-final") }
            app.terminate()
        }
    }

    private func launch(_ scenario: String, preserving: Bool = false) {
        app.launchArguments = ["--elsepin-ui-test"]
        if scenario == "route-paused-stop" { app.launchArguments.append("--stop-wifi") }
        else { app.launchArguments.append("--guided-capture") }
        if preserving { app.launchArguments.append("--preserve-favorites") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        if scenario == "route-paused-stop", prompts["Allow"].waitForExistence(timeout: 4) {
            prompts["Allow"].tap()
        }
        for title in ["Allow Once", "Allow While Using App", "Allow", "Keep Only While Using"] where prompts[title].exists {
            prompts[title].tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Library"].appears(within: 20))
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.appears(within: 10), "Missing \(button)", file: file, line: line)
        XCTAssertTrue(button.isEnabled && button.isHittable, "Unavailable \(button)", file: file, line: line)
        button.tap()
    }

    private func openRoutes() {
        tap(app.tabBars.buttons["Library"])
        tap(app.buttons["library.category.routes"])
    }

    private func choose(_ action: String, for name: String) {
        tap(app.buttons["Options for " + name])
        tap(app.buttons[action])
    }

    private func openHistory(_ name: String) {
        choose("Edit history", for: name)
        XCTAssertTrue(app.navigationBars["Edit history"].appears(within: 8))
        XCTAssertTrue(app.staticTexts[name].firstMatch.appears(within: 5))
    }

    private func openVersion(named name: String, reason: String) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, reason))
        tap(row.firstMatch)
        XCTAssertTrue(app.navigationBars["Earlier version"].appears(within: 8))
        XCTAssertTrue(app.staticTexts[name].exists)
        XCTAssertTrue(app.staticTexts[reason].exists)
    }

    private func restore(_ frame: String) {
        let restore = app.buttons["Restore this version"]
        for _ in 0..<3 {
            if restore.exists && restore.isHittable { break }
            app.swipeUp()
        }
        tap(restore)
        let confirm = app.buttons["Restore version"]
        XCTAssertTrue(confirm.appears(within: 8))
        capture(frame)
        tap(confirm)
        XCTAssertTrue(app.navigationBars["Earlier version"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Edit history"].appears(within: 8))
    }

    private func verifyIdleMap() {
        tap(app.tabBars.buttons["Map"])
        XCTAssertTrue(app.buttons["map.whereTo"].appears(within: 10))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
        XCTAssertFalse(app.buttons["Start route"].exists)
    }

    func testRestoreEarlierRouteKeepsReplacedVersionAfterRelaunch() {
        let original = "Riverside walk"
        let edited = "Sunset walk"
        launch("home-professional-demo")
        openRoutes()
        openHistory(original)
        XCTAssertTrue(app.staticTexts["Earlier versions appear here after you edit and save this trip."].exists)
        XCTAssertFalse(app.buttons["Delete earlier versions"].exists)
        capture("history-01-empty")
        tap(app.navigationBars["Edit history"].buttons["Done"])

        choose("Rename", for: original)
        let rename = app.alerts["Rename trip"]
        XCTAssertTrue(rename.appears(within: 8))
        let field = rename.textFields.firstMatch
        XCTAssertEqual(field.value as? String, original)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count) + edited)
        XCTAssertEqual(field.value as? String, edited)
        tap(rename.buttons["Save"])
        openHistory(edited)
        capture("history-02-renamed")
        openVersion(named: original, reason: "Before renaming")
        capture("history-03-preview")
        tap(app.navigationBars["Earlier version"].buttons.firstMatch)
        XCTAssertTrue(app.navigationBars["Edit history"].appears(within: 8))
        XCTAssertTrue(app.staticTexts[edited].exists, "Going back from a preview must keep the current trip")
        openVersion(named: original, reason: "Before renaming")
        restore("history-04-confirm")
        XCTAssertTrue(app.staticTexts[original].appears(within: 6))
        capture("history-05-restored")
        tap(app.navigationBars["Edit history"].buttons["Done"])
        XCTAssertTrue(app.buttons["Options for " + original].appears(within: 8))
        XCTAssertFalse(app.buttons["Options for " + edited].exists)
        verifyIdleMap()

        app.terminate()
        launch("home-professional-demo", preserving: true)
        openRoutes()
        openHistory(original)
        openVersion(named: edited, reason: "Before restoring an earlier version")
        capture("history-06-replaced-after-relaunch")
        restore("history-07-confirm-undo")
        XCTAssertTrue(app.staticTexts[edited].appears(within: 6))
        tap(app.navigationBars["Edit history"].buttons["Done"])
        XCTAssertTrue(app.buttons["Options for " + edited].appears(within: 8))
        XCTAssertFalse(app.buttons["Options for " + original].exists)
        capture("history-08-recovered")
        verifyIdleMap()
    }

    // The validation probe opens a fresh TripLibrary from disk. The fixture has
    // a single three-point drawn route with a 45-second stop at its bend.
    private func readSavedRoute() throws -> [String: Any] {
        tap(app.buttons["validation.readRouteLibrary"])
        let snapshot = app.staticTexts["validation.routeLibrarySnapshot"]
        XCTAssertTrue(snapshot.waitForExistence(timeout: 8))
        let value = try JSONSerialization.jsonObject(with: Data(snapshot.label.utf8))
        let routes = try XCTUnwrap(value as? [[String: Any]])
        XCTAssertEqual(routes.count, 1)
        return try XCTUnwrap(routes.first)
    }

    private func selectPoint(_ number: Int, count: Int) {
        let stepper = app.steppers.firstMatch
        XCTAssertTrue(stepper.waitForExistence(timeout: 8))
        XCTAssertTrue(stepper.label.contains("Select a point"))
        for index in 1...number {
            tap(stepper.buttons["Increment"])
            let selected = app.steppers.matching(NSPredicate(format: "label CONTAINS %@", "Point \(index) of \(count)")).firstMatch
            XCTAssertTrue(selected.waitForExistence(timeout: 5))
        }
    }

    func testDrawnPathEditsUndoRedoAndRestoreOriginalPoints() throws {
        launch("route-paused-stop")
        let original = try readSavedRoute()
        let name = try XCTUnwrap(original["name"] as? String)
        let points = try XCTUnwrap(original["points"] as? [[String: Double]])
        XCTAssertEqual(points.count, 3)
        let originalStop = try XCTUnwrap((original["stops"] as? [[String: Any]])?.first)
        XCTAssertEqual(originalStop["name"] as? String, "Museum stop")
        XCTAssertEqual(originalStop["waitSeconds"] as? Double, 45)
        // The fixture is a favorite. Use its visible Options menu directly.
        tap(app.tabBars.buttons["Library"])
        choose("Edit path", for: name)
        let editor = app.navigationBars["Edit path"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        selectPoint(2, count: 3)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Stops, waits, and speed sections")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Delete"].isEnabled)
        XCTAssertFalse(app.buttons["Undo edit"].isEnabled)
        XCTAssertFalse(app.buttons["Redo edit"].isEnabled)
        capture("path-01-bend")
        tap(app.buttons["Delete"])
        tap(app.buttons["Undo edit"])
        selectPoint(2, count: 3)
        XCTAssertTrue(app.buttons["Delete"].isEnabled)
        tap(app.buttons["Redo edit"])
        selectPoint(1, count: 2)
        XCTAssertFalse(app.buttons["Delete"].isEnabled)
        XCTAssertTrue(app.buttons["Undo edit"].isEnabled)
        XCTAssertFalse(app.buttons["Redo edit"].isEnabled)
        capture("path-02-shortened")
        tap(editor.buttons["Save"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        let updated = try readSavedRoute()
        XCTAssertEqual(try XCTUnwrap(updated["points"] as? [[String: Double]]), [points[0], points[2]])
        XCTAssertEqual(updated["id"] as? String, try XCTUnwrap(original["id"] as? String))
        XCTAssertEqual(updated["speedMPH"] as? Double, 90)
        let stops = try XCTUnwrap(updated["stops"] as? [[String: Any]])
        XCTAssertEqual(stops.count, 1)
        let stop = try XCTUnwrap(stops.first)
        XCTAssertEqual(stop["id"] as? String, try XCTUnwrap(originalStop["id"] as? String))
        XCTAssertEqual(stop["name"] as? String, "Museum stop")
        XCTAssertEqual(stop["waitSeconds"] as? Double, 45)
        let locations = try points.map { point in
            CLLocation(latitude: try XCTUnwrap(point["latitude"]), longitude: try XCTUnwrap(point["longitude"]))
        }
        // Core Location uses an ellipsoid while the playback track uses a sphere.
        let oldLength = locations[0].distance(from: locations[1]) + locations[1].distance(from: locations[2])
        let scale = locations[0].distance(from: locations[2]) / oldLength
        let expected = try XCTUnwrap(originalStop["metres"] as? Double) * scale
        XCTAssertEqual(try XCTUnwrap(stop["metres"] as? Double), expected, accuracy: 0.1)

        openHistory(name)
        openVersion(named: name, reason: "Before editing the drawn path")
        capture("path-03-original")
        restore("path-04-confirm")
        tap(app.navigationBars["Edit history"].buttons["Done"])
        var restored = try readSavedRoute()
        var before = original
        // A restoration is a new save of the complete previous content.
        let priorDate = try XCTUnwrap(before.removeValue(forKey: "savedAt") as? Double)
        XCTAssertGreaterThan(try XCTUnwrap(restored.removeValue(forKey: "savedAt") as? Double), priorDate)
        XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: restored))
        choose("Edit path", for: name)
        selectPoint(2, count: 3)
        capture("path-05-restored")
        tap(editor.buttons["Cancel"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        verifyIdleMap()
    }

    func testDrawingOptionsEditPointsAndCancelPreserveDraft() {
        launch("drawn-route")
        tap(app.buttons["Draw a route"])
        XCTAssertTrue(app.staticTexts["Tap for exact points. Two fingers move or zoom the map."].waitForExistence(timeout: 15))
        let review = app.buttons["Review route"]
        XCTAssertFalse(review.isEnabled)
        for point in [CGVector(dx: 0.35, dy: 0.35), CGVector(dx: 0.55, dy: 0.44), CGVector(dx: 0.65, dy: 0.53)] {
            app.coordinate(withNormalizedOffset: point).tap()
        }
        let editor = app.navigationBars["Edit drawing"]
        func openDraft(points: Int) {
            tap(app.buttons["Drawing options"])
            tap(app.buttons["Edit points"])
            XCTAssertTrue(editor.waitForExistence(timeout: 8))
            selectPoint(2, count: points)
        }
        openDraft(points: 3)
        capture("drawing-01-selected")
        tap(app.buttons["Delete"])
        tap(editor.buttons["Cancel"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        openDraft(points: 3)
        capture("drawing-02-cancelled")
        tap(app.buttons["Delete"])
        tap(editor.buttons["Save"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        tap(app.buttons["Undo drawing"])
        openDraft(points: 3)
        tap(editor.buttons["Cancel"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        tap(app.buttons["Redo drawing"])
        openDraft(points: 2)
        XCTAssertFalse(app.buttons["Delete"].isEnabled)
        capture("drawing-03-redone")
        tap(editor.buttons["Cancel"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        tap(review)
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        let focus = app.buttons["planner.cycleStops"]
        XCTAssertTrue(focus.waitForExistence(timeout: 5))
        XCTAssertEqual(focus.label, "Show Start")
        capture("drawing-04-review")
        for (step, next) in ["Show Finish", "Show Overview", "Show Start"].enumerated() {
            tap(focus)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", next), object: focus)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed)
            XCTAssertTrue(app.buttons["Show route"].isHittable)
            XCTAssertGreaterThanOrEqual(focus.frame.height, 44)
            XCTAssertLessThanOrEqual(focus.frame.height, 52)
            XCTAssertGreaterThanOrEqual(focus.frame.width, 80)
            capture("drawing-05-focus-\(step)")
        }
        tap(planner.buttons["Cancel"])
        XCTAssertTrue(planner.waitForNonExistence(timeout: 10))
        verifyIdleMap()
    }
}

extension RouteHistoryUITests {
    private var planner: XCUIElement { app.navigationBars["Plan a route"] }

    private struct PlannerSnapshot: Decodable, Equatable {
        struct Trip: Decodable, Equatable {
            struct Stop: Decodable, Equatable {
                let id: UUID
                let name: String
                let metres: Double
                let waitSeconds: Double
            }
            let id: UUID
            let name, originName, destinationName, mode: String
            let speedMPH: Double
            let smoothMovement: Bool
            let points: [[String: Double]]
            let stops: [Stop]
            let savedAt: Double
        }
        let loadError: String
        let count: Int
        var directionsRequests: Int
        let saved: Trip
    }

    private func plannerSnapshot() throws -> PlannerSnapshot {
        tap(app.buttons["Read saved data"])
        let json = app.staticTexts["validation.savedSnapshot"].label
        let snapshot = try JSONDecoder().decode(PlannerSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.loadError, "")
        return snapshot
    }

    private func openPlannerFixture() throws -> PlannerSnapshot {
        app.launchArguments = ["--elsepin-ui-test", "--short-sample", "--guided-capture"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-editing"
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        for label in ["Allow Once", "Allow"] where prompts[label].exists { prompts[label].tap() }
        let rules = app.staticTexts["validation.routeRules"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Passed'"), object: rules)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed, rules.label)
        let original = try plannerSnapshot()
        XCTAssertEqual(original.saved.stops.map(\.name), ["Test cafe", "Test pond"])
        XCTAssertEqual(original.saved.stops.map(\.waitSeconds), [90, 30])
        tap(app.buttons["Open saved route"])
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        return original
    }

    // Keep the target above the pinned playback actions and scroll from the
    // side of the form so a map or picker never consumes the gesture.
    private func routeButton(_ label: String, live: Bool = false, towardTop: Bool = false) -> XCUIElement {
        let button = app.buttons[label]
        let footer = app.buttons[live ? "End route" : "Show route"]
        let header = live ? app.navigationBars["Your route"] : planner
        for _ in 0..<9 {
            let top = header.frame.maxY
            let bottom = footer.exists ? footer.frame.minY - 24 : app.frame.maxY - 60
            if button.exists && button.isHittable && button.frame.minY >= top && button.frame.maxY <= bottom {
                return button
            }
            let above = button.exists ? button.frame.minY < top : towardTop
            let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.35))
            let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.77))
            (above ? upper : lower).press(forDuration: 0.05, thenDragTo: above ? lower : upper)
        }
        XCTFail("Cannot reach \(label)")
        return button
    }

    private func closePlanner(saving: Bool) throws -> PlannerSnapshot {
        if saving {
            tap(routeButton("Save changes"))
            let alert = app.alerts["Save trip"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            tap(alert.buttons["Save"])
            XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 6))
        }
        tap(planner.buttons["Cancel"])
        XCTAssertTrue(planner.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        return try plannerSnapshot()
    }

    func testFullScreenPausePreservesSavedPath() throws {
        let before = try openPlannerFixture()
        tap(routeButton("Stop and route options"))
        tap(app.buttons["Pause on this path"])
        let pause = app.navigationBars["Pause along path"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        tap(app.buttons["Choose pause on full-screen map"])
        XCTAssertTrue(app.navigationBars["Choose stop"].waitForExistence(timeout: 8))
        let use = app.buttons["Use this place"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        XCTAssertFalse(use.isEnabled)
        tap(app.buttons["Map center"])
        XCTAssertTrue(app.staticTexts["Dropped pin"].firstMatch.waitForExistence(timeout: 5))
        capture("path-pause-01-choose-pin")
        tap(use)
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        let name = try XCTUnwrap(app.textFields["Stop name"].value as? String)
        XCTAssertTrue(["Dropped pin", "Near Dropped pin"].contains(name))
        XCTAssertTrue(app.staticTexts["Wait: 1 min"].exists)
        capture("path-pause-02-on-path")
        tap(pause.buttons["Add"])
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        _ = routeButton("Wait at \(name), 1 min", towardTop: true)
        capture("path-pause-03-timeline")

        let after = try closePlanner(saving: true)
        XCTAssertEqual(after.directionsRequests, before.directionsRequests)
        XCTAssertEqual(after.count, before.count)
        XCTAssertEqual(after.saved.id, before.saved.id)
        XCTAssertEqual(after.saved.points, before.saved.points)
        XCTAssertEqual(after.saved.originName, before.saved.originName)
        XCTAssertEqual(after.saved.destinationName, before.saved.destinationName)
        XCTAssertEqual(after.saved.stops.count, 3)
        let inserted = try XCTUnwrap(after.saved.stops.first { $0.name == name })
        XCTAssertEqual(inserted.waitSeconds, 60)
        XCTAssertGreaterThan(inserted.metres, 0)
        XCTAssertLessThan(inserted.metres, before.saved.stops[0].metres * 3)
        XCTAssertEqual(after.saved.stops.map(\.metres), after.saved.stops.map(\.metres).sorted())
        XCTAssertEqual(after.saved.stops.filter { $0.id != inserted.id }, before.saved.stops)
        tap(app.buttons["Reopen last saved route"])
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        _ = routeButton("Wait at \(name), 1 min")
        capture("path-pause-04-reopened")
        XCTAssertEqual(try closePlanner(saving: false), after)
    }

    func testMapStopRecalculatesOnceAndCancelPreservesRoute() throws {
        var original = try openPlannerFixture()
        tap(routeButton("Options"))
        tap(routeButton("Move places on map"))
        let editor = app.navigationBars["Edit route on map"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        tap(app.buttons["Add stop"])
        XCTAssertTrue(app.staticTexts["Tap the map to add a stop"].waitForExistence(timeout: 5))
        let handles = app.descendants(matching: .any)
        let added = handles["waypoint.stop 3"].firstMatch
        XCTAssertFalse(added.exists)
        // The sample runs southwest to northeast. Choose a clear point northwest
        // of the line, separated from every existing draggable handle.
        let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.40))
        let location = point.screenPoint
        for name in ["start", "stop 1", "stop 2", "finish"] {
            let handle = handles["waypoint.\(name)"].firstMatch
            XCTAssertTrue(handle.exists)
            XCTAssertFalse(handle.frame.insetBy(dx: -10, dy: -10).contains(location))
        }
        // The instruction changes height after the tap. Measure from the
        // unchanged start handle so the map can move with the updated header.
        let start = handles["waypoint.start"].firstMatch
        let startBefore = start.frame
        point.tap()
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertEqual(added.frame.midX - start.frame.midX, location.x - startBefore.midX, accuracy: 6)
        XCTAssertEqual(added.frame.midY - start.frame.midY, location.y - startBefore.midY, accuracy: 6)
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        capture("map-stop-01-added")
        tap(editor.buttons["Done"])
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        _ = routeButton("Wait at Map stop 3, Pass through", towardTop: true)
        _ = routeButton("Stop 3, Map stop 3", towardTop: true)
        capture("map-stop-02-recalculated")
        _ = routeButton("Wait at Test pond, 30 sec", towardTop: true)
        _ = routeButton("Wait at Test cafe, 1 min 30 sec", towardTop: true)
        original.directionsRequests += 1
        XCTAssertEqual(try closePlanner(saving: false), original)
        tap(app.buttons["Reopen last saved route"])
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        _ = routeButton("Stop 2, Test pond")
        _ = routeButton("Destination, \(original.saved.destinationName)")
        XCTAssertFalse(app.buttons["Stop 3, Map stop 3"].exists)
        capture("map-stop-03-original-restored")
        XCTAssertEqual(try closePlanner(saving: false), original)
    }

    func testSwapRequiresConfirmationAndReversesStops() throws {
        let before = try openPlannerFixture()
        let confirm = app.alerts["Replace this saved path with new directions?"]
        func requestSwap() {
            tap(routeButton("Stop and route options"))
            tap(app.buttons["Swap start and destination"])
            XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        }
        requestSwap()
        capture("swap-01-confirmation")
        tap(confirm.buttons["Keep current path"])
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        _ = routeButton("Start, \(before.saved.originName)", towardTop: true)
        _ = routeButton("Stop 1, Test cafe")
        _ = routeButton("Stop 2, Test pond")
        _ = routeButton("Destination, \(before.saved.destinationName)")
        capture("swap-02-kept")
        requestSwap()
        tap(confirm.buttons["Recalculate directions"])
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        _ = routeButton("Start, \(before.saved.destinationName)", towardTop: true)
        _ = routeButton("Stop 1, Test pond")
        _ = routeButton("Stop 2, Test cafe")
        _ = routeButton("Destination, \(before.saved.originName)")
        capture("swap-03-reversed")
        let after = try closePlanner(saving: true)
        XCTAssertEqual(after.directionsRequests, before.directionsRequests + 1)
        XCTAssertEqual(after.count, before.count)
        XCTAssertEqual(after.saved.id, before.saved.id)
        XCTAssertEqual(after.saved.originName, before.saved.destinationName)
        XCTAssertEqual(after.saved.destinationName, before.saved.originName)
        XCTAssertEqual(after.saved.points.first, before.saved.points.last)
        XCTAssertEqual(after.saved.points.last, before.saved.points.first)
        XCTAssertEqual(after.saved.stops.map(\.id), before.saved.stops.reversed().map(\.id))
        XCTAssertEqual(after.saved.stops.map(\.name), ["Test pond", "Test cafe"])
        XCTAssertEqual(after.saved.stops.map(\.waitSeconds), [30, 90])
        XCTAssertLessThan(after.saved.stops[0].metres, after.saved.stops[1].metres)
    }
}

extension RouteHistoryUITests {
    private struct LocationWrite: Decodable {
        let latitude, longitude, startedAt: Double
    }

    private func confirmedWrites(_ name: String) throws -> [LocationWrite] {
        tap(app.buttons["validation.readPlaybackTrace"])
        let raw = app.staticTexts["validation.playbackTrace"].label
        let attachment = XCTAttachment(string: raw)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return try JSONDecoder().decode([LocationWrite].self, from: Data(raw.utf8))
    }

    func testPassedStopKeepsPauseAndAllowsAnotherPoint() throws {
        launch("route-paused-stop")
        let original = try readSavedRoute()
        tap(app.tabBars.buttons["Library"])
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch)
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        tap(app.buttons["Show route"])
        tap(app.buttons["Start route"])
        XCTAssertTrue(app.buttons["Continue now"].waitForExistence(timeout: 12))
        tap(app.buttons["session.pause"])
        let resume = app.buttons.matching(NSPredicate(format: "identifier == 'session.pause' AND label == 'Resume'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        let skip = app.buttons["Skip wait"]
        tap(skip)
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))
        let paused = try confirmedWrites("passed-stop-01-paused-confirmations")
        let observeThrough = ProcessInfo.processInfo.systemUptime + 11
        let museum = try XCTUnwrap(paused.last)
        XCTAssertEqual(museum.latitude, 40.7705, accuracy: 0.000001)
        XCTAssertEqual(museum.longitude, -73.981, accuracy: 0.000001)
        capture("passed-stop-01-paused")

        // The same label appears on the map. Target the visible menu cell.
        tap(app.buttons["route.actions"])
        let details = app.collectionViews.buttons["Route details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        let cell = details.frame
        let bounds = app.frame
        XCTAssertTrue(!cell.isEmpty && bounds.contains(cell) && details.isEnabled)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: cell.midX - bounds.minX, dy: cell.midY - bounds.minY)).tap()
        let live = app.navigationBars["Your route"]
        XCTAssertTrue(live.waitForExistence(timeout: 8))
        tap(routeButton("Add stop ahead", live: true))
        let editor = app.navigationBars["Add stop ahead"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        let position = app.sliders["Stop position along route"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        position.adjust(toNormalizedSliderPosition: 0)
        let name = app.textFields["Stop name"]
        tap(name)
        name.typeText("Oak gate\n")
        XCTAssertEqual(name.value as? String, "Oak gate")
        tap(editor.buttons["Add"])
        let warning = app.staticTexts["Choose a point farther ahead on the route."]
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.4))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.8))
        for _ in 0..<3 where !warning.exists || !warning.isHittable {
            lower.press(forDuration: 0.05, thenDragTo: upper)
        }
        XCTAssertTrue(warning.exists && warning.isHittable)
        XCTAssertTrue(editor.exists)
        XCTAssertTrue(app.staticTexts["Wait: 1 min"].exists)
        capture("passed-stop-02-rejected")
        for _ in 0..<3 where !position.exists || !position.isHittable {
            upper.press(forDuration: 0.05, thenDragTo: lower)
        }
        XCTAssertEqual(name.value as? String, "Oak gate")
        XCTAssertTrue(position.isEnabled && position.isHittable)
        position.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
        tap(editor.buttons["Add"])
        XCTAssertTrue(live.waitForExistence(timeout: 8))
        _ = routeButton("Wait at Oak gate, 1 min", live: true, towardTop: true)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Wait at Oak gate, 1 min'")).count, 1)
        XCTAssertTrue(app.buttons["Continue route"].isEnabled)
        capture("passed-stop-03-ahead")
        tap(live.buttons["Done"])
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        // Include a ten-second refresh even if the simulator completed the
        // editor interaction more quickly. No playback command until Resume.
        let remaining = observeThrough - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            let observed = expectation(description: "Observe a held-location refresh")
            DispatchQueue.global().asyncAfter(deadline: .now() + remaining) { observed.fulfill() }
            XCTAssertEqual(XCTWaiter.wait(for: [observed], timeout: remaining + 5), .completed)
        }
        let held = try confirmedWrites("passed-stop-04-held-confirmations")
        XCTAssertGreaterThan(held.count, paused.count, "A held-location refresh should occur while editing")
        func atMuseum(_ write: LocationWrite) -> Bool {
            abs(write.latitude - museum.latitude) < 0.0000001 && abs(write.longitude - museum.longitude) < 0.0000001
        }
        XCTAssertTrue(held.dropFirst(paused.count).allSatisfy(atMuseum))
        capture("passed-stop-04-still-paused")
        let resumedAt = ProcessInfo.processInfo.systemUptime
        tap(resume)
        let waiting = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "left · Oak gate")).firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 12))
        let moved = try confirmedWrites("passed-stop-05-departure-confirmations")
        let departure = try XCTUnwrap(moved.dropFirst(paused.count).first { !atMuseum($0) })
        XCTAssertGreaterThanOrEqual(departure.startedAt, resumedAt)
        let newStop = try XCTUnwrap(moved.last)
        XCTAssertEqual(newStop.latitude, museum.latitude, accuracy: 0.000001)
        XCTAssertGreaterThan(newStop.longitude, museum.longitude)
        XCTAssertLessThan(newStop.longitude, -73.9802)
        capture("passed-stop-05-waiting-at-new-stop")
        let stop = app.buttons["session.stop"]
        tap(stop)
        tap(app.alerts["session.stopConfirmation"].buttons["Stop spoofing"])
        XCTAssertTrue(stop.waitForNonExistence(timeout: 12))
        let film = app.descendants(matching: .any)["session.daisies"].firstMatch
        if film.waitForExistence(timeout: 2) { XCTAssertTrue(film.waitForNonExistence(timeout: 24)) }
        let saved = try readSavedRoute()
        XCTAssertTrue(NSDictionary(dictionary: original).isEqual(to: saved), "A live edit changed the saved route")
    }
}
