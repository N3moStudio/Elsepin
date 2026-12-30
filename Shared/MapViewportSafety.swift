import Foundation

/// Validate transient camera samples before building another native map camera.
/// This affects drawing/magnifier presentation, never location commands or speed.
enum MapViewportSafety {
    static func validCamera(latitude: Double, longitude: Double, distance: Double,
                            pitch: Double, heading: Double) -> Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude)
            && (-180...180).contains(longitude) && distance.isFinite && distance > 0
            && pitch.isFinite && (0...90).contains(pitch) && heading.isFinite
    }

    /// MapKit fits the requested map rect to the whole screen. For a prepared trip,
    /// reserve space for the pins and their captions between the tools and tray.
    /// Return nil when the existing overview already fits or layout is incomplete.
    static func preparedRouteRect(bounds: CGRect, overviewSize: CGSize,
                                  size: CGSize, visibleRect: CGRect) -> CGRect? {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              bounds.midX.isFinite, bounds.midY.isFinite, overviewSize.width.isFinite,
              overviewSize.height.isFinite, overviewSize.width > 0, overviewSize.height > 0,
              !visibleRect.isNull else { return nil }
        let screen = CGRect(origin: .zero, size: size)
        let visible = screen.intersection(visibleRect)
        guard visible.width > 48, visible.height > 64 else { return nil }
        let target = visible.insetBy(dx: min(52, visible.width / 6), dy: min(48, visible.height / 4))
        let originalScale = max(overviewSize.width / size.width, overviewSize.height / size.height)
        let halfWidth = bounds.width / (2 * originalScale)
        let halfHeight = bounds.height / (2 * originalScale)
        if screen.midX - halfWidth >= target.minX, screen.midX + halfWidth <= target.maxX,
           screen.midY - halfHeight >= target.minY, screen.midY + halfHeight <= target.maxY {
            return nil
        }
        // Preserve at least the original padding. Offset in map points so the
        // midpoint lands in the usable space even when the tray is taller.
        let scale = max(originalScale, bounds.width / target.width, bounds.height / target.height)
        return CGRect(x: bounds.midX - target.midX * scale, y: bounds.midY - target.midY * scale,
                      width: size.width * scale, height: size.height * scale)
    }

    enum RouteFollow { case hold, animate, recenter }
    private static let earliestCorrection: TimeInterval = 0.30

    /// The last confirmed point can arrive just before we may move the map.
    /// Only recheck if it would already need an early correction at that time.
    static func routeRecheckDelay(following: Bool, positionedByUser: Bool,
                                  elapsed: TimeInterval, interval: TimeInterval,
                                  size: CGSize, visibleRect: CGRect, previousAtTurn: () -> CGPoint? = { nil },
                                  project: () -> CGPoint?) -> TimeInterval? {
        guard interval == 1, elapsed >= 0, elapsed < earliestCorrection,
              shouldFollowRoute(following: following, positionedByUser: positionedByUser,
                  elapsed: earliestCorrection, interval: interval, size: size,
                  visibleRect: visibleRect, previousAtTurn: previousAtTurn, project: project) else { return nil }
        return earliestCorrection - elapsed
    }

    /// Repeated animation requests can interrupt a previous pan before it has
    /// moved. When there is little room left, go straight to the confirmed
    /// point. Keep ordinary pans and all constrained camera intervals intact.
    static func routeFollow(following: Bool, positionedByUser: Bool,
                            elapsed: TimeInterval, interval: TimeInterval,
                            size: CGSize, visibleRect: CGRect, previousAtTurn: () -> CGPoint? = { nil },
                            alreadyTargeted: () -> Bool = { false },
                            project: () -> CGPoint?) -> RouteFollow {
        var marker: CGPoint?
        let due = shouldFollowRoute(following: following, positionedByUser: positionedByUser,
            elapsed: elapsed, interval: interval, size: size, visibleRect: visibleRect,
            previousAtTurn: previousAtTurn) {
            marker = project()
            return marker
        }
        guard due else { return .hold }
        guard interval == 1 else { return .animate }
        // The offset can span several accepted updates. Reserve one more
        // camera interval at that rate, or at least one comparable step
        // after a stall. Reuse the early projection if we already have one.
        let margin = 1 + max(1, CGFloat(interval / elapsed))
        let urgent = needsRouteCorrection(size: size, visibleRect: visibleRect, margin: margin,
                                          previousAtTurn: previousAtTurn) {
            if marker == nil { marker = project() }
            return marker
        }
        if urgent { return .recenter }
        // A late progress callback can arrive a full interval after receipt.
        // Don't spend another camera interval panning to the same point.
        if let marker, hypot(marker.x - size.width / 2, marker.y - size.height / 2) < 1,
           alreadyTargeted() { return .hold }
        return .animate
    }

    /// Only early updates need to check the edge to decide whether to move.
    static func shouldFollowRoute(following: Bool, positionedByUser: Bool,
                                  elapsed: TimeInterval, interval: TimeInterval,
                                  size: CGSize, visibleRect: CGRect, previousAtTurn: () -> CGPoint? = { nil },
                                  project: () -> CGPoint?) -> Bool {
        guard following, !positionedByUser, elapsed.isFinite, interval.isFinite, interval > 0 else { return false }
        if elapsed >= interval { return true }
        guard interval == 1, elapsed >= earliestCorrection else { return false }
        return needsRouteCorrection(size: size, visibleRect: visibleRect, margin: 3,
                                    previousAtTurn: previousAtTurn, project: project)
    }

    /// Apply urgent camera changes in the same update as the confirmed
    /// marker. At a bend, a pan toward the old vertex can still be running.
    /// Compare both ends of the step in the same projection in that case.
    static func centerOnRouteReceipt(elapsed: TimeInterval, size: CGSize, visibleRect: CGRect,
                                     project: () -> CGPoint?, previousAtTurn: () -> CGPoint?) -> Bool {
        guard elapsed.isFinite, elapsed >= earliestCorrection else { return false }
        return needsRouteCorrection(size: size, visibleRect: visibleRect, margin: 2,
                                    previousAtTurn: previousAtTurn, project: project)
    }

    struct BadgePlacement: Equatable {
        let point: RoutePoint
        let screen: CGPoint
    }

    /// Project confirmed points on the same map, newest first. Two receipts
    /// can arrive while the camera is still showing the original point.
    static func followBadge(target: RoutePoint, previous: RoutePoint?, intermediate: RoutePoint? = nil,
                            snappedCenter: RoutePoint? = nil, cameraCenter: RoutePoint? = nil,
                            size: CGSize, visibleRect: CGRect,
                            project: (RoutePoint) -> CGPoint?) -> BadgePlacement? {
        func placement(_ point: RoutePoint) -> BadgePlacement? {
            guard point.isValid, let screen = project(point),
                  screen.x.isFinite, screen.y.isFinite else { return nil }
            return BadgePlacement(point: point, screen: screen)
        }
        let incoming = placement(target)
        guard let (center, safe) = routeWindow(size: size, visibleRect: visibleRect) else { return incoming }
        // During a nonanimated center change the old map and the new one
        // can report projections in either order. Their shared anchor is
        // the viewport center. Never apply this to a pan or another receipt.
        // A camera callback can briefly lose MapReader conversion. Its own
        // measured center still proves the position of a matching snap.
        if snappedCenter == target, target.isValid {
            // MapKit round-trips its center through map points. Only allow
            // rounding on that measurement, never on the confirmed receipt.
            if incoming != nil || (cameraCenter.map { $0.isValid && $0.distance(to: target) <= 0.02 } ?? false) {
                return BadgePlacement(point: target, screen: center)
            }
        }
        guard previous != target, incoming.map({ !safe.contains($0.screen) }) ?? true else { return incoming }
        if let intermediate, intermediate != target, intermediate != previous,
           let middle = placement(intermediate), safe.contains(middle.screen) { return middle }
        guard let previous, let old = placement(previous), safe.contains(old.screen) else { return incoming }
        return old
    }

    private static func routeWindow(size: CGSize, visibleRect: CGRect) -> (CGPoint, CGRect)? {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0, !visibleRect.isNull else { return nil }
        let visible = CGRect(origin: .zero, size: size).intersection(visibleRect)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        guard visible.width > 96, visible.height > 96,
              visible.insetBy(dx: 48, dy: 48).contains(center) else { return nil }
        return (center, visible.insetBy(dx: 24, dy: 24))
    }

    private static func needsRouteCorrection(size: CGSize, visibleRect: CGRect, margin: CGFloat,
                                             previousAtTurn: () -> CGPoint?, project: () -> CGPoint?) -> Bool {
        guard let (center, safe) = routeWindow(size: size, visibleRect: visibleRect),
              let marker = project(), marker.x.isFinite, marker.y.isFinite else { return false }
        let dx = marker.x - center.x, dy = marker.y - center.y
        if !safe.contains(CGPoint(x: center.x + margin * dx, y: center.y + margin * dy)) { return true }
        guard hypot(dx, dy) > 24, let old = previousAtTurn(), old.x.isFinite, old.y.isFinite else { return false }
        // The car can leave along a different edge at this vertex.
        let room = min(center.x - safe.minX, safe.maxX - center.x, center.y - safe.minY, safe.maxY - center.y)
        return hypot(marker.x - old.x, marker.y - old.y) * 3 >= room
    }

    /// Map-local points account for the current heading and zoom. Look one
    /// delivered movement ahead so the camera recenters before a fast marker
    /// reaches the reserved space, including at close zoom.
    static func joystickFollowCenter(marker: CGPoint, previous: CGPoint?, size: CGSize,
                                     visibleRect: CGRect, labelWidth: CGFloat) -> CGPoint? {
        guard marker.x.isFinite, marker.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0, labelWidth.isFinite, !visibleRect.isNull else { return nil }
        let visible = CGRect(origin: .zero, size: size).intersection(visibleRect)
        guard visible.width > 48, visible.height > 64 else { return nil }
        let side = min(max(24, labelWidth / 2 + 12), visible.width * 0.46)
        // The native annotation title sits below the glyph.
        let safe = CGRect(x: visible.minX + side, y: visible.minY + 24,
                          width: visible.width - 2 * side, height: max(1, visible.height - 64))
        var next = marker
        if let previous, previous.x.isFinite, previous.y.isFinite {
            next.x += marker.x - previous.x
            next.y += marker.y - previous.y
        }
        guard !safe.contains(marker) || !safe.contains(next) else { return nil }
        // Recenter the camera so the *confirmed* marker lands between the
        // overlays. The projected next point is used only to trigger the move.
        return CGPoint(x: marker.x + size.width / 2 - safe.midX, y: marker.y + size.height / 2 - safe.midY)
    }

}

/// A local, unpitched map uses a rotated Mercator plane. The two points
/// measured for the scale bar define screen right and its perpendicular.
struct FlatMapViewportProjection {
    let size: CGSize
    private let center: CGPoint
    private let right: CGPoint
    private let magnitudeSquared: CGFloat
    private let worldWidth: CGFloat

    init?(left: CGPoint, right: CGPoint, sampleWidth: CGFloat, size: CGSize, worldWidth: CGFloat) {
        guard sampleWidth > 0, worldWidth > 0, worldWidth.isFinite,
              size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return nil }
        let dx = Self.wrapped(right.x - left.x, width: worldWidth)
        let dy = right.y - left.y
        let axis = CGPoint(x: dx / sampleWidth, y: dy / sampleWidth)
        let magnitudeSquared = axis.x * axis.x + axis.y * axis.y
        guard left.x.isFinite, left.y.isFinite, magnitudeSquared.isFinite, magnitudeSquared > 0 else { return nil }
        self.center = CGPoint(x: left.x + dx / 2, y: left.y + dy / 2)
        self.right = axis
        self.magnitudeSquared = magnitudeSquared
        self.size = size
        self.worldWidth = worldWidth
    }

    func screenPoint(for point: CGPoint) -> CGPoint? {
        let dx = Self.wrapped(point.x - center.x, width: worldWidth)
        let dy = point.y - center.y
        let x = (dx * right.x + dy * right.y) / magnitudeSquared
        let y = (-dx * right.y + dy * right.x) / magnitudeSquared
        // Outside this local neighborhood MapKit supplies the projection.
        guard abs(x) <= size.width, abs(y) <= size.height else { return nil }
        return CGPoint(x: size.width / 2 + x, y: size.height / 2 + y)
    }

    private static func wrapped(_ delta: CGFloat, width: CGFloat) -> CGFloat {
        delta - (delta / width).rounded() * width
    }
}
