import Foundation

/// A queued departure is a one-session permission, never restored from disk.
enum NextRouteTiming {
    enum Decision: Equatable { case wait, start, cancel }
    static let maximumLateness: TimeInterval = 30

    static func decision(now: TimeInterval, due: TimeInterval, connected: Bool,
                         sameRoute: Bool, atOrigin: Bool) -> Decision {
        guard now.isFinite, due.isFinite, connected, sameRoute, atOrigin else { return .cancel }
        guard now >= due else { return .wait }
        // A suspended app must not launch a delayed route unexpectedly much later.
        return now - due <= maximumLateness ? .start : .cancel
    }

    /// The worker and the serial writer can each be delayed after the decision.
    /// Neither may restart the opening budget or extend the departure window.
    static func firstWriteDeadline(due: TimeInterval, startingAt start: TimeInterval) -> TimeInterval {
        min(due + maximumLateness, start + SessionTiming.operationDeadline)
    }
}
