import XCTest

/// Watch for a late notification sheet throughout the existing setup window.
/// Never start a timed route until the app receives the actual system callback.
func requireValidationStart(_ start: XCUIElement, timeout: TimeInterval,
                            file: StaticString = #filePath, line: UInt = #line) {
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        if start.exists && start.isEnabled && start.isHittable { return true }
        if allow.exists && allow.isHittable { allow.tap() }
        return false
    }, object: start)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed,
                   "Session setup: \(start.value as? String ?? "unknown")", file: file, line: line)
    XCTAssertTrue(start.isEnabled && start.isHittable, file: file, line: line)
}
