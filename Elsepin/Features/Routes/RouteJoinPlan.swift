import Foundation

extension PlannedRoute {
    /// Prepare the route's index once before accepting holds, then retain this
    /// matcher while dragging. The live route is never an input.
    @MainActor func joinMatcher(policy: RouteJoinPolicy = .init()) -> RouteJoinMatcher {
        RouteJoinMatcher(routeID: id, track: track, policy: policy, prepared: preparedSnapIndex)
    }

    @MainActor func joinPoint(near query: RoutePoint, tolerance: Double,
                              policy: RouteJoinPolicy = .init()) -> RouteJoinPoint? {
        joinMatcher(policy: policy).point(near: query, tolerance: tolerance)
    }

    func joinPoint(at metres: Double, policy: RouteJoinPolicy = .init()) -> RouteJoinPoint? {
        RouteJoinPoint(routeID: id, track: track, metres: metres, policy: policy)
    }

    /// A non-nil slice is required before offering Plan travel route. Progress,
    /// if supplied, must belong to this target at the chosen distance.
    func joined(at point: RouteJoinPoint, mode: TravelMode, progress: RouteStopProgress? = nil) -> PlannedRoute? {
        guard supports(mode),
              let suffix = RouteJoinSlice(at: point, routeID: id, track: track, source: source,
                  stops: stops, instructions: instructions, sections: travelSections,
                  spans: pathSpans, limits: roadLimits, traffic: traffic, progress: progress) else { return nil }
        let firstMode = suffix.sections.first?.mode ?? mode
        guard suffix.traffic == nil || DriveTraffic.supports(mode: firstMode, sections: suffix.sections) else { return nil }
        var plan = PlannedRoute(name: name, hasExplicitName: hasExplicitName,
            origin: RoutePlace(name: "Join here", coordinate: point.point.coordinate),
            destination: destination, coordinates: suffix.track.points.map(\.coordinate),
            track: suffix.track, source: suffix.source, distance: suffix.track.length, notices: notices,
            appleTravelTime: nil, instructions: suffix.instructions, calculatedAt: calculatedAt,
            stops: suffix.stops, storedMode: firstMode, travelSections: suffix.sections, pathSpans: suffix.spans)
        plan.roadLimits = suffix.limits
        plan.mapCheck = suffix.limits?.zones.isEmpty == false ? mapCheck : .unchecked
        plan.setActiveDriveMPH(manualDriveMPH, mode: firstMode)
        // Assignment after initialization also builds the merged playback list.
        plan.traffic = suffix.traffic
        return plan
    }
}

extension PreparedRoute {
    /// A separately reviewable target, never a rewrite of the complete saved
    /// trip. A conflicting continuation needs an explicit owner decision.
    func joined(at point: RouteJoinPoint, progress: RouteStopProgress? = nil) -> PreparedRoute? {
        guard nextRoute == nil, let plan = route.joined(at: point, mode: mode, progress: progress) else { return nil }
        let first = plan.travelSections.first
        return .storedPath(plan, mode: first?.mode ?? mode, speedMPH: first?.speedMPH ?? speedMPH,
                           smoothMovement: smoothMovement, arrival: arrival, editingTripID: nil)
    }

    private var joinTiming: RouteTimingProfile {
        route.timingCache.profile(routeID: route.id, track: route.track, mode: mode,
            speed: route.driveSpeed(fallback: SpeedConversion.metresPerSecond(mph: speedMPH), mode: mode),
            smooth: smoothMovement, stops: route.playbackStops, sections: route.movementSections,
            limits: route.appliedRoadLimits, pace: route.traffic?.pace)
    }

    /// Use the actual approach progress, including a partly elapsed stop.
    /// A manual departure or indeterminate approach has no promised arrival.
    func remainingTravelSeconds(from metres: Double = 0, progress: RouteStopProgress? = nil) -> Double? {
        guard let stops = RouteJoinStops(stops: route.playbackStops, length: route.track.length,
                                         from: metres, progress: progress) else { return nil }
        return joinTiming.remaining(from: metres) + stops.retained.reduce(0) { $0 + $1.waitSeconds }
    }

    /// Call on the prepared suffix with a stop from the original whole route.
    /// Restart timing at the marker so smoothing and waits match the new trip.
    func joinVisit(for stop: RouteStop, approachSeconds: Double?) -> RouteJoinStops.Visit? {
        guard let stops = RouteJoinStops(stops: route.playbackStops, length: route.track.length, from: 0) else { return nil }
        guard route.stops.contains(where: { $0.id == stop.id }) else { return .skipped }
        return stops.visit(stop.id, approachSeconds: approachSeconds, timing: joinTiming)
    }
}
