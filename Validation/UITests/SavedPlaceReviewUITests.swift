import XCTest

@MainActor
final class SavedPlaceReviewUITests: XCTestCase {
    private let app = XCUIApplication()
    private var editor: XCUIElement { app.navigationBars["Edit pin"] }
    private var nameField: XCUIElement { app.textFields["Pin name"] }
    private var recovery: XCUIElement { app.navigationBars["Saved place recovery"] }

    func testEditPinKeepsLocationAndFavoriteChoiceAfterRelaunch() {
        continueAfterFailure = false
        defer { app.terminate() }
        let original = "Riverside Park"
        let renamed = "Riverside Park East"
        openPins()
        XCTAssertEqual(app.buttons[original].value as? String, "Favorite")
        capture("edit-pin-01-library")
        edit(original)
        let favorite = favoriteSwitch()
        XCTAssertEqual(favorite.value as? String, "1")
        capture("edit-pin-02-original")
        let x: CGFloat = favorite.frame.width > 100 ? 0.9 : 0.75
        favorite.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).press(forDuration: 0.15)
        XCTAssertEqual(favorite.value as? String, "0")
        appendName(" East", expecting: renamed)
        capture("edit-pin-03-save-with-keyboard")
        tap(editor.buttons["Save"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        assertEditedPin(renamed, replaced: original)
        capture("edit-pin-04-saved")

        openPins(preservingLibrary: true)
        assertEditedPin(renamed, replaced: original)
        edit(renamed)
        XCTAssertEqual(favoriteSwitch().value as? String, "0")
        capture("edit-pin-05-reopened")
        appendName(" Annex", expecting: renamed + " Annex")
        tap(editor.buttons["Cancel"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        assertEditedPin(renamed, replaced: original)
        XCTAssertFalse(app.buttons[renamed + " Annex"].exists)
        tap(app.buttons["library.category.favorites"])
        XCTAssertTrue(app.buttons["Hudson Greenway"].waitForExistence(timeout: 5))
        let route = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons[renamed].exists)
        XCTAssertFalse(app.buttons[original].exists)
        capture("edit-pin-06-favorites")

        // A fresh process reads the real archive without reseeding either pin.
        app.terminate()
        app.launchArguments = ["--elsepin-ui-test", "--read-saved-pins"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-solid-pin-layout"
        app.launch()
        let stored = app.staticTexts["validation.storedPins"]
        XCTAssertTrue(stored.waitForExistence(timeout: 15))
        XCTAssertEqual(stored.label.components(separatedBy: " | ").sorted(), [
            "Hudson Greenway 40.77000, -73.97500", "\(renamed) 40.76800, -73.98100"
        ])
    }

    func testLibraryRecoveryCancelKeepsCurrentPinAndRecoveryCopy() {
        continueAfterFailure = false
        defer { app.terminate() }
        // Seed only the disposable validation sandbox. All recovery actions start in Library.
        app.launchArguments = ["--elsepin-ui-test", "--validated-recovery"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "import-review"
        app.launch()
        XCTAssertTrue(app.buttons["Open GPX"].waitForExistence(timeout: 20))
        openPins(preservingLibrary: true)
        reviewRecovery(entryCapture: "recovery-01-library-warning")
        capture("recovery-02-readable-copy")
        cancelRecovery("Restore saved places", action: "Restore",
                       warning: "This replaces the current saved-place library with the readable copy.")
        cancelRecovery("Discard all saved-place recovery copies", action: "Discard",
                       warning: "This removes all saved-place recovery copies and any unreadable original.")
        tap(recovery.buttons.firstMatch)
        XCTAssertTrue(recovery.waitForNonExistence(timeout: 5))
        assertCurrentPin()
        capture("recovery-05-current-pin-kept")
        openPins(preservingLibrary: true)
        reviewRecovery(entryCapture: "recovery-06-library-after-relaunch")
        capture("recovery-07-copy-kept-after-relaunch")
    }

    private func openPins(preservingLibrary: Bool = false) {
        if preservingLibrary { app.terminate() }
        app.launchArguments = ["--elsepin-ui-test", "--guided-capture"]
        if preservingLibrary { app.launchArguments.append("--preserve-favorites") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-professional-demo"
        app.launch()
        let prompts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
        for label in ["Allow Once", "Allow"] where prompts[label].exists { prompts[label].tap() }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
        tap(app.tabBars.buttons["Library"])
        let pins = app.buttons["library.category.pins"]
        tap(pins)
        XCTAssertTrue(pins.isSelected)
    }

    private func edit(_ name: String) {
        tap(app.buttons["Options for " + name])
        tap(app.buttons["Edit pin"])
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        XCTAssertEqual(nameField.value as? String, name)
    }

    private func favoriteSwitch() -> XCUIElement {
        let row = app.switches["Add to Favorites"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let thumb = row.descendants(matching: .switch).firstMatch
        let control = thumb.exists ? thumb : row
        XCTAssertTrue(control.isHittable && control.isEnabled)
        return control
    }

    private func appendName(_ suffix: String, expecting name: String) {
        nameField.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        nameField.typeText(suffix)
        XCTAssertEqual(nameField.value as? String, name)
    }

    private func assertEditedPin(_ name: String, replaced original: String) {
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons[name].value as? String, "Saved")
        XCTAssertFalse(app.buttons[original].exists)
        XCTAssertEqual(app.buttons["Hudson Greenway"].value as? String, "Favorite")
    }

    private func assertCurrentPin() {
        XCTAssertTrue(app.buttons["Current saved place"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Validated recovery place"].exists)
        XCTAssertFalse(app.buttons["Duplicate saved place"].exists)
    }

    private func reviewRecovery(entryCapture: String) {
        assertCurrentPin()
        let link = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@", "Some saved-place data", "Review recovery copies."
        )).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        capture(entryCapture)
        tap(link)
        XCTAssertTrue(recovery.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Validated recovery place"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["43.00000, -72.00000"].exists)
        XCTAssertFalse(app.staticTexts["Duplicate saved place"].exists)
        XCTAssertTrue(app.buttons["recovery.export"].isHittable)
        XCTAssertTrue(app.buttons["Restore saved places"].isHittable)
        XCTAssertTrue(app.buttons["Discard all saved-place recovery copies"].isHittable)
    }

    private func cancelRecovery(_ label: String, action: String, warning: String) {
        tap(app.buttons[label])
        let confirm = app.buttons[action]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        if action == "Discard" {
            XCTAssertTrue(app.alerts["Discard all saved-place recovery copies?"].exists)
        }
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", warning)).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        capture("recovery-cancel-" + action)
        tap(app.buttons["Cancel"])
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Validated recovery place"].exists)
        XCTAssertTrue(app.buttons[label].isHittable)
    }

    private func tap(_ control: XCUIElement) {
        XCTAssertTrue(control.waitForExistence(timeout: 8))
        XCTAssertTrue(control.isHittable && control.isEnabled)
        control.tap()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
