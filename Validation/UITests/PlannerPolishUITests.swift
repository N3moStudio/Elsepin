import XCTest

final class PlannerPolishUITests: XCTestCase {
    private let app = XCUIApplication()

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func openDraft(narrow: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test", "--short-sample"]
        if narrow { app.launchArguments.append("--narrow-draft") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "route-editing"
        app.launch()
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Allow Once", "Allow"] {
            let allow = spring.buttons[label]
            if allow.waitForExistence(timeout: 1), allow.isHittable { allow.tap() }
        }
        XCTAssertTrue(app.buttons["Open saved route"].waitForExistence(timeout: 20))
        app.buttons["Open saved route"].tap()
    }

    private func checkGap(_ above: XCUIElement, _ below: XCUIElement) {
        XCTAssertTrue(above.exists && below.exists)
        XCTAssertGreaterThanOrEqual(above.frame.height, 44)
        XCTAssertGreaterThanOrEqual(below.frame.height, 44)
        let gap = below.frame.minY - above.frame.maxY
        print("DRAFT_GAP \(above.label) to \(below.label) = \(gap)")
        XCTAssertEqual(gap, 8, accuracy: 1)
    }

    func testNarrowDraftKeepsLongStopsSpeedsAndWaitsReachable() {
        openDraft(narrow: true)
        let first = "Riverside Conservatory Terrace"
        let second = "Waterfront Observatory Gardens"
        let planner = app.navigationBars["Plan a route"]
        XCTAssertTrue(planner.waitForExistence(timeout: 8))
        let footer = app.buttons["Show route"]
        XCTAssertTrue(footer.waitForExistence(timeout: 8))
        let list = app.collectionViews.containing(.button, identifier: "route.reorder").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertEqual(list.frame.width, 320, accuracy: 1)
        func reveal(_ label: String) -> XCUIElement {
            let button = app.buttons[label]
            for _ in 0..<8 {
                let top = planner.frame.maxY
                if button.exists, button.frame.minY >= top, button.frame.maxY < footer.frame.minY,
                   button.isHittable {
                    XCTAssertGreaterThanOrEqual(button.frame.height, 44)
                    return button
                }
                let above = button.exists && button.frame.minY < top
                let upper = list.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.49))
                let lower = list.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.73))
                (above ? upper : lower).press(forDuration: 0.06, thenDragTo: above ? lower : upper,
                                              withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            XCTFail("Cannot reach \(label)")
            return button
        }
        func visitSearch(_ button: XCUIElement) {
            button.tap()
            let search = app.navigationBars["Find a stop"]
            XCTAssertTrue(search.waitForExistence(timeout: 8))
            search.buttons.firstMatch.tap()
            XCTAssertTrue(planner.waitForExistence(timeout: 6))
        }
        let movement = reveal("Movement to " + first)
        XCTAssertEqual(movement.value as? String, "Walk · 2.0 mph")
        let name = reveal("Stop 1, " + first)
        XCTAssertGreaterThan(name.frame.height, 44)
        capture("narrow-draft-01-names")
        visitSearch(name)
        let wait = reveal("Wait at " + first + ", 1 min 30 sec")
        wait.tap()
        let editor = app.navigationBars["Wait at stop"]
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Wait: 1 min 30 sec"].exists)
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 6))
        let next = reveal("Movement to " + second)
        XCTAssertEqual(next.value as? String, "Walk · 4.0 mph")
        checkGap(wait, next)
        next.tap()
        let leg = app.navigationBars["Leg movement"]
        XCTAssertTrue(leg.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["4.0 mph"].exists)
        leg.buttons.matching(NSPredicate(format: "label != 'Done'")).firstMatch.tap()
        XCTAssertTrue(planner.waitForExistence(timeout: 6))
        XCTAssertGreaterThan(reveal("Stop 2, " + second).frame.height, 44)
        let lastWait = reveal("Wait at " + second + ", 30 sec")
        let last = reveal("Movement to Riverside Walk")
        XCTAssertEqual(last.value as? String, "Walk · 3.0 mph")
        checkGap(lastWait, last)
        let addStop = reveal("Add stop")
        checkGap(app.buttons["route.arrival"], addStop)
        capture("narrow-draft-02-arrival")
        visitSearch(addStop)
        XCTAssertTrue(footer.isEnabled && footer.isHittable)
        footer.tap()
        XCTAssertTrue(planner.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testDragStopsAndPreviewMotion() throws {
        openDraft()
        let practice = app.buttons["Preview without changing location"]
        XCTAssertTrue(practice.waitForExistence(timeout: 8))
        practice.tap()
        let speed = app.staticTexts["route.preview.speed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        let initial = speed.label
        let slider = app.sliders["Preview position"]
        slider.adjust(toNormalizedSliderPosition: 0.43)
        XCTAssertNotEqual(speed.label, initial)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("planner-01-motion")
        let graph = app.buttons["Speed details"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        if !graph.isHittable { app.swipeUp() }
        graph.tap()
        XCTAssertTrue(app.staticTexts["The line shows speed by distance. Orange marks your position."].waitForExistence(timeout: 6))
        app.swipeUp()
        capture("planner-01-speed-details")
        app.navigationBars["Route preview"].buttons["Done"].tap()
        let reorder = app.buttons["route.reorder"]
        XCTAssertTrue(reorder.waitForExistence(timeout: 6))
        reorder.tap()
        let apply = app.buttons["route.order.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled)
        capture("planner-02-before")
        // The two movable rows live in their own List. Drag the first native
        // reorder handle below the second row without moving either endpoint.
        let first = app.cells.element(boundBy: 0)
        let second = app.cells.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        let handle = first.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch
        let dragOrigin = handle.exists ? handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) :
            first.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        dragOrigin.press(forDuration: 0.65, thenDragTo: second.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.83)),
                    withVelocity: .slow, thenHoldForDuration: 0.35)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 6), .completed)
        capture("planner-03-reordered")
        apply.tap()
        let recalculate = app.buttons["Recalculate route"]
        XCTAssertTrue(recalculate.waitForExistence(timeout: 6))
        recalculate.tap()
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 10))
        let pond = app.buttons["Movement to Test pond"]
        let cafe = app.buttons["Movement to Test cafe"]
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.76))
        start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(pond.waitForExistence(timeout: 5))
        XCTAssertTrue(cafe.waitForExistence(timeout: 5))
        XCTAssertLessThan(pond.frame.minY, cafe.frame.minY)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("planner-04-legs")
        checkGap(app.buttons["Wait at Test pond, 30 sec"], cafe)
        checkGap(app.buttons["Wait at Test cafe, 1 min 30 sec"], app.buttons["Movement to Riverside Walk"])
        checkGap(app.buttons["route.arrival"], app.buttons["Add stop"])
    }
}
