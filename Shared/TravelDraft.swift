import Foundation

/// PlannedRoute supplies the full geometry, directions and provider metadata.
/// Only stop positions and movement intervals can change on an exact path.
protocol TravelPath {
    var track: RouteTrack { get }
    var stops: [RouteStop] { get set }
    var travelSections: [RouteTravelSection] { get set }
}

enum TravelEditError: Error, Equatable {
    case invalidStop, invalidLeg, invalidOrder, invalidPath, endpointMismatch
    case pendingEdit, staleEdit, directionsLimit, exactPathLimit, conflictingContinuation
}

/// The endpoint is the inspected route's first actual sample (the join point
/// on a trimmed route). Neither a map edit nor a directions result may move it.
struct TravelDraft<Path: TravelPath> {
    let targetID: UUID
    let origin: RoutePoint
    let destination: RoutePoint
    let fallback: RouteLegChoice
    private(set) var path: Path
    private(set) var choices: [UUID: RouteLegChoice]
    var waypoints: [TripWaypoint] {
        path.stops.map { TripWaypoint(id: $0.id, name: $0.name,
            point: path.track.point(at: $0.metres), waitSeconds: $0.waitSeconds) }
    }

    init(targetID: UUID, origin: RoutePoint, destination: RoutePoint, path: Path,
         fallback: RouteLegChoice, choices explicit: [UUID: RouteLegChoice] = [:]) throws {
        let length = path.track.length
        guard origin.isValid, destination.isValid,
              origin.distance(to: path.track.point(at: 0)) <= 5,
              destination.distance(to: path.track.point(at: length)) <= 5 else {
            throw TravelEditError.endpointMismatch
        }
        guard path.stops.count <= 20 else { throw TravelEditError.exactPathLimit }
        let ids = path.stops.map(\.id) + [RouteLegChoice.destinationID]
        guard Set(ids).count == ids.count,
              path.stops.allSatisfy({ $0.isValid(length: length) }),
              zip(path.stops, path.stops.dropFirst()).allSatisfy({ $0.metres <= $1.metres }) else {
            throw TravelEditError.invalidStop
        }
        guard fallback.isValid, path.travelSections.isEmpty ||
                RouteTravelSection.valid(path.travelSections, length: length) else {
            throw TravelEditError.invalidLeg
        }
        let incoming = RouteLegEditing.incomingChoices(stops: path.stops, length: length,
                                                       sections: path.travelSections, explicit: [:])
        var choices: [UUID: RouteLegChoice] = [:]
        var start = 0.0
        for (id, end) in zip(ids, path.stops.map(\.metres) + [length]) {
            let actual = incoming[id] ?? fallback
            let requested = explicit[id] ?? actual
            // Consecutive stops at the same place have no moving interval.
            // Keep their incoming settings in case one is moved later.
            guard requested.isValid, start == end || requested == actual else { throw TravelEditError.invalidLeg }
            choices[id] = requested
            start = end
        }
        self.targetID = targetID
        self.origin = origin
        self.destination = destination
        self.path = path
        self.fallback = fallback
        self.choices = choices
    }

    fileprivate mutating func setWait(_ value: Double, for id: UUID, all: Bool) {
        for index in path.stops.indices where all || path.stops[index].id == id {
            path.stops[index].waitSeconds = value
        }
    }

    fileprivate mutating func insert(_ stop: RouteStop) {
        let incoming = RouteTravelSection.incoming(in: path.travelSections, endingAt: stop.metres)
        choices[stop.id] = incoming.map { RouteLegChoice(mode: $0.mode, speedMPH: $0.speedMPH) } ?? fallback
        path.stops.append(stop)
        path.stops.sort { $0.metres < $1.metres }
    }

    fileprivate mutating func changeMovement(_ choice: RouteLegChoice, to id: UUID) throws {
        let length = path.track.length
        guard let range = RouteLegEditing.range(to: id, stops: path.stops, length: length),
              let updated = RouteLegEditing.replacing(path.travelSections, in: range, length: length,
                                                       id: id, choice: choice, fallback: fallback)
        else { throw TravelEditError.invalidLeg }
        choices[id] = choice
        path.travelSections = updated
    }

    /// Rebuild only affected incoming legs. A dragged number may cross several
    /// others. Preserve the order of coincident stops and never renumber IDs.
    fileprivate mutating func reposition(_ stops: [RouteStop]) throws {
        let length = path.track.length
        var edits: [RouteLegEditing.MovementEdit] = []
        var start = 0.0
        let ids = stops.map(\.id) + [RouteLegChoice.destinationID]
        for (id, end) in zip(ids, stops.map(\.metres) + [length]) {
            guard let choice = choices[id] else { throw TravelEditError.invalidLeg }
            let range = start...end
            if RouteLegEditing.range(to: id, stops: path.stops, length: length) != range {
                edits.append(.init(id: id, range: range, choice: choice))
            }
            start = end
        }
        if !edits.isEmpty, !path.travelSections.isEmpty || edits.contains(where: { $0.choice != fallback }) {
            guard let updated = RouteLegEditing.replacing(path.travelSections, edits: edits,
                                                          length: length, fallback: fallback) else {
                throw TravelEditError.invalidLeg
            }
            path.travelSections = updated
        }
        path.stops = stops
        choices = choices.filter { ids.contains($0.key) }
    }
}

/// A proposed path change has no effect until confirmation and a successful
/// directions result for the same ticket. No user location or session rights.
struct TravelDirections: Identifiable {
    let id = UUID()
    let origin: RoutePoint
    let destination: RoutePoint
    let waypoints: [TripWaypoint]
    let choices: [UUID: RouteLegChoice]
    fileprivate let selection: UUID?
}

/// Review advances only the planner's checkpoint. Leaving the map discards
/// everything since that checkpoint, including a successfully routed detour.
struct TravelStopEditor<Path: TravelPath> {
    private(set) var reviewed: TravelDraft<Path>
    private(set) var draft: TravelDraft<Path>
    private(set) var selectedID: UUID?
    private(set) var pendingWait: Double?
    private(set) var proposal: TravelDirections?
    private(set) var routing: TravelDirections?

    init(_ draft: TravelDraft<Path>) { self.draft = draft; reviewed = draft }

    var canApplyToAll: Bool { pendingWait != nil && draft.path.stops.count >= 2 }
    private func requireIdle() throws {
        guard pendingWait == nil, proposal == nil, routing == nil else { throw TravelEditError.pendingEdit }
    }

    mutating func select(_ id: UUID) throws {
        try requireIdle()
        guard draft.path.stops.contains(where: { $0.id == id }) else { throw TravelEditError.invalidStop }
        selectedID = id
    }

    mutating func beginWait() throws {
        try requireIdle()
        guard let stop = draft.path.stops.first(where: { $0.id == selectedID }) else { throw TravelEditError.invalidStop }
        pendingWait = stop.waitSeconds
    }

    mutating func setWaitComponent(_ component: StopDuration.Component, value: Int) throws {
        guard let old = pendingWait else { throw TravelEditError.staleEdit }
        pendingWait = StopDuration.replacing(component, in: old, with: value)
    }

    mutating func cancelWait() { pendingWait = nil }

    mutating func applyWait(toAll: Bool = false) throws {
        guard let id = selectedID, let wait = pendingWait, !toAll || canApplyToAll else {
            throw TravelEditError.staleEdit
        }
        draft.setWait(wait, for: id, all: toAll)
        pendingWait = nil
    }

    /// The map supplies an already-resolved distance, not a point to snap a
    /// second time. This preserves the chosen lap on a crossing.
    @discardableResult
    mutating func add(at metres: Double, name: String = "") throws -> UUID {
        try requireIdle()
        let count = draft.path.stops.count
        guard count < 20 else { throw TravelEditError.exactPathLimit }
        let title = NameLimit.normalized(name)
        guard metres.isFinite, (0...draft.path.track.length).contains(metres),
              title.isEmpty || NameLimit.stop.acceptsNewName(title) else { throw TravelEditError.invalidStop }
        let waypoint = TripWaypoint(name: title.isEmpty ? "Stop \(count + 1)" : title,
                                    point: draft.path.track.point(at: metres))
        draft.insert(RouteStop(id: waypoint.id, name: waypoint.name, metres: metres, waitSeconds: waypoint.waitSeconds))
        selectedID = waypoint.id
        return waypoint.id
    }

    mutating func move(_ id: UUID, to metres: Double) throws {
        try requireIdle()
        var stops = draft.path.stops
        guard let i = stops.firstIndex(where: { $0.id == id }),
              metres.isFinite, (0...draft.path.track.length).contains(metres) else { throw TravelEditError.invalidStop }
        stops[i].metres = metres
        try draft.reposition(stops.sorted { $0.metres < $1.metres })
        selectedID = id
    }

    mutating func remove(_ id: UUID) throws {
        try requireIdle()
        let remaining = draft.path.stops.filter { $0.id != id }
        guard remaining.count < draft.path.stops.count else { throw TravelEditError.invalidStop }
        try draft.reposition(remaining)
        if selectedID == id { selectedID = nil }
    }

    mutating func setLeg(_ choice: RouteLegChoice, to id: UUID, path: RouteLegPathChoice) throws {
        try requireIdle()
        guard choice.isValid, draft.choices[id] != nil else { throw TravelEditError.invalidLeg }
        if path == .keepCurrent {
            try draft.changeMovement(choice, to: id)
        } else {
            var choices = draft.choices
            choices[id] = choice
            try propose(draft.waypoints, choices: choices, selection: selectedID)
        }
    }

    /// Both search results and off-path drops require explicit detour approval.
    /// Insertion uses the reviewed travel order, never a nearest-lap guess.
    mutating func proposeDetour(to point: RoutePoint, name: String, before nextID: UUID = RouteLegChoice.destinationID,
                                replacing id: UUID? = nil) throws {
        try requireIdle()
        guard point.isValid, !NameLimit.normalized(name).isEmpty else { throw TravelEditError.invalidStop }
        var stops = draft.waypoints
        var choices = draft.choices
        if let id {
            guard let i = stops.firstIndex(where: { $0.id == id }) else { throw TravelEditError.invalidStop }
            stops[i].point = point
            stops[i].name = name
            try propose(stops, choices: choices, selection: id)
        } else {
            let ids = stops.map(\.id) + [RouteLegChoice.destinationID]
            guard let i = ids.firstIndex(of: nextID) else { throw TravelEditError.invalidOrder }
            let new = TripWaypoint(name: name, point: point)
            stops.insert(new, at: i)
            choices[new.id] = choices[nextID]
            try propose(stops, choices: choices, selection: new.id)
        }
    }

    mutating func proposeOrder(_ ids: [UUID]) throws {
        try requireIdle()
        guard draft.path.stops.count <= 8 else { throw TravelEditError.directionsLimit }
        guard let stops = RouteStopOrder.applying(ids, to: draft.waypoints) else { throw TravelEditError.invalidOrder }
        try propose(stops, choices: draft.choices, selection: selectedID)
    }

    mutating func proposeRefresh(from origin: RoutePoint) throws {
        try requireIdle()
        guard origin.isValid else { throw TravelEditError.endpointMismatch }
        try propose(draft.waypoints, choices: draft.choices, selection: selectedID, origin: origin)
    }

    private mutating func propose(_ stops: [TripWaypoint], choices: [UUID: RouteLegChoice],
                                  selection: UUID?, origin: RoutePoint? = nil) throws {
        guard stops.count <= 8 else { throw TravelEditError.directionsLimit }
        proposal = TravelDirections(origin: origin ?? draft.origin, destination: draft.destination,
                                    waypoints: stops, choices: choices, selection: selection)
    }

    mutating func confirm(_ id: UUID) throws -> TravelDirections {
        guard let request = proposal, request.id == id else { throw TravelEditError.staleEdit }
        proposal = nil
        routing = request
        return request
    }

    mutating func cancel(_ id: UUID) {
        if proposal?.id == id { proposal = nil }
        if routing?.id == id { routing = nil }
    }

    mutating func finish(_ id: UUID, with path: Path) throws {
        guard let request = routing, request.id == id else { throw TravelEditError.staleEdit }
        defer { routing = nil }
        guard path.stops.count == request.waypoints.count,
              zip(path.stops, request.waypoints).allSatisfy({
                  $0.id == $1.id && $0.name == $1.name && $0.waitSeconds == $1.waitSeconds
              }) else { throw TravelEditError.invalidPath }
        draft = try TravelDraft(targetID: draft.targetID, origin: request.origin, destination: request.destination,
                                path: path, fallback: draft.fallback, choices: request.choices)
        selectedID = request.selection
    }

    mutating func reviewStops() throws {
        try requireIdle()
        reviewed = draft
    }

    mutating func discardMapEdits() {
        pendingWait = nil
        proposal = nil
        routing = nil
        selectedID = nil
        draft = reviewed
    }
}

/// Local to the full-screen map editor. A gesture is owned until every
/// finger lifts, including when a second touch turns a hold into a pinch.
/// Gesture recognizers supply the platform's tap, long-press and pan decisions.
struct TravelMapInput {
    enum Mode { case join, stops }
    enum Action: Equatable {
        case setJoin(RouteJoinPoint)
        case select(UUID)
        case add(Double)
        case move(UUID, Double)
    }
    private enum Touch { case idle, down(UUID?), holding(UUID?), camera }
    private var touch: Touch = .idle
    private(set) var mode: Mode?
    private(set) var candidate: RouteJoinPoint?
    var ownsMap: Bool { mode != nil }

    mutating func enter(_ mode: Mode) {
        self.mode = mode
        touch = .idle
        candidate = nil
    }
    mutating func leave() {
        self = Self()
    }
    mutating func begin(on stop: UUID? = nil) {
        guard ownsMap else { return }
        guard case .idle = touch else { cameraGesture(); return }
        touch = .down(stop)
    }
    mutating func cameraGesture() {
        touch = .camera
        candidate = nil
    }
    mutating func hold() {
        guard case .down(let id) = touch, mode == .join || (mode == .stops && id != nil) else { return }
        touch = .holding(id)
    }

    /// Resolve a single preview marker without changing the travel draft.
    /// A missed/ambiguous refinement invalidates this gesture through lift.
    mutating func refine(_ point: RoutePoint, on matcher: RouteJoinMatcher, tolerance: Double) {
        guard case .holding = touch else { return }
        guard let match = matcher.point(near: point, tolerance: tolerance, refining: candidate) else {
            cameraGesture()
            return
        }
        candidate = match
    }

    mutating func end(tapMetres: Double? = nil) -> Action? {
        defer { candidate = nil; touch = .idle }
        guard let mode else { return nil }
        switch (mode, touch) {
        case (.join, .holding): return candidate.map(Action.setJoin)
        case (.stops, .holding(let id?)):
            guard let candidate else { return nil }
            return .move(id, candidate.metres)
        case (.stops, .down(let id?)): return .select(id)
        case (.stops, .down(nil)):
            guard let metres = tapMetres, metres.isFinite, metres >= 0 else { return nil }
            return .add(metres)
        default: return nil
        }
    }
}
