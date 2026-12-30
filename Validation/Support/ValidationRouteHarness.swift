#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Route fixtures are simulator tests only")
#endif
import SwiftUI
import MapKit

struct ValidationGeometryHarness: View {
    @State private var report = "Measuring route geometry"

    var body: some View {
        ScrollView { Text(report).accessibilityIdentifier("validation.geometryLatency") }
            .task { report = await measureGeometry() }
    }

    @MainActor private func measureGeometry() async -> String {
        let count = 80_000
        let coordinates = (0..<count).map { index in
            CLLocationCoordinate2D(latitude: 37 + sin(Double(index) / 140) * 0.003,
                                   longitude: -122 + Double(index) * 0.00001)
        }
        guard let route = makeRoute(coordinates) else { return "Failed: large route fixture was invalid" }
        let anchor = route.track.length * 0.43
        var renamed = route
        renamed.name = "Renamed fixture"
        let copy = renamed
        guard route.preparedSnapIndex == nil else { return "Failed: the fixture index was built eagerly" }
        let indexStart = DispatchTime.now().uptimeNanoseconds
        let firstWaiter = Task { await route.prepareSnapIndex() }
        let secondWaiter = Task { await copy.prepareSnapIndex() }
        guard let index = await firstWaiter.value, let joined = await secondWaiter.value, index === joined else {
            return "Failed: concurrent callers did not share the route index"
        }
        let indexCold = milliseconds(since: indexStart)
        let projectionStart = DispatchTime.now().uptimeNanoseconds
        await route.prepareMapProjection()
        let projectionCold = milliseconds(since: projectionStart)
        let (adopted, fullCold) = timed { route.makeProjectedMapPolyline() }
        let (bounds, boundsCold) = timed { adopted?.boundingMapRect }
        let remainingStart = DispatchTime.now().uptimeNanoseconds
        guard let line = adopted, let bounds, !bounds.isNull, let zeroSlice = await route.prepareRemainingPolyline(from: 0),
              let slice = await route.prepareRemainingPolyline(from: anchor) else {
            return "Failed: prepared route lines were unavailable"
        }
        let sliceCold = milliseconds(since: remainingStart)

        let batchSize = 200
        var repeatedFull: [Double] = [], repeatedWindow: [Double] = []
        for _ in 0..<50 {
            let (fullCheck, fullTime) = timed { () -> Int in
                var checksum = 0
                for _ in 0..<batchSize {
                    guard copy.preparedSnapIndex === index, let repeatLine = copy.preparedMapPolyline,
                          repeatLine === line, copy.preparedRemainingPolyline(from: 0) === zeroSlice else { return -1 }
                    checksum += repeatLine.pointCount
                }
                return checksum
            }
            let (windowCheck, windowTime) = timed { () -> Int in
                var checksum = 0
                for _ in 0..<batchSize {
                    guard let repeatIndex = copy.preparedSnapIndex,
                          let repeatSlice = copy.preparedRemainingPolyline(from: anchor), repeatSlice === slice else { return -1 }
                    let corridor = RouteSearchCorridor(track: copy.track, index: repeatIndex, fromMetres: anchor)
                    guard corridor.index === index, corridor.startMetres == anchor else { return -1 }
                    checksum += repeatSlice.pointCount
                }
                return checksum
            }
            guard fullCheck == batchSize * count, windowCheck == batchSize * slice.pointCount else {
                return "Failed: copying or reopening rebuilt route geometry"
            }
            repeatedFull.append(fullTime * 1_000 / Double(batchSize))
            repeatedWindow.append(windowTime * 1_000 / Double(batchSize))
        }

        let track = route.track
        let anotherAnchor = track.length * 0.445
        let nextStart = DispatchTime.now().uptimeNanoseconds
        let nextSlice = await route.prepareRemainingPolyline(from: anotherAnchor)
        let nextElapsed = milliseconds(since: nextStart)
        guard line === zeroSlice, sameLine(line, as: coordinates), sameLine(slice, as: referenceSlice(track, at: anchor)),
              let nextSlice, sameLine(nextSlice, as: referenceSlice(track, at: anotherAnchor)),
              route.preparedRemainingPolyline(from: anchor) == nil,
              let end = await route.prepareRemainingPolyline(from: track.length + 1),
              sameLine(end, as: [track.points[count - 1].coordinate]) else {
            return "Failed: cached line or interior and final slices changed vertices"
        }
        let suffix = Array(coordinates.suffix(3))
        guard let replacement = makeRoute([suffix[0]] + suffix), replacement.id != route.id else {
            return "Failed: replacement geometry was unavailable"
        }
        let obsoleteWaiter = Task { await replacement.prepareSnapIndex() }
        obsoleteWaiter.cancel()
        guard await obsoleteWaiter.value == nil, replacement.preparedSnapIndex == nil,
              let replacementIndex = await replacement.prepareSnapIndex(), replacementIndex !== index,
              let destination = replacementIndex.nearest(to: RoutePoint(suffix[2])),
              abs(destination.metres - replacement.track.length) < 0.001,
              let replacementLine = await replacement.prepareMapPolyline(), replacementLine !== line,
              sameLine(replacementLine, as: [suffix[0]] + suffix),
              let replacementFull = await replacement.prepareRemainingPolyline(from: -1),
              sameLine(replacementFull, as: suffix),
              let vertex = await replacement.prepareRemainingPolyline(from: replacement.track.cumulative[1]),
              sameLine(vertex, as: Array(suffix.dropFirst())) else {
            return "Failed: canceled or replacement geometry carried over stale data"
        }
        let crossings: [[CLLocationCoordinate2D]] = [
            [.init(latitude: 47, longitude: 179.8), .init(latitude: 47.01, longitude: -179.9), .init(latitude: 47.02, longitude: -179.6)],
            [.init(latitude: 85.2, longitude: 171), .init(latitude: 89.9, longitude: 178), .init(latitude: 86.2, longitude: 177)],
            [.init(latitude: -89.9, longitude: -179.8), .init(latitude: -86.2, longitude: 179.9), .init(latitude: -85.2, longitude: 179.8)]
        ]
        for coordinates in crossings {
            guard let edge = makeRoute(coordinates), let edgeLine = await edge.prepareMapPolyline(), sameLine(edgeLine, as: coordinates) else {
                return "Failed: MapKit projection changed a polar or date-line path"
            }
            let middle = edge.track.length / 2
            guard let middleLine = await edge.prepareRemainingPolyline(from: middle),
                  sameLine(middleLine, as: referenceSlice(edge.track, at: middle)) else {
                return "Failed: polar or date-line slice disagrees with native coordinates"
            }
        }

        let full = repeatedFull.sorted(), part = repeatedWindow.sorted()
        return String(format: "Passed. 80,000 points. Cold elapsed off-main index %.3f ms; off-main projection %.3f ms. Main actor map-line adoption %.3f ms; first map bounds %.3f ms; first remaining overlay setup %.3f ms; new cursor setup %.3f ms. Warm full %.3f µs median / %.3f µs p95. Warm remaining %.3f µs median / %.3f µs p95 (50 x 200 accesses).",
                      indexCold, projectionCold, fullCold, boundsCold, sliceCold, nextElapsed, (full[24] + full[25]) / 2, full[47], (part[24] + part[25]) / 2, part[47])
    }

    private func makeRoute(_ coordinates: [CLLocationCoordinate2D]) -> PlannedRoute? {
        guard let first = coordinates.first, let last = coordinates.last,
              let track = RouteTrack(coordinates.map(RoutePoint.init)) else { return nil }
        return PlannedRoute(name: "Geometry fixture", origin: RoutePlace(name: "Start", coordinate: first),
            destination: RoutePlace(name: "End", coordinate: last), coordinates: coordinates,
            track: track, source: .drawn, distance: track.length, notices: [], appleTravelTime: nil,
            instructions: [], calculatedAt: Date())
    }

    private func sameLine(_ line: MKPolyline, as coordinates: [CLLocationCoordinate2D]) -> Bool {
        let reference = MKPolyline(coordinates: coordinates, count: coordinates.count)
        let actualBounds = line.boundingMapRect, expectedBounds = reference.boundingMapRect
        guard line.pointCount == reference.pointCount,
              actualBounds.origin.x == expectedBounds.origin.x, actualBounds.origin.y == expectedBounds.origin.y,
              actualBounds.size.width == expectedBounds.size.width, actualBounds.size.height == expectedBounds.size.height else { return false }
        return withExtendedLifetime((line, reference)) {
            let actual = line.points(), expected = reference.points()
            return (0..<line.pointCount).allSatisfy { actual[$0].x == expected[$0].x && actual[$0].y == expected[$0].y }
        }
    }

    private func referenceSlice(_ track: RouteTrack, at metres: Double) -> [CLLocationCoordinate2D] {
        let first = track.cumulative.firstIndex { $0 > metres } ?? track.points.endIndex
        return [track.point(at: metres).coordinate] + track.points[first...].map(\.coordinate)
    }

    private func timed<T>(_ work: () -> T) -> (T, Double) {
        let start = DispatchTime.now().uptimeNanoseconds
        let value = work()
        return (value, milliseconds(since: start))
    }

    private func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}

/// Exercise the production planner with deterministic directions. No pairing,
/// location write or Apple routing response is claimed by these checks.
@MainActor
private final class ValidationRouteDriver: ObservableObject {
    struct Request {
        let start: RoutePlace; let end: RoutePlace; let stops: [TripWaypoint]
        let mode: TravelMode; let choices: [UUID: RouteLegChoice]; let speed: Double
    }
    @Published var report = "Running"
    var requests: [Request] = []
    var fail = false
    var failNextWalk = false
    lazy var planner = RoutePlanner { [weak self] start, end, stops, mode, _, choices, speed in
        guard let self else { throw CancellationError() }
        self.requests.append(.init(start: start, end: end, stops: stops, mode: mode, choices: choices, speed: speed))
        try await Task.sleep(for: .milliseconds(50))
        if self.failNextWalk && mode == .walk {
            self.failNextWalk = false
            throw NSError(domain: "ValidationDirections", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Walking directions unavailable"])
        }
        if self.fail { throw NSError(domain: "ValidationDirections", code: 1) }
        // Different vertices, stop distances and instructions distinguish the
        // recalculated geometry from the saved path during restore and redo.
        let middle = CLLocationCoordinate2D(latitude: (start.coordinate.latitude + end.coordinate.latitude) / 2 + 0.001,
                                            longitude: (start.coordinate.longitude + end.coordinate.longitude) / 2)
        let points = [start.coordinate, middle, end.coordinate]
        let track = RouteTrack(points.map(RoutePoint.init))!
        let routeStops = stops.enumerated().map { index, stop in
            RouteStop(id: stop.id, name: stop.name, metres: track.length * Double(index + 1) / Double(stops.count + 1),
                      waitSeconds: stop.waitSeconds)
        }
        let ids = stops.map(\.id) + [RouteLegChoice.destinationID]
        let boundaries = [0.0] + routeStops.map(\.metres) + [track.length]
        let sections = ids.enumerated().map { index, id in
            let choice = choices[id] ?? .init(mode: mode, speedMPH: speed)
            return RouteTravelSection(id: id, startMetres: boundaries[index], endMetres: boundaries[index + 1], mode: choice.mode, speedMPH: choice.speedMPH)
        }
        let spans = sections.map {
            RoutePathSpan(startMetres: $0.startMetres, endMetres: $0.endMetres, source: .apple($0.mode.routeNetwork))
        }
        let source = RouteDirectionsPolicy.itinerarySource(spans.map(\.source))
        return [PlannedRoute(name: end.name, origin: start, destination: end, coordinates: points,
            track: track, source: source, distance: track.length, notices: [], appleTravelTime: nil,
            instructions: [.init(id: 0, text: "Fixture turn", endDistance: track.length)], calculatedAt: Date(),
            stops: routeStops, storedMode: mode, travelSections: sections, pathSpans: spans)]
    }
    let trip: SavedTrip

    init() {
        var route = ValidationFixture.route
        route.stops = [RouteStop(name: "Test cafe", metres: route.track.length / 3, waitSeconds: 90),
                       RouteStop(name: "Test pond", metres: route.track.length * 2 / 3, waitSeconds: 30)]
        var saved = route.savedTrip(name: "Test saved walk", mode: .walk, speed: 1.4, smooth: true, arrival: .stay)
        saved.source = .apple(.walking)
        trip = saved
    }

    func savedTripWithMixedFirstLeg() -> SavedTrip {
        var mixed = trip
        let length = ValidationFixture.route.track.length
        let boundaries = [0, length / 6, length / 3, length * 2 / 3, length]
        let choices: [RouteLegChoice] = [
            .init(mode: .walk, speedMPH: 1.4), .init(mode: .drive, speedMPH: 23),
            .init(mode: .walk, speedMPH: 1.4), .init(mode: .walk, speedMPH: 1.4)
        ]
        mixed.travelSections = choices.enumerated().map { index, choice in
            RouteTravelSection(id: UUID(), startMetres: boundaries[index], endMetres: boundaries[index + 1],
                               mode: choice.mode, speedMPH: choice.speedMPH)
        }
        return mixed
    }

    func waitForDirections() async {
        for _ in 0..<100 where planner.isLoading { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func check(_ condition: Bool, _ message: String, failures: inout [String]) {
        if !condition { failures.append(message) }
    }

    private func checkNextRoute(session: SpoofSession, failures: inout [String]) {
        let count = requests.count
        var route = ValidationFixture.route
        route.stops = trip.stops
        let length = route.track.length
        let limits = RoadSpeedProfile(date: 20260810, zones: [
            .init(start: 0, end: length / 2, metresPerSecond: 11)
        ])
        let gap = RoadSpeedProfile.Span(start: length / 2, end: length, metresPerSecond: nil)
        route.roadLimits = limits.settingStretchMPH(19, for: gap, length: length)
        route.mapCheck = .matched
        route.manualDriveMPH = 41
        var chosen = PreparedRoute.storedPath(route, mode: .drive, speedMPH: 30,
            smoothMovement: true, arrival: .repeatTrip, editingTripID: nil)
        let next = NextRoutePlan(prepared: chosen, waitSeconds: 15, automatically: true)
        planner.edit(next.prepared)
        check(planner.selectedRoute?.geometry === route.geometry && planner.selectedID == route.id
                && planner.selectedRoute?.roadLimits?.stretchMPH(at: length * 0.75) == 19
                && planner.selectedRoute?.manualDriveMPH == 41 && planner.selectedRoute?.mapCheck == .matched,
              "Reopening the next route replaced its path or lost driving settings", failures: &failures)
        check(planner.editingTripID == nil && planner.draftArrival == .repeatTrip && planner.draftSmoothMovement
                && planner.draftSpeedMPH == 30 && planner.editableWaypoints == chosen.waypoints,
              "An unsaved next route changed its identity, movement or waits", failures: &failures)
        chosen.editingTripID = trip.id
        chosen.nextRoute = next
        let linked = NextRoutePlan(prepared: chosen, waitSeconds: 0, automatically: false)
        planner.edit(linked.prepared)
        check(planner.editingTripID == trip.id && planner.draftNextRoute == nil && requests.count == count,
              "The next route lost its saved ID, queued a third departure or requested directions", failures: &failures)
        var unmapped = route
        unmapped.roadLimits = nil
        unmapped.setActiveDriveMPH(42, mode: .drive)
        let edit = unmapped.draftForEditing(in: session)
        check(edit.speedMPH == 90 && edit.route.manualDriveMPH == nil && unmapped.manualDriveMPH == 42
                && edit.route.geometry === route.geometry,
              "Editing an unmapped route saved a temporary target or rebuilt its path", failures: &failures)
        let mixed = savedTripWithMixedFirstLeg().plannedRoute
        let first = mixed?.plannedStart(in: session)
        check(first == RouteLegChoice(mode: .walk, speedMPH: 1.4),
              "Saving a mixed route during Drive lost its first movement", failures: &failures)
    }

    private func checkPauseDirections(_ split: SavedTrip, failures: inout [String]) async {
        enum Edit: CaseIterable { case reorder, swap, refresh, moveStart }
        for edit in Edit.allCases {
            planner.useSaved(split)
            planner.addPathStop(name: "Jog", fraction: 0.25, wait: 20)
            let stops = planner.editableWaypoints
            guard stops.count == 3, let route = planner.selectedRoute else {
                failures.append("Missing added pause")
                return
            }
            let count = requests.count
            let pause = stops[0].id
            let expected = RouteLegChoice(mode: .run, speedMPH: 7)
            check(planner.sectionChoice(for: pause, defaultMode: .walk) == expected,
                  "Pause did not show its incoming movement", failures: &failures)
            switch edit {
            case .reorder:
                planner.reorderWaypoints([stops[1].id, pause, stops[2].id], routeID: route.id, generation: planner.generation)
            case .swap: planner.swap(mode: .walk)
            case .refresh: planner.rebuild(mode: .walk)
            case .moveStart:
                let start = RoutePoint(latitude: route.origin.coordinate.latitude + 0.001,
                                       longitude: route.origin.coordinate.longitude)
                planner.applyMapEdit(origin: start, destination: RoutePoint(route.destination.coordinate), stops: stops, mode: .walk)
            }
            await waitForDirections()
            let target = edit == .swap ? RouteLegChoice.destinationID : pause
            check(requests.count == count + 1 && requests.last?.choices[target] == expected
                    && planner.selectedRoute?.stops.first(where: { $0.id == pause })?.waitSeconds == 20,
                  "Changing the route lost the new pause's movement or wait during \(edit)", failures: &failures)
        }

        // Driving roads at E-bike pace, with a final leg explicitly changed
        // to running directions. Swap must reverse the path choices as well.
        var route = ValidationFixture.route
        let middle = route.track.length / 2
        let stop = RouteStop(name: "Transfer", metres: middle, waitSeconds: 15)
        route.stops = [stop]
        let end = RouteLegChoice.destinationID
        route.travelSections = [
            .init(id: stop.id, startMetres: 0, endMetres: middle, mode: .eBike, speedMPH: 13),
            .init(id: end, startMetres: middle, endMetres: route.track.length, mode: .run, speedMPH: 7)
        ]
        var plan = PreparedRoute.storedPath(route, mode: .eBike, speedMPH: 13,
            smoothMovement: false, arrival: .stay, editingTripID: nil)
        plan.directions = DraftDirections(preferred: .drive, editedLegs: [end])
        planner.edit(plan)
        planner.swap(mode: .eBike)
        await waitForDirections()
        check(requests.last?.choices[stop.id]?.mode == .run && requests.last?.choices[end]?.mode == .drive
                && planner.selectedRoute?.travelSections.map(\.speedMPH) == [7, 13],
              "Swap failed to reverse an explicit path independently of movement", failures: &failures)
    }

    private func checkMapsImport(failures: inout [String]) async {
        planner.useSaved(trip)
        let savedID = planner.selectedID
        let route = ValidationFixture.route
        let transfer = RoutePlace(name: "North entrance to the neighborhood station",
                                  coordinate: route.track.point(at: route.track.length / 2).coordinate)
        let places = [route.origin, transfer, route.destination]
        let walk = RouteLegChoice(mode: .walk, speedMPH: 3.7)
        let drive = RouteLegChoice(mode: .drive, speedMPH: 32)
        let mixed = MapsImportMovement(standard: drive, overrides: [1: walk])
        let before = requests.count
        planner.importDirections(Array(places.prefix(2)), movement: .init(standard: drive, overrides: [2: walk]))
        check(planner.selectedID == savedID && !planner.isLoading && requests.count == before,
              "An invalid import replaced the saved draft", failures: &failures)
        fail = true
        planner.importDirections(places, movement: mixed)
        await waitForDirections()
        fail = false
        check(planner.canRestorePreviousRoute && planner.editingTripID == nil,
              "Failed import lost draft recovery or retained overwrite authority", failures: &failures)
        planner.restorePreviousRoute()
        check(planner.selectedID == savedID && planner.editingTripID == trip.id,
              "Import recovery lost the original route identity", failures: &failures)
        planner.importDirections(places, movement: mixed)
        await waitForDirections()
        if let stop = planner.waypoints.first {
            let expected = [stop.id: walk, RouteLegChoice.destinationID: drive]
            check(stop.name == transfer.name && stop.waitSeconds == 0 && planner.editingTripID == nil
                  && requests.count == before + 2 && requests.last?.choices == expected
                  && planner.draftMode == walk.mode && planner.draftSpeedMPH == walk.speedMPH,
                  "Mixed import lost its reviewed places or incoming choices", failures: &failures)
            planner.rebuild(mode: planner.draftMode)
            await waitForDirections()
            check(requests.last?.choices == expected && requests.count == before + 3,
                  "Refresh directions reset the reviewed legs", failures: &failures)
        } else { failures.append("Mixed import lost its stop") }
        planner.discardDraft()
        planner.importDirections([transfer, route.destination], movement: .init(standard: drive))
        await waitForDirections()
        check(planner.waypoints.isEmpty && planner.sectionChoices.isEmpty && planner.origin?.name == transfer.name
              && planner.draftMode == .drive && !planner.draftSmoothMovement && planner.editingTripID == nil,
              "The next shared place inherited previous route choices", failures: &failures)
    }

    /// Two 36-byte map files leave a gap around the directions driver’s middle
    /// vertex. Write them through the production importer in this disposable app.
    /// The subsequent planner action has only the cache, not these source files.
    private func prepareRoadMaps() async throws -> Bool {
        let track = RouteTrack([
            RoutePoint(latitude: 37.801, longitude: -122.349),
            RoutePoint(latitude: 37.802, longitude: -122.345),
            RoutePoint(latitude: 37.801, longitude: -122.341)
        ])!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Adjacent 0.005° cells starting at 37.800, -122.350. Speeds are
        // hundredths of km/h corresponding to 25 and 55 mph.
        let records = [[900, 975, 3700, 1675, 4023, 0], [1300, 1675, 4100, 975, 8851, 0]]
        var urls: [URL] = []
        for (index, record) in records.enumerated() {
            let url = directory.appendingPathComponent("\(index).elspeeds")
            var data = Data("ELSPRD01".utf8)
            let key = 25_560 * 72_000 + 11_530 + index
            for word in [20261212, 1, key, 0] {
                withUnsafeBytes(of: UInt32(word).littleEndian) { data.append(contentsOf: $0) }
            }
            for word in record {
                withUnsafeBytes(of: Int16(word).littleEndian) { data.append(contentsOf: $0) }
            }
            try data.write(to: url)
            urls.append(url)
        }
        let files = RoadLimitFiles(workspace: AppDataWorkspace.shared.context)
        guard RoadLimitMap.hasRust, let result = try await files.match(track, importing: urls) else { return false }
        return files.savedCount == 2 && result.zones.map { Int(($0.metresPerSecond * 360).rounded()) } == [4023, 8851]
            && result.limit(at: track.length / 2) == nil && (0.60...0.75).contains(result.coveredMetres / track.length)
    }

    func exercise(session: SpoofSession) async {
        var failures: [String] = []
        session.setSpeedMPH(1.5, for: .walk)
        session.setUsualSpeedMPH(4.5, for: .walk)
        session.setUsualSpeedMPH(85, for: .drive)
        session.setUsualSpeedMPH(31, for: .eBike)
        check(session.speedMPH(for: .walk) == 1.5, "Changing defaults changed the current speed", failures: &failures)
        session.changeTravelMode(.drive, keepCurrentPath: true)
        check(session.speedMPH(for: .drive) == 85, "Drive used a cached speed", failures: &failures)
        session.setSpeedMPH(90, for: .drive)
        check(session.speedMPH(for: .drive) == 90 && abs(session.cruiseSpeed(for: .drive) - 40.2336) < 0.0001,
              "Drive engine did not use 90 mph", failures: &failures)
        checkNextRoute(session: session, failures: &failures)
        session.changeTravelMode(.eBike, keepCurrentPath: true)
        check(session.speedMPH(for: .eBike) == 31, "E-bike used a cached speed", failures: &failures)
        session.changeTravelMode(.walk, keepCurrentPath: true)

        planner.discardDraft()
        planner.useCustom(ValidationFixture.points, source: .drawn)
        planner.initializeDraftIfNeeded(mode: .walk, speedMPH: session.usualSpeedMPH(for: .walk), smoothMovement: false)
        check(planner.draftSpeedMPH == 4.5, "New drawn draft ignored Usual speeds", failures: &failures)
        planner.discardDraft()
        planner.initializeDraftIfNeeded(mode: .drive, speedMPH: session.usualSpeedMPH(for: .drive), smoothMovement: false)
        check(planner.draftSpeedMPH == 85, "New planned draft ignored Usual speeds", failures: &failures)

        planner.useSaved(trip)
        planner.initializeDraftIfNeeded(mode: .drive, speedMPH: 85, smoothMovement: false)
        check(planner.draftSpeedMPH == 1.4 && planner.draftMode == .walk && planner.draftSmoothMovement,
              "Saved settings were overwritten", failures: &failures)
        let originalID = planner.selectedID
        let stops = planner.waypoints
        let origin = RoutePoint(planner.origin!.coordinate), destination = RoutePoint(planner.destination!.coordinate)
        planner.setSectionChoice(.init(mode: .drive, speedMPH: 85), for: stops[0].id, defaultMode: .walk, pathChoice: .keepCurrent)
        check(requests.isEmpty && planner.selectedID == originalID, "Keeping a saved path requested directions", failures: &failures)
        planner.useSaved(trip)
        planner.setSectionChoice(.init(mode: .drive, speedMPH: 90), for: stops[0].id, defaultMode: .walk, pathChoice: .recalculate)
        await waitForDirections()
        check(requests.count == 1 && requests.last?.choices[stops[0].id]?.speedMPH == 90,
              "Saved leg did not request the chosen directions", failures: &failures)
        if let recalculated = planner.selectedRoute {
            let cafeID = stops[0].id
            check(recalculated.source == .mixedModes, "A driving leg and walking legs need a mixed route summary", failures: &failures)
            check(recalculated.pathFamily(to: cafeID) == "Drive path"
                    && planner.pathAlternative?.actionTitle(for: cafeID) == "Restore previous Walk/Run path",
                  "Mixed itinerary labeled the leg by movement or route-wide source", failures: &failures)
            check(recalculated.track.points != trip.points && planner.pathAlternative?.legID == cafeID,
                  "Leg recalculation did not preserve an identifiable earlier path", failures: &failures)
            planner.setWait(cafeID, seconds: 110)
            planner.renameRoute("Edited route")
            let requestCount = requests.count
            let newSpeed = RouteLegChoice(mode: .drive, speedMPH: 52)
            planner.switchDraftPath(movement: newSpeed, for: cafeID)
            check(planner.selectedRoute?.track.points == trip.points && planner.selectedRoute?.source == trip.source
                    && planner.selectedRoute?.instructions == trip.instructions && planner.selectedRoute?.name == "Edited route"
                    && planner.selectedRoute?.stops.map(\.metres) == trip.stops.map(\.metres)
                    && planner.selectedRoute?.stops.first?.waitSeconds == 110 && planner.editingTripID == trip.id
                    && planner.sectionChoice(for: cafeID, defaultMode: .walk) == newSpeed,
                  "Restoring lost geometry, route identity, or current edits", failures: &failures)
            check(planner.selectedRoute?.travelSections.first?.id == cafeID
                    && planner.selectedRoute?.travelSections.first?.speedMPH == 52
                    && planner.selectedRoute?.travelSections.last?.mode == .walk,
                  "Restoring did not remap only the changed movement onto the earlier path", failures: &failures)
            check(planner.prepareSelectedRoute(mode: .walk, speedMPH: 1.4, smoothMovement: true),
                  "Could not prepare restored route", failures: &failures)
            planner.discardDraft()
            planner.editPreparedRoute()
            check(planner.pathAlternative?.isPrevious == false, "Reopening discarded the recalculated path", failures: &failures)
            check(planner.selectedRoute?.pathFamily(to: cafeID) == "Walk/Run path"
                    && planner.pathAlternative?.actionTitle(for: cafeID) == "Use recalculated Drive path",
                  "Restoring geometry lost the path family", failures: &failures)
            planner.switchDraftPath()
            check(planner.selectedID == recalculated.id && planner.selectedRoute?.track.points == recalculated.track.points
                    && planner.selectedRoute?.instructions == recalculated.instructions && planner.selectedRoute?.source == recalculated.source
                    && planner.selectedRoute?.stops.first?.waitSeconds == 110 && planner.selectedRoute?.travelSections.first?.id == cafeID
                    && planner.selectedRoute?.travelSections.first?.speedMPH == 52 && requests.count == requestCount,
                  "Redo lost recalculated geometry, current speed or stop edits, or requested fresh directions", failures: &failures)
            let previousPathID = planner.pathAlternative?.selectedID
            fail = true
            planner.setSectionChoice(.init(mode: .run, speedMPH: 6), for: cafeID, defaultMode: .walk)
            await waitForDirections()
            check(planner.error != nil && planner.canRestorePreviousRoute && requests.count == requestCount + 1,
                  "Failed leg directions did not retain draft recovery", failures: &failures)
            planner.restorePreviousRoute()
            check(planner.selectedID == recalculated.id && planner.selectedRoute?.track.points == recalculated.track.points
                    && planner.pathAlternative?.selectedID == previousPathID
                    && planner.selectedRoute?.stops.first?.waitSeconds == 110
                    && planner.sectionChoice(for: cafeID, defaultMode: .walk) == newSpeed,
                  "Recovering failed leg directions lost previous geometry, history or movement", failures: &failures)
            fail = false
            planner.discardPreparedRoute()
        } else { failures.append("Missing recalculated leg path") }

        planner.useSaved(trip)
        planner.recalculateAllLegs(using: .init(mode: .eBike, speedMPH: 31))
        await waitForDirections()
        if let request = requests.last {
            check(request.mode == .eBike && request.speed == 31 && request.choices.count == 3 && request.choices.values.allSatisfy { $0.mode == .eBike && $0.speedMPH == 31 },
                  "Recalculation lost all-leg mode or speed", failures: &failures)
            check(request.stops == stops && RoutePoint(request.start.coordinate) == origin && RoutePoint(request.end.coordinate) == destination,
                  "Recalculation changed places, order, IDs or waits", failures: &failures)
        } else { failures.append("No recalculation request") }
        check(planner.editingTripID == trip.id && planner.selectedRoute?.name == trip.name && planner.draftSmoothMovement,
              "Recalculation lost the saved identity, name or smoothing", failures: &failures)
        check(trip.mode == .walk && trip.speedMPH == 1.4, "Library value mutated", failures: &failures)
        planner.switchDraftPath()
        check(planner.selectedRoute?.track.points == trip.points && planner.draftMode == .eBike
                && planner.selectedRoute?.travelSections.map(\.id) == stops.map(\.id) + [RouteLegChoice.destinationID]
                && planner.selectedRoute?.travelSections.allSatisfy { $0.mode == .eBike && $0.speedMPH == 31 } == true,
              "All-leg restore lost the selected movement or incoming leg IDs", failures: &failures)
        planner.addPathStop(name: "Different itinerary", fraction: 0.25, wait: 15)
        check(planner.pathAlternative == nil, "An itinerary edit retained stale geometry", failures: &failures)

        planner.useSaved(trip)
        let previousID = planner.selectedID
        fail = true
        planner.recalculateAllLegs(using: .init(mode: .drive, speedMPH: 85))
        await waitForDirections()
        check(planner.error != nil && planner.canRestorePreviousRoute, "Failure lost the recovery action", failures: &failures)
        planner.restorePreviousRoute()
        check(planner.selectedID == previousID && planner.editingTripID == trip.id && planner.waypoints == stops && planner.draftMode == .walk && planner.draftSpeedMPH == 1.4 && planner.usesStoredPath,
              "Failure restore lost saved path or settings", failures: &failures)
        fail = false
        planner.recalculateAllLegs(using: .init(mode: .drive, speedMPH: 85))
        planner.discardDraft()
        try? await Task.sleep(for: .milliseconds(100))
        check(planner.selectedRoute == nil && !planner.isLoading, "Canceled directions replaced the discarded draft", failures: &failures)

        // Split section IDs are not necessarily the IDs of their destination
        // stops. Reopening and reversing must retain each leg's actual choice.
        var mixed = trip
        let length = trip.plannedRoute!.track.length
        let boundaries = [0.0, length / 3, length * 2 / 3, length]
        let choices: [RouteLegChoice] = [.init(mode: .walk, speedMPH: 1.4),
            .init(mode: .drive, speedMPH: 23), .init(mode: .eBike, speedMPH: 15)]
        mixed.travelSections = choices.enumerated().map { index, choice in
            RouteTravelSection(id: UUID(), startMetres: boundaries[index], endMetres: boundaries[index + 1],
                               mode: choice.mode, speedMPH: choice.speedMPH)
        }
        planner.useSaved(mixed)
        let targets = stops.map(\.id) + [RouteLegChoice.destinationID]
        for (id, choice) in zip(targets, choices) {
            check(planner.sectionChoices[id] == choice, "Reopened split section lost its leg choice", failures: &failures)
        }
        planner.swap(mode: .walk)
        await waitForDirections()
        let reversedTargets = stops.reversed().map(\.id) + [RouteLegChoice.destinationID]
        for (id, choice) in zip(reversedTargets, choices.reversed()) {
            check(requests.last?.choices[id] == choice, "Swap lost a reopened leg's mode or speed", failures: &failures)
        }

        // Add a pause inside a split incoming leg. This new stop has no explicit
        // choice yet; editing a different leg must backfill its trailing mode.
        var split = mixed
        split.travelSections = [
            .init(id: UUID(), startMetres: 0, endMetres: length / 8, mode: .walk, speedMPH: 3),
            .init(id: UUID(), startMetres: length / 8, endMetres: length / 3, mode: .run, speedMPH: 7)
        ] + Array((mixed.travelSections ?? []).dropFirst())
        planner.useSaved(split)
        planner.addPathStop(name: "Split pause", fraction: 0.25, wait: 20)
        if let pause = planner.waypoints.first(where: { $0.name == "Split pause" }),
           let geometry = planner.selectedRoute?.track.points {
            check(planner.sectionChoices[pause.id] == nil, "Split-pause regression did not exercise missing choice", failures: &failures)
            let beforeRequests = requests.count
            planner.setSectionChoice(.init(mode: .eBike, speedMPH: 18), for: RouteLegChoice.destinationID,
                                     defaultMode: .walk, pathChoice: .keepCurrent)
            check(planner.sectionChoices[pause.id] == RouteLegChoice(mode: .run, speedMPH: 7),
                  "Editing another leg backfilled the split pause with its first fragment", failures: &failures)
            check(planner.selectedRoute?.track.points == geometry && requests.count == beforeRequests,
                  "Choice backfill changed geometry or requested new directions", failures: &failures)
        } else { failures.append("Split pause fixture missing") }
        await checkPauseDirections(split, failures: &failures)

        planner.useSaved(trip)
        planner.addPathStop(name: "Added pause", fraction: 0.5, wait: 45)
        check(planner.waypoints.count == stops.count + 1 && planner.waypoints.contains { $0.name == "Added pause" && $0.waitSeconds == 45 },
              "Added path pause did not reach the planner waypoints", failures: &failures)
        check(planner.prepareSelectedRoute(mode: .walk, speedMPH: 1.4, smoothMovement: true)
                && planner.preparedRoute?.waypoints.count == stops.count + 1,
              "Preview lost the added pause", failures: &failures)
        planner.discardPreparedRoute()

        var longRoute = ValidationFixture.route
        longRoute.stops = (1...9).map { index in
            RouteStop(name: "Pause \(index)", metres: longRoute.track.length * Double(index) / 10, waitSeconds: 30)
        }
        let longTrip = longRoute.savedTrip(name: "Nine pauses", mode: .walk, speed: 3, smooth: false, arrival: .stay)
        planner.useSaved(longTrip)
        let longID = planner.selectedID
        let longStops = planner.editableWaypoints
        let longStart = RoutePoint(longRoute.origin.coordinate), longEnd = RoutePoint(longRoute.destination.coordinate)
        let requestCount = requests.count
        planner.applyMapEdit(origin: longStart, destination: longEnd, stops: longStops, mode: .walk)
        check(planner.error == nil && planner.selectedID == longID && planner.editingTripID == longTrip.id && requests.count == requestCount,
              "Accepting an unchanged nine-pause map rejected or rebuilt the path", failures: &failures)
        let changedStart = RoutePoint(latitude: longStart.latitude + 0.001, longitude: longStart.longitude)
        planner.applyMapEdit(origin: changedStart, destination: longEnd, stops: longStops, mode: .walk)
        check(planner.error != nil && planner.selectedID == longID && planner.editableWaypoints == longStops
                && RoutePoint(planner.origin!.coordinate) == longStart && requests.count == requestCount,
              "Over-limit map edit mutated the existing route before rejection", failures: &failures)
        let leg = longStops[0].id
        let originalChoices = planner.sectionChoices
        let originalPoints = planner.selectedRoute?.track.points
        let generation = planner.generation
        for operation in [
            { self.planner.swap(mode: .walk) },
            { self.planner.rebuild(mode: .walk) },
            { self.planner.plan(to: longRoute.origin, defaultOrigin: longRoute.destination, mode: .walk) }
        ] {
            planner.error = nil
            operation()
            check(planner.error?.contains("eight stops") == true && planner.generation == generation
                    && !planner.isLoading && planner.selectedID == longID && planner.editingTripID == longTrip.id
                    && planner.editableWaypoints == longStops && planner.sectionChoices == originalChoices
                    && planner.selectedRoute?.track.points == originalPoints && requests.count == requestCount,
                  "A directions request changed the nine-pause route before rejecting it", failures: &failures)
            check(planner.origin.map { RoutePoint($0.coordinate) } == longStart
                    && planner.destination.map { RoutePoint($0.coordinate) } == longEnd,
                  "Rejecting directions changed the stored endpoints", failures: &failures)
        }
        let drive = RouteLegChoice(mode: .drive, speedMPH: 25)
        planner.setSectionChoice(drive, for: leg, defaultMode: .walk)
        check(planner.exceedsDirectionsStopLimit && planner.error?.contains("eight stops") == true
                && planner.selectedID == longID && planner.selectedRoute?.track.points == originalPoints
                && planner.editableWaypoints == longStops && planner.sectionChoices == originalChoices
                && !planner.isLoading && requests.count == requestCount,
              "Over-limit leg directions changed the current path, stops or movement before rejection", failures: &failures)
        planner.setSectionChoice(drive, for: leg, defaultMode: .walk, pathChoice: .keepCurrent)
        check(planner.error == nil && planner.selectedID == longID && planner.selectedRoute?.track.points == originalPoints
                && planner.sectionChoices[leg] == drive && requests.count == requestCount,
              "Keep path did not apply movement on an over-limit route", failures: &failures)
        // Retry the same map edit after following the eight-stop guidance.
        planner.applyMapEdit(origin: changedStart, destination: longEnd, stops: longStops, mode: .walk)
        check(planner.error == "New directions support up to eight stops. Remove stops first, or keep this path."
                && requests.count == requestCount && planner.editableWaypoints == longStops,
              "The rejected map edit did not explain how to recover", failures: &failures)
        let remaining = Array(longStops.dropLast())
        planner.removePathStop(longRoute.stops[8].id)
        check(!planner.exceedsDirectionsStopLimit && planner.editableWaypoints == remaining
                && planner.sectionChoices[longRoute.stops[8].id] == nil
                && planner.selectedRoute?.track.points == originalPoints && requests.count == requestCount,
              "Removing the ninth pause changed the stored path or remaining stops", failures: &failures)
        planner.applyMapEdit(origin: changedStart, destination: longEnd, stops: planner.editableWaypoints, mode: .walk)
        await waitForDirections()
        check(planner.error == nil && !planner.isLoading && planner.editingTripID == longTrip.id
                && requests.count == requestCount + 1 && requests.last?.stops == remaining
                && planner.selectedRoute?.track.points.first == changedStart
                && planner.selectedRoute?.track.points.last == longEnd,
              "Retry after removing one pause failed to apply the map edit once", failures: &failures)
        check(planner.selectedRoute?.stops.map(\.id) == remaining.map(\.id)
                && planner.selectedRoute?.stops.map(\.waitSeconds) == remaining.map(\.waitSeconds)
                && planner.sectionChoices[leg] == drive && planner.selectedRoute?.travelSections.first?.speedMPH == 25,
              "Retry after removing one pause lost stops, waits or movement settings", failures: &failures)
        await checkMapsImport(failures: &failures)
        planner.useSaved(trip)
        if ValidationFixture.scenario == "route-editing-limits" {
            do {
                let valid = try await prepareRoadMaps()
                check(valid, "Two-region offline match failed", failures: &failures)
            } catch {
                failures.append("Offline map import failed: \(error)")
            }
        }
        report = failures.isEmpty ? "Passed" : failures.joined(separator: "; ")
    }
}

struct ValidationRouteHarness: View {
    private let narrowDraft = ProcessInfo.processInfo.arguments.contains("--narrow-draft")
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var library: TripLibrary
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var driver = ValidationRouteDriver()
    @State private var started = false
    @State private var showPlanner = false
    @State private var showSettings = false
    @State private var snapshot = "{}"
    @State private var lastID: UUID?

    // Read a fresh instance from disk, not the in-memory object used by Save.
    // This probe only observes the shipping persistence API; it never saves.
    private func refreshSnapshot() {
        let disk = TripLibrary()
        let id = lastID ?? driver.trip.id
        let trip = disk.trips.first { $0.id == id }
        var value: [String: Any] = ["loadError": disk.error ?? "", "count": disk.trips.count,
            "usualWalk": session.usualSpeedMPH(for: .walk), "usualDrive": session.usualSpeedMPH(for: .drive),
            "draftSpeed": driver.planner.draftSpeedMPH, "draftMode": driver.planner.draftMode.rawValue,
            "directionsRequests": driver.requests.count]
        if let trip, let data = try? JSONEncoder().encode(trip),
           let object = try? JSONSerialization.jsonObject(with: data) { value["saved"] = object }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) { snapshot = text }
    }

    private func openSaved(_ id: UUID) {
        guard let trip = TripLibrary().trips.first(where: { $0.id == id }) else {
            driver.report = "Saved trip missing from disk"; return
        }
        lastID = id
        driver.planner.useSaved(trip)
        showPlanner = true
    }

    private func newRoute(drawn: Bool) {
        driver.planner.discardDraft()
        if drawn {
            driver.planner.useCustom(ValidationFixture.points, source: .drawn)
        } else {
            // Same initial draft inputs as the map's new-route action, with
            // deterministic places/directions instead of a remote service.
            driver.planner.initializeNewRouteIfNeeded(session: session, smooth: false)
            driver.planner.plan(to: ValidationFixture.route.destination,
                defaultOrigin: ValidationFixture.route.origin, mode: driver.planner.draftMode)
        }
        driver.planner.savesToLibraryOnCompletion = true
        showPlanner = true
    }

    var body: some View {
        NavigationStack {
            List {
                Text(driver.report).accessibilityIdentifier("validation.routeRules")
                if driver.report == "Passed" {
                    Button("Route defaults") { showSettings = true }
                    Button("New drawn route") { newRoute(drawn: true) }
                    Button("New planned route") { newRoute(drawn: false) }
                    Button("Open saved route") { openSaved(driver.trip.id) }
                    Button("Reopen last saved route") { openSaved(lastID ?? driver.trip.id) }
                    Button("Read saved data") { refreshSnapshot() }
                    Button("Unavailable walk") {
                        session.changeTravelMode(.walk, keepCurrentPath: true)
                        driver.failNextWalk = true
                        newRoute(drawn: false)
                    }
                    Text(snapshot).font(.system(size: 7)).lineLimit(1)
                        .accessibilityIdentifier("validation.savedSnapshot")
                }
            }
            // Keep the test driver's controls reachable while applying the
            // requested text size to the actual planner and its editors below.
            .dynamicTypeSize(ValidationFixture.largeText ? .large : typeSize)
            .navigationTitle("Route validation")
        }
            .sheet(isPresented: $showSettings, onDismiss: refreshSnapshot) {
                NavigationStack {
                    UsualSpeedsSettingsView()
                        .toolbar { ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showSettings = false }
                        } }
                }
            }
            .sheet(isPresented: $showPlanner, onDismiss: {
                lastID = library.lastSavedID ?? lastID
                driver.planner.isPresented = false
                refreshSnapshot()
            }) {
                RoutePlannerSheet().environmentObject(driver.planner)
                    .environment(\.elsepinEditorEmbedded, true)
                    .environment(\.dynamicTypeSize, ValidationFixture.largeText ? .accessibility5 : typeSize)
                    .frame(maxWidth: narrowDraft ? 320 : .infinity)
            }
            .task {
                guard !started else { return }; started = true
                preferences.speedUnit = .mph
                await driver.exercise(session: session)
                var seed = ValidationFixture.scenario == "route-editing-mixed" ? driver.savedTripWithMixedFirstLeg() : driver.trip
                if narrowDraft {
                    seed.stops[0].name = "Riverside Conservatory Terrace"
                    seed.stops[1].name = "Waterfront Observatory Gardens"
                    let ids = seed.stops.map(\.id) + [RouteLegChoice.destinationID]
                    let bounds = [0.0] + seed.stops.map(\.metres) + [ValidationFixture.route.track.length]
                    let speeds = [2.0, 4.0, 3.0]
                    seed.travelSections = ids.indices.map { i in
                        RouteTravelSection(id: ids[i], startMetres: bounds[i], endMetres: bounds[i + 1],
                                           mode: .walk, speedMPH: speeds[i])
                    }
                }
                if ProcessInfo.processInfo.arguments.contains("--starred-saved-route") { seed.favorite = true }
                do { _ = try library.merge([seed]) }
                catch { driver.report = "Could not seed disposable route: \(error)" }
                lastID = driver.trip.id
                refreshSnapshot()
            }
    }
}

/// Opt-in live check with fixed public landmarks. Never use a current or saved place.
struct ValidationCyclingHarness: View {
    @State private var report = "Checking MapKit"

    var body: some View {
        Text(report).accessibilityIdentifier("validation.cyclingResult")
            .task {
                // Apple's cycling directions sample, then a public Irvine pair.
                let ny = await check("NY", from: .init(latitude: 40.77396, longitude: -73.97097),
                                     to: .init(latitude: 40.7528, longitude: -73.97715), mode: .cycle)
                let ca = await check("CA", from: .init(latitude: 33.68525, longitude: -117.8263),
                                     to: .init(latitude: 33.6814, longitude: -117.8004), mode: .eBike)
                report = "Complete · " + ny + " · " + ca
            }
    }

    @MainActor private func check(_ name: String, from origin: CLLocationCoordinate2D,
                                  to destination: CLLocationCoordinate2D, mode: TravelMode) async -> String {
        do {
            let routes = try await RouteBuilder.mapRoutes(from: RoutePlace(name: "Start", coordinate: origin),
                to: RoutePlace(name: "End", coordinate: destination), mode: mode)
            guard let route = routes.first, route.track.length > 100, route.supports(mode) else {
                return name + " invalid route"
            }
            switch route.source {
            case .apple(.cycling), .mixedCyclingWalking:
                return "\(name) ride \(route.source.title) · \(routes.count) options"
            case .walkingForCycling(fallback: true):
                // Only run these comparisons on the two fixed public pairs.
                // No probe can replace the production result or satisfy "ride".
                var observations = [name + " walking"]
                for variant in ["basic", "depart", "any"] {
                    try Task.checkCancellation()
                    let request = MKDirections.Request()
                    request.transportType = variant == "any" ? .any : .cycling
                    request.source = RouteBuilder.directionsItem(origin)
                    request.destination = RouteBuilder.directionsItem(destination)
                    if variant == "depart" { request.departureDate = Date() }
                    request.requestsAlternateRoutes = variant == "any"
                    do {
                        let reply = try await RouteDirectionsRequest(request).calculate(seconds: 6)
                        let modes = reply.routes.map { route in
                            let steps = Set(route.steps.filter { $0.distance > 0 }.map { $0.transportType.rawValue })
                            return "\(route.transportType.rawValue) steps \(steps.sorted())"
                        }.joined(separator: ",")
                        observations.append("\(variant) \(request.transportType.rawValue)→\(modes)")
                    } catch {
                        observations.append("\(variant) error \((error as NSError).code)")
                    }
                }
                return observations.joined(separator: " · ")
            default: return name + " unexpected source"
            }
        } catch {
            let reason = error as NSError
            return "\(name) failed \(reason.domain) \(reason.code)"
        }
    }
}
