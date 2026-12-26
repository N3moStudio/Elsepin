import Foundation

/// A missing cycling route may use a labeled walking path. Connection failures
/// and cancellation must propagate, rather than masquerading as missing coverage.
enum RouteDirectionsPolicy {
    struct NoBikePath: Error { }

    /// MKRoute describes the primary mode. Individual steps may require
    /// dismounting. A missing primary mode needs positive cycling evidence.
    static func cyclingSource<Transport: SetAlgebra>(
        reported: Transport, movingSteps: [Transport],
        cycling: Transport, walking: Transport, unspecified: Transport
    ) -> RoutePathSource? {
        let mixed = cycling.union(walking)
        let unknown = reported.isEmpty || reported == unspecified
        guard unknown || reported == cycling || reported == walking || reported == mixed else { return nil }
        var hasCycling = reported == cycling || reported == mixed
        var hasWalk = reported == walking || reported == mixed
        for step in movingSteps {
            // Connectors can omit transport. Never infer cycling from a wildcard,
            // and never describe a drive/transit step as a cycling route.
            if step.isEmpty || step == unspecified { continue }
            guard step == cycling || step == walking || step == mixed else { return nil }
            if step == cycling || step == mixed { hasCycling = true }
            if step == walking || step == mixed { hasWalk = true }
        }
        guard hasCycling else { return nil }
        return hasWalk ? .mixedCyclingWalking : .apple(.cycling)
    }

    /// Prefer a continuous ride to one requiring dismounts. Leave provider
    /// order alone within each group, including on individual itinerary legs.
    static func orderedBikeRoutes<T>(_ routes: [T], source: (T) -> RoutePathSource?) -> [(T, RoutePathSource)] {
        var bike: [(T, RoutePathSource)] = []
        var mixed: [(T, RoutePathSource)] = []
        for route in routes {
            switch source(route) {
            case .apple(.cycling): bike.append((route, .apple(.cycling)))
            case .mixedCyclingWalking: mixed.append((route, .mixedCyclingWalking))
            default: continue
            }
        }
        return bike + mixed
    }

    static let maximumJoinMetres = 25.0

    /// Empty rows mark coincident stops. Keep their indices, but test continuity
    /// between the moving legs on either side. Preserve the provider's order.
    static func connectedLegs<Leg>(_ options: [[Leg]], gap: (Leg, Leg) -> Double) -> [Leg?]? {
        // A locally valid join can lead to a dead end several stops later.
        // Work backwards to retain only alternatives that reach the finish.
        var viable = options
        var next: [Leg] = []
        for i in options.indices.reversed() where !options[i].isEmpty {
            if !next.isEmpty {
                viable[i] = options[i].filter { leg in next.contains { gap(leg, $0) <= maximumJoinMetres } }
                guard !viable[i].isEmpty else { return nil }
            }
            next = viable[i]
        }
        var previous: Leg?
        var result: [Leg?] = []
        for choices in viable {
            guard !choices.isEmpty else { result.append(nil); continue }
            let leg = choices.first { candidate in
                guard let previous else { return true }
                return gap(previous, candidate) <= maximumJoinMetres
            }
            guard let leg else { return nil }
            result.append(leg)
            previous = leg
        }
        return result
    }

    /// Summarize the paths actually returned, independent of the selected speeds.
    /// A walk followed by a bicycle on a walking fallback contains no bike path.
    static func itinerarySource(_ paths: [RoutePathSource]) -> RoutePathSource {
        guard let first = paths.first else { return .mixedModes }
        if paths.allSatisfy({ $0 == first }) { return first }
        if paths.allSatisfy({ $0.pathNetwork == .walking }) {
            return .walkingForCycling(fallback: paths.contains(.walkingForCycling(fallback: true)))
        }
        if paths.allSatisfy({ $0.pathNetwork == .walking || $0.pathNetwork == .cycling ||
                             $0 == .mixedCyclingWalking }) {
            return .mixedCyclingWalking
        }
        return .mixedModes
    }

    /// A speed edit changes playback, never the street network used for nearby stops.
    /// The point at a mode change belongs to the outgoing leg.
    static func detourNetwork(at metres: Double, source: RoutePathSource,
                              spans: [RoutePathSpan], legacyNetwork: RouteNetwork?) -> RouteNetwork? {
        guard source.isAutomatic, metres.isFinite, metres >= 0 else { return nil }
        let path: RoutePathSource
        if spans.isEmpty {
            if source == .mixedModes {
                // Older plans have no evidence to distinguish a ride from a walking fallback.
                return legacyNetwork == .cycling ? nil : legacyNetwork
            }
            path = source
        } else if let span = spans.last(where: { $0.startMetres <= metres && metres <= $0.endMetres }) {
            path = span.source
        } else {
            return nil
        }
        if path == .mixedCyclingWalking { return .cycling }
        return path.pathNetwork
    }

    static func calculate<Result>(
        mode: TravelMode, preferWalkingPaths: Bool,
        isMissingPath: (Error) -> Bool,
        request: (RouteNetwork, RoutePathSource) async throws -> Result
    ) async throws -> Result {
        try Task.checkCancellation()
        guard mode.routeNetwork == .cycling else {
            return try await request(mode.routeNetwork, .apple(mode.routeNetwork))
        }
        if preferWalkingPaths {
            return try await request(.walking, .walkingForCycling(fallback: false))
        }
        do { return try await request(.cycling, .apple(.cycling)) }
        catch {
            try Task.checkCancellation()
            guard isMissingPath(error) else { throw error }
        }
        try Task.checkCancellation()
        do { return try await request(.walking, .walkingForCycling(fallback: true)) }
        catch {
            try Task.checkCancellation()
            guard isMissingPath(error) else { throw error }
            throw NoBikePath()
        }
    }
}
