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

    // AX subtracts screen coordinates. A 44 pt row at fractional y can
    // come back as 43.999999999999886. Normalize only one coordinate ULP.
    private func checkTarget(_ frame: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let error = max(frame.minY.ulp, frame.maxY.ulp)
        let height = abs(frame.height - 44) <= error ? 44 : frame.height
        XCTAssertGreaterThanOrEqual(height, 44, "\(frame)", file: file, line: line)
    }

    private func checkGap(_ above: XCUIElement, _ below: XCUIElement) {
        XCTAssertTrue(above.exists && below.exists)
        let first = above.frame
        let second = below.frame
        checkTarget(first)
        checkTarget(second)
        let gap = second.minY - first.maxY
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
        let reorder = app.buttons["route.reorder"]
        checkTarget(reorder.frame)
        XCTAssertGreaterThanOrEqual(reorder.frame.width, 44)
        let focus = app.buttons["planner.cycleStops"].frame
        let preview = app.buttons["Preview without changing location"].frame
        checkTarget(focus)
        checkTarget(preview)
        XCTAssertTrue(list.frame.contains(focus) && list.frame.contains(preview))
        XCTAssertLessThan(focus.maxX, preview.minX)
        // VoiceOver still reported Preview when the visible label collapsed
        // to a 57 × 91 pt icon. Require room for the caption in a single row.
        XCTAssertGreaterThanOrEqual(preview.width, 70, "\(preview)")
        XCTAssertEqual(preview.height, 44, accuracy: 1)
        XCTAssertEqual(focus.height, preview.height, accuracy: 1)
        XCTAssertEqual(focus.midY, preview.midY, accuracy: 1)
        func reveal(_ label: String) -> XCUIElement {
            let button = app.buttons[label]
            for _ in 0..<8 {
                let top = planner.frame.maxY
                if button.exists, button.frame.minY >= top, button.frame.maxY < footer.frame.minY,
                   button.isHittable {
                    checkTarget(button.frame)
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
        checkTarget(reorder.frame)
        XCTAssertTrue(reorder.isHittable)
        reorder.tap()
        let apply = app.buttons["route.order.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled)
        capture("planner-02-before")
        // The presenting list can still contribute cells. Both native grips
        // identify the movable rows on the sheet, even with a map behind it.
        let first = app.buttons["Reorder 1"]
        let second = app.buttons["Reorder 2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(first.exists && first.isHittable && second.isHittable)
        XCTAssertLessThan(first.frame.maxY, second.frame.minY)
        let dragOrigin = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let destination = second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        dragOrigin.press(forDuration: 0.65, thenDragTo: destination,
                         withVelocity: .slow, thenHoldForDuration: 0.35)
        // Start reading as soon as the drag ends. The predicate waiter deferred
        // its first read, then spent the remaining budget describing the map.
        // Keep the same six-second limit, including the cost of the AX read.
        let started = ProcessInfo.processInfo.systemUptime
        let enabled = apply.isEnabled || apply.wait(
            for: \.isEnabled, toEqual: true,
            timeout: max(0, 6 - (ProcessInfo.processInfo.systemUptime - started))
        )
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        print("DRAFT_APPLY enabled=\(enabled) elapsed=\(elapsed)")
        XCTAssertTrue(enabled)
        XCTAssertLessThanOrEqual(elapsed, 6)
        XCTAssertTrue(app.staticTexts["Order changed. Tap Apply for new directions."].exists)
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
