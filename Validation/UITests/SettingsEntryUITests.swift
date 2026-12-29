import XCTest

@MainActor
final class SettingsEntryUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(offlineUpdateCheck: Bool = false, traceLibrary: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test", traceLibrary ? "--trace-library-ready" : "--guided-capture"]
        if offlineUpdateCheck { app.launchArguments.append("--offline-update-check") }
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-professional-demo"
        app.launch()
        let location = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow Once"]
        if location.exists && location.isHittable { location.tap() }
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 18))
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func openTab(_ title: String) {
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(tab.isHittable)
        tab.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
        XCTAssertTrue(tab.isSelected)
    }

    // A row partly hidden behind the floating tab bar can still be hittable.
    private func reveal(_ row: XCUIElement) {
        let list = app.collectionViews.firstMatch
        let bottom = app.tabBars.firstMatch.frame.minY
        for _ in 0..<6 {
            if row.exists && row.frame.maxY <= bottom && row.isHittable { return }
            list.swipeUp(velocity: .slow)
        }
        XCTFail("Could not uncover the full row above the tabs: \(row)")
    }

    private func open(_ row: XCUIElement, title: String, captureAs name: String) {
        reveal(row)
        XCTAssertTrue(row.isEnabled)
        capture(name)
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
    }

    private func back(from title: String, to parent: String) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.buttons.firstMatch.isHittable)
        bar.buttons.firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars[parent].waitForExistence(timeout: 5))
    }

    func testSwitchingDemoLoadsPersonalLibraryOnceAndRestoresRoutes() {
        launch(traceLibrary: true)
        defer { app.terminate() }
        let banner = app.staticTexts["validation.banner"]
        func library(_ report: String, shows: String, hides: String, captureAs: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", report), object: banner)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
            openTab("Library")
            func route(_ name: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            }
            XCTAssertTrue(route(shows).waitForExistence(timeout: 8))
            XCTAssertTrue(route(shows).isHittable)
            XCTAssertFalse(route(hides).exists)
            XCTAssertFalse(app.buttons["session.stop"].exists)
            XCTAssertEqual(banner.value as? String, report, "Expected one ready event per workspace")
            capture(captureAs)
        }
        func switchMode(enable: Bool, prefix: String) {
            openTab("Settings")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Diagnostics")).firstMatch
            open(row, title: "Diagnostics", captureAs: prefix + "-settings")
            open(app.buttons["Dev Mode"], title: "Dev Mode", captureAs: prefix + "-diagnostics")
            let control = app.switches["settings.devMode"].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 6))
            let thumb = control.descendants(matching: .switch).firstMatch
            let toggle = thumb.exists ? thumb : control
            XCTAssertEqual(toggle.value as? String, enable ? "0" : "1")
            XCTAssertTrue(toggle.isHittable)
            capture(prefix + "-switch")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: toggle.frame.width > 100 ? 0.9 : 0.5, dy: 0.5)).tap()
            if enable {
                let confirm = app.alerts["Use demo data?"].buttons["Enable Dev Mode"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                confirm.tap()
            }
            XCTAssertTrue(app.navigationBars["Dev Mode"].waitForNonExistence(timeout: 10))
        }
        let saved = "Riverside walk", demo = "Terrace to the lake"
        library("personal-1", shows: saved, hides: demo, captureAs: "switch-01-original")
        switchMode(enable: true, prefix: "switch-02")
        library("personal-1,demo-6", shows: demo, hides: saved, captureAs: "switch-03-demo")
        switchMode(enable: false, prefix: "switch-04")
        library("personal-1,demo-6,personal-1", shows: saved, hides: demo, captureAs: "switch-05-restore")
    }

    func testDevModeCancelKeepsSavedLibrary() {
        launch()
        defer { app.terminate() }
        func checkLibrary(_ name: String) {
            openTab("Library")
            for pin in ["Riverside Park", "Hudson Greenway"] {
                XCTAssertTrue(app.buttons[pin].waitForExistence(timeout: 8))
                XCTAssertTrue(app.buttons[pin].isHittable)
            }
            let route = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Riverside walk")).firstMatch
            XCTAssertTrue(route.waitForExistence(timeout: 5))
            XCTAssertTrue(route.isHittable)
            capture(name)
        }
        checkLibrary("dev-01-original-library")
        openTab("Settings")
        let diagnostics = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Diagnostics")).firstMatch
        open(diagnostics, title: "Diagnostics", captureAs: "dev-02-settings")
        open(app.buttons["Dev Mode"], title: "Dev Mode", captureAs: "dev-03-diagnostics")
        let row = app.switches["settings.devMode"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let thumb = row.descendants(matching: .switch).firstMatch
        let toggle = thumb.exists ? thumb : row
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(toggle.isHittable)
        capture("dev-04-off")
        let x: CGFloat = toggle.frame.width > 100 ? 0.9 : 0.5
        toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        let prompt = app.alerts["Use demo data?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue(prompt.buttons["Enable Dev Mode"].isHittable)
        XCTAssertTrue(prompt.buttons["Cancel"].isHittable)
        capture("dev-05-confirmation")
        prompt.buttons["Cancel"].tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        capture("dev-06-cancelled")
        back(from: "Dev Mode", to: "Diagnostics")
        back(from: "Diagnostics", to: "Settings")
        checkLibrary("dev-07-library-kept")
    }

    func testAppIconAndAcknowledgmentsReturnWithoutChangingIcon() {
        launch()
        defer { app.terminate() }
        openTab("Settings")
        open(app.buttons["settings.appearance"], title: "Appearance", captureAs: "identity-01-settings")
        let icon = app.buttons["appearance.appIcon"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        XCTAssertEqual(icon.value as? String, "Prism Jumpgate")
        open(icon, title: "App Icon", captureAs: "identity-02-appearance")
        XCTAssertTrue(app.staticTexts["Current icon"].waitForExistence(timeout: 5))
        let current = app.buttons["Prism Jumpgate"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isSelected)
        capture("identity-03-current-icon")
        // Alternate icons may be disabled on the simulator. Review without choosing one.
        let last = app.buttons["Porcelain · Tinted"]
        for _ in 0..<5 {
            if last.exists && last.frame.maxY <= app.tabBars.firstMatch.frame.minY { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(last.exists)
        XCTAssertTrue(app.frame.contains(last.frame))
        XCTAssertLessThanOrEqual(last.frame.maxY, app.tabBars.firstMatch.frame.minY)
        XCTAssertFalse(last.isSelected)
        capture("identity-04-last-design")
        back(from: "App Icon", to: "Appearance")
        XCTAssertEqual(icon.value as? String, "Prism Jumpgate")
        capture("identity-05-icon-unchanged")
        back(from: "Appearance", to: "Settings")
        open(app.buttons["About Elsepin"], title: "About Elsepin", captureAs: "identity-06-about-entry")
        let licenses = app.buttons["Licenses & acknowledgments"]
        open(licenses, title: "Acknowledgments", captureAs: "identity-07-about")
        XCTAssertTrue(app.staticTexts["Built on open source"].waitForExistence(timeout: 5))
        let heading = "ELSEPIN — LICENSES & CREDITS"
        let notices = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ OR value BEGINSWITH %@", heading, heading
        )).firstMatch
        XCTAssertTrue(notices.waitForExistence(timeout: 5))
        capture("identity-08-bundled-notices")
        back(from: "Acknowledgments", to: "About Elsepin")
        XCTAssertTrue(licenses.isHittable)
        capture("identity-09-about-return")
        back(from: "About Elsepin", to: "Settings")
    }

    func testAutomaticUpdateUsesDailyLimitAndManualCheckStillWorks() {
        launch(offlineUpdateCheck: true)
        defer { app.terminate() }
        openTab("Settings")
        open(app.buttons["Software updates"], title: "Software updates", captureAs: "updates-daily-entry")
        let check = app.buttons["updates.check"]
        let link = app.descendants(matching: .any)["updates.releaseLink"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(link.label.contains("Official releases on GitHub"))
        XCTAssertTrue(check.isHittable && check.isEnabled)
        capture("updates-daily-automatic")
        check.tap()
        XCTAssertTrue(app.staticTexts["Version 9.8.7 is available."].waitForExistence(timeout: 5))
        XCTAssertTrue(link.label.contains("9.8.7"))
        XCTAssertTrue(link.isHittable)
        capture("updates-daily-manual")
        // The third request simulates going offline. Preserve the known release
        // and show a single error with the check button available for retry.
        check.tap()
        let failure = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Couldn’t check"))
        XCTAssertTrue(failure.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(failure.count, 1)
        XCTAssertTrue(check.isEnabled && check.isHittable)
        XCTAssertTrue(link.label.contains("9.8.7"))
        capture("updates-daily-offline")
        back(from: "Software updates", to: "Settings")
        XCTAssertTrue(app.buttons["Dismiss update notice"].waitForExistence(timeout: 5))
        capture("updates-daily-notice")
    }

    func testNotificationsAndUpdatesReturnWithoutExternalActions() {
        launch()
        defer { app.terminate() }
        openTab("Settings")
        open(app.buttons["Notifications"], title: "Notifications", captureAs: "alerts-01-settings")
        let warnings = app.switches["Connection warnings"].firstMatch
        XCTAssertTrue(warnings.waitForExistence(timeout: 5))
        XCTAssertTrue(warnings.isHittable)
        let before = warnings.value as? String
        XCTAssertNotNil(before)
        open(app.buttons["Session safety"], title: "Session safety", captureAs: "alerts-02-notifications")
        XCTAssertTrue(app.buttons["safety.limit"].firstMatch.waitForExistence(timeout: 5))
        capture("alerts-03-session-safety")
        back(from: "Session safety", to: "Notifications")
        XCTAssertEqual(warnings.value as? String, before)
        capture("alerts-04-return")
        back(from: "Notifications", to: "Settings")
        let updates = app.buttons["Software updates"]
        open(updates, title: "Software updates", captureAs: "updates-01-settings")
        let check = app.buttons["updates.check"]
        let release = app.descendants(matching: .any)["updates.releaseLink"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        XCTAssertTrue(check.isHittable)
        XCTAssertTrue(check.label.contains("Check for updates now"))
        XCTAssertTrue(release.waitForExistence(timeout: 5))
        XCTAssertTrue(release.isHittable)
        XCTAssertLessThanOrEqual(check.frame.maxY, release.frame.minY)
        XCTAssertLessThanOrEqual(release.frame.maxY, app.tabBars.firstMatch.frame.minY)
        capture("updates-02-local-status")
        back(from: "Software updates", to: "Settings")
        XCTAssertTrue(updates.isHittable)
        capture("updates-03-return")
    }
}
