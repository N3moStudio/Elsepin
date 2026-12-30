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
        let query = buttons.matching(match)
        let button = identifier == nil ? query.firstMatch : query.element
        let started = ProcessInfo.processInfo.systemUptime
        let deadline = started + timeout
        var center: XCUICoordinate?
        let result = routeControlReadback(timeout: timeout, read: {
            if let identifier {
                // A snapshot of the entire moving map can outlast the deadline.
                // Resolve one exact button and keep its own center as the target.
                guard ProcessInfo.processInfo.systemUptime < deadline else { return "deadline reached" }
                guard let node = try? button.snapshot() else { return "no unique button snapshot" }
                guard node.elementType == .button, node.identifier == identifier, node.label == label,
                      node.isEnabled, !node.frame.isEmpty, !node.frame.isInfinite else { return "invalid or disabled" }
                guard ProcessInfo.processInfo.systemUptime < deadline else { return "late button snapshot" }
                let window = self.frame
                guard !window.isEmpty, !window.isInfinite, window.contains(node.frame) else { return "outside window" }
                guard ProcessInfo.processInfo.systemUptime < deadline else { return "late window bounds" }
                guard button.isHittable else { return "not hittable" }
                center = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                return "ready"
            }
            guard let app = try? self.snapshot(), !app.frame.isEmpty, !app.frame.isInfinite else {
                return "invalid window"
            }
            var nodes: [any XCUIElementSnapshot] = [app]
            var row: CGRect?
            while let node = nodes.popLast() {
                nodes.append(contentsOf: node.children)
                guard node.elementType == .button, node.label == label else { continue }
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
        let finished = ProcessInfo.processInfo.systemUptime
        guard let center, finished <= deadline else {
            let elapsed = identifier == nil ? "" : " after \(finished - started)s"
            XCTFail("\(label) button missed the \(timeout)s deadline. Last state was \(result)\(elapsed)", file: file, line: line)
            return nil
        }
        return center
    }
}
#endif
