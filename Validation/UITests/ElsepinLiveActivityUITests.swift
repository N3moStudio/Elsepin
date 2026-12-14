import UIKit
import Vision
import XCTest

final class ElsepinLiveActivityUITests: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "system-live-activity"
        app.launch()
        XCTAssertTrue(app.staticTexts["Activity fixture ready"].waitForExistence(timeout: 12))
    }

    override func tearDownWithError() throws {
        app.activate()
        if app.buttons["End activity"].waitForExistence(timeout: 3) {
            app.buttons["End activity"].tap()
            _ = app.staticTexts["Activity fixture ready"].waitForExistence(timeout: 8)
        }
        app.terminate()
    }

    func testExpandedPairingShowsSyntheticCode() throws {
        try checkExpanded(button: "Show pairing", printed: "001234", captureRoute: false)
    }

    func testExpandedIslandShowsRouteStatus() throws {
        try checkExpanded(button: "Show route", printed: "Following route", captureRoute: true)
    }

    private func checkExpanded(button: String, printed: String, captureRoute: Bool) throws {
        app.buttons[button].tap()
        let status = app.staticTexts["activity.fixture.status"]
        let accepted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "ActivityKit accepted"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 8), .completed, "ActivityKit setup: \(status.label)")
        XCUIDevice.shared.press(.home)
        let allow = home.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Always Allow", "Allow Live Activities"])).firstMatch
        if allow.waitForExistence(timeout: 1),
           home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "live activit")).firstMatch.exists {
            allow.tap()
        }
        let screenWidth = home.frame.width
        let island = home.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screenWidth / 2, dy: 30))
        let expected = printed.lowercased().filter { !$0.isWhitespace }
        var summary: [String] = []
        // Only visible pixels establish that the Island is already expanded.
        // SpringBoard can expose its remote AX children while it is collapsed.
        for attempt in 0...2 {
            if attempt > 0 { island.press(forDuration: 1.1) }
            let deadline = Date().addingTimeInterval(attempt == 0 ? 0 : 5)
            repeat {
                let screenshot = XCUIScreen.main.screenshot()
                let lines = try readIsland(in: screenshot, screenWidth: screenWidth)
                let recognized = lines.joined().lowercased().filter { !$0.isWhitespace }
                if recognized.contains(expected) {
                    if captureRoute {
                        let image = XCTAttachment(screenshot: screenshot)
                        image.name = "expanded-route-live-activity"
                        image.lifetime = .keepAlways
                        add(image)
                    }
                    return
                }
                if captureRoute {
                    // Only the disposable route case records text. Never add OCR
                    // output or screenshots of a pairing attempt to diagnostics.
                    let safe = lines.filter { $0.filter(\.isNumber).count < 6 }.joined(separator: " | ")
                    let entry = "\(attempt) [\(safe.prefix(160))]"
                    if summary.last != entry { summary.append(entry) }
                }
                if attempt > 0 { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
            } while Date() < deadline
        }
        if captureRoute {
            XCTFail("Expanded route title missing from SpringBoard pixels. OCR before/after long press: \(summary.suffix(4).joined(separator: "; "))")
        } else {
            XCTFail("SpringBoard did not render the expected legible pairing code in the expanded Island")
        }
    }

    private func readIsland(in screenshot: XCUIScreenshot, screenWidth: CGFloat) throws -> [String] {
        let source = try XCTUnwrap(screenshot.image.cgImage)
        // Read the leading and trailing regions, plus the full expanded body.
        // A short headline can sit above the previous 48-point upper cutoff.
        let body = CGRect(x: screenWidth * 0.04, y: 10, width: screenWidth * 0.92, height: 190)
        let scale = CGFloat(source.width) / screenWidth
        let image = try XCTUnwrap(source.cropping(to: body.applying(CGAffineTransform(scaleX: scale, y: scale)).integral))
        let request = VNRecognizeTextRequest()
        request.usesLanguageCorrection = false
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
