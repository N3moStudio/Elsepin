import Foundation

/// Provisional map tolerances in metres, separate from the touch radius supplied
/// at the current zoom. The two end exclusions avoid offering a start or finish
/// as an intermediate join. Never move the selection to meet those limits.
struct RouteJoinPolicy {
    var minimumSkipped = 5.0
    var minimumRemaining = 5.0
    var ambiguity = 2.0

    func permits(_ metres: Double, length: Double) -> Bool {
        minimumSkipped.isFinite && minimumSkipped >= 0 &&
            minimumRemaining.isFinite && minimumRemaining >= 0 &&
            ambiguity.isFinite && ambiguity >= 0 && metres.isFinite &&
            metres > 0 && metres < length && metres >= minimumSkipped &&
            length - metres >= minimumRemaining
    }
}

/// The target is the inspected geometry and its along-path distance. Moving
/// the live pin cannot cause an already chosen entry to jump to another lap.
struct RouteJoinPoint: Equatable {
    let routeID: UUID
    let metres: Double
    let point: RoutePoint

    init?(routeID: UUID, track: RouteTrack, metres: Double, policy: RouteJoinPolicy = .init()) {
        guard policy.permits(metres, length: track.length) else { return nil }
        self.routeID = routeID
        self.metres = metres
        point = track.point(at: metres)
    }

    func matches(routeID: UUID, track: RouteTrack) -> Bool {
        self.routeID == routeID && metres < track.length && point == track.point(at: metres)
    }
}

/// Reuse this index throughout a drag. A nearest-point tie-break alone cannot
/// distinguish two visits to an intersection, even with an accurate touch.
struct RouteJoinMatcher {
    let routeID: UUID
    let track: RouteTrack
    let policy: RouteJoinPolicy
    private let index: RouteSnapIndex

    init(routeID: UUID, track: RouteTrack, policy: RouteJoinPolicy = .init(), prepared: RouteSnapIndex? = nil) {
        self.routeID = routeID
        self.track = track
        self.policy = policy
        index = prepared ?? RouteSnapIndex(track: track)
    }

    func point(near query: RoutePoint, tolerance: Double, refining prior: RouteJoinPoint? = nil) -> RouteJoinPoint? {
        guard tolerance.isFinite, tolerance > 0, query.isValid,
              let match = index.nearest(to: query),
              let result = RouteJoinPoint(routeID: routeID, track: track, metres: match.metres, policy: policy)
        else { return nil }
        let distance = query.distance(to: result.point)
        guard distance <= tolerance else { return nil }
        if let prior {
            // Refuse a discontinuous jump to a nearby, much later branch.
            // An explicit earlier/later adjustment already has a path distance.
            guard prior.matches(routeID: routeID, track: track),
                  abs(result.metres - prior.metres) <= 2 * prior.point.distance(to: result.point) + policy.ambiguity
            else { return nil }
        }
        // Test both sides of the small, contiguous piece under the finger.
        // Count competing visits even at the endpoints, where we refuse a
        // join instead of silently preferring the other, eligible visit.
        func competingVisit(near location: RoutePoint, radius: Double) -> Bool {
            func overlaps(_ range: ClosedRange<Double>) -> Bool {
                guard let other = index.nearest(to: location, within: range) else { return false }
                return location.distance(to: track.point(at: other.metres)) <= radius
            }
            let halfWindow = 2 * radius + 0.001
            let earlier = result.metres - halfWindow
            let later = result.metres + halfWindow
            return (earlier >= 0 && overlaps(0...earlier)) ||
                (later <= track.length && overlaps(later...track.length))
        }
        // A turn back along the same line can put both visits inside the
        // touch window. Check the projected point itself at sub-vertex scale.
        guard !competingVisit(near: query, radius: min(tolerance, distance + policy.ambiguity)),
              !competingVisit(near: result.point, radius: 0.0001) else { return nil }
        return result
    }

    /// Buttons follow path order, including on a figure eight. No resnap.
    func adjusting(_ point: RouteJoinPoint, by metres: Double) -> RouteJoinPoint? {
        guard point.matches(routeID: routeID, track: track) else { return nil }
        return RouteJoinPoint(routeID: routeID, track: track, metres: point.metres + metres, policy: policy)
    }
}

/// Stops are visited in array order, including multiple stops at one point.
/// Match the live worker's 1 cm threshold. A wait on the boundary belongs to
/// the retained path. Earlier completed waits cannot reappear on the new path.
struct RouteJoinStops {
    static let boundary = 0.01

    enum Visit: Equatable {
        case skipped
        case upcoming(arrivalSeconds: Double?, waitSeconds: Double)
    }

    let retained: [RouteStop]
    private let start: Double
    private let originalIDs: Set<UUID>

    init?(stops: [RouteStop], length: Double, from metres: Double, progress: RouteStopProgress? = nil) {
        guard length.isFinite, length > 0, (0...length).contains(metres),
              stops.allSatisfy({ $0.isValid(length: length) }),
              zip(stops, stops.dropFirst()).allSatisfy({ $0.metres <= $1.metres }),
              progress?.isValid(for: stops, at: metres) != false else { return nil }
        let ids = Set(stops.map(\.id))
        guard ids.count == stops.count else { return nil }
        originalIDs = ids
        start = metres
        var remaining: [RouteStop] = []
        for var stop in stops {
            let here = stop.metres >= metres - Self.boundary && stop.metres <= metres + Self.boundary
            if progress?.completed.contains(stop.id) == true {
                guard here || stop.metres < metres else { return nil }
                continue
            }
            if progress?.currentID == stop.id {
                guard here, let progress else { return nil }
                stop.waitSeconds = progress.remainingSeconds
            } else if !here && stop.metres < metres {
                continue
            }
            if here { stop.metres = metres }
            remaining.append(stop)
        }
        retained = remaining
    }

    /// The approach includes its own waits and any actual outstanding delay
    /// before departure. The supplied moving profile excludes all waits.
    func visit(_ id: UUID, approachSeconds: Double?, timing: RouteTimingProfile) -> Visit? {
        guard originalIDs.contains(id) else { return nil }
        guard let index = retained.firstIndex(where: { $0.id == id }) else { return .skipped }
        let stop = retained[index]
        var arrival: Double?
        if let approachSeconds, approachSeconds.isFinite, approachSeconds >= 0 {
            let earlierWait = retained[..<index].reduce(0.0) { $0 + $1.waitSeconds }
            let moving = timing.remaining(from: start) - timing.remaining(from: stop.metres)
            let total = approachSeconds + moving + earlierWait
            if total.isFinite, total >= 0 { arrival = total }
        }
        return .upcoming(arrivalSeconds: arrival, waitSeconds: stop.waitSeconds)
    }
}
