import Foundation

/// Value snapshots only. A route switch cannot be restored by a checkpoint or a backup.
struct RouteSwitchReview: Identifiable {
    struct Source: Equatable {
        var workspace: UUID
        var epoch: Int
        var worker: UUID
        var route: UUID
        var savedID: UUID?
        var pairing: UUID
        var pauseRevision: UInt64
        var paused: Bool
        var waitRevision: Int
        var stop: UUID?
    }

    /// A prepared route's UUID survives some edits. Capture the actual playback
    /// inputs, including the settings that are absent from library files.
    struct Draft: Equatable {
        var trip: SavedTrip
        var savedID: UUID?
        var historyID: UUID?
        var origin: RoutePoint
        var destination: RoutePoint
        var waypoints: [TripWaypoint]
        var choices: [UUID: RouteLegChoice]
        var manualDriveMPH: Double?
        var limits: RoadSpeedProfile?
        var traffic: DriveTraffic?
    }

    enum Action: Equatable {
        case jump
        case travel(Draft, automatically: Bool)
    }

    let id = UUID()
    let source: Source
    let selection: RouteSelectionSnapshot
    let target: Draft
    let action: Action

    enum Issue: String, Error {
        case changed = "The trip or route changed. Review the switch again."
        case unavailable = "Wait for an active trip and a confirmed location before switching."
        case conflict = "Remove the queued route before switching."
        case refresh = "Your position changed. Refresh and review the travel route."
        case invalid = "Check the route and its stops before switching."
        case interrupted = "The switch was interrupted. Check your location before continuing."
    }

    func issue(current: Source?, point: RoutePoint?, queued: Bool, deadline: Date?, now: Date = Date()) -> Issue? {
        guard !queued else { return .conflict }
        guard let current, let point, point.isValid, deadline.map({ now < $0 }) ?? true else { return .unavailable }
        guard source == current else { return .changed }
        guard case .travel(let approach, _) = action else { return nil }
        guard let start = approach.trip.points.first, start.isValid, approach.origin.isValid,
              point.distance(to: start) <= 5, point.distance(to: approach.origin) <= 5 else { return .refresh }
        guard let end = approach.trip.points.last, end.isValid, approach.destination.isValid,
              let linked = target.trip.points.first, linked.isValid, target.origin.isValid,
              end.distance(to: linked) <= 5, end.distance(to: target.origin) <= 5,
              approach.destination.distance(to: linked) <= 5 else { return .invalid }
        return nil
    }
}

/// One confirmation authorizes one replacement write by the current route
/// worker. A Stop invalidates that worker. Inactivity after dispatch cannot
/// retract the write, but it can still revoke movement and the next departure.
struct RouteSwitchAuthorization {
    private enum Phase {
        case idle, reviewing(UUID), queued(UUID, until: TimeInterval), writing(UUID, interrupted: Bool)
    }
    private var phase = Phase.idle
    var pending: Bool {
        switch phase {
        case .queued, .writing: return true
        default: return false
        }
    }

    mutating func review(_ id: UUID) {
        guard !pending else { return }
        phase = .reviewing(id)
    }

    mutating func dismiss(_ id: UUID) {
        if case .reviewing(id) = phase { phase = .idle }
    }

    mutating func confirm(_ id: UUID, now: TimeInterval) -> Bool {
        guard case .reviewing(id) = phase, now.isFinite else { return false }
        phase = .queued(id, until: now + SessionTiming.operationDeadline)
        return true
    }

    mutating func dispatch(_ id: UUID, now: TimeInterval) -> Bool {
        guard case .queued(id, let deadline) = phase else { return false }
        guard now.isFinite, now < deadline else { phase = .idle; return false }
        phase = .writing(id, interrupted: false)
        return true
    }

    mutating func interrupt() {
        if case .writing(let id, _) = phase { phase = .writing(id, interrupted: true) }
        else { phase = .idle }
    }

    enum Result: Equatable { case replace, hold, ignore }
    mutating func acknowledge(_ id: UUID) -> Result {
        guard case .writing(id, let interrupted) = phase else { return .ignore }
        phase = .idle
        return interrupted ? .hold : .replace
    }
}

/// Retain the source Library revision even when Join builds a new unsaved
/// suffix. The visible route's UUID alone cannot detect a saved item update.
struct RouteSelectionSnapshot {
    let context: RouteReviewContext
    let revision: UUID
    let original: SavedTrip?

    func matches(now: RouteReviewContext, revision: UUID?, current: SavedTrip?) -> Bool {
        self.revision == revision && context.destination(now: now, blocked: false) == .preview &&
            original == current
    }
}
