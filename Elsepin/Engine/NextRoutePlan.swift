import Foundation

/// Intentionally not Codable: restoring a backup or relaunching cannot grant
/// permission to start another route. A plan contains only one continuation.
final class NextRoutePlan {
    let prepared: PreparedRoute
    let waitSeconds: Double
    let automatically: Bool
    var route: PlannedRoute { prepared.route }
    var mode: TravelMode { prepared.mode }

    init(prepared: PreparedRoute, waitSeconds: Double, automatically: Bool) {
        // Keep the exact geometry, speed profile and editor identity. The
        // arrival choice still permits a preview, never a third departure.
        var next = prepared
        next.nextRoute = nil
        next.pathAlternative = nil
        self.prepared = next
        self.waitSeconds = waitSeconds
        self.automatically = automatically
    }

    var summary: String {
        let departure = automatically
            ? (waitSeconds == 0 ? "On arrival" : "After \(StopDuration.label(waitSeconds))")
            : "Manually"
        return "\(route.destination.name) · \(departure)"
    }
    func begins(at source: PlannedRoute) -> Bool {
        StopDuration.isValid(waitSeconds) && route.supports(mode) &&
            RoutePoint(route.origin.coordinate).distance(to: source.track.point(at: source.track.length)) <= 5 &&
            route.track.point(at: 0).distance(to: source.track.point(at: source.track.length)) <= 5
    }
}
