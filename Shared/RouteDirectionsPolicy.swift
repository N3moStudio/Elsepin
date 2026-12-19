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
        if reported == mixed { return .mixedCyclingWalking }
        if reported != cycling {
            guard reported.isEmpty || reported == unspecified,
                  movingSteps.contains(cycling),
                  movingSteps.allSatisfy({ $0 == walking || $0 == cycling }) else { return nil }
        }
        return movingSteps.contains(walking) || movingSteps.contains(mixed)
            ? .mixedCyclingWalking : .apple(.cycling)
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
