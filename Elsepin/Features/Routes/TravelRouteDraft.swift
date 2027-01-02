import Foundation

extension PlannedRoute: TravelPath {}

/// Independent of the live planner and session. The inspected target (including
/// an already-trimmed join) stays immutable for the life of this approach.
@MainActor
final class TravelRouteDraft {
    let target: PreparedRoute
    var automatically: Bool
    var editor: TravelStopEditor<PlannedRoute>
    private let smoothMovement: Bool
    private let preferWalkingPaths: Bool
    private let build: RoutePlanner.ItineraryBuilder

    private init(target: PreparedRoute, approach: TravelDraft<PlannedRoute>, automatically: Bool,
                 smoothMovement: Bool, preferWalkingPaths: Bool, build: @escaping RoutePlanner.ItineraryBuilder) {
        self.target = target
        self.automatically = automatically
        self.editor = TravelStopEditor(approach)
        self.smoothMovement = smoothMovement
        self.preferWalkingPaths = preferWalkingPaths
        self.build = build
    }

    static func plan(from point: RoutePoint, to target: PreparedRoute, movement: RouteLegChoice,
                     automatically: Bool, smoothMovement: Bool, preferWalkingPaths: Bool,
                     build: @escaping RoutePlanner.ItineraryBuilder = { start, end, stops, mode, walking, choices, speed in
                         try await RouteBuilder.itinerary(from: start, to: end, via: stops, mode: mode,
                             preferWalkingPaths: walking, legChoices: choices, defaultSpeedMPH: speed)
                     }) async throws -> TravelRouteDraft {
        guard target.nextRoute == nil else { throw TravelEditError.conflictingContinuation }
        guard movement.isValid, target.route.supports(target.mode) else { throw TravelEditError.invalidLeg }
        let end = target.route.track.point(at: 0)
        let choices = [RouteLegChoice.destinationID: movement]
        let path = try await approach(from: point, target: target, stops: [], choices: choices,
                                      fallback: movement, walking: preferWalkingPaths, build: build)
        try Task.checkCancellation()
        guard path.stops.isEmpty else { throw TravelEditError.invalidPath }
        let draft = try TravelDraft(targetID: target.id, origin: point, destination: end, path: path,
                                    fallback: movement, choices: choices)
        return TravelRouteDraft(target: target, approach: draft, automatically: automatically,
                                smoothMovement: smoothMovement, preferWalkingPaths: preferWalkingPaths, build: build)
    }

    private static func approach(from point: RoutePoint, target: PreparedRoute, stops: [TripWaypoint],
                                 choices: [UUID: RouteLegChoice], fallback: RouteLegChoice, walking: Bool,
                                 build: RoutePlanner.ItineraryBuilder) async throws -> PlannedRoute {
        try Task.checkCancellation()
        guard point.isValid else { throw TravelEditError.endpointMismatch }
        let origin = RoutePlace(name: "Current position", coordinate: point.coordinate)
        let end = target.route.track.point(at: 0)
        let destination = RoutePlace(name: target.route.origin.name, coordinate: end.coordinate)
        let results = try await build(origin, destination, stops, fallback.mode, walking, choices, fallback.speedMPH)
        try Task.checkCancellation()
        guard var path = results.first else { throw TravelEditError.invalidPath }
        let finish = path.track.point(at: path.track.length)
        guard point.distance(to: path.track.point(at: 0)) <= 5,
              finish.distance(to: end) <= 5, finish.distance(to: RoutePoint(target.route.origin.coordinate)) <= 5
        else { throw TravelEditError.endpointMismatch }
        path.origin = origin
        path.destination = destination
        path.name = destination.name
        return path
    }

    /// Only the matching confirmation may publish a routed result. Discarding
    /// the map, cancelling the task or a failed leg keeps the old route intact.
    func confirmDirections(_ id: UUID) async throws {
        let request = try editor.confirm(id)
        do {
            let route = try await Self.approach(from: request.origin, target: target,
                stops: request.waypoints, choices: request.choices, fallback: editor.draft.fallback,
                walking: preferWalkingPaths, build: build)
            try Task.checkCancellation()
            try editor.finish(id, with: route)
        } catch {
            editor.cancel(id)
            throw error
        }
    }

    /// Show route consumes the last Review stops snapshot. This never starts
    /// movement. The switch coordinator checks the live location again at commit.
    func preview() throws -> PreparedRoute {
        let draft = editor.reviewed
        guard draft.targetID == target.id, draft.destination == target.route.track.point(at: 0),
              editor.routing == nil, editor.proposal == nil, editor.pendingWait == nil else {
            throw TravelEditError.staleEdit
        }
        var path = draft.path
        path.traffic?.reserve(draft.path.stops)
        let choice = path.travelSections.first.map { RouteLegChoice(mode: $0.mode, speedMPH: $0.speedMPH) }
            ?? draft.fallback
        let next = NextRoutePlan(prepared: target, waitSeconds: 0, automatically: automatically)
        guard next.begins(at: path), path.supports(choice.mode) else { throw TravelEditError.endpointMismatch }
        return PreparedRoute(route: path, mode: choice.mode, speedMPH: choice.speedMPH,
                             smoothMovement: smoothMovement, nextRoute: next, waypoints: draft.waypoints,
                             usesStoredPath: true, sectionChoices: draft.choices)
    }
}
