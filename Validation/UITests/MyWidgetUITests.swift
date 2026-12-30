import XCTest

extension XCUIApplication {
    // SwiftUI Link exposes the link role on iOS 27. Older widget previews
    // exposed buttons. Require the precise role instead of matching static text.
    var widgetPreviewLinks: XCUIElementQuery {
        if #available(iOS 27, *) { return links }
        return buttons
    }
}

final class MyWidgetUITests: XCTestCase {
    private let app = XCUIApplication()
    private func open(_ scenario: String, arguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test"] + arguments
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        if ["widget-settings", "widget-mine"].contains(scenario) {
            let mine = app.buttons["widgets.mine"]
            XCTAssertTrue(mine.waitForExistence(timeout: 20))
            capture("my-01-settings")
            mine.tap()
            XCTAssertTrue(app.buttons["myWidget.new"].waitForExistence(timeout: 12))
        }
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 7), identifier, file: file, line: line)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, identifier, file: file, line: line)
        button.tap()
    }

    func testSmallLocationNameOnlyPreservesPromptsAndMediumActions() {
        open("widget-gallery", arguments: ["--name-only-gallery"])
        func card(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "example." + id).element
        }
        XCTAssertTrue(card("pinName").waitForExistence(timeout: 15))
        capture("small-location-name-and-prompts")
        for (id, title, action) in [("pin", "Oak Terrace", "Preview pin"),
                                    ("trip", "Riverside Walk", "Preview start pin")] {
            let standard = card(id)
            XCTAssertTrue(standard.staticTexts[title].exists)
            XCTAssertTrue(standard.staticTexts[action].exists)
            let compact = card(id + "Name")
            XCTAssertEqual(compact.staticTexts.count, 1)
            XCTAssertEqual(compact.images.count, 0)
            let text = compact.staticTexts[title]
            XCTAssertTrue(text.exists)
            let bounds = compact.frame
            XCTAssertEqual(bounds.midX, text.frame.midX, accuracy: 2)
            XCTAssertEqual(bounds.midY, text.frame.midY, accuracy: 2)
            XCTAssertTrue(app.frame.contains(bounds))
        }
        XCTAssertTrue(card("empty").staticTexts["Choose a location"].exists)
        XCTAssertTrue(card("removed").staticTexts["Location unavailable"].exists)
        for id in ["empty", "removed"] { XCTAssertTrue(card(id).staticTexts["Edit Widget"].exists) }
        for id in ["widget.startPin", "widget.reviewRoute"] {
            let link = app.widgetPreviewLinks.matching(identifier: id).element
            XCTAssertTrue(link.isHittable)
            XCTAssertGreaterThanOrEqual(link.frame.maxY, link.frame.minY + 44)
        }
    }

    func testEveryCombinationAtBothSizes() {
        open("widget-matrix")
        let next = app.buttons["matrix.next"]
        for i in 0..<58 {
            let label = app.staticTexts["matrix.\(i)"]
            XCTAssertTrue(label.waitForExistence(timeout: i == 0 ? 20 : 4))
            if i == 1 {
                // Both sizes must offer a full route review and its starting pin.
                XCTAssertEqual(app.widgetPreviewLinks.matching(identifier: "widget.reviewRoute").count, 2)
                XCTAssertEqual(app.widgetPreviewLinks.matching(identifier: "widget.startPin").count, 2)
            }
            capture(String(format: "matrix-%02d", i + 1))
            if i < 57 { next.tap() }
        }
        XCTAssertFalse(next.isEnabled)
    }

    func testMixedLayoutInEveryColor() {
        open("widget-theme-matrix")
        let next = app.buttons["matrix.next"]
        let colors = ["Match app", "Porcelain", "Glacier", "Afterhours", "Sand", "Ion", "Ember",
                      "Bloom", "Blueprint", "Titanium", "Lagoon", "Dusk", "Apricot"]
        for (i, color) in colors.enumerated() {
            let caption = app.staticTexts["matrix.\(i)"]
            XCTAssertTrue(caption.waitForExistence(timeout: i == 0 ? 20 : 4))
            XCTAssertTrue(caption.label.contains(color))
            capture(String(format: "palette-%02d", i + 1))
            if i < colors.count - 1 { next.tap() }
        }
        XCTAssertFalse(next.isEnabled)
    }

    func testCreateMixSwapAndPersist() {
        open("widget-mine")
        capture("my-02-list")
        tap("myWidget.new")
        XCTAssertTrue(app.buttons["myWidget.add"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["myWidget.save"].exists)
        XCTAssertFalse(app.buttons["myWidget.save"].isEnabled)
        capture("my-03-new")
        tap("myWidget.add")
        tap("myWidget.item.Riverside Walk")
        tap("myWidget.item.Oak Terrace")
        tap("myWidget.item.Garden loop")
        capture("my-04-picker")
        tap("myWidget.addSelection")
        let name = app.textFields["myWidget.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Weekend\n")
        tap("myWidget.layout.right")
        let first = app.buttons["myWidget.slot.0"]
        let second = app.buttons["myWidget.slot.1"]
        XCTAssertTrue(first.label.contains("Riverside Walk"))
        XCTAssertTrue(second.label.contains("Oak Terrace"))
        XCTAssertGreaterThan(second.frame.height, first.frame.height)
        capture("my-05-right")
        tap("myWidget.slot.0")
        capture("my-06-swap")
        tap("myWidget.slot.1")
        XCTAssertTrue(first.label.contains("Oak Terrace"))
        XCTAssertTrue(second.label.contains("Riverside Walk"))
        capture("my-07-swapped")
        app.swipeUp()
        tap("myWidget.theme")
        tap("widgets.theme.apricot")
        capture("my-08-theme")
        app.navigationBars["Widget theme"].buttons.firstMatch.tap()
        tap("myWidget.save")
        XCTAssertTrue(app.buttons["myWidget.edit.Weekend"].waitForExistence(timeout: 7))
        tap("myWidget.edit.Weekend")
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertTrue(first.label.contains("Oak Terrace"))
        XCTAssertTrue(second.label.contains("Riverside Walk"))
        XCTAssertTrue(app.buttons["myWidget.layout.right"].isSelected)
        capture("my-09-saved")
        tap("Large")
        capture("my-10-large")
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    func testRepairMissingTileKeepsOtherSlotsAndExplainsSharedEdits() {
        open("widget-mine", arguments: ["--missing-widget-tile"])
        tap("myWidget.repair.Riverside Walk")
        XCTAssertTrue(app.staticTexts["myWidget.sharedEdits"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["myWidget.save"].isEnabled)
        capture("my-repair-missing")
        tap("myWidget.repairSlot.1")
        tap("myWidget.item.Oak Terrace")
        XCTAssertTrue(app.buttons["myWidget.save"].isEnabled)
        tap("myWidget.save")
        tap("myWidget.edit.Riverside Walk")
        let first = app.buttons["myWidget.slot.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertTrue(first.label.contains("Riverside Walk"))
        XCTAssertTrue(app.buttons["myWidget.slot.1"].label.contains("Oak Terrace"))
        XCTAssertTrue(app.buttons["myWidget.layout.rows"].isSelected)
        XCTAssertFalse(app.buttons["myWidget.repairSlot.1"].exists)
        capture("my-repair-saved")
    }

    func testEditReplaceAndRemove() {
        open("widget-mine")
        tap("myWidget.edit.Garden loop")
        tap("myWidget.add")
        tap("myWidget.item.Cedar Point")
        tap("myWidget.addSelection")
        tap("myWidget.layout.rows")
        capture("my-11-stacked")
        tap("myWidget.replace.1")
        tap("myWidget.item.East Gate")
        let slot = app.buttons["myWidget.slot.1"]
        XCTAssertTrue(slot.waitForExistence(timeout: 6))
        XCTAssertTrue(slot.label.contains("East Gate"))
        tap("myWidget.add")
        tap("myWidget.item.Riverside Walk")
        tap("myWidget.item.Oak Terrace")
        tap("myWidget.addSelection")
        XCTAssertTrue(app.buttons["myWidget.slot.3"].waitForExistence(timeout: 6))
        capture("my-12-grid")
        tap("myWidget.slot.0")
        tap("myWidget.slot.3")
        XCTAssertTrue(app.buttons["myWidget.slot.3"].label.contains("Garden loop"))
        tap("myWidget.remove.1")
        XCTAssertTrue(app.buttons["myWidget.layout.left"].waitForExistence(timeout: 6))
        tap("myWidget.layout.left")
        tap("myWidget.save")
        XCTAssertTrue(app.buttons["myWidget.edit.Garden loop"].waitForExistence(timeout: 6))
        capture("my-13-edited")
    }

    func testSavedWidgetSwappedPinHandoff() {
        open("widget-saved-links")
        let target = app.widgetPreviewLinks["Preview pin, Cedar Point"]
        XCTAssertTrue(target.waitForExistence(timeout: 18))
        let route = app.widgetPreviewLinks["Review route, Riverside Walk"]
        XCTAssertGreaterThan(target.frame.height, route.frame.height)
        XCTAssertLessThan(target.frame.midX, route.frame.midX)
        capture("my-15-links")
        XCTAssertTrue(target.isHittable)
        target.tap()
        XCTAssertTrue(app.buttons["simple.route"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Cedar Point"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("my-16-pin")
    }

    func testSavedWidgetRouteHandoff() {
        open("widget-saved-links")
        let route = app.widgetPreviewLinks["Review route, Riverside Walk"]
        XCTAssertTrue(route.waitForExistence(timeout: 18))
        XCTAssertTrue(route.isHittable)
        route.tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Show route"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("my-17-route")
    }

    func testDuplicateAndDeleteOnlyTheCopy() {
        open("widget-mine")
        tap("myWidget.options.Garden loop")
        tap("myWidget.duplicate")
        let name = app.textFields["myWidget.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertEqual(name.value as? String, "Garden loop copy")
        tap("myWidget.save")
        tap("myWidget.options.Garden loop copy")
        tap("myWidget.delete")
        tap("Delete widget")
        XCTAssertTrue(app.buttons["myWidget.edit.Garden loop copy"].waitForNonExistence(timeout: 7))
        XCTAssertTrue(app.buttons["myWidget.edit.Garden loop"].exists)
    }

    func testEmptyStateAndCancellation() {
        open("widget-settings")
        capture("my-14-empty")
        tap("myWidget.new")
        tap("myWidget.add")
        tap("myWidget.item.Riverside Walk")
        tap("myWidget.addSelection")
        XCTAssertTrue(app.buttons["myWidget.save"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["myWidget.save"].isEnabled)
        tap("Cancel")
        tap("Discard changes")
        XCTAssertTrue(app.buttons["myWidget.new"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["myWidget.edit.Riverside Walk"].exists)
    }
}
