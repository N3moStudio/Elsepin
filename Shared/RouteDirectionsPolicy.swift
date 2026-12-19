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
