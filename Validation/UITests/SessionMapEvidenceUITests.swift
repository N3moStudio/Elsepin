import Foundation
import XCTest

/// The validation app uses the simulator adapter. Keep its test-data banner
/// in every capture and exercise the same map controls as a regular session.
final class SessionMapEvidenceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testSimpleRoute() {
        captureRoute(simple: true, moving: "M01-simple-moving", paused: "M02-simple-paused",
                     menu: "M07-simple-route-actions")
    }

    func testSimpleLocation() {
        captureHold(simple: true, name: "M03-simple-holding")
    }

    func testAdvancedRoute() {
        captureRoute(simple: false, moving: "M04-advanced-moving", paused: "M05-advanced-paused",
                     menu: "M08-advanced-route-actions")
    }

    func testAdvancedLocation() {
        captureHold(simple: false, name: "M06-advanced-holding")
    }

    private func launch(_ scenario: String, extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi"] + extra
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if scenario == "route-directions-demo" || extra.contains("--prepare-held-session") {
            let allow = system.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
        }
        for name in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = system.alerts.buttons[name]
            if button.exists { button.tap() }
        }
        XCTAssertTrue(app.staticTexts["validation.banner"].waitForExistence(timeout: 20))
    }

    private func ready(_ button: XCUIElement) {
        let available = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true AND hittable == true"),
            object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 12), .completed)
    }

    private func playback(_ action: String) -> XCUIElement {
        let button = app.buttons.matching(NSPredicate(
            format: "identifier == 'session.pause' AND label == %@", action)).firstMatch
        ready(button)
        return button
    }

    private func selectSimple() {
        app.tabBars.buttons["Settings"].tap()
        let appearance = app.buttons["settings.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        appearance.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 8))
        let simple = app.segmentedControls["appearance.mapView"].buttons["Simple"]
        if !simple.isHittable { app.collectionViews.firstMatch.swipeUp() }
        ready(simple)
        simple.tap()
        XCTAssertTrue(simple.isSelected)
        app.tabBars.buttons["Map"].tap()
    }

    private func captureRoute(simple: Bool, moving: String, paused: String, menu: String) {
        launch("route-directions-demo")
        let start = app.buttons["validation.start"]
        requireValidationStart(start, timeout: 12)
        start.tap()

        // The native turn review jumps to the interior bend of Hudson
        // Greenway. Starting at the origin would give an empty progress bar.
        let instruction = app.buttons["map.routeInstruction"]
        ready(instruction)
        playback("Pause").tap()
        _ = playback("Resume")
        instruction.tap()
        let turn = app.buttons["directions.step.1"]
        ready(turn)
        turn.tap()
        let jump = app.buttons["directions.confirmJump"]
        ready(jump)
        jump.tap()
        let undo = app.buttons["Undo last route jump"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        if simple { selectSimple() }
        playback("Resume").tap()
        let pause = playback("Pause")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["route.destinationName"].label, "Hudson Greenway")
        let actions = app.buttons["route.actions"]
        ready(actions)
        let progress = app.descendants(matching: .any)["Route progress"].firstMatch
        XCTAssertEqual(progress.exists, !simple)
        capture(moving, header: instruction, controls: [pause, actions])
        pause.tap()
        let resume = playback("Resume")
        capture(paused, header: instruction, controls: [resume, actions])

        actions.tap()
        let movement = app.buttons["Mode & speed"]
        XCTAssertTrue(movement.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["End route and hold location"].exists)
        // Native menus temporarily block the map controls under them.
        Thread.sleep(forTimeInterval: 0.7)
        attachScreenshot(menu)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.18)).tap()
        XCTAssertTrue(movement.waitForNonExistence(timeout: 5))
        ready(resume)
        ready(app.buttons["session.stop"])
    }

    private func captureHold(simple: Bool, name: String) {
        // Resolve first-use notification UI before the held point starts
        // aging. The real evidence deadline and marker assertions still apply.
        launch("held-location", extra: ["--prepare-held-session"])
        if simple { selectSimple() }
        let teleport = app.buttons[simple ? "simple.teleport" : "Teleport"]
        // A late notification prompt can still be pending on return from
        // Appearance. The host prepares this pin only after the real callback.
        requireValidationStart(teleport, timeout: 12)
        for id in ["simple.save", "simple.dismiss", "simple.route"] { ready(app.buttons[id]) }
        XCTAssertFalse(app.buttons["map.favorite"].exists)
        Thread.sleep(forTimeInterval: 1)
        attachScreenshot(simple ? "M11-simple-pin" : "M12-advanced-pin")
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 12))
        let follow = app.buttons["map.follow"]
        ready(follow)
        follow.tap()
        // Let the Follow animation settle before the first marker snapshot.
        Thread.sleep(forTimeInterval: 2)
        let marker = app.descendants(matching: .any)["map.heldLocationMarker"].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["session.pause"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["simple.holdingCard"].firstMatch.exists, simple)
        capture(name, header: app.buttons["map.whereTo"], controls: [follow, marker], settled: true)
        app.buttons["map.connectionStatus"].tap()
        let details = app.navigationBars["Connection details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.buttons["Done"].tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        let stop = app.buttons["session.stop"]
        ready(stop)
        stop.tap()
        let panel = app.alerts["session.stopConfirmation"]
        let confirm = panel.buttons["Stop spoofing"]
        ready(confirm)
        let cancel = panel.buttons["Cancel"]
        ready(cancel)
        attachScreenshot(simple ? "M10-stop-alert" : "M09-stop-alert")
        cancel.tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 6))
        ready(stop)
        XCTAssertTrue(app.staticTexts["Holding location"].exists)

        if !simple {
            app.tabBars.buttons["Settings"].tap()
            let replay = app.buttons["settings.replayTour"]
            uncoverSettingsRow(replay)
            attachScreenshot("M13-replay-available")
            replay.tap()
            let skip = app.buttons["tour.skip"].firstMatch
            ready(skip)
            skip.tap()
            ready(stop)
            XCTAssertTrue(app.staticTexts["Holding location"].exists)
        }
        stop.tap()
        ready(confirm)
        confirm.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
    }

    func testFavoritesOrder() {
        launch("home-professional-demo")
        app.tabBars.buttons["Library"].tap()
        let edit = app.buttons["favorites.order"]
        ready(edit)
        edit.tap()
        XCTAssertTrue(app.navigationBars["Favorite order"].waitForExistence(timeout: 5))
        let reset = app.buttons["favorites.resetOrder"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(reset.isEnabled)
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot("M14-favorites")
        app.buttons["Cancel"].firstMatch.tap()
        ready(edit)
    }

    private func reveal(_ element: XCUIElement) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            list.swipeUp()
        }
        ready(element)
    }

    private func snapshot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(name)
    }

    func testAdvancedPinOverLiveHold() {
        launch("home-solid-pin-layout")
        let select = app.buttons["Select short address"]
        ready(select)
        select.tap()
        let teleport = app.buttons["Teleport"]
        ready(teleport)
        teleport.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let held = app.staticTexts["Holding location"]
        XCTAssertTrue(held.waitForExistence(timeout: 12))
        let point = app.staticTexts["validation.banner"]
        XCTAssertEqual(point.value as? String, "Holding first pin")
        let next = app.buttons["Select long address"]
        ready(next)
        next.tap()
        let bookmark = app.buttons["simple.save"]
        let stop = app.buttons["session.stop"]
        for button in [bookmark, stop, app.buttons["simple.route"], teleport] { ready(button) }
        XCTAssertFalse(app.buttons["map.favorite"].exists)
        XCTAssertEqual(point.value as? String, "Holding first pin")
        snapshot("M25-holding-with-preview")
        bookmark.tap()
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        XCTAssertEqual(app.textFields["Pin name"].value as? String, "Oak entrance")
        snapshot("M26-pin-sheet")
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        app.buttons["simple.dismiss"].tap()
        XCTAssertTrue(held.waitForExistence(timeout: 5))
        ready(stop)
        XCTAssertFalse(bookmark.exists)
        XCTAssertEqual(point.value as? String, "Holding first pin")
        snapshot("M27-holding-after-dismiss")
    }

    func testSandWithGlassAndTour() {
        launch("home-professional-demo")
        let settings = app.tabBars.buttons["Settings"]
        settings.tap()
        let appearance = app.buttons["settings.appearance"]
        ready(appearance)
        appearance.tap()
        let themes = app.buttons["appearance.themes"]
        ready(themes)
        XCTAssertTrue(themes.value as? String == "Porcelain")
        themes.tap()
        let sand = app.buttons["appearance.theme.sand"]
        let grid = app.scrollViews.firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            if sand.exists && sand.isHittable { break }
            grid.swipeUp()
        }
        ready(sand)
        sand.tap()
        XCTAssertTrue(sand.isSelected)
        snapshot("M28-sand-selection")
        app.navigationBars["Themes"].buttons.firstMatch.tap()
        ready(themes)
        XCTAssertEqual(themes.value as? String, "Sand")
        XCTAssertFalse(app.segmentedControls["appearance.material"].exists)
        let finish = app.buttons["appearance.stopPauseFinish"]
        ready(finish)
        XCTAssertEqual(finish.value as? String, "Solid")
        finish.tap()
        let glass = app.buttons["Liquid Glass"].firstMatch
        ready(glass)
        glass.tap()
        ready(finish)
        XCTAssertEqual(finish.value as? String, "Liquid Glass")
        snapshot("M29-sand-appearance")
        app.navigationBars["Appearance"].buttons.firstMatch.tap()
        ready(appearance)
        snapshot("M30-sand-settings")
        let replay = app.buttons["settings.replayTour"]
        uncoverSettingsRow(replay)
        replay.tap()
        let next = app.buttons["tour.next"].firstMatch
        ready(next)
        next.tap()
        XCTAssertTrue(app.staticTexts["tour.step.2"].firstMatch.waitForExistence(timeout: 5))
        snapshot("M31-sand-tour")
        app.buttons["tour.skip"].firstMatch.tap()
        XCTAssertFalse(app.buttons["session.stop"].exists)
        app.terminate()
        launch("home-professional-demo", extra: ["--preserve-favorites"])
        app.tabBars.buttons["Settings"].tap()
        ready(appearance)
        appearance.tap()
        ready(themes)
        XCTAssertEqual(themes.value as? String, "Sand")
        let restoredFinish = app.buttons["appearance.stopPauseFinish"]
        ready(restoredFinish)
        XCTAssertEqual(restoredFinish.value as? String, "Liquid Glass")
    }

    // A row can be tappable at its leading edge while its caption sits
    // under the floating tab bar. Scroll it clear before taking evidence.
    private func uncoverSettingsRow(_ row: XCUIElement) {
        reveal(row)
        if row.frame.maxY > app.frame.height * 0.8 {
            let list = app.collectionViews.firstMatch
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            ready(row)
        }
        XCTAssertLessThan(row.frame.maxY, app.tabBars.firstMatch.frame.minY)
    }

    func testPhoneReviewSettings() {
        for dark in [false, true] {
            launch("home-professional-demo", extra: dark ? ["--dark", "--afterhours-review"] : [])
            app.tabBars.buttons["Settings"].tap()
            let appearance = app.buttons["settings.appearance"]
            ready(appearance)
            snapshot(dark ? "M19-afterhours" : "M15-porcelain")
            let connection = app.buttons["settings.connection"]
            uncoverSettingsRow(connection)
            snapshot(dark ? "M20-connection-night" : "M16-connection")
        }

        launch("home-professional-demo")
        app.tabBars.buttons["Settings"].tap()
        let speeds = app.buttons["settings.speeds"]
        reveal(speeds)
        speeds.tap()
        XCTAssertTrue(app.navigationBars["Route defaults"].waitForExistence(timeout: 8))
        uncoverSettingsRow(app.buttons["speeds.restore"])
        snapshot("M17-usual-speeds")
        app.navigationBars["Route defaults"].buttons.firstMatch.tap()
        let appearance = app.buttons["settings.appearance"]
        ready(appearance)
        appearance.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 8))
        ready(app.buttons["appearance.appIcon"])
        snapshot("M18-app-icon")
        reveal(app.buttons["appearance.marker"])
        snapshot("M21-location-marker")
        let saved = app.switches["Saved pins"].firstMatch
        let areas = app.switches["Named areas"].firstMatch
        uncoverSettingsRow(areas)
        let title = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Show on map")).firstMatch
        XCTAssertTrue(title.exists)
        for item in [saved, areas] {
            let control = item.descendants(matching: .switch).firstMatch
            let toggle = control.exists ? control : item
            ready(toggle)
            let original = toggle.value as? String
            XCTAssertTrue(original == "0" || original == "1")
            toggle.tap()
            XCTAssertEqual(toggle.value as? String, original == "1" ? "0" : "1")
            snapshot("visibility-" + item.label)
            toggle.tap()
            XCTAssertEqual(toggle.value as? String, original)
        }
        snapshot("visibility-restored")
    }

    func testMixedFavoriteOrderPersistsAndResets() {
        for relaunch in [false, true] {
            launch("home-professional-demo", extra: relaunch ? ["--preserve-favorites"] : [])
            app.tabBars.buttons["Library"].tap()
            let edit = app.buttons["favorites.order"]
            ready(edit)
            edit.tap()
            XCTAssertTrue(app.navigationBars["Favorite order"].waitForExistence(timeout: 5))
            let reset = app.buttons["favorites.resetOrder"]
            XCTAssertTrue(reset.waitForExistence(timeout: 5))
            let cells = app.cells
            let first = cells.element(boundBy: 0)
            let third = cells.element(boundBy: 2)
            XCTAssertTrue(third.waitForExistence(timeout: 5))
            if !relaunch {
                XCTAssertFalse(reset.isEnabled)
                Thread.sleep(forTimeInterval: 0.7)
                let handle = third.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
                handle.press(forDuration: 0.6, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.15)))
                ready(reset)
                snapshot("M22-mixed-order")
            }
            XCTAssertTrue(reset.isEnabled)
            XCTAssertTrue(first.staticTexts["Riverside walk"].exists)
            if relaunch {
                reset.tap()
                XCTAssertFalse(reset.isEnabled)
                XCTAssertTrue(third.staticTexts["Riverside walk"].exists)
            }
            app.navigationBars["Favorite order"].buttons["Done"].tap()
            ready(edit)
            snapshot(relaunch ? "M24-grouped-library" : "M23-custom-library")
        }
    }

    private func capture(_ name: String, header: XCUIElement, controls: [XCUIElement], settled: Bool = false) {
        let stop = app.buttons["session.stop"]
        let status = app.buttons["map.connectionStatus"]
        ready(stop)
        ready(status)
        // MapKit tile drawing and camera movement can outlast AX readiness.
        if !settled { Thread.sleep(forTimeInterval: 2) }
        XCTAssertTrue(app.staticTexts["validation.banner"].exists)
        XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["map.distanceLegend"].firstMatch.exists)
        XCTAssertEqual(status.value as? String, "Latest location update accepted")
        XCTAssertEqual(status.frame.midY, header.frame.midY, accuracy: 1)
        XCTAssertGreaterThanOrEqual(status.frame.minX, header.frame.maxX - 1)
        let screen = app.frame
        for control in controls + [header, stop, status] {
            XCTAssertTrue(screen.contains(control.frame))
            XCTAssertFalse(control.frame.isEmpty)
            XCTAssertTrue(control.isHittable)
        }
        attachScreenshot(name)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation,
                                      uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
