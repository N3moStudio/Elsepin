import XCTest

final class StopChoiceUITests: XCTestCase {
    private let app = XCUIApplication()
    private var planner: XCUIElement { app.navigationBars["Plan a route"] }
    private var editor: XCUIElement { app.navigationBars["Wait at stop"] }

    private func launch(_ scenario: String, arguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test"] + arguments
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        for label in ["Allow Once", "Allow"] where prompts[label].exists { prompts[label].tap() }
    }

    override func tearDown() {
        if app.state == .runningForeground && testRun?.failureCount != 0 {
            capture("stop-choice-failure")
            add(XCTAttachment(string: app.debugDescription))
        }
        app.terminate()
        super.tearDown()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // The route fixture reads a fresh TripLibrary from disk. Compare the full
    // stop rows and route geometry after each save, including order and IDs.
    private struct Readback: Decodable, Equatable {
        struct Trip: Decodable, Equatable {
            struct Stop: Decodable, Equatable {
                let id: UUID
                let name: String
                let metres: Double
                var waitSeconds: Double
            }
            let id: UUID
            let points: [[String: Double]]
            var stops: [Stop]
        }
        let loadError: String
        let count: Int
        let directionsRequests: Int
        var saved: Trip
    }

    private func readback() throws -> Readback {
        let read = app.buttons["Read saved data"]
        XCTAssertTrue(read.waitForExistence(timeout: 8))
        read.tap()
        let json = app.staticTexts["validation.savedSnapshot"].label
        let snapshot = try JSONDecoder().decode(Readback.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.loadError, "")
        return snapshot
    }

    // As in the route editing suite, scroll outside the preview map and keep
    // the whole row above the fixed Show route action before tapping it.
    private func routeButton(_ label: String) -> XCUIElement {
        let button = app.buttons[label]
        let footer = app.buttons["Show route"]
        for _ in 0..<9 {
            let top = planner.frame.maxY
            let bottom = footer.exists ? footer.frame.minY - 24 : app.frame.maxY - 60
            if button.exists && button.isHittable && button.frame.minY >= top && button.frame.maxY <= bottom {
                return button
            }
            let above = button.exists && button.frame.minY < top
            let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.35))
            let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.77))
            (above ? upper : lower).press(forDuration: 0.05, thenDragTo: above ? lower : upper)
        }
        XCTFail("Cannot reach \(label)")
        return button
    }

    private func chooseSeconds(at name: String, from original: String, to seconds: Int, expected: String) {
        routeButton("Wait at \(name), \(original)").tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Wait: \(original)"].waitForExistence(timeout: 5))
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.element(boundBy: 2).waitForExistence(timeout: 5))
        XCTAssertEqual(wheels.count, 3)
        let secondsWheel = wheels.element(boundBy: 2)
        XCTAssertTrue(secondsWheel.isHittable)
        secondsWheel.adjust(toPickerWheelValue: String(seconds))
        XCTAssertTrue(app.staticTexts["Wait: \(expected)"].waitForExistence(timeout: 5))
    }

    private func saveAndClose() {
        routeButton("Save changes").tap()
        let alert = app.alerts["Save trip"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 5))
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 5))
    }

    func testSecondsWheelCancelsEditsOneStopAndAppliesToAll() throws {
        launch("route-editing")
        let rules = app.staticTexts["validation.routeRules"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Passed'"), object: rules)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
        var expected = try readback()
        XCTAssertEqual(expected.saved.stops.map(\.name), ["Test cafe", "Test pond"])
        XCTAssertEqual(expected.saved.stops.map(\.waitSeconds), [90, 30])

        app.buttons["Open saved route"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        chooseSeconds(at: "Test cafe", from: "1 min 30 sec", to: 32, expected: "1 min 32 sec")
        capture("stop-choice-01-before-cancel")
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(routeButton("Wait at Test cafe, 1 min 30 sec").isHittable)
        capture("stop-choice-02-cancelled")

        chooseSeconds(at: "Test cafe", from: "1 min 30 sec", to: 37, expected: "1 min 37 sec")
        capture("stop-choice-03-before-done")
        editor.buttons["Done"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(routeButton("Wait at Test cafe, 1 min 37 sec").isHittable)
        XCTAssertTrue(routeButton("Wait at Test pond, 30 sec").isHittable)
        capture("stop-choice-04-only-cafe")
        saveAndClose()
        expected.saved.stops[0].waitSeconds = 97
        XCTAssertEqual(try readback(), expected)

        app.buttons["Reopen last saved route"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        XCTAssertTrue(routeButton("Wait at Test cafe, 1 min 37 sec").isHittable)
        chooseSeconds(at: "Test pond", from: "30 sec", to: 43, expected: "43 sec")
        let apply = app.buttons["Apply to all 2 stops"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        capture("stop-choice-05-before-apply-all")
        // Even a blank sliver of a clipped row can count as hittable.
        // Require the full control before any scroll or sheet expansion.
        let frame = apply.frame
        XCTAssertTrue(apply.isHittable && apply.isEnabled)
        XCTAssertGreaterThanOrEqual(frame.height, 44)
        XCTAssertGreaterThanOrEqual(frame.minY, editor.frame.maxY)
        XCTAssertLessThanOrEqual(frame.maxY, app.frame.maxY - 34)
        XCTAssertTrue(app.frame.contains(frame))
        apply.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(routeButton("Wait at Test pond, 43 sec").isHittable)
        capture("stop-choice-06-applied")
        saveAndClose()
        expected.saved.stops[0].waitSeconds = 43
        expected.saved.stops[1].waitSeconds = 43
        XCTAssertEqual(try readback(), expected)
        app.buttons["Reopen last saved route"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        XCTAssertTrue(routeButton("Wait at Test cafe, 43 sec").isHittable)
        XCTAssertTrue(routeButton("Wait at Test pond, 43 sec").isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("stop-choice-07-reopened")
    }

    #if !ELSEPIN_LIVE_SEARCH
    func testPlanRouteFromSearchThenCancelKeepsPreparedRoute() {
        launch("home-professional-demo", arguments: ["--area-search-fixture"])
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 8))
        routes.tap()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        let show = app.buttons["Show route"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertTrue(show.isEnabled)
        show.tap()

        let name = app.buttons["route.preparedName"]
        func assertPrepared() {
            let start = app.buttons["Start route"]
            XCTAssertTrue(start.waitForExistence(timeout: 10))
            XCTAssertTrue(start.isHittable && start.isEnabled)
            XCTAssertEqual(name.label, "Hudson Greenway")
            XCTAssertTrue(app.buttons["Discard route preview"].isHittable)
            XCTAssertFalse(app.buttons["session.stop"].exists)
            XCTAssertFalse(app.buttons["session.pause"].exists)
        }
        assertPrepared()
        capture("search-plan-01-original")
        app.buttons["map.whereTo"].tap()
        let field = app.textFields["route.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("bakery\n")
        let results = app.buttons.matching(identifier: "placeSearch.result")
        let bakery = results.matching(NSPredicate(format: "label CONTAINS %@", "Park Bakery")).firstMatch
        XCTAssertTrue(bakery.waitForExistence(timeout: 8))
        XCTAssertEqual(results.count, 2)
        capture("search-plan-02-results")
        bakery.tap()
        let plan = app.buttons["placeSearch.planRoute"]
        XCTAssertTrue(plan.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Park Bakery"].exists)
        capture("search-plan-03-actions")
        plan.tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 10))
        XCTAssertTrue(routeButton("Destination, Park Bakery").isHittable)
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        XCTAssertFalse(show.isEnabled, "A destination alone must not enable Show route")
        XCTAssertTrue(planner.buttons["Cancel"].isHittable)
        capture("search-plan-04-draft")
        planner.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.navigationBars["Where to?"].exists)
        assertPrepared()
        capture("search-plan-05-cancelled")

        // Reopen the original preview to verify both endpoints behind its title.
        name.tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        XCTAssertTrue(routeButton("Start, Riverside Park").isHittable)
        XCTAssertTrue(routeButton("Destination, Hudson Greenway").isHittable)
        XCTAssertTrue(show.isEnabled)
        capture("search-plan-06-original-reopened")
        planner.buttons["Cancel"].tap()
        assertPrepared()
    }
    #endif
}
