import XCTest

final class ElsepinImportUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUpWithError() throws { continueAfterFailure = false; executionTimeAllowance = 180 }
    override func tearDownWithError() throws {
        if let app {
            let shot = XCTAttachment(screenshot:app.screenshot()); shot.name = "import-final"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
    }
    private func launch(_ extra: [String] = []) {
        app = XCUIApplication(); app.launchArguments = ["--elsepin-ui-test"] + extra
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "import-review"
        app.launch()
        XCTAssertTrue(app.buttons["Open GPX"].waitForExistence(timeout:20))
    }
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot:app.screenshot()); shot.name=name; shot.lifetime = .keepAlways; add(shot)
    }
    private func checkDraft(_ cancellations: Int) {
        let status = app.staticTexts["import.result"]
        XCTAssertEqual(status.label, cancellations == 0 ? "Creek walk ready" : "Existing route preserved")
        XCTAssertEqual(status.value as? String, "Verified cancellations: \(cancellations)")
    }
    func testImportReviewApplyAndCancelPreserveEditor() {
        launch()
        checkDraft(0)
        app.buttons["Open GPX"].tap()
        XCTAssertTrue(app.buttons["gpx.apply"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["2 points"].exists)
        capture("gpx-review-light")
        app.buttons["gpx.cancel"].tap()
        XCTAssertTrue(app.staticTexts["Existing route preserved"].waitForExistence(timeout:5))
        checkDraft(1)
        capture("gpx-draft-after-cancel")
        app.buttons["Open GPX"].tap()
        XCTAssertTrue(app.buttons["gpx.apply"].waitForExistence(timeout:10))
        app.buttons["gpx.apply"].tap()
        XCTAssertTrue(app.staticTexts["Imported 2 points into planner"].waitForExistence(timeout:10))
    }
    func testLargeGPXCanSaveAndReopenWithoutLosingCorners() {
        launch()
        checkDraft(0)
        app.buttons["Open large GPX"].tap()
        XCTAssertTrue(app.buttons["gpx.apply"].waitForExistence(timeout:30))
        XCTAssertTrue(app.staticTexts["90,001 points"].exists)
        capture("large-gpx-review")
        app.buttons["gpx.apply"].tap()
        XCTAssertTrue(app.staticTexts["Large GPX saved and reopened; all corners preserved"].waitForExistence(timeout:30))
    }
    func testRecoveryLimitsRetainExportableOriginals() {
        launch()
        app.buttons["Check recovery edge cases"].tap()
        XCTAssertTrue(app.staticTexts["Recovery limits and raw copies preserved"].waitForExistence(timeout:15))
        capture("recovery-edge-results")
    }
    func testRootImportOpensActualPlannerAfterReview() {
        app = XCUIApplication(); app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "import-root"
        app.launch()
        XCTAssertTrue(app.buttons["validation.openGPX"].waitForExistence(timeout:20))
        app.buttons["validation.openGPX"].tap()
        XCTAssertTrue(app.buttons["gpx.apply"].waitForExistence(timeout:10))
        app.buttons["gpx.apply"].tap()
        XCTAssertTrue(app.navigationBars["Plan a route"].waitForExistence(timeout:15))
        let focus = app.buttons["planner.cycleStops"]
        let preview = app.buttons["Preview without changing location"]
        for control in [focus, preview] {
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(min(control.frame.width, control.frame.height), 44)
        }
        XCTAssertFalse(focus.frame.intersects(preview.frame))
        XCTAssertEqual(focus.frame.midY, preview.frame.midY, accuracy: 1)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        capture("gpx-root-planner")
    }
    func testFailureRetryAndCancellationNeverReplaceEditor() {
        launch()
        checkDraft(0)
        app.buttons["Open broken GPX"].tap()
        XCTAssertTrue(app.staticTexts["gpx.error"].waitForExistence(timeout:10))
        app.buttons["gpx.retry"].tap()
        XCTAssertTrue(app.staticTexts["gpx.error"].waitForExistence(timeout:10))
        capture("gpx-failure-retry")
        app.buttons["gpx.cancel"].tap()
        XCTAssertTrue(app.staticTexts["Existing route preserved"].waitForExistence(timeout: 5))
        checkDraft(1)
        app.buttons["Open slow GPX"].tap()
        XCTAssertTrue(app.buttons["gpx.cancel"].waitForExistence(timeout:5))
        XCTAssertTrue(app.descendants(matching: .any)["gpx.loading"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["gpx.apply"].exists)
        capture("gpx-cancel-during-read")
        app.buttons["gpx.cancel"].tap()
        XCTAssertTrue(app.staticTexts["Existing route preserved"].waitForExistence(timeout:5))
        checkDraft(2)
        capture("gpx-draft-after-interrupted-read")
        app.buttons["Open GPX"].tap()
        XCTAssertTrue(app.buttons["gpx.apply"].waitForExistence(timeout:10))
        app.buttons["gpx.apply"].tap()
        XCTAssertTrue(app.staticTexts["Imported 2 points into planner"].waitForExistence(timeout:10))
    }
    func testRecoveryDiscardSurvivesReload() {
        launch()
        app.buttons["Recovery copies"].tap()
        XCTAssertTrue(app.buttons["recovery.export"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["These saved places can’t be restored. You can still export the original data."].exists)
        XCTAssertFalse(app.buttons["Restore saved places"].exists)
        capture("saved-place-recovery")
        app.buttons["Discard saved-place recovery copy"].tap()
        XCTAssertTrue(app.alerts.firstMatch.buttons["Cancel"].waitForExistence(timeout: 5))
        capture("saved-place-discard-confirmation")
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.staticTexts["Saved-place recovery copy discarded. Your current library is unchanged."].waitForExistence(timeout:5))
        app.navigationBars.buttons.element(boundBy:0).tap()
        app.buttons["Check recovery persisted"].tap()
        XCTAssertTrue(app.staticTexts["Recovery discarded after reload"].waitForExistence(timeout:5))
    }
    func testSavedPlaceRecoveryPreviewsAndRestoresValidatedCopy() {
        launch(["--validated-recovery"])
        app.buttons["Recovery copies"].tap()
        let restore = app.buttons["Restore saved places"]
        XCTAssertTrue(restore.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Validated recovery place"].exists)
        XCTAssertFalse(app.staticTexts["Duplicate saved place"].exists)
        let discardAll = app.buttons["Discard all saved-place recovery copies"]
        XCTAssertTrue(discardAll.isHittable)
        capture("validated-recovery-place-preview")

        restore.tap()
        XCTAssertTrue(app.alerts.firstMatch.buttons["Cancel"].waitForExistence(timeout: 5))
        capture("validated-recovery-confirmation")
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts["Saved places restored from the recovery copy."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["recovery.export"].exists)
        XCTAssertFalse(restore.exists)
        XCTAssertFalse(discardAll.exists)
        XCTAssertTrue(app.buttons["Discard saved-place recovery copy"].isHittable)
        capture("validated-recovery-other-copy-kept")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Check recovery persisted"].tap()
        XCTAssertTrue(app.staticTexts["Validated place restored and other copy kept"].waitForExistence(timeout: 5))
    }
    func testExpiredRecoveryPreservesCurrentRecents() {
        launch(["--expired-recent-recovery"])
        app.buttons["Recovery copies"].tap()
        let page = app.navigationBars["Saved place recovery"]
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        let explanation = app.staticTexts["No locations in this copy meet your history limits. Your current history stays unchanged."]
        let discard = app.buttons["Discard recent-location recovery copy"]
        let export = app.buttons["Export recent-location recovery copies"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Restore recent locations"].exists)
        XCTAssertFalse(app.staticTexts["Expired recent"].exists)
        XCTAssertTrue(export.isHittable && discard.isHittable)
        capture("recent-recovery-all-expired")
        discard.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.buttons["Cancel"].waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Discard"].isHittable)
        capture("recent-recovery-cancel-discard")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(explanation.exists && export.isHittable && discard.isHittable)
        XCTAssertFalse(app.buttons["Restore recent locations"].exists)
        page.buttons.firstMatch.tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        app.buttons["Check recovery persisted"].tap()
        XCTAssertTrue(app.staticTexts["Empty restore refused. History and original kept."].waitForExistence(timeout: 5))
    }
    func testNarrowLargeTextDarkImportControlsRemainReachable() {
        launch(["--narrow","--large-text","--dark"])
        app.buttons["Open GPX"].tap()
        let apply = app.buttons["gpx.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout:10))
        for _ in 0..<5 where !apply.isHittable { app.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        XCTAssertTrue(app.buttons["gpx.cancel"].isHittable)
        capture("gpx-large-dark")
        apply.tap()
        XCTAssertTrue(app.staticTexts["Imported 2 points into planner"].waitForExistence(timeout:10))
    }
}
