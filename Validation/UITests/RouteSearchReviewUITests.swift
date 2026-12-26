import XCTest

/// Both journeys use the shipping Find a stop screen and a saved drawn path.
/// The short path has one search window and never requests Apple detour directions.
final class RouteSearchReviewUITests: XCTestCase {
    private let app = XCUIApplication()
    private var planner: XCUIElement { app.navigationBars["Plan a route"] }
    private var live: XCUIElement { app.navigationBars["Your route"] }
    private var picker: XCUIElement { app.navigationBars["Find a stop"] }
    private var stop: XCUIElement { app.buttons["session.stop"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 420
    }

    private func launch(longApproach: Bool = false) {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi"]
        if longApproach { app.launchArguments.append("--long-museum-approach") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-paused-stop"
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        if prompts["Allow"].waitForExistence(timeout: 4) { prompts["Allow"].tap() }
        for title in ["Allow Once", "Allow While Using App", "Allow", "Keep Only While Using"] where prompts[title].exists {
            prompts[title].tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
    }

    override func tearDownWithError() throws {
        if app.state == .runningForeground && testRun?.hasSucceeded != true { capture("stop-search-failure") }
        app.terminate()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 10), file: file, line: line)
        XCTAssertTrue(control.isEnabled && control.isHittable, file: file, line: line)
        control.tap()
    }

    // Keep each route row clear of the preview and the fixed action bar.
    private func reveal(_ name: String) -> XCUIElement {
        let target = app.buttons[name]
        for _ in 0..<7 {
            let footer = app.buttons[live.exists ? "End route" : "Show route"]
            let top = app.frame.minY + 150
            let bottom = footer.exists ? footer.frame.minY - 12 : app.frame.maxY - 60
            if target.exists, target.isHittable, target.frame.minY >= top, target.frame.maxY <= bottom {
                return target
            }
            let above = target.exists && target.frame.minY < top
            let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.77))
            let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.39))
            (above ? upper : lower).press(forDuration: 0.05, thenDragTo: above ? lower : upper)
        }
        XCTFail("Cannot reach \(name)")
        return target
    }

    private func savedCopy() throws -> NSDictionary {
        tap(app.buttons["validation.readRouteLibrary"])
        let json = app.staticTexts["validation.routeLibrarySnapshot"].label
        let trips = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [NSDictionary])
        XCTAssertEqual(trips.count, 1)
        let trip = try XCTUnwrap(trips.first)
        XCTAssertEqual(trip["name"] as? String, "Test straight drive")
        XCTAssertEqual(trip["speedMPH"] as? Double, 90)
        XCTAssertEqual((trip["points"] as? [NSDictionary])?.count, 3)
        let stops = try XCTUnwrap(trip["stops"] as? [NSDictionary])
        XCTAssertEqual(stops.count, 1)
        XCTAssertEqual(stops.first?["name"] as? String, "Museum stop")
        XCTAssertEqual(stops.first?["waitSeconds"] as? Double, 45)
        return trip
    }

    private func openSavedRoute() {
        tap(app.tabBars.buttons["Library"])
        tap(app.buttons["library.category.routes"])
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Test straight drive")).firstMatch)
        checkPlanner()
    }

    private func checkPlanner() {
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Start, Museum Mile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stop 1, Museum stop"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Wait at Museum stop, 45 sec"].exists)
        XCTAssertTrue(app.buttons["Destination, Riverside Park"].exists)
        XCTAssertTrue(app.buttons["Show route"].isEnabled)
        XCTAssertFalse(app.buttons["Movement to Dropped pin"].exists)
        XCTAssertFalse(app.alerts["Recalculate this path?"].exists)
    }

    private func checkPicker() {
        XCTAssertTrue(picker.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Coffee"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["routeSearch.fullMap"].label, "Choose stop on full-screen map")
    }

    #if !ELSEPIN_LIVE_SEARCH
    func testRetryMissedSectionsReturnsOneStopAndBackKeepsRoute() throws {
        launch()
        let original = try savedCopy()
        openSavedRoute()
        tap(reveal("Add stop"))
        checkPicker()
        capture("retry-01-find-a-stop")
        let field = app.textFields["route.searchField"]
        tap(field)
        field.typeText("retry\n")
        let retry = app.buttons["routeSearch.more"]
        let error = app.staticTexts["routeSearch.empty"]
        let results = app.buttons.matching(identifier: "routeSearch.result")
        // The simulator adapter fails exactly two requests in this process.
        for attempt in 1...2 {
            XCTAssertTrue(error.waitForExistence(timeout: 8))
            XCTAssertTrue(error.label.contains("Check your connection and try again."))
            XCTAssertEqual(field.value as? String, "retry")
            XCTAssertEqual(results.count, 0)
            XCTAssertEqual(retry.label, "Retry missed sections")
            capture("retry-failure-\(attempt)")
            tap(retry)
        }
        XCTAssertTrue(results.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results.firstMatch.label.hasPrefix("Test cafe result for retry"))
        XCTAssertTrue(results.firstMatch.isHittable)
        XCTAssertTrue(app.staticTexts["routeSearch.resultsHeader"].exists)
        XCTAssertFalse(error.exists || retry.exists || app.staticTexts["routeSearch.note"].exists)
        capture("retry-04-recovered")
        tap(picker.buttons.firstMatch)
        XCTAssertTrue(picker.waitForNonExistence(timeout: 8))
        checkPlanner()
        XCTAssertFalse(field.exists)
        XCTAssertFalse(app.buttons["Movement to Test cafe result for retry"].exists)
        capture("retry-05-back-to-planner")
        tap(planner.buttons["Cancel"])
        tap(app.tabBars.buttons["Map"])
        XCTAssertFalse(stop.exists || app.buttons["Start route"].exists)
        XCTAssertEqual(try savedCopy(), original)
    }
    #endif

    private struct Write: Decodable {
        let startedAt, latitude, longitude: Double
    }

    private func confirmations(_ name: String) throws -> [Write] {
        tap(app.buttons["validation.readPlaybackTrace"])
        let json = app.staticTexts["validation.playbackTrace"].label
        let evidence = XCTAttachment(string: json)
        evidence.name = name
        evidence.lifetime = .keepAlways
        add(evidence)
        return try JSONDecoder().decode([Write].self, from: Data(json.utf8))
    }

    private func activePlan() throws -> NSDictionary {
        let json = try XCTUnwrap(app.staticTexts["validation.banner"].value as? String)
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
        XCTAssertNotNil(value["id"] as? String)
        return value
    }

    private func playback(_ title: String) -> XCUIElement {
        let button = app.buttons["session.pause"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "exists == true AND enabled == true AND hittable == true AND label == %@", title
        ), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
        XCTAssertTrue(stop.isHittable)
        return button
    }

    private func openOffRouteWarning(_ step: String) -> XCUIElement {
        tap(app.buttons["route.actions"])
        // The menu and underlying map can both expose a Route details action.
        let details = app.collectionViews.buttons["Route details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        XCTAssertTrue(details.isEnabled && !details.frame.isEmpty && app.frame.contains(details.frame))
        details.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        tap(reveal("Stop and route options"))
        let offRoute = app.collectionViews.buttons["Add stop off route…"].firstMatch
        XCTAssertTrue(offRoute.waitForExistence(timeout: 5))
        capture("off-route-\(step)-menu")
        // XCTest resolved an invalid default activation point while this
        // menu was open. Require the visible row and tap its actual center.
        XCTAssertTrue(offRoute.isEnabled && offRoute.isHittable)
        XCTAssertTrue(!offRoute.frame.isEmpty && app.frame.contains(offRoute.frame))
        offRoute.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let alert = app.alerts["Edit this route?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Hold location and edit"].isHittable)
        XCTAssertTrue(alert.buttons["Cancel"].isHittable)
        capture("off-route-\(step)-warning")
        return alert
    }

    func testOffRouteStopCancelKeepsMovementThenHoldAndKeepPath() throws {
        // At 1 mph the original 56 m approach ended during XCTest's animation
        // waits. This case needs to cancel while moving, before the 45 s stop.
        launch(longApproach: true)
        let saved = try savedCopy()
        openSavedRoute()
        // Edit only the current preview, never the 90 mph saved trip.
        tap(reveal("Movement to Museum stop"))
        let leg = app.navigationBars["Leg movement"]
        XCTAssertTrue(leg.waitForExistence(timeout: 8))
        let speed = app.sliders["Drive speed in miles per hour"]
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        XCTAssertEqual(speed.value as? String, "90.0 mph")
        let thumb = speed.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        thumb.press(forDuration: 0.1, thenDragTo: speed.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)))
        XCTAssertEqual(speed.value as? String, "1.0 mph")
        tap(leg.buttons["Done"])
        checkPlanner()
        tap(app.buttons["Show route"])
        tap(app.buttons["Start route"])
        _ = playback("Pause")
        let moving = try activePlan()
        XCTAssertEqual(moving["points"] as? NSArray, saved["points"] as? NSArray)
        let legs = try XCTUnwrap(moving["legs"] as? [NSDictionary])
        XCTAssertEqual(legs.first?["speedMPH"] as? Double, 1)
        capture("off-route-01-moving")

        let warning = openOffRouteWarning("02-moving")
        tap(warning.buttons["Cancel"])
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
        let cancelledAt = ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(app.buttons["Pause route"].isHittable)
        XCTAssertTrue(app.buttons["End route"].isHittable)
        tap(live.buttons["Done"])
        _ = playback("Pause")
        XCTAssertEqual(try activePlan(), moving, "Cancel must keep the same live route ID, geometry, stops and speeds")
        capture("off-route-03-cancelled")
        let resumed = try confirmations("moving-after-cancel").filter { $0.startedAt >= cancelledAt }
        let first = try XCTUnwrap(resumed.first)
        let last = try XCTUnwrap(resumed.last)
        XCTAssertGreaterThan(last.latitude, first.latitude)
        XCTAssertGreaterThan(last.startedAt, first.startedAt)
        XCTAssertLessThan(last.latitude, 40.7705, "Cancel must be tested before reaching Museum stop")
        for write in resumed {
            XCTAssertEqual(write.longitude, -73.981, accuracy: 0.00000001)
        }
        print("OFF_ROUTE confirmations=\(resumed.count) seconds=\(last.startedAt - first.startedAt) north=\(last.latitude - first.latitude)")

        playback("Pause").tap()
        _ = playback("Resume")
        let paused = try confirmations("paused-before-edit")
        let held = try XCTUnwrap(paused.last)
        capture("off-route-04-paused")
        let pausedWarning = openOffRouteWarning("05-paused")
        tap(pausedWarning.buttons["Hold location and edit"])
        checkPicker()
        capture("off-route-06-find-a-stop")
        tap(app.buttons["routeSearch.fullMap"])
        XCTAssertTrue(app.navigationBars["Choose stop"].waitForExistence(timeout: 8))
        let add = app.buttons["Add stop here"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        XCTAssertFalse(add.isEnabled)
        capture("off-route-07-map")
        tap(app.buttons["Map center"])
        XCTAssertTrue(app.staticTexts["Dropped pin"].waitForExistence(timeout: 5))
        capture("off-route-08-map-center")
        tap(add)
        let recalculate = app.alerts["Recalculate this path?"]
        XCTAssertTrue(recalculate.waitForExistence(timeout: 10))
        XCTAssertTrue(recalculate.buttons["Recalculate route"].isHittable)
        capture("off-route-09-recalculate")
        tap(recalculate.buttons["Keep current path"])
        XCTAssertTrue(recalculate.waitForNonExistence(timeout: 5))
        checkPlanner()
        XCTAssertFalse(app.buttons["End route"].exists)
        capture("off-route-10-original-path")
        tap(planner.buttons["Cancel"])
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(app.buttons["session.pause"].exists || app.staticTexts["route.activeStatus"].exists)
        XCTAssertEqual(try savedCopy(), saved)
        let writes = try confirmations("held-after-keep-path")
        XCTAssertGreaterThan(writes.count, paused.count)
        for write in writes.dropFirst(paused.count) {
            XCTAssertEqual(write.latitude, held.latitude, accuracy: 0.00000001)
            XCTAssertEqual(write.longitude, held.longitude, accuracy: 0.00000001)
        }
        capture("off-route-11-location-held")
        tap(stop)
        tap(app.alerts["session.stopConfirmation"].buttons["Stop spoofing"])
        XCTAssertTrue(stop.waitForNonExistence(timeout: 15))
    }
}
