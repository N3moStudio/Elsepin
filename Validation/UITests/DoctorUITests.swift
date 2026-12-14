import XCTest

@MainActor
final class DoctorUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ scenario: String) {
        app.launchArguments = ["--elsepin-ui-test", "--stop-wifi", "--guided-capture"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launch()
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["Allow While Using App", "Allow Once", "Allow", "Keep Only While Using"] {
            let button = spring.alerts.buttons[title]
            if button.exists && button.isHittable { button.tap() }
        }
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 18))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openDoctor() {
        let button = app.buttons["connection.doctor"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.tap()
        XCTAssertTrue(app.navigationBars["Connection Doctor"].waitForExistence(timeout: 8))
    }

    func testDoctorRetriesOnceWithoutSendingLocation() {
        // This adapter returns a transient failure and never opens a real socket.
        launch("direct-wifi-no-reply")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        let settings = app.buttons["settings.connection"]
        for _ in 0..<4 {
            if settings.exists && settings.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        openDoctor()
        let all = app.descendants(matching: .any)
        XCTAssertTrue(all["doctor.retried"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(all["doctor.issue"].firstMatch.exists)
        XCTAssertTrue(app.buttons["doctor.check"].isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("doctor-01-setup")
        let details = app.buttons["Extensions & signing"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        if !details.isHittable { app.swipeUp() }
        details.tap()
        XCTAssertTrue(all["doctor.group"].firstMatch.waitForExistence(timeout: 5))
    }

    func testDoctorShowsLastAcceptedUpdateOnRelaunch() {
        launch("hold-relaunch")
        let teleport = app.buttons["Teleport"]
        XCTAssertTrue(teleport.waitForExistence(timeout: 10))
        teleport.tap()
        XCTAssertTrue(app.staticTexts["Holding location"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments.append("--preserve-everyday-test-data")
        app.launch()
        let status = app.buttons["map.connectionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        XCTAssertEqual(status.label, "Last location unverified")
        status.tap()
        openDoctor()
        let all = app.descendants(matching: .any)
        XCTAssertTrue(all["doctor.lastAccepted"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(all["doctor.session"].firstMatch.label, "Session interrupted")
        XCTAssertFalse(app.buttons["doctor.check"].exists)
        capture("doctor-02-interrupted")
    }
}
