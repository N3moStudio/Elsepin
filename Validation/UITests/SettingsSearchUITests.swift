import XCTest

@MainActor
final class SettingsSearchUITests: XCTestCase {
    private let app = XCUIApplication()

    func testAppLockSearchAndCancelDeleteAllSavedPins() {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test", "--guided-capture", "--retained-library-item"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-native-library"
        app.launch()
        defer { app.terminate() }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = springboard.alerts.buttons[label]
            if button.exists && button.isHittable { button.tap() }
        }
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 18))
        tap(settings)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable { app.collectionViews.firstMatch.swipeDown() }
        tap(search)
        search.typeText("App Lock")
        XCTAssertEqual(search.value as? String, "App Lock")
        let privacy = app.buttons["Privacy & history"]
        ready(privacy)
        capture("settings-01-app-lock-results")
        privacy.tap()

        let page = app.navigationBars["Privacy & history"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Require Face ID or passcode"].firstMatch.waitForExistence(timeout: 5))
        capture("settings-02-privacy")
        let deletePins = app.buttons["Delete all saved pins…"]
        reveal(deletePins)
        capture("settings-03-saved-library")
        deletePins.tap()
        let warning = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Permanently deletes all saved pins, including those in Recently Deleted."
        )).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("This cannot be undone."))
        let cancel = app.buttons["Cancel"]
        ready(cancel)
        capture("settings-04-delete-pins-warning")
        cancel.tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
        XCTAssertTrue(page.exists)
        XCTAssertTrue(deletePins.isEnabled)
        capture("settings-05-cancelled")

        tap(app.tabBars.buttons["Library"])
        tap(app.buttons["library.category.pins"])
        ready(app.buttons["Riverside Park"])
        ready(app.buttons["Hudson Greenway"])
        capture("settings-06-saved-pins-kept")
        let deleted = app.buttons["library.recentlyDeleted"]
        reveal(deleted)
        deleted.tap()
        XCTAssertTrue(app.navigationBars["Recently Deleted"].waitForExistence(timeout: 5))
        tap(app.buttons["recentlyDeleted.select"])
        ready(app.buttons["recentlyDeleted.row.Old pin"])
        capture("settings-07-deleted-pin-kept")
    }

    private func ready(_ element: XCUIElement) {
        let predicate = NSPredicate(format: "exists == true AND hittable == true AND enabled == true")
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 5), .completed, element.description)
    }

    private func tap(_ element: XCUIElement) {
        ready(element)
        element.tap()
    }

    private func reveal(_ row: XCUIElement) {
        for _ in 0..<4 {
            if row.exists && row.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        ready(row)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
