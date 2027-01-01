import CoreLocation
import XCTest

/// Exercise the production viewport picker, search cache, filters and pin handoff.
/// The saved route is synthetic. Only the single live test uses Apple's provider.
final class AreaSearchUITests: XCTestCase {
    private let app = XCUIApplication()
    private var field: XCUIElement { app.textFields["route.searchField"] }
    private var area: XCUIElement { app.buttons["placeSearch.area"] }
    private var results: XCUIElementQuery { app.buttons.matching(identifier: "placeSearch.result") }
    private var reset: XCUIElement { app.buttons["Reset"] }
    private var whereTo: XCUIElement { app.navigationBars["Where to?"] }
    private let park = "Park Bakery"
    private let harbor = "Harbor Bakery"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test"]
        #if !ELSEPIN_LIVE_SEARCH
        app.launchArguments.append("--area-search-fixture")
        #endif
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-professional-demo"
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        if prompts["Allow Once"].exists { prompts["Allow Once"].tap() }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
    }

    override func tearDown() {
        if app.state == .runningForeground { capture("area-search-final") }
        app.terminate()
        super.tearDown()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func prepareRoute() {
        app.tabBars.buttons["Library"].tap()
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
        assertPreparedRoute()
    }

    private func assertPreparedRoute() {
        let start = app.buttons["Start route"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable && start.isEnabled)
        XCTAssertEqual(app.buttons["route.preparedName"].label, "Hudson Greenway")
        XCTAssertTrue(app.buttons["Discard route preview"].isHittable)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        XCTAssertFalse(app.buttons["session.pause"].exists)
    }

    private func searchBakeries() {
        app.buttons["map.whereTo"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertFalse(area.exists)
        XCTAssertFalse(reset.exists)
        field.tap()
        field.typeText("bakery\n")
        expectResults([park, harbor])
    }

    private func expectResults(_ names: [String]) {
        for name in names {
            let result = results.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 8), "Missing \(name)")
        }
        XCTAssertEqual(results.count, names.count, "The current area must exclude other cities")
        XCTAssertEqual((field.value as? String)?.lowercased(), "bakery")
        XCTAssertFalse(app.buttons["Cancel search"].exists)
    }

    private func pick(_ city: String, result: String, apply: Bool = true) {
        XCTAssertTrue(area.isHittable)
        area.tap()
        let picker = app.navigationBars["Search area"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let location = app.textFields["Find an area or nearby place"]
        XCTAssertTrue(location.waitForExistence(timeout: 5))
        location.tap()
        location.typeText(city + "\n")
        // The underlying Where to? sheet can still expose suggestions with the same city name.
        let cityRows = app.buttons.matching(identifier: "mapLocationSearch.result")
        let match = cityRows.matching(NSPredicate(format: "label BEGINSWITH[c] %@", result)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 16), "No city result for \(city)")
        XCTAssertTrue(match.isHittable)
        capture("area-\(city)-result")
        match.tap()
        XCTAssertTrue(match.waitForNonExistence(timeout: 5))
        XCTAssertEqual(cityRows.count, 0, "Choosing a city must clear every area search result")
        let action = apply ? app.buttons["Use this area"] : picker.buttons["Cancel"]
        XCTAssertTrue(action.isHittable && action.isEnabled)
        capture("area-\(city)-\(apply ? "apply" : "cancel")")
        action.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 8))
        XCTAssertTrue(whereTo.waitForExistence(timeout: 5))
    }

    private func showCoordinates() {
        // Use the real display preference to check which coordinate reaches the editor.
        app.tabBars.buttons["Settings"].tap()
        let appearance = app.buttons["settings.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        appearance.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 8))
        let row = app.switches["appearance.showCoordinates"].firstMatch
        for _ in 0..<4 {
            if row.exists && row.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        let thumb = row.descendants(matching: .switch).firstMatch
        let toggle = thumb.exists ? thumb : row
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.value as? String, "0")
        let offset = CGVector(dx: toggle.frame.width > 100 ? 0.9 : 0.25, dy: 0.5)
        toggle.coordinate(withNormalizedOffset: offset).press(forDuration: 0.15)
        XCTAssertEqual(toggle.value as? String, "1")
    }

    private func openPinDraft(named name: String) -> String {
        let save = app.buttons["placeSearch.savePin"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(app.staticTexts[name].exists)
        save.tap()
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertEqual(editor.textFields["Pin name"].value as? String, name)
        return editor.staticTexts["pin.coordinates"].label
    }

    private func cancelPinDraft() {
        app.buttons["pin.cancel"].tap()
        let editor = app.descendants(matching: .any)["pin.quickEditor"].firstMatch
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        assertPreparedRoute()
    }

    #if ELSEPIN_LIVE_SEARCH
    func testLiveMapKitSearchInNewYorkAndBoston() throws {
        showCoordinates()
        prepareRoute()
        let landmarks = [
            ("New York", "NY", "Empire State Building", CLLocation(latitude: 40.7484, longitude: -73.9857)),
            ("Boston", "MA", "Fenway Park", CLLocation(latitude: 42.3467, longitude: -71.0972))
        ]
        for (city, state, name, expected) in landmarks {
            app.buttons["map.whereTo"].tap()
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            XCTAssertFalse(area.exists)
            field.tap()
            field.typeText(city)
            pick(city + ", " + state, result: city)
            XCTAssertTrue(reset.waitForExistence(timeout: 18))
            app.buttons["Clear search"].tap()
            XCTAssertTrue(reset.isHittable, "Changing the query must retain the chosen area")
            field.tap()
            field.typeText(name)
            let matches = NSPredicate(format: "label BEGINSWITH[c] %@", name)
            let suggestion = app.buttons.matching(identifier: "placeSearch.suggestion").matching(matches).firstMatch
            XCTAssertTrue(suggestion.waitForExistence(timeout: 15), "No Apple completion for \(name)")
            capture("live-\(city)-suggestion")
            field.typeText("\n")
            let result = results.matching(matches).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 18), "No matching place inside \(city)")
            capture("live-\(city)-result")
            result.tap()
            XCTAssertTrue(app.buttons["placeSearch.savePin"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts[name].exists)
            capture("live-\(city)-actions")
            let coordinates = openPinDraft(named: name)
            capture("live-\(city)-pin")
            let values = coordinates.components(separatedBy: ", ").compactMap { Double($0) }
            XCTAssertEqual(values.count, 2)
            let actual = CLLocation(latitude: try XCTUnwrap(values.first), longitude: try XCTUnwrap(values.last))
            let metres = actual.distance(from: expected)
            // A provider may return the entrance instead of the building center.
            XCTAssertLessThan(metres, 500, "Wrong landmark or stale search area for \(name)")
            print("LIVE_AREA_SEARCH city=\(city) landmark=\(name) metres=\(metres)")
            cancelPinDraft()
        }
    }
    #else
    func testSwitchCitiesAndCancelPinWithoutChangingRoute() {
        showCoordinates()
        prepareRoute()
        capture("area-prepared-route")
        searchBakeries()
        capture("area-unfiltered")
        pick("New York", result: "New York, NY")
        expectResults([park])
        XCTAssertTrue(reset.isHittable)
        results.firstMatch.tap()
        let close = app.buttons["Close place actions"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[park].exists)
        capture("area-new-york-actions")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        expectResults([park])

        pick("Boston", result: "Boston, MA", apply: false)
        expectResults([park])
        capture("area-cancel-preserved-new-york")
        pick("Boston", result: "Boston, MA")
        expectResults([harbor])
        capture("area-boston-only")
        results.firstMatch.tap()
        XCTAssertEqual(openPinDraft(named: harbor), "42.35900, -71.05700")
        capture("area-boston-pin")
        cancelPinDraft()
    }

    func testEmptyAreaResetAndCancelKeepPreparedRoute() {
        searchBakeries()
        XCTAssertFalse(area.exists, "The idle map has no route context")
        whereTo.buttons["Cancel"].tap()
        XCTAssertTrue(whereTo.waitForNonExistence(timeout: 5))
        prepareRoute()
        searchBakeries()
        pick("Chicago", result: "Chicago, IL")
        let empty = app.staticTexts["No matches here. Enlarge the area or tap Reset."]
        XCTAssertTrue(empty.waitForExistence(timeout: 8))
        expectResults([])
        XCTAssertTrue(reset.isHittable)
        capture("area-chicago-empty")
        reset.tap()
        expectResults([park, harbor])
        XCTAssertFalse(empty.exists)
        XCTAssertFalse(reset.exists)
        XCTAssertTrue(area.isHittable)
        capture("area-reset-results")
        whereTo.buttons["Cancel"].tap()
        XCTAssertTrue(whereTo.waitForNonExistence(timeout: 5))
        assertPreparedRoute()
    }
    #endif
}
