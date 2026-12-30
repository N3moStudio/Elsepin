import XCTest

/// Watch for a late notification sheet throughout the existing setup window.
/// Never start a timed route until the app receives the actual system callback.
func requireValidationStart(_ start: XCUIElement, timeout: TimeInterval,
                            allowButton: XCUIElement? = nil, file: StaticString = #filePath, line: UInt = #line) {
    let allow = allowButton ?? XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
    // Existence and enabled state must refer to the same button. Serial
    // remote queries were enough to exhaust the setup window on a busy Mac.
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    func ready() -> Bool {
        if let button = try? start.snapshot(), button.isEnabled,
           !button.frame.isEmpty, start.isHittable { return true }
        if allow.exists && allow.isHittable { allow.tap() }
        return false
    }
    let immediate = ready()
    let remaining = deadline - ProcessInfo.processInfo.systemUptime
    guard remaining > 0 else {
        return XCTFail("Session setup exceeded the readiness deadline", file: file, line: line)
    }
    if !immediate {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in ready() }, object: start)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: remaining), .completed,
                       "Session setup: \(start.value as? String ?? "unknown")", file: file, line: line)
    }
    XCTAssertTrue(start.isEnabled && start.isHittable, file: file, line: line)
}
