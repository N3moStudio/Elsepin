import Foundation
#if canImport(XCTest) && os(iOS)
import XCTest
#endif

/// A failed XCTest predicate snapshots the entire moving map. That can exhaust
/// the wait before the next reading. Poll the requested property only and use
/// the same snapshot for the assertion and its failure message. Never tap twice.
func routeControlReadback(timeout: TimeInterval, read: () -> String,
                          until matches: (String) -> Bool) -> String {
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    var sample = read()
    while !matches(sample) && ProcessInfo.processInfo.systemUptime < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        sample = read()
    }
    return sample
}

#if canImport(XCTest) && os(iOS)
extension XCUIApplication {
    // UIKit may replace a menu button's identifier with its SF Symbol during
    // presentation. Read the label, enabled state and bounds from one AX tree.
    func movementMenuRow(in window: CGRect) throws -> CGRect? {
        let snapshot = try self.snapshot()
        var pending: [any XCUIElementSnapshot] = [snapshot]
        var row: CGRect?
        while let node = pending.popLast() {
            pending.append(contentsOf: node.children)
            guard node.elementType == .button, node.label == "Mode & speed" else { continue }
            guard row == nil, node.isEnabled, !node.frame.isEmpty, !node.frame.isInfinite,
                  window.contains(node.frame) else { return nil }
            row = node.frame
        }
        return row
    }

    /// During a map transition XCTest can return empty frames for the entire
    /// window. Require one consistent on-screen row before testing hittability.
    func routeButtonCenter(_ label: String, identifier: String? = nil, timeout: TimeInterval,
                           file: StaticString = #filePath, line: UInt = #line) -> XCUICoordinate? {
        let match = identifier.map { NSPredicate(format: "label == %@ AND identifier == %@", label, $0) }
            ?? NSPredicate(format: "label == %@", label)
        let button = buttons.matching(match).firstMatch
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var center: XCUICoordinate?
        let result = routeControlReadback(timeout: timeout, read: {
            guard let app = try? self.snapshot(), !app.frame.isEmpty, !app.frame.isInfinite else {
                return "invalid window"
            }
            var nodes: [any XCUIElementSnapshot] = [app]
            var row: CGRect?
            while let node = nodes.popLast() {
                nodes.append(contentsOf: node.children)
                guard node.elementType == .button, node.label == label,
                      identifier == nil || node.identifier == identifier else { continue }
                guard row == nil, node.isEnabled, !node.frame.isEmpty, !node.frame.isInfinite,
                      app.frame.contains(node.frame) else { return "ambiguous, disabled or outside window" }
                row = node.frame
            }
            guard let row else { return "missing" }
            guard button.isHittable else { return "not hittable" }
            center = self.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: row.midX - app.frame.minX, dy: row.midY - app.frame.minY))
            return "ready"
        }, until: { $0 == "ready" })
        guard let center, ProcessInfo.processInfo.systemUptime <= deadline else {
            XCTFail("\(label) button missed the \(timeout)s deadline. Last state was \(result)", file: file, line: line)
            return nil
        }
        return center
    }
}
#endif
