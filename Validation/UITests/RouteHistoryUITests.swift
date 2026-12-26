import CoreLocation
import XCTest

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
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.waitForExistence(timeout: 10), "Missing \(button)", file: file, line: line)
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
        XCTAssertTrue(app.navigationBars["Edit history"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 5))
    }

    private func openVersion(named name: String, reason: String) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, reason))
        tap(row.firstMatch)
        XCTAssertTrue(app.navigationBars["Earlier version"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[name].exists)
        XCTAssertTrue(app.staticTexts[reason].exists)
    }

    private func restore(_ frame: String) {
        let restore = app.buttons["Restore this version"]
        for _ in 0..<3 where !restore.exists || !restore.isHittable { app.swipeUp() }
        tap(restore)
        let confirm = app.buttons["Restore version"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        capture(frame)
        tap(confirm)
        XCTAssertTrue(app.navigationBars["Earlier version"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Edit history"].waitForExistence(timeout: 8))
    }

    private func verifyIdleMap() {
        tap(app.tabBars.buttons["Map"])
        XCTAssertTrue(app.buttons["map.whereTo"].waitForExistence(timeout: 10))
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
        XCTAssertTrue(rename.waitForExistence(timeout: 8))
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
        XCTAssertTrue(app.navigationBars["Edit history"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[edited].exists, "Going back from a preview must keep the current trip")
        openVersion(named: original, reason: "Before renaming")
        restore("history-04-confirm")
        XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 6))
        capture("history-05-restored")
        tap(app.navigationBars["Edit history"].buttons["Done"])
        XCTAssertTrue(app.buttons["Options for " + original].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Options for " + edited].exists)
        verifyIdleMap()

        app.terminate()
        launch("home-professional-demo", preserving: true)
        openRoutes()
        openHistory(original)
        openVersion(named: edited, reason: "Before restoring an earlier version")
        capture("history-06-replaced-after-relaunch")
        restore("history-07-confirm-undo")
        XCTAssertTrue(app.staticTexts[edited].waitForExistence(timeout: 6))
        tap(app.navigationBars["Edit history"].buttons["Done"])
        XCTAssertTrue(app.buttons["Options for " + edited].waitForExistence(timeout: 8))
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
        capture("path-01-bend")
        tap(app.buttons["Delete"])
        tap(app.buttons["Undo edit"])
        selectPoint(2, count: 3)
        XCTAssertTrue(app.buttons["Delete"].isEnabled)
        tap(app.buttons["Redo edit"])
        selectPoint(1, count: 2)
        XCTAssertFalse(app.buttons["Delete"].isEnabled)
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
        capture("drawing-04-review")
        tap(planner.buttons["Cancel"])
        XCTAssertTrue(planner.waitForNonExistence(timeout: 10))
        verifyIdleMap()
    }
}
