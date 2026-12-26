import CoreLocation
import Foundation
import MapKit

struct RoutePlace {
    let name: String
    let coordinate: CLLocationCoordinate2D
    init(name: String, coordinate: CLLocationCoordinate2D) {
        self.name = String(PlaceLabel.readable(name, fallback: "Selected place").prefix(120))
        self.coordinate = coordinate
    }
}

extension TripCheckpoint {
    var recoveredRoute: PlannedRoute? {
        guard var route = trip.plannedRoute else { return nil }
        route.roadLimits = roadLimits
        route.setActiveDriveMPH(activeDriveMPH, mode: trip.mode)
        route.traffic = traffic
        return route
    }
}

struct PlannedRoute: Identifiable {
    let id = UUID()
    var name: String
    var hasExplicitName = false
    var origin: RoutePlace
    var destination: RoutePlace
    let coordinates: [CLLocationCoordinate2D]
    let track: RouteTrack
    let source: RoutePathSource
    let distance: CLLocationDistance
    let notices: [String]
    let appleTravelTime: TimeInterval?
    let instructions: [RouteInstruction]
    let calculatedAt: Date
    var stops: [RouteStop] = [] {
        didSet { combinedStops = traffic?.combined(with: stops) }
    }
    var traffic: DriveTraffic? = nil {
        didSet { combinedStops = traffic?.combined(with: stops) }
    }
    // User stops stay editable and are the only stops saved in the library.
    // Merge only on edits, never in the route worker or at preview frame rate.
    private(set) var combinedStops: [RouteStop]? = nil
    var playbackStops: [RouteStop] { combinedStops ?? stops }
    var storedMode: TravelMode? = nil
    var travelSections: [RouteTravelSection] = [] {
        didSet {
            if traffic != nil, travelSections.contains(where: { $0.mode != .drive }) {
                traffic = nil
            }
            if let manual = manualDrive {
                manualDrive = ManualDriveSpeed(mph: manual.mph, sections: travelSections)
            }
        }
    }
    var pathSpans: [RoutePathSpan] = []
    let geometry = PlannedRouteGeometry()
    let timingCache = RouteTimingCache()
    // Bound to this preview's exact geometry. Rebuilding a road requires a fresh match.
    // This state belongs to the draft geometry. Never carry an unchecked
    // result or a transient download failure into a different trip.
    enum MapCheck: String {
        case unchecked = "Check maps"
        case off = "Off"
        case noMatch = "No match"
        case retry = "Try again"
        case partial = "More maps available"
        case matched = "Checked"
    }
    var mapCheck: MapCheck = .unchecked
    var roadLimits: RoadSpeedProfile? {
        didSet { if roadLimits?.zones.isEmpty != false { manualDrive = nil } }
    }
    private(set) var manualDrive: ManualDriveSpeed? = nil
    var manualDriveMPH: Double? {
        get { manualDrive?.mph }
        set {
            manualDrive = roadLimits?.zones.isEmpty == false
                ? ManualDriveSpeed(mph: newValue, sections: travelSections) : nil
        }
    }
    // The planner's mapped switch still requires recorded zones. During an
    // active trip the user can also temporarily replace unmapped leg speeds.
    mutating func setActiveDriveMPH(_ target: Double?, mode: TravelMode) {
        guard RouteTravelSection.hasDrivingLeg(travelSections, fallback: mode) else {
            manualDrive = nil
            return
        }
        manualDrive = ManualDriveSpeed(mph: target, sections: travelSections)
    }
    var appliedRoadLimits: RoadSpeedProfile? { manualDrive == nil ? roadLimits : nil }
    var movementSections: [RouteTravelSection] { manualDrive?.sections ?? travelSections }
    func driveSpeed(fallback: Double, mode: TravelMode) -> Double {
        manualDrive?.speed(fallback: fallback, mode: mode) ?? fallback
    }

    @MainActor var preparedSnapIndex: RouteSnapIndex? { geometry.snapIndex }
    @MainActor var preparedMapPolyline: MKPolyline? { geometry.polyline }

    @MainActor func prepareSnapIndex() async -> RouteSnapIndex? {
        await geometry.prepareIndex(for: track)
    }

    @MainActor func prepareMapProjection() async {
        await geometry.prepareProjection(track: track, coordinates: coordinates)
    }

    @MainActor func makeProjectedMapPolyline() -> MKPolyline? { geometry.fullLine() }

    @MainActor func prepareMapPolyline() async -> MKPolyline? {
        if let preparedMapPolyline { return preparedMapPolyline }
        await prepareMapProjection()
        return Task.isCancelled ? nil : makeProjectedMapPolyline()
    }

    @MainActor func preparedRemainingPolyline(from metres: Double) -> MKPolyline? {
        geometry.preparedRemainingLine(from: boundedLineStart(metres))
    }

    @MainActor func prepareRemainingPolyline(from metres: Double) async -> MKPolyline? {
        let start = boundedLineStart(metres)
        if let line = geometry.preparedRemainingLine(from: start) { return line }
        await prepareMapProjection()
        guard !Task.isCancelled else { return nil }
        return await geometry.remainingLine(track: track, from: start)
    }

    private func boundedLineStart(_ metres: Double) -> Double {
        metres.isFinite ? min(track.length, max(0, metres)) : 0
    }

    func supports(_ mode: TravelMode) -> Bool {
        if !travelSections.isEmpty { return RouteTravelSection.valid(travelSections, length: track.length) }
        return source.supports(mode) || storedMode == mode
    }
    var cyclingWarning: String? {
        if let warning = source.cyclingWarning { return warning }
        // A Drive + E-bike itinerary can still contain a walking fallback.
        guard pathSpans.contains(where: { $0.source.cyclingWarning != nil }) else { return nil }
        return RoutePathSource.mixedCyclingWalking.cyclingWarning
    }
    func network(to stopID: UUID) -> RouteNetwork? {
        guard let range = RouteLegEditing.range(to: stopID, stops: stops, length: track.length) else {
            return source.pathNetwork
        }
        let sources = pathSpans.filter { $0.startMetres < range.upperBound && $0.endMetres > range.lowerBound }.map(\.source)
        guard let first = sources.first else { return source.pathNetwork }
        return sources.allSatisfy { $0.pathNetwork == first.pathNetwork } ? first.pathNetwork : nil
    }

    func pathFamily(to stopID: UUID) -> String {
        guard let range = RouteLegEditing.range(to: stopID, stops: stops, length: track.length) else {
            return source.familyTitle
        }
        return RoutePathSpan.familyTitle(in: pathSpans, for: range, fallback: source)
    }
    func movingEstimate(mode: TravelMode, speed: Double, smooth: Bool, from metres: Double = 0) -> Double {
        timingCache.profile(routeID: id, track: track, mode: mode, speed: driveSpeed(fallback: speed, mode: mode),
                            smooth: smooth, stops: playbackStops, sections: movementSections,
                            limits: appliedRoadLimits, pace: traffic?.pace).remaining(from: metres)
    }
    func estimate(mode: TravelMode, speed: Double, smooth: Bool) -> Double {
        movingEstimate(mode: mode, speed: speed, smooth: smooth) + playbackStops.reduce(0) { $0 + $1.waitSeconds }
    }
}

/// Copies of a plan share its immutable geometry. The main actor owns cache
/// state while projection and index construction run on detached tasks.
final class PlannedRouteGeometry {
    @MainActor fileprivate private(set) var snapIndex: RouteSnapIndex?
    @MainActor private var indexPreparation: Task<RouteSnapIndex, Never>?
    @MainActor fileprivate private(set) var polyline: MKPolyline?
    @MainActor private var completeSearchLine: MKPolyline?
    @MainActor private var latestSlice: (metres: Double, line: MKPolyline)?
    @MainActor private var projected: ProjectedRouteLines?
    @MainActor private var projectionPreparation: Task<ProjectedRouteLines, Never>?
    @MainActor private var slicePreparation: (metres: Double, id: UUID, task: Task<[MKMapPoint], Never>)?

    @MainActor fileprivate func prepareIndex(for track: RouteTrack) async -> RouteSnapIndex? {
        guard !Task.isCancelled else { return nil }
        if let snapIndex { return snapIndex }
        let preparation = indexPreparation ?? Task.detached(priority: .userInitiated) {
            RouteSnapIndex(track: track)
        }
        indexPreparation = preparation
        let index = await preparation.value
        // A disappearing view drops its result, but another view may still be
        // awaiting the same immutable route. Keep the completed value per route.
        snapIndex = index
        indexPreparation = nil
        return Task.isCancelled ? nil : index
    }

    @MainActor fileprivate func prepareProjection(track: RouteTrack, coordinates: [CLLocationCoordinate2D]) async {
        guard projected == nil, !Task.isCancelled else { return }
        let preparation = projectionPreparation ?? Task.detached(priority: .userInitiated) {
            ProjectedRouteLines(track: track, coordinates: coordinates)
        }
        projectionPreparation = preparation
        projected = await preparation.value
        projectionPreparation = nil
    }

    @MainActor fileprivate func fullLine() -> MKPolyline? {
        if let polyline { return polyline }
        guard let projected else { return nil }
        let line = MKPolyline(points: projected.original, count: projected.original.count)
        polyline = line
        return line
    }

    @MainActor fileprivate func preparedRemainingLine(from start: Double) -> MKPolyline? {
        if start == 0 { return completeSearchLine ?? (projected?.sameVertices == true ? polyline : nil) }
        return latestSlice?.metres == start ? latestSlice?.line : nil
    }

    @MainActor fileprivate func remainingLine(track: RouteTrack, from start: Double) async -> MKPolyline? {
        if let line = preparedRemainingLine(from: start) { return line }
        guard let projected else { return nil }
        if start == 0 {
            let line = projected.sameVertices ? fullLine() : MKPolyline(points: projected.cleaned, count: projected.cleaned.count)
            completeSearchLine = line
            return line
        }
        let first = track.firstVertex(after: start)
        let line: MKPolyline
        if projected.requiresNativeSlice {
            // Let MapKit decide how to project freshly cropped geometry near
            // the world seam or the poles. No MapKit object crosses actors.
            let request: (metres: Double, id: UUID, task: Task<[MKMapPoint], Never>)
            if let existing = slicePreparation, existing.metres == start {
                request = existing
            } else {
                request = (start, UUID(), Task.detached(priority: .userInitiated) {
                    let coordinates = [track.point(at: start).coordinate] + track.points[first...].map(\.coordinate)
                    return ProjectedRouteLines.project(coordinates)
                })
                slicePreparation = request
            }
            let points = await request.task.value
            guard !Task.isCancelled else { return nil }
            if let line = preparedRemainingLine(from: start) { return line }
            guard slicePreparation?.id == request.id else { return MKPolyline(points: points, count: points.count) }
            slicePreparation = nil
            line = MKPolyline(points: points, count: points.count)
        } else if track.cumulative[first - 1] == start {
            // A valid track has at least two cleaned map points, and MapKit
            // copies the selected region before the borrowed buffer closes.
            line = projected.cleaned.withUnsafeBufferPointer { points in
                MKPolyline(points: points.baseAddress!.advanced(by: first - 1), count: points.count - first + 1)
            }
        } else {
            var points: [MKMapPoint] = []
            points.reserveCapacity(track.points.count - first + 1)
            points.append(MKMapPoint(track.point(at: start).coordinate))
            points.append(contentsOf: projected.cleaned[first...])
            line = MKPolyline(points: points, count: points.count)
        }
        latestSlice = (start, line)
        return Task.isCancelled ? nil : line
    }
}

/// Transfer only value data between executors. The worker never publishes its
/// MKPolyline or its borrowed point buffer.
private struct ProjectedRouteLines: Sendable {
    let original: [MKMapPoint]
    let cleaned: [MKMapPoint]
    let sameVertices: Bool
    let requiresNativeSlice: Bool

    init(track: RouteTrack, coordinates: [CLLocationCoordinate2D]) {
        original = Self.project(coordinates)
        sameVertices = coordinates.count == track.points.count && zip(coordinates, track.points).allSatisfy { coordinate, point in
            coordinate.latitude == point.latitude && coordinate.longitude == point.longitude
        }
        cleaned = sameVertices ? original : Self.project(track.points.map(\.coordinate))
        requiresNativeSlice = track.points.contains { abs($0.latitude) > 85 } ||
            zip(track.points, track.points.dropFirst()).contains { abs($0.longitude - $1.longitude) > 180 }
    }

    static func project(_ coordinates: [CLLocationCoordinate2D]) -> [MKMapPoint] {
        let line = MKPolyline(coordinates: coordinates, count: coordinates.count)
        return withExtendedLifetime(line) {
            Array(UnsafeBufferPointer(start: line.points(), count: line.pointCount))
        }
    }
}

extension MKRoute {
    var cyclingPathSource: RoutePathSource? {
        RouteDirectionsPolicy.cyclingSource(
            reported: transportType,
            movingSteps: steps.compactMap { $0.distance > 0 ? $0.transportType : nil },
            cycling: .cycling, walking: .walking, unspecified: .any
        )
    }
}

enum RouteBuilder {
    static func directionsItem(_ point: CLLocationCoordinate2D) -> MKMapItem {
        if #available(iOS 26.0, *) {
            return MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil)
        }
        return MKMapItem(placemark: MKPlacemark(coordinate: point))
    }

    static func disconnectedStop(_ name: String) -> NSError {
        NSError(domain: "Elsepin", code: 5, userInfo: [
            NSLocalizedDescriptionKey: "Directions do not join at \(name). Move that stop closer to the path and try again."
        ])
    }

    /// Request each leg in order. Never replace a failed leg with a straight line.
    static func itinerary(from start: RoutePlace, to end: RoutePlace, via stops: [TripWaypoint],
                          mode: TravelMode, preferWalkingPaths: Bool, legChoices: [UUID: RouteLegChoice] = [:],
                          defaultSpeedMPH: Double? = nil) async throws -> [PlannedRoute] {
        if stops.isEmpty && legChoices.isEmpty { return try await mapRoutes(from: start, to: end, mode: mode, preferWalkingPaths: preferWalkingPaths) }
        var options: [[PlannedRoute]] = []
        var origin = start
        let destinations = stops.map({ RoutePlace(name: $0.name, coordinate: $0.point.coordinate) }) + [end]
        let ids = stops.map(\.id) + [RouteLegChoice.destinationID]
        for (index, destination) in destinations.enumerated() {
            try Task.checkCancellation()
            if RoutePoint(origin.coordinate).distance(to: RoutePoint(destination.coordinate)) < 1 {
                options.append([])
                origin = destination
                continue
            }
            let choice = legChoices[ids[index]]
            let choices = try await mapRoutes(from: origin, to: destination, mode: choice?.mode ?? mode, preferWalkingPaths: preferWalkingPaths)
            guard let leg = choices.first else { throw MissingRoute() }
            options.append(choices.filter { $0.source == leg.source })
            origin = destination
        }
        // Use only alternatives already returned for the same path type. If
        // none join, keep the original failure and its exact stop name below.
        let legs = RouteDirectionsPolicy.connectedLegs(options) { previous, next in
            guard let end = previous.coordinates.last, let start = next.coordinates.first else { return .infinity }
            return RoutePoint(end).distance(to: RoutePoint(start))
        } ?? options.map { $0.first }
        var points: [CLLocationCoordinate2D] = [], pauses: [RouteStop] = [], instructions: [RouteInstruction] = []
        var distance = 0.0
        var sections: [RouteTravelSection] = []
        var pathSpans: [RoutePathSpan] = []
        var hasConnector = false
        for (index, candidate) in legs.enumerated() {
            guard let leg = candidate else {
                if index < stops.count {
                    pauses.append(RouteStop(id: stops[index].id, name: stops[index].name, metres: distance, waitSeconds: stops[index].waitSeconds))
                }
                continue
            }
            let sectionStart = distance
            if let last = points.last, let first = leg.coordinates.first {
                let gap = RoutePoint(last).distance(to: RoutePoint(first))
                guard gap <= RouteDirectionsPolicy.maximumJoinMetres else {
                    throw disconnectedStop(stops[index - 1].name)
                }
                distance += gap >= 0.001 ? gap : 0
                if gap > 1 { hasConnector = true }
            }
            for instruction in leg.instructions {
                instructions.append(instruction.rebased(id: instructions.count, by: distance,
                    limit: distance + leg.track.length, from: leg.source))
            }
            distance += leg.track.length
            pathSpans.append(RoutePathSpan(startMetres: sectionStart, endMetres: distance, source: leg.source))
            if !legChoices.isEmpty {
                let choice = legChoices[ids[index]] ?? RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(defaultSpeedMPH ?? mode.defaultSpeedMPH))
                sections.append(RouteTravelSection(id: ids[index], startMetres: sectionStart, endMetres: distance,
                    mode: choice.mode, speedMPH: choice.mode.clampedSpeedMPH(choice.speedMPH)))
            }
            points += leg.coordinates
            if index < stops.count {
                pauses.append(RouteStop(id: stops[index].id, name: stops[index].name, metres: distance, waitSeconds: stops[index].waitSeconds))
            }
        }
        guard let track = RouteTrack(points.map(RoutePoint.init)) else { throw MissingRoute() }
        let actualLegs = legs.compactMap { $0 }
        guard !actualLegs.isEmpty else { throw MissingRoute() }
        let source = RouteDirectionsPolicy.itinerarySource(actualLegs.map(\.source))
        if !sections.isEmpty { sections[sections.count - 1].endMetres = track.length }
        pathSpans[pathSpans.count - 1].endMetres = track.length
        let boundedStops = pauses.map { RouteStop(id: $0.id, name: $0.name, metres: min(track.length, $0.metres), waitSeconds: $0.waitSeconds) }
        var notices = Array(Set(actualLegs.flatMap(\.notices))).sorted()
        if !sections.isEmpty { notices.append("Optional section settings are on. Each section uses its own travel mode, speed, and matching directions.") }
        if hasConnector { notices.append("Short links of at most 25 metres join directions at stops.") }
        return [PlannedRoute(name: stops.isEmpty ? end.name : "\(stops.count) stops to \(end.name)", origin: start, destination: end,
            coordinates: track.points.map(\.coordinate), track: track, source: source, distance: track.length,
            notices: notices, appleTravelTime: nil, instructions: instructions, calculatedAt: Date(), stops: boundedStops,
            travelSections: sections, pathSpans: pathSpans)]
    }

    static func mapRoutes(
        from start: RoutePlace,
        to end: RoutePlace,
        mode: TravelMode,
        preferWalkingPaths: Bool = false
    ) async throws -> [PlannedRoute] {
        do {
            return try await RouteDirectionsPolicy.calculate(mode: mode, preferWalkingPaths: preferWalkingPaths,
                isMissingPath: { error in
                    let nsError = error as NSError
                    return error is MissingRoute || (nsError.domain == MKErrorDomain && nsError.code == MKError.Code.directionsNotFound.rawValue)
                }, request: { network, source in
                    try await requestRoutes(from: start, to: end, network: network, source: source)
                })
        } catch is RouteDirectionsPolicy.NoBikePath {
            throw CyclingUnavailable()
        }
    }

    private struct MissingRoute: LocalizedError {
        var errorDescription: String? { "No matching path was found. Try other endpoints or draw your own route." }
    }

    struct CyclingUnavailable: LocalizedError {
        var errorDescription: String? { "Apple Maps couldn't connect these points by cycling or walking. Move the start or destination closer to a street or path, or draw a route." }
    }

    private static func requestRoutes(from start: RoutePlace, to end: RoutePlace,
                                      network: RouteNetwork, source requestedSource: RoutePathSource) async throws -> [PlannedRoute] {
        guard CLLocationCoordinate2DIsValid(start.coordinate), CLLocationCoordinate2DIsValid(end.coordinate) else { throw MissingRoute() }
        let request = MKDirections.Request()
        request.source = directionsItem(start.coordinate)
        request.destination = directionsItem(end.coordinate)
        switch network {
        case .walking: request.transportType = .walking
        // MapKit declares cycling available from iOS 14, before our iOS 18 minimum.
        case .cycling: request.transportType = .cycling
        case .driving: request.transportType = .automobile
        }
        request.requestsAlternateRoutes = true
        // An immediate bike trip needs no scheduling constraint.
        if network != .cycling { request.departureDate = Date() }

        DeveloperLogStore.shared.record("directions_request_started", ["network": network.title])
        let directions = await RouteDirectionsRequest(request)
        let response: MKDirections.Response
        do {
            response = try await directions.calculate()
        } catch {
            DeveloperLogStore.shared.record("directions_request_failed", ["network": network.title,
                "domain": (error as NSError).domain, "code": String((error as NSError).code)])
            throw error
        }
        try Task.checkCancellation()
        DeveloperLogStore.shared.record("directions_response_received", ["network": network.title,
            "routes": String(response.routes.count),
            "transport_types": response.routes.map { String($0.transportType.rawValue) }.joined(separator: ",")])
        var plans: [PlannedRoute] = []
        let candidates: [(MKRoute, RoutePathSource)]
        if network == .cycling {
            candidates = RouteDirectionsPolicy.orderedBikeRoutes(response.routes) { $0.cyclingPathSource }
        } else {
            candidates = response.routes.filter { $0.transportType == request.transportType }.map { ($0, requestedSource) }
        }
        for (alternative, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            let (route, source) = candidate
            let coordinates = sample(polyline: route.polyline, every: 12)
            guard let track = RouteTrack(coordinates.map(RoutePoint.init)) else { continue }
            let metres = track.length
            let steps = route.steps
            let stepTotal = steps.reduce(0.0) { $0 + max(0, $1.distance) }
            var geometry = RouteStepGeometry(track: track)
            var cumulative = 0.0
            var instructions: [RouteInstruction] = []
            for (stepIndex, step) in steps.enumerated() {
                cumulative += max(0, step.distance)
                let shape = Self.coordinates(of: step.polyline).map(RoutePoint.init)
                let span = geometry.consume(shape, reportedDistance: step.distance)
                guard !step.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    if stepIndex < 8, DeveloperLogStore.shared.enabled {
                        DeveloperLogStore.shared.record("directions_anchor", ["route_alternative": String(alternative),
                            "step": String(stepIndex),
                            "geometry": geometry.lastMatch?.rawValue ?? "unknown", "availability": "silent"])
                    }
                    continue
                }
                let estimate = stepTotal > 0 ? metres * cumulative / stepTotal : metres
                let end = span?.upperBound ?? min(metres, max(instructions.last?.endDistance ?? 0, estimate))
                let maneuver = span.flatMap { span in
                    shape.first.map { RouteManeuverAnchor(metres: span.lowerBound, point: $0) }
                }
                let instruction = RouteInstruction(id: instructions.count, text: step.instructions,
                    endDistance: end, isTurnByTurn: true, maneuver: maneuver)
                if instructions.count < 4, DeveloperLogStore.shared.enabled {
                    let availability = instruction.jumpAvailability(on: track, source: source,
                                                                     previousEnd: instructions.last?.endDistance ?? 0)
                    DeveloperLogStore.shared.record("directions_anchor", ["route_alternative": String(alternative),
                        "step": String(stepIndex),
                        "instruction": String(instructions.count), "geometry": geometry.lastMatch?.rawValue ?? "unknown",
                        "availability": availability.diagnosticCode])
                }
                instructions.append(instruction)
            }
            let plan = PlannedRoute(name: route.name.isEmpty ? network.title : route.name,
                                origin: start, destination: end, coordinates: coordinates,
                                track: track, source: source, distance: metres, notices: route.advisoryNotices,
                                appleTravelTime: route.expectedTravelTime > 0 ? route.expectedTravelTime : nil,
                                instructions: instructions, calculatedAt: Date())
            DeveloperLogStore.shared.record("directions_anchor_route",
                ["route_alternative": String(alternative), "route": plan.id.uuidString, "source": source.title])
            plans.append(plan)
            if plans.count == 3 { break }
        }
        DeveloperLogStore.shared.record("directions_paths_decoded", ["network": network.title,
            "matching_transport": String(candidates.count),
            "routes": String(plans.count), "points": String(plans.reduce(0) { $0 + $1.coordinates.count })])
        guard !plans.isEmpty else { throw MissingRoute() }
        return plans
    }

    static func distance(of coordinates: [CLLocationCoordinate2D]) -> Double {
        zip(coordinates, coordinates.dropFirst()).reduce(0.0) { total, pair in
            total + CLLocation(latitude: pair.0.latitude, longitude: pair.0.longitude)
                .distance(from: CLLocation(latitude: pair.1.latitude, longitude: pair.1.longitude))
        }
    }

    static func customRoute(_ coordinates: [CLLocationCoordinate2D], source: RoutePathSource) -> PlannedRoute? {
        guard coordinates.count > 1, coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }),
              let first = coordinates.first, let last = coordinates.last else { return nil }
        let points = sample(coordinates: coordinates, every: 10)
        guard let track = RouteTrack(points.map(RoutePoint.init)) else { return nil }
        let metres = track.length
        return PlannedRoute(name: source.title, origin: RoutePlace(name: "Path start", coordinate: first),
                            destination: RoutePlace(name: "Path end", coordinate: last), coordinates: points,
                            track: track, source: source, distance: metres, notices: [], appleTravelTime: nil,
                            instructions: [RouteInstruction(id: 0, text: RouteInstruction.suppliedPathText,
                                                            endDistance: metres, isTurnByTurn: false)],
                            calculatedAt: Date())
    }

    static func sample(polyline: MKPolyline, every meters: CLLocationDistance) -> [CLLocationCoordinate2D] {
        sample(coordinates: coordinates(of: polyline), every: meters)
    }

    private static func coordinates(of polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        guard polyline.pointCount > 0 else { return [] }
        var coords = [CLLocationCoordinate2D](repeating: .init(), count: polyline.pointCount)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: polyline.pointCount))
        return coords
    }

    static func sample(coordinates: [CLLocationCoordinate2D], every meters: CLLocationDistance) -> [CLLocationCoordinate2D] {
        guard coordinates.count > 1 else { return coordinates }
        guard coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }), meters.isFinite, meters > 0 else { return [] }
        let distances = zip(coordinates, coordinates.dropFirst()).map { a, b in
            CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        }
        let spacing = max(meters, distances.reduce(0, +) / 50_000)
        let subdivisions = RouteSamplingBudget.steps(distances: distances, spacing: spacing)
        guard subdivisions.count == distances.count else { return [] }
        var sampled = [coordinates[0]]
        sampled.reserveCapacity(1 + subdivisions.reduce(0, +))
        for (index, pair) in zip(coordinates, coordinates.dropFirst()).enumerated() {
            let (a, b) = pair
            let steps = subdivisions[index]
            for i in 1...steps {
                let t = Double(i) / Double(steps)
                sampled.append(i == steps ? b : RoutePoint(a).interpolated(to: RoutePoint(b), fraction: t).coordinate)
            }
        }
        return sampled
    }
}

extension RoutePoint {
    init(_ coordinate: CLLocationCoordinate2D) { self.init(latitude: coordinate.latitude, longitude: coordinate.longitude) }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

enum GPXCodec {
    static func export(_ coordinates: [CLLocationCoordinate2D], name: String = "Elsepin Route") -> String {
        GPXDocument.export(coordinates.map(RoutePoint.init), name: name)
    }
}
