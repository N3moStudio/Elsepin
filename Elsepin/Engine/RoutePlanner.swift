import Combine
import MapKit

/// One alternate geometry belongs to this draft. Movement edits apply to the
/// same destination leg on either path, using each path's own stop distances.
struct DraftPathAlternative {
    let routes: [PlannedRoute]
    let selectedID: UUID
    let waypoints: [TripWaypoint]
    let usesStoredPath: Bool
    let legID: UUID?
    let isPrevious: Bool
    let fallback: RouteLegChoice
    var movementEdits: [UUID: RouteLegChoice]

    func actionTitle(for leg: UUID) -> String? {
        guard let selected = routes.first(where: { $0.id == selectedID }) else { return nil }
        let family = selected.pathFamily(to: leg)
        return isPrevious ? "Restore previous \(family)" : "Use recalculated \(family)"
    }
}

struct DraftDirections {
    var preferred: TravelMode?
    var editedLegs: Set<UUID> = []
}

struct PreparedRoute: Identifiable {
    var directions = DraftDirections()
    let route: PlannedRoute
    let mode: TravelMode
    let speedMPH: Double
    let smoothMovement: Bool
    var arrival: ArrivalChoice = .stay
    var editingTripID: UUID? = nil
    var continuationNote: String? = nil
    var historyID: UUID? = nil
    var nextRoute: NextRoutePlan? = nil
    let waypoints: [TripWaypoint]
    let usesStoredPath: Bool
    let sectionChoices: [UUID: RouteLegChoice]
    var pathAlternative: DraftPathAlternative? = nil
    var id: UUID { route.id }

    static func storedPath(_ route: PlannedRoute, mode: TravelMode, speedMPH: Double,
                           smoothMovement: Bool, arrival: ArrivalChoice, editingTripID: UUID?) -> Self {
        let choices = Dictionary(uniqueKeysWithValues: route.travelSections.map {
            ($0.id, RouteLegChoice(mode: $0.mode, speedMPH: $0.speedMPH))
        })
        return Self(route: route, mode: mode, speedMPH: speedMPH, smoothMovement: smoothMovement,
                    arrival: arrival, editingTripID: editingTripID, historyID: editingTripID ?? route.id,
                    waypoints: route.pathWaypoints, usesStoredPath: true,
                    sectionChoices: RouteLegEditing.incomingChoices(stops: route.stops, length: route.track.length,
                        sections: route.travelSections, explicit: choices))
    }
}

extension PlannedRoute {
    fileprivate var pathWaypoints: [TripWaypoint] {
        stops.map { TripWaypoint(id: $0.id, name: $0.name, point: track.point(at: $0.metres), waitSeconds: $0.waitSeconds) }
    }

    /// A whole trip starts with the first leg. A live driving override is
    /// temporary, even on routes with no explicit movement sections.
    @MainActor func plannedStart(in session: SpoofSession) -> RouteLegChoice {
        if let first = travelSections.first { return RouteLegChoice(mode: first.mode, speedMPH: first.speedMPH) }
        let mode = session.travelMode
        return RouteLegChoice(mode: mode, speedMPH: session.plannedSpeedMPH(for: mode))
    }

    @MainActor func draftForEditing(in session: SpoofSession) -> PreparedRoute {
        let start = plannedStart(in: session)
        var draft = self
        draft.storedMode = start.mode
        // Only a mapped override has a planner switch to restore the plan.
        if draft.roadLimits?.zones.isEmpty != false { draft.manualDriveMPH = nil }
        return .storedPath(draft, mode: start.mode, speedMPH: start.speedMPH,
                           smoothMovement: session.currentSmoothMovement, arrival: session.arrivalChoice,
                           editingTripID: session.activeSavedTripID)
    }
}

@MainActor
final class RoutePlanner: ObservableObject {
    typealias ItineraryBuilder = @MainActor (RoutePlace, RoutePlace, [TripWaypoint], TravelMode, Bool, [UUID: RouteLegChoice], Double) async throws -> [PlannedRoute]
    private let buildItinerary: ItineraryBuilder

    init(buildItinerary: @escaping ItineraryBuilder = { start, end, stops, mode, walking, choices, speed in
        try await RouteBuilder.itinerary(from: start, to: end, via: stops, mode: mode,
            preferWalkingPaths: walking, legChoices: choices, defaultSpeedMPH: speed)
    }) {
        self.buildItinerary = buildItinerary
    }

    @Published private(set) var preparedRoute: PreparedRoute?
    private var previewSelection: UUID?
    @Published var editingTripID: UUID?
    @Published var savesToLibraryOnCompletion = false
    @Published var draftNextRoute: NextRoutePlan?
    private var draftContinuationNote: String?
    @Published var draftArrival: ArrivalChoice = .stay
    @Published private(set) var continuationLoading = false
    @Published private(set) var continuationError: String?
    @Published var draftMode: TravelMode = .walk
    @Published var draftSpeedMPH = 3.0
    @Published var draftSmoothMovement = false
    private var draftSettingsInitialized = false
    private var directions = DraftDirections()
    private var draftHistoryID = UUID()
    private var draftName: String?
    @Published private(set) var origin: RoutePlace?
    @Published private(set) var destination: RoutePlace?
    @Published private(set) var alternatives: [PlannedRoute] = []
    @Published private(set) var selectedID: UUID?
    @Published private(set) var isLoading = false
    @Published var error: String?
    @Published var cyclingUnavailable = false
    @Published private(set) var canRestorePreviousRoute = false
    @Published private(set) var pathAlternative: DraftPathAlternative?
    @Published var isPresented = false
    @Published var isDrawing = false
    @Published private(set) var waypoints: [TripWaypoint] = []
    @Published private(set) var usesStoredPath = false
    @Published private(set) var sectionChoices: [UUID: RouteLegChoice] = [:]
    @Published var preferWalkingPaths = AppDataWorkspace.defaults.bool(forKey: "locus.preferWalkingPaths") {
        didSet { AppDataWorkspace.defaults.set(preferWalkingPaths, forKey: "locus.preferWalkingPaths") }
    }
    private(set) var generation = UUID()
    private var task: Task<Void, Never>?
    private var previousDraft: DraftSnapshot?
    private var pendingPathEdit: PathEdit?

    private struct PathEdit {
        let legID: UUID?
        let choices: [UUID: RouteLegChoice]
    }

    /// A failed directions request must not destroy a saved/drawn path or its
    /// editing identity. Capture before mutating the requested endpoints/legs.
    private struct DraftSnapshot {
        let directions: DraftDirections
        let origin: RoutePlace?
        let destination: RoutePlace?
        let alternatives: [PlannedRoute]
        let selectedID: UUID?
        let waypoints: [TripWaypoint]
        let sectionChoices: [UUID: RouteLegChoice]
        let usesStoredPath: Bool
        let mode: TravelMode
        let speed: Double
        let smooth: Bool
        let arrival: ArrivalChoice
        let nextRoute: NextRoutePlan?
        let editingID: UUID?
        let historyID: UUID
        let name: String?
        let continuationNote: String?
        let savesToLibrary: Bool
        let pathAlternative: DraftPathAlternative?

        func alternate(for edit: PathEdit, isPrevious: Bool) -> DraftPathAlternative? {
            guard let selectedID else { return nil }
            return DraftPathAlternative(routes: alternatives, selectedID: selectedID,
                waypoints: waypoints, usesStoredPath: usesStoredPath, legID: edit.legID, isPrevious: isPrevious,
                fallback: RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(speed)), movementEdits: edit.choices)
        }
    }

    private func draftSnapshot() -> DraftSnapshot? {
        guard selectedRoute != nil else { return previousDraft }
        return DraftSnapshot(directions: directions, origin: origin, destination: destination, alternatives: alternatives, selectedID: selectedID,
            waypoints: waypoints, sectionChoices: sectionChoices, usesStoredPath: usesStoredPath,
            mode: draftMode, speed: draftSpeedMPH, smooth: draftSmoothMovement, arrival: draftArrival,
            nextRoute: draftNextRoute, editingID: editingTripID, historyID: draftHistoryID,
            name: draftName, continuationNote: draftContinuationNote, savesToLibrary: savesToLibraryOnCompletion,
            pathAlternative: pathAlternative)
    }

    private func clearDirectionsRecovery() {
        previousDraft = nil
        pendingPathEdit = nil
        canRestorePreviousRoute = false
    }

    func restorePreviousRoute() {
        guard canRestorePreviousRoute, let previous = previousDraft else { return }
        cancel()
        origin = previous.origin; destination = previous.destination
        alternatives = previous.alternatives; selectedID = previous.selectedID
        waypoints = previous.waypoints; sectionChoices = previous.sectionChoices
        usesStoredPath = previous.usesStoredPath
        draftMode = previous.mode; draftSpeedMPH = previous.speed; draftSmoothMovement = previous.smooth
        draftArrival = previous.arrival; draftNextRoute = previous.nextRoute
        editingTripID = previous.editingID; draftHistoryID = previous.historyID
        draftName = previous.name; draftContinuationNote = previous.continuationNote
        savesToLibraryOnCompletion = previous.savesToLibrary
        directions = previous.directions
        pathAlternative = previous.pathAlternative
        draftSettingsInitialized = true
        error = nil; cyclingUnavailable = false
        clearDirectionsRecovery()
    }

    func switchDraftPath(movement choice: RouteLegChoice? = nil, for legID: UUID? = nil) {
        guard !isLoading, var other = pathAlternative, let current = selectedRoute,
              legID == nil || other.legID == nil || other.legID == legID,
              other.waypoints.map(\.id) == current.stops.map(\.id),
              let snapshot = draftSnapshot(),
              var reverse = snapshot.alternate(for: PathEdit(legID: other.legID, choices: [:]),
                  isPrevious: !other.isPrevious) else { return }
        let targets = current.stops.map(\.id) + [RouteLegChoice.destinationID]
        if let choice, let legID {
            guard choice.isValid, targets.contains(legID) else { return }
            other.movementEdits[legID] = choice
            reverse.movementEdits[legID] = choice
        }
        var restored = other.routes
        for index in restored.indices {
            var route = restored[index]
            route.roadLimits?.clearStretchSpeeds()
            guard route.stops.map(\.id) == current.stops.map(\.id) else { return }
            // Retain names and wait edits while restoring the original metres,
            // waypoints, instructions, geometry and provider provenance.
            route.name = RouteNameDraft.display(destination: current.destination.name, explicit: draftName)
            route.hasExplicitName = draftName != nil
            route.origin = RoutePlace(name: current.origin.name, coordinate: route.origin.coordinate)
            route.destination = RoutePlace(name: current.destination.name, coordinate: route.destination.coordinate)
            for stopIndex in route.stops.indices {
                let stop = current.stops[stopIndex]
                route.stops[stopIndex].name = stop.name
                route.stops[stopIndex].waitSeconds = stop.waitSeconds
            }
            guard applyMovement(other.movementEdits, in: &route, fallback: other.fallback) else {
                error = "This path cannot fit your current movement sections."
                return
            }
            restored[index] = route
        }
        guard let selected = restored.first(where: { $0.id == other.selectedID }) else { return }
        alternatives = restored
        selectedID = selected.id
        origin = selected.origin
        destination = selected.destination
        waypoints = zip(other.waypoints, current.stops).map { old, stop in
            var updated = old
            updated.name = stop.name
            updated.waitSeconds = stop.waitSeconds
            return updated
        }
        usesStoredPath = other.usesStoredPath
        if let choice, let legID { sectionChoices[legID] = choice }
        pathAlternative = reverse
        error = nil
    }

    private func applyMovement(_ choices: [UUID: RouteLegChoice], in route: inout PlannedRoute,
                               fallback: RouteLegChoice) -> Bool {
        guard !choices.isEmpty else { return true }
        var edits: [RouteLegEditing.MovementEdit] = []
        for id in route.stops.map(\.id) + [RouteLegChoice.destinationID] {
            guard let choice = choices[id] else { continue }
            guard let range = RouteLegEditing.range(to: id, stops: route.stops, length: route.track.length) else { return false }
            edits.append(.init(id: id, range: range, choice: choice))
        }
        guard edits.count == choices.count,
              let sections = RouteLegEditing.replacing(route.travelSections, edits: edits,
                  length: route.track.length, fallback: fallback) else { return false }
        route.travelSections = sections
        return true
    }

    var selectedRoute: PlannedRoute? { alternatives.first { $0.id == selectedID } }

    var hasDrivingLeg: Bool {
        guard let route = selectedRoute else { return false }
        return RouteTravelSection.hasDrivingLeg(route.travelSections, fallback: draftMode)
    }

    /// Road limits edits the actual driving target. Updating the original
    /// draft speed alone is ineffective after an explicit leg edit.
    func setDriveTarget(_ mph: Double, routeID: UUID) {
        guard !isLoading, mph.isFinite, hasDrivingLeg, let route = selectedRoute,
              route.id == routeID else { return }
        if route.manualDriveMPH != nil {
            setManualDriveMPH(mph, routeID: routeID)
            return
        }
        let target = TravelMode.drive.clampedSpeedMPH(mph)
        let drives = route.travelSections.filter { $0.mode == .drive }
        guard Set(drives.map(\.speedMPH)).count <= 1 else { return }
        if draftMode == .drive { draftSpeedMPH = target }
        guard !drives.isEmpty else { return }
        for id in Array(sectionChoices.keys) where sectionChoices[id]?.mode == .drive {
            sectionChoices[id]?.speedMPH = target
        }
        for index in alternatives.indices {
            var sections = alternatives[index].travelSections
            for slot in sections.indices where sections[slot].mode == .drive {
                sections[slot].speedMPH = target
            }
            alternatives[index].travelSections = sections
        }
    }

    func setRoadLimits(_ profile: RoadSpeedProfile?, routeID: UUID, check: PlannedRoute.MapCheck = .matched) {
        guard !isLoading, selectedID == routeID, hasDrivingLeg,
              let index = alternatives.firstIndex(where: { $0.id == routeID }) else { return }
        alternatives[index].mapCheck = check
        alternatives[index].roadLimits = profile
        if let traffic = alternatives[index].traffic {
            setTraffic(traffic.pace.level, routeID: routeID, seed: traffic.pace.seed)
        }
    }

    func setStretchMPH(_ mph: Double?, for stretch: RoadSpeedProfile.Span, routeID: UUID, profileID: UUID?) {
        guard !isLoading, selectedID == routeID, hasDrivingLeg,
              let index = alternatives.firstIndex(where: { $0.id == routeID }),
              alternatives[index].manualDriveMPH == nil,
              alternatives[index].roadLimits?.id == profileID else { return }
        let profile = alternatives[index].roadLimits ?? .unmapped
        guard let updated = profile.settingPartMPH(mph, for: stretch, length: alternatives[index].track.length),
              updated.id != profile.id else { return }
        alternatives[index].roadLimits = updated.zones.isEmpty && !updated.hasCustomSpeeds ? nil : updated
    }

    func setTraffic(_ level: DriveTraffic.Level?, routeID: UUID, seed: UInt32? = nil) {
        guard !isLoading, selectedID == routeID,
              let index = alternatives.firstIndex(where: { $0.id == routeID }) else { return }
        let route = alternatives[index]
        guard DriveTraffic.supports(mode: draftMode, sections: route.travelSections) else {
            alternatives[index].traffic = nil
            return
        }
        let traffic = level.map { level in
            DriveTraffic(level: level, seed: seed ?? route.traffic?.pace.seed ?? .random(in: .min ... .max),
                         track: route.track, source: route.source, instructions: route.instructions,
                         planned: route.stops, sections: route.travelSections, limits: route.roadLimits,
                         fallback: draftMode, speedMPH: draftSpeedMPH)
        }
        alternatives[index].traffic = traffic
    }

    func setManualDriveMPH(_ mph: Double?, routeID: UUID) {
        guard !isLoading, selectedID == routeID, hasDrivingLeg,
              let index = alternatives.firstIndex(where: { $0.id == routeID }),
              alternatives[index].roadLimits?.zones.isEmpty == false else { return }
        alternatives[index].manualDriveMPH = mph
    }

    func initializeNewRouteIfNeeded(session: SpoofSession, smooth: Bool) {
        guard !draftSettingsInitialized else { return }
        let defaults = session.preferences.newRouteDefaults.resolve(last: session.travelMode)
        initializeDraftIfNeeded(mode: defaults.movement, speedMPH: session.usualSpeedMPH(for: defaults.movement),
                                smoothMovement: smooth)
        if defaults.directions.routeNetwork != defaults.movement.routeNetwork {
            directions.preferred = defaults.directions
        }
    }

    func initializeDraftIfNeeded(mode: TravelMode, speedMPH: Double, smoothMovement: Bool) {
        guard !draftSettingsInitialized else { return }
        draftMode = mode
        draftSpeedMPH = mode.clampedSpeedMPH(speedMPH)
        draftSmoothMovement = smoothMovement
        draftSettingsInitialized = true
    }
    @discardableResult
    func prepareSelectedRoute(mode: TravelMode, speedMPH: Double, smoothMovement: Bool) -> Bool {
        guard !isLoading, var route = selectedRoute, route.supports(mode) else { return false }
        guard route.name.count <= 120 else {
            error = "This route name exceeds the storage limit. Choose a shorter name before continuing."
            return false
        }
        if !DriveTraffic.supports(mode: mode, sections: route.travelSections) { route.traffic = nil }
        if let next = draftNextRoute, !next.begins(at: route) {
            error = "The destination changed. Edit or remove the next route before continuing."
            return false
        }
        preparedRoute = PreparedRoute(directions: directions, route: route, mode: mode, speedMPH: mode.clampedSpeedMPH(speedMPH), smoothMovement: smoothMovement,
            arrival: draftArrival, editingTripID: editingTripID, continuationNote: draftContinuationNote, historyID: draftHistoryID, nextRoute: draftNextRoute,
            waypoints: waypoints, usesStoredPath: usesStoredPath, sectionChoices: sectionChoices, pathAlternative: pathAlternative)
        return true
    }
    func discardPreparedRoute() { preparedRoute = nil }
    func discardPreparedRoute(ifMatching id: UUID) {
        guard preparedRoute?.id == id else { return }
        preparedRoute = nil
    }
    func rememberSavedTrip(_ id: UUID, routeID: UUID) {
        guard preparedRoute?.id == routeID else { return }
        preparedRoute?.editingTripID = id
        editingTripID = id
    }
    func setArrivalChoice(_ choice: ArrivalChoice, session: SpoofSession) {
        guard session.arrivalChoice != choice else { return }
        // A late response for Return must never replace a newly selected Repeat or Stay.
        if continuationLoading { cancel() }
        continuationError = nil
        session.arrivalChoice = choice
    }

    func previewContinuation(choice: ArrivalChoice, session: SpoofSession) {
        guard choice != .stay, choice == session.arrivalChoice, !continuationLoading, session.journey?.state == .arrived,
              let original = session.activeRoute, let coordinate = session.simulated else { return }
        cancel()
        continuationLoading = true
        error = nil
        let token = generation
        let mode = session.travelMode
        let speed = session.speedMPH(for: mode)
        let smooth = session.currentSmoothMovement
        let preferWalking = preferWalkingPaths
        task = Task { [weak self, weak session] in
            do {
                let (route, note) = try await RouteContinuation.make(original: original, from: coordinate,
                    choice: choice, mode: mode, speed: speed, preferWalking: preferWalking)
                guard let self, let session, !Task.isCancelled, generation == token,
                      session.activeRoute?.id == original.id, session.journey?.state == .arrived,
                      session.arrivalChoice == choice else {
                    if let self, self.generation == token { self.continuationLoading = false; self.task = nil }
                    return
                }
                session.stopRoute()
                guard session.journey == nil else { self.continuationLoading = false; self.task = nil; return }
                preparedRoute = PreparedRoute(route: route, mode: mode, speedMPH: speed, smoothMovement: smooth,
                    continuationNote: note, waypoints: [], usesStoredPath: true, sectionChoices: [:])
                continuationLoading = false
                task = nil
                isPresented = false
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.continuationLoading = false
                self.task = nil
                guard let session, session.activeRoute?.id == original.id,
                      session.journey?.state == .arrived, session.arrivalChoice == choice else { return }
                self.continuationError = error.localizedDescription
            }
        }
    }
    func editPreparedRoute() {
        guard let preparedRoute else { return }
        edit(preparedRoute)
    }

    func edit(_ preparedRoute: PreparedRoute) {
        cancel()
        clearDirectionsRecovery()
        savesToLibraryOnCompletion = false
        cyclingUnavailable = false
        let route = preparedRoute.route
        origin = route.origin
        destination = route.destination
        alternatives = [route]
        selectedID = route.id
        waypoints = preparedRoute.waypoints
        sectionChoices = preparedRoute.sectionChoices
        usesStoredPath = preparedRoute.usesStoredPath
        directions = preparedRoute.directions
        pathAlternative = preparedRoute.pathAlternative
        editingTripID = preparedRoute.editingTripID
        draftHistoryID = preparedRoute.historyID ?? route.id
        draftName = route.hasExplicitName || preparedRoute.editingTripID != nil ? route.name : nil
        draftContinuationNote = preparedRoute.continuationNote
        draftArrival = preparedRoute.arrival
        draftNextRoute = preparedRoute.nextRoute
        draftMode = preparedRoute.mode
        draftSpeedMPH = preparedRoute.speedMPH
        draftSmoothMovement = preparedRoute.smoothMovement
        draftSettingsInitialized = true
        error = nil
        isPresented = true
    }

    /// Replace only the working draft on confirmation. Imported via points
    /// have no scheduled dwell. Build all legs once using the normal planner.
    func importDirections(_ places: [RoutePlace], movement: MapsImportMovement) {
        guard (2...10).contains(places.count), let start = places.first, let end = places.last,
              places.allSatisfy({ RoutePoint($0.coordinate).isValid }) else { return }
        // RoutePlace already applies the stored name limit. Keep the name
        // the user reviewed, including longer names returned by Maps.
        let stops = places.dropFirst().dropLast().map {
            TripWaypoint(name: $0.name, point: RoutePoint($0.coordinate), waitSeconds: 0)
        }
        guard let choices = movement.sections(for: stops.map(\.id)) else { return }
        let first = movement.choice(to: 1)
        let previous = draftSnapshot()
        let smooth = draftSettingsInitialized ? draftSmoothMovement : movement.smoothMovement
        let saveFromLibrary = savesToLibraryOnCompletion
        discardDraft()
        savesToLibraryOnCompletion = saveFromLibrary
        initializeDraftIfNeeded(mode: first.mode, speedMPH: first.speedMPH, smoothMovement: smooth)
        origin = start
        destination = end
        waypoints = stops
        sectionChoices = choices
        rebuild(mode: first.mode, preserving: previous)
    }

    func plan(to place: RoutePlace, defaultOrigin: RoutePlace?, mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let previous = draftSnapshot()
        destination = place
        origin = defaultOrigin ?? origin
        isPresented = true
        rebuild(mode: mode, preserving: previous)
    }

    /// A Simple preview belongs to one selection and one session command.
    /// The same coordinate may be selected again while directions are pending.
    func previewPlan(to place: RoutePlace, session: SpoofSession) {
        discardDraft()
        initializeNewRouteIfNeeded(session: session, smooth: session.smoothMovement)
        let mode = draftMode
        destination = place
        origin = session.defaultRouteOrigin
        guard origin != nil else {
            error = "Choose a starting point to preview this route."
            isPresented = true
            return
        }
        let selection = session.pinSelectionID
        let command = session.commandGeneration
        rebuild(mode: mode, preserving: nil) { [weak session] in
            guard let session else { return false }
            return session.pinIsPreview && session.pinSelectionID == selection
                && session.commandGeneration == command
        }
        previewSelection = selection
    }

    func cancelPendingPreview(unlessMatching selection: UUID? = nil) {
        guard let previewSelection, previewSelection != selection else { return }
        discardDraft()
    }

    func setOrigin(_ place: RoutePlace, mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let previous = draftSnapshot()
        origin = place
        rebuild(mode: mode, preserving: previous)
    }
    func setDestination(_ place: RoutePlace, defaultOrigin: RoutePlace?, mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let previous = draftSnapshot()
        destination = place
        if origin == nil { origin = defaultOrigin }
        rebuild(mode: mode, preserving: previous)
    }
    func swap(mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let previousDraft = draftSnapshot()
        syncPathStops()
        let reversed = RouteLegEditing.reversed(waypoints: waypoints, choices: sectionChoices, editedLegs: directions.editedLegs)
        usesStoredPath = false
        waypoints = reversed.waypoints
        sectionChoices = reversed.choices
        directions.editedLegs = reversed.editedLegs
        let previous = origin
        origin = destination
        destination = previous
        rebuild(mode: mode, preserving: previousDraft)
    }
    func choose(_ route: PlannedRoute) {
        if selectedID != route.id, let index = alternatives.firstIndex(where: { $0.id == selectedID }) {
            alternatives[index].roadLimits?.clearStretchSpeeds()
        }
        selectedID = route.id
    }

    /// Dismissing an unaccepted draft clears only that draft. A route explicitly
    /// staged with Show route stays on the map until Start or Discard.
    func discardDraft() {
        directions = DraftDirections()
        pathAlternative = nil
        draftNextRoute = nil
        savesToLibraryOnCompletion = false
        cancel()
        clearDirectionsRecovery()
        origin = nil
        destination = nil
        alternatives = []
        selectedID = nil
        error = nil
        cyclingUnavailable = false
        waypoints = []
        sectionChoices = [:]
        usesStoredPath = false
        draftSettingsInitialized = false
        draftArrival = .stay
        editingTripID = nil
        draftContinuationNote = nil
        draftHistoryID = UUID()
        draftName = nil
    }
    func cancel() {
        previewSelection = nil
        generation = UUID()
        task?.cancel()
        task = nil
        isLoading = false
        continuationLoading = false
        continuationError = nil
    }
    func rebuild(mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let edit = selectedRoute == nil ? pendingPathEdit : PathEdit(legID: nil, choices: [:])
        rebuild(mode: mode, preserving: draftSnapshot(), pathEdit: edit)
    }

    /// Reuse the itinerary, not the old road geometry. This is an explicit
    /// draft edit; it must not change the Library copy or an active session.
    func recalculateAllLegs(using choice: RouteLegChoice) {
        guard !isLoading, origin != nil, destination != nil, choice.isValid, checkDirectionsLimit() else { return }
        let previous = draftSnapshot()
        if usesStoredPath { waypoints = editableWaypoints }
        directions = DraftDirections()
        draftMode = choice.mode
        draftSpeedMPH = choice.speedMPH
        draftSettingsInitialized = true
        sectionChoices = Dictionary(uniqueKeysWithValues:
            (waypoints.map(\.id) + [RouteLegChoice.destinationID]).map { ($0, choice) })
        rebuild(mode: choice.mode, preserving: previous, pathEdit: PathEdit(legID: nil, choices: sectionChoices))
    }

    private func rebuild(mode: TravelMode, preserving previous: DraftSnapshot?, pathEdit: PathEdit? = nil,
                         previewIsCurrent: (@MainActor () -> Bool)? = nil) {
        cancel()
        previousDraft = previous
        pendingPathEdit = pathEdit
        pathAlternative = nil
        canRestorePreviousRoute = false
        syncPathStops()
        usesStoredPath = false
        error = nil
        cyclingUnavailable = false
        alternatives = []
        selectedID = nil
        guard let origin, let destination else { return }
        let token = generation
        let stops = waypoints
        let preferWalking = preferWalkingPaths
        // Ask MapKit for geometry first. Restore movement only on legs that
        // deliberately use a different pace. Keep all single-leg alternatives.
        let requestedMode = directions.preferred ?? mode
        var requestedChoices = sectionChoices
        var movement: [UUID: RouteLegChoice] = [:]
        let fallback = RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(draftSpeedMPH))
        if let preferred = directions.preferred {
            for id in stops.map(\.id) + [RouteLegChoice.destinationID] where !directions.editedLegs.contains(id) {
                let choice = sectionChoices[id] ?? fallback
                movement[id] = choice
                if !sectionChoices.isEmpty {
                    requestedChoices[id] = RouteLegChoice(mode: preferred, speedMPH: preferred.defaultSpeedMPH)
                }
            }
        }
        let defaultSpeed = mode.clampedSpeedMPH(draftSpeedMPH)
        let buildItinerary = self.buildItinerary
        isLoading = true
        let started = ProcessInfo.processInfo.systemUptime
        DeveloperLogStore.shared.record("route_plan_started", ["attempt": token.uuidString,
            "mode": mode.rawValue, "stops": String(stops.count), "walking_selected": String(preferWalking),
            "origin_latitude": String(origin.coordinate.latitude), "origin_longitude": String(origin.coordinate.longitude),
            "destination_latitude": String(destination.coordinate.latitude), "destination_longitude": String(destination.coordinate.longitude)])
        task = Task { [weak self] in
            do {
                var routes = try await buildItinerary(origin, destination, stops, requestedMode, preferWalking,
                                                      requestedChoices, requestedMode.clampedSpeedMPH(defaultSpeed))
                guard let first = routes.first else {
                    throw NSError(domain: "Elsepin", code: 5, userInfo: [
                        NSLocalizedDescriptionKey: "No directions were found for these places."
                    ])
                }
                DeveloperLogStore.shared.record("route_plan_finished", ["attempt": token.uuidString,
                    "routes": String(routes.count), "duration_ms": String(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))])
                guard let self, !Task.isCancelled, self.generation == token else { return }
                guard previewIsCurrent?() != false else { self.discardDraft(); return }
                for index in routes.indices where !movement.isEmpty {
                    guard self.applyMovement(movement, in: &routes[index], fallback: fallback) else {
                        throw NSError(domain: "Elsepin", code: 6, userInfo: [
                            NSLocalizedDescriptionKey: "Couldn’t apply the selected movement speed. Review the route settings."
                        ])
                    }
                }
                self.previewSelection = nil
                self.alternatives = routes.map { route in
                    var named = route
                    named.name = RouteNameDraft.display(destination: route.destination.name, explicit: self.draftName)
                    named.hasExplicitName = self.draftName != nil
                    return named
                }
                self.selectedID = first.id
                if let pathEdit {
                    self.pathAlternative = previous?.alternate(for: pathEdit, isPrevious: true)
                }
                self.isLoading = false
                self.task = nil
                self.clearDirectionsRecovery()
                if previewIsCurrent != nil {
                    if !self.prepareSelectedRoute(mode: self.draftMode, speedMPH: self.draftSpeedMPH,
                                                  smoothMovement: self.draftSmoothMovement) {
                        // Keep a recovery path when the chosen mode cannot use
                        // this route; never leave Simple with silent nothing.
                        self.error = "This route needs a different travel mode. Review it in the planner."
                        self.isPresented = true
                    }
                }
            } catch {
                DeveloperLogStore.shared.record("route_plan_failed", ["attempt": token.uuidString,
                    "domain": (error as NSError).domain, "code": String((error as NSError).code),
                    "cancelled": String(Task.isCancelled), "duration_ms": String(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))])
                guard let self, !Task.isCancelled, self.generation == token else { return }
                guard previewIsCurrent?() != false else { self.discardDraft(); return }
                self.previewSelection = nil
                self.error = error.localizedDescription
                self.cyclingUnavailable = error is RouteBuilder.CyclingUnavailable
                self.canRestorePreviousRoute = self.previousDraft != nil
                self.isLoading = false
                self.task = nil
                if previewIsCurrent != nil {
                    // The Simple map hid the planner for this build. Reopen it so
                    // the failure message and its recovery choices stay reachable.
                    self.isPresented = true
                }
            }
        }
    }
    func useGPX(_ selection: GPXSelection) {
        useCustom(selection.points.map(\.coordinate), source: .gpx, name: selection.name,
                  nameWasGenerated: selection.nameWasGenerated)
    }

    func useCustom(_ coordinates: [CLLocationCoordinate2D], source: RoutePathSource,
                   name: String? = nil, nameWasGenerated: Bool = false) {
        draftNextRoute = nil
        guard var route = RouteBuilder.customRoute(coordinates, source: source) else {
            error = "Choose at least two different, valid points for the path."
            return
        }
        cancel()
        pathAlternative = nil
        clearDirectionsRecovery()
        cyclingUnavailable = false
        waypoints = []
        editingTripID = nil
        draftHistoryID = route.id
        draftName = nil
        sectionChoices = [:]
        usesStoredPath = true
        origin = route.origin
        destination = route.destination
        // A generated track number is a picker label, not an explicit title.
        route.name = route.destination.name
        if let name, !nameWasGenerated {
            let imported = NameLimit.normalized(name)
            if !imported.isEmpty {
                draftName = imported
                route.name = imported
                route.hasExplicitName = true
            }
        }
        alternatives = [route]
        selectedID = route.id
        error = nil
        isPresented = true
    }

    func useSaved(_ trip: SavedTrip, prepared: PlannedRoute? = nil) {
        guard let route = prepared ?? trip.plannedRoute else { error = "The saved trip is invalid."; return }
        edit(.storedPath(route, mode: trip.mode, speedMPH: trip.speedMPH,
                         smoothMovement: trip.smoothMovement, arrival: trip.arrival ?? .stay, editingTripID: trip.id))
    }

    func useRecent(_ trip: SavedTrip) {
        useSaved(trip)
        // A history entry is not a saved Library item until the user saves it.
        editingTripID = nil
    }

    func rememberDraft(in session: SpoofSession) {
        guard !isLoading, let route = selectedRoute, route.name.count <= 120, route.supports(draftMode) else { return }
        var trip = route.savedTrip(name: route.name, mode: draftMode, speed: draftSpeedMPH,
                                  smooth: draftSmoothMovement, arrival: draftArrival)
        trip.id = editingTripID ?? draftHistoryID
        session.rememberPlannedRoute(trip, track: route.track)
    }

    func addWaypoint(_ place: RoutePlace, mode: TravelMode, speedMPH: Double? = nil, matchedMetres: Double? = nil) {
        guard CLLocationCoordinate2DIsValid(place.coordinate), checkDirectionsLimit(stopCount: pathStopCount + 1) else { return }
        let previous = draftSnapshot()
        syncPathStops()
        DeveloperLogStore.shared.record("route_stop_inserting", ["count_before": String(waypoints.count),
            "mode": mode.rawValue, "along_route": String(matchedMetres != nil)])
        usesStoredPath = false
        let waypoint = TripWaypoint(name: place.name, point: RoutePoint(place.coordinate))
        var insertion = waypoints.count
        if let matchedMetres, let route = selectedRoute {
            let positions = waypoints.compactMap { stop in route.stops.first { $0.id == stop.id }?.metres }
            if positions.count == waypoints.count {
                insertion = RouteSearchCorridor.insertionIndex(at: matchedMetres, stopMetres: positions)
            }
        }
        if hasSectionSettings {
            let nextID = waypoints.indices.contains(insertion) ? waypoints[insertion].id : RouteLegChoice.destinationID
            if directions.editedLegs.contains(nextID) { directions.editedLegs.insert(waypoint.id) }
            sectionChoices[waypoint.id] = sectionChoices[nextID] ?? (selectedRoute != nil
                ? sectionChoice(for: nextID, defaultMode: mode)
                : RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(speedMPH ?? mode.defaultSpeedMPH)))
        }
        waypoints.insert(waypoint, at: insertion)
        rebuild(mode: mode, preserving: previous)
    }
    func removeWaypoint(_ id: UUID, mode: TravelMode) {
        guard !usesStoredPath else { return }
        let previous = draftSnapshot()
        waypoints.removeAll { $0.id == id }
        sectionChoices.removeValue(forKey: id)
        directions.editedLegs.remove(id)
        rebuild(mode: mode, preserving: previous)
    }
    /// Rebuild once when the user applies the proposed stop order. Endpoints
    /// stay fixed and incoming movement choices remain keyed by destination ID.
    func reorderWaypoints(_ ids: [UUID], routeID: UUID, generation original: UUID) {
        guard !isLoading, selectedID == routeID, generation == original,
              let reordered = RouteStopOrder.applying(ids, to: editableWaypoints) else { return }
        let previous = draftSnapshot()
        // syncPathStops would otherwise hydrate the previous order from a saved path.
        syncPathMovement()
        usesStoredPath = false
        waypoints = reordered
        rebuild(mode: draftMode, preserving: previous)
    }

    func moveWaypoint(_ id: UUID, offset: Int, mode: TravelMode) {
        guard !usesStoredPath, let index = waypoints.firstIndex(where: { $0.id == id }),
              waypoints.indices.contains(index + offset) else { return }
        let previous = draftSnapshot()
        waypoints.swapAt(index, index + offset)
        rebuild(mode: mode, preserving: previous)
    }
    func setWait(_ id: UUID, seconds: Double) {
        guard seconds.isFinite else { return }
        let value = StopDuration.normalized(seconds)
        if let index = waypoints.firstIndex(where: { $0.id == id }) {
            waypoints[index].waitSeconds = value
        }
        for index in alternatives.indices {
            if let stop = alternatives[index].stops.firstIndex(where: { $0.id == id }) {
                alternatives[index].stops[stop].waitSeconds = value
            }
        }
    }
    func setAllWaits(seconds: Double) {
        guard !isLoading, seconds.isFinite else { return }
        let value = StopDuration.normalized(seconds)
        waypoints = waypoints.map { var stop = $0; stop.waitSeconds = value; return stop }
        alternatives = alternatives.map { route in
            var updated = route
            updated.stops = route.stops.map { var stop = $0; stop.waitSeconds = value; return stop }
            return updated
        }
    }
    func addPathStop(name: String, fraction: Double, wait: Double) {
        guard let route = selectedRoute, route.stops.count < 20, fraction.isFinite, wait.isFinite else { return }
        let title = NameLimit.normalized(name)
        guard title.isEmpty || NameLimit.stop.acceptsNewName(title) else { error = NameLimit.stop.tooLongMessage; return }
        let stop = RouteStop(name: title.isEmpty ? "Stop \(route.stops.count + 1)" : title,
            metres: min(1, max(0, fraction)) * route.track.length, waitSeconds: StopDuration.normalized(wait))
        guard let index = alternatives.firstIndex(where: { $0.id == route.id }) else { return }
        var updated = alternatives[index]
        updated.stops.append(stop)
        pathAlternative = nil
        updated.stops.sort { $0.metres < $1.metres }
        updated.traffic?.reserve([stop])
        alternatives = [updated]
        selectedID = updated.id
        usesStoredPath = true
        waypoints = updated.pathWaypoints
        if let index = waypoints.firstIndex(where: { $0.id == stop.id }) {
            let nextID = index + 1 < waypoints.count ? waypoints[index + 1].id : RouteLegChoice.destinationID
            if directions.editedLegs.contains(nextID) { directions.editedLegs.insert(stop.id) }
        }
    }
    func removePathStop(_ id: UUID) {
        guard let index = alternatives.firstIndex(where: { $0.id == selectedID }) else { return }
        pathAlternative = nil
        alternatives[index].stops.removeAll { $0.id == id }
        waypoints.removeAll { $0.id == id }
        sectionChoices.removeValue(forKey: id)
        directions.editedLegs.remove(id)
        if !exceedsDirectionsStopLimit, error == Self.stopLimitMessage { error = nil }
    }

    var hasSectionSettings: Bool { !sectionChoices.isEmpty }

    func renameRoute(_ value: String) {
        let name = NameLimit.normalized(value)
        guard !name.isEmpty else { return }
        let existing = draftName ?? selectedRoute?.name
        guard NameLimit.route.acceptsSave(name, replacing: existing) else {
            error = NameLimit.route.tooLongMessage
            return
        }
        draftName = name
        for index in alternatives.indices {
            alternatives[index].name = name
            alternatives[index].hasExplicitName = true
        }
    }

    func replaceWaypoint(_ id: UUID, with place: RoutePlace, mode: TravelMode) {
        guard checkDirectionsLimit() else { return }
        let previous = draftSnapshot()
        syncPathStops()
        guard let index = waypoints.firstIndex(where: { $0.id == id }) else { return }
        waypoints[index].name = place.name
        waypoints[index].point = RoutePoint(place.coordinate)
        usesStoredPath = false
        rebuild(mode: mode, preserving: previous)
    }

    func sectionChoice(for id: UUID, defaultMode: TravelMode) -> RouteLegChoice {
        if let choice = sectionChoices[id] { return choice }
        if let route = selectedRoute,
           let range = RouteLegEditing.range(to: id, stops: route.stops, length: route.track.length),
           let section = RouteTravelSection.incoming(in: route.travelSections, endingAt: range.upperBound) {
            return RouteLegChoice(mode: section.mode, speedMPH: section.speedMPH)
        }
        return RouteLegChoice(mode: defaultMode, speedMPH: defaultMode.clampedSpeedMPH(draftSpeedMPH))
    }

    func setSectionChoice(_ choice: RouteLegChoice, for id: UUID, defaultMode: TravelMode,
                          pathChoice: RouteLegPathChoice = .recalculate) {
        guard !isLoading, choice.isValid else { return }
        let previous = sectionChoice(for: id, defaultMode: defaultMode)
        let keepsExactPath = selectedRoute?.source.isAutomatic == false
        let keepsGeometry = RouteLegPathPolicy.keepsGeometry(from: previous.mode, to: choice.mode,
                                                             exactPath: keepsExactPath, choice: pathChoice,
                                                             currentNetwork: selectedRoute?.network(to: id))
        guard keepsGeometry || checkDirectionsLimit() else { return }
        let previousDraft = draftSnapshot()
        if usesStoredPath { waypoints = editableWaypoints }
        let targets = waypoints.map(\.id) + [RouteLegChoice.destinationID]
        guard targets.contains(id) else { return }
        let fallback = RouteLegChoice(mode: defaultMode, speedMPH: defaultMode.clampedSpeedMPH(draftSpeedMPH))
        var choices = sectionChoices
        for target in targets where choices[target] == nil {
            choices[target] = sectionChoice(for: target, defaultMode: defaultMode)
        }
        choices[id] = choice
        // Speed changes (and Walk/Run or Cycle/E-bike switches) don't require
        // MapKit. Preserve the path, other legs and old mixed-section backups.
        if let route = selectedRoute, keepsGeometry {
            var updated = alternatives
            for index in updated.indices {
                guard applyMovement([id: choice], in: &updated[index], fallback: fallback) else {
                    error = "This change exceeds the movement-section limit. Your existing legs are unchanged."
                    return
                }
            }
            alternatives = updated
            sectionChoices = choices
            pathAlternative?.movementEdits[id] = choice
            error = nil
            DeveloperLogStore.shared.record("route_leg_updated", ["leg": id.uuidString, "mode": choice.mode.rawValue,
                "speed_mph": String(choice.speedMPH), "directions_requested": "false", "route": route.id.uuidString])
        } else {
            sectionChoices = choices
            directions.editedLegs.insert(id)
            rebuild(mode: defaultMode, preserving: previousDraft, pathEdit: PathEdit(legID: id, choices: [id: choice]))
        }
    }
    func applyMapEdit(origin start: RoutePoint, destination end: RoutePoint, stops: [TripWaypoint], mode: TravelMode, speedMPH: Double? = nil) {
        guard start.isValid, end.isValid, stops.count <= 20, stops.allSatisfy({ $0.point.isValid }),
              Set(stops.map(\.id)).count == stops.count else { return }
        if let route = selectedRoute {
            let original = RouteMapGeometry(origin: RoutePoint(route.origin.coordinate), destination: RoutePoint(route.destination.coordinate),
                stops: editableWaypoints.map { .init(id: $0.id, point: $0.point) })
            let edited = RouteMapGeometry(origin: start, destination: end, stops: stops.map { .init(id: $0.id, point: $0.point) })
            guard original != edited else { return }
        }
        // Stored paths allow twenty pauses. Accepting the unchanged map is a
        // no-op, even above MapKit's eight-stop directions limit.
        guard checkDirectionsLimit(stopCount: stops.count) else { return }
        let previous = draftSnapshot()
        syncPathMovement()
        cancel()
        let oldStart = origin, oldEnd = destination
        origin = RoutePlace(name: oldStart.map { RoutePoint($0.coordinate) == start ? $0.name : "Edited start" } ?? "Start", coordinate: start.coordinate)
        destination = RoutePlace(name: oldEnd.map { RoutePoint($0.coordinate) == end ? $0.name : "Edited destination" } ?? "Destination", coordinate: end.coordinate)
        waypoints = stops
        usesStoredPath = false
        let allowed = Set(stops.map(\.id) + [RouteLegChoice.destinationID])
        sectionChoices = sectionChoices.filter { allowed.contains($0.key) }
        directions.editedLegs.formIntersection(allowed)
        if hasSectionSettings {
            for id in allowed where sectionChoices[id] == nil {
                sectionChoices[id] = RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(speedMPH ?? mode.defaultSpeedMPH))
            }
        }
        rebuild(mode: mode, preserving: previous)
    }

    var editableWaypoints: [TripWaypoint] {
        if usesStoredPath, let route = selectedRoute {
            return route.pathWaypoints
        }
        return waypoints
    }

    private static let stopLimitMessage = "New directions support up to eight stops. Remove stops first, or keep this path."
    private var pathStopCount: Int {
        if usesStoredPath, let route = selectedRoute { return route.stops.count }
        return waypoints.count
    }
    var exceedsDirectionsStopLimit: Bool { pathStopCount > 8 }

    // Check before changing the itinerary, so a stored path with up to
    // twenty pauses stays editable even if it cannot request new directions.
    func checkDirectionsLimit(stopCount: Int? = nil) -> Bool {
        guard (stopCount ?? pathStopCount) <= 8 else {
            error = Self.stopLimitMessage
            return false
        }
        return true
    }

    func applyPlaceEdits(_ places: [TripWaypoint], mode: TravelMode) {
        guard places.count >= 2, places.count <= 22, let start = places.first, let end = places.last,
              places.allSatisfy({ $0.point.isValid && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 && StopDuration.isValid($0.waitSeconds) }),
              let route = selectedRoute else { return }
        let previous = draftSnapshot()
        let stops = Array(places.dropFirst().dropLast())
        let old = editableWaypoints
        let sameGeometry = RoutePoint(route.origin.coordinate) == start.point && RoutePoint(route.destination.coordinate) == end.point &&
            old.map(\.id) == stops.map(\.id) && zip(old, stops).allSatisfy { pair in pair.0.point == pair.1.point }
        guard sameGeometry || checkDirectionsLimit(stopCount: stops.count) else { return }
        origin = RoutePlace(name: start.name, coordinate: start.point.coordinate)
        destination = RoutePlace(name: end.name, coordinate: end.point.coordinate)
        if sameGeometry {
            waypoints = stops
            for index in alternatives.indices {
                alternatives[index].origin = RoutePlace(name: start.name, coordinate: start.point.coordinate)
                alternatives[index].destination = RoutePlace(name: end.name, coordinate: end.point.coordinate)
                alternatives[index].name = RouteNameDraft.display(destination: end.name, explicit: draftName)
                for j in alternatives[index].stops.indices {
                    if let value = stops.first(where: { $0.id == alternatives[index].stops[j].id }) {
                        alternatives[index].stops[j].name = value.name
                        alternatives[index].stops[j].waitSeconds = value.waitSeconds
                    }
                }
            }
        } else {
            // Prevent syncPathStops from bringing the old positions back.
            syncPathMovement()
            usesStoredPath = false
            waypoints = stops
            let allowed = Set(stops.map(\.id) + [RouteLegChoice.destinationID])
            sectionChoices = sectionChoices.filter { allowed.contains($0.key) }
            directions.editedLegs.formIntersection(allowed)
            rebuild(mode: mode, preserving: previous)
        }
    }

    private func syncPathStops() {
        guard usesStoredPath, let route = selectedRoute else { return }
        waypoints = route.pathWaypoints
        syncPathMovement()
    }

    private func syncPathMovement() {
        guard usesStoredPath, let route = selectedRoute, !route.travelSections.isEmpty else { return }
        sectionChoices = RouteLegEditing.incomingChoices(stops: route.stops, length: route.track.length,
            sections: route.travelSections, explicit: sectionChoices)
    }
}
