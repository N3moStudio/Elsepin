#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Validation fixtures must never compile into a device app")
#endif
import Combine
import CoreFoundation
import SwiftUI
import MapKit
import Network
import OSLog
import UIKit

@MainActor
enum ValidationSpeedSliderTrace {
    struct LateCallback: Encodable {
        let raw, restored, binding: Double
    }

    struct Sample: Encodable {
        var late: [LateCallback] = []
        let phase: String
        let thumb: Double
        let thumbX: Double
        let fingerX: Double?
        let requested: Double
        let binding: Double
    }

    static let enabled = ProcessInfo.processInfo.arguments.contains("--speed-slider-trace")
    private static var samples: [Sample] = []

    static func record(phase: String, slider: UISlider, fingerX: CGFloat?, requested: Double, binding: Double) {
        guard enabled, samples.count < 512 else { return }
        let bounds = slider.bounds
        let track = slider.trackRect(forBounds: bounds)
        let thumb = slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.value)
        let x = bounds.width > 0 ? (thumb.midX - bounds.minX) / bounds.width : -1
        samples.append(Sample(phase: phase, thumb: Double(slider.value), thumbX: Double(x),
                              fingerX: fingerX.map { Double($0) },
                              requested: requested, binding: binding))
    }

    static func lateCallback(raw: Float, restored: Float, binding: Double) {
        guard enabled, let index = samples.indices.last, samples[index].late.count < 512 else { return }
        samples[index].late.append(LateCallback(raw: Double(raw), restored: Double(restored), binding: binding))
    }

    static func drain() -> String {
        defer { samples.removeAll(keepingCapacity: true) }
        guard let data = try? JSONEncoder().encode(samples) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

// Freeze numeric diagnostics once, alongside the independent MapKit samples.
// No extra snapshots or storage writes during movement.
@MainActor
enum ValidationFollowTrace {
    private static var began: TimeInterval?
    private static var samples: [(ms: Int, event: String)] = []
    private(set) static var report = ""

    static func start() {
        began = ProcessInfo.processInfo.systemUptime
        samples.removeAll(keepingCapacity: true)
        report = ""
    }

    static func record(_ event: String, at point: CGPoint? = nil) {
        guard let began, samples.count < 96 else { return }
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - began) * 1000)
        var entry = event
        if let point, (-10000...10000).contains(point.x), (-10000...10000).contains(point.y) {
            entry += "\(Int(point.x.rounded()))/\(Int(point.y.rounded()))"
        }
        samples.append((elapsed, entry))
    }

    static func finish() {
        began = nil
        report = samples.map { "\($0.ms)\($0.event)" }.joined(separator: ",")
    }
}

enum ValidationFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("--elsepin-ui-test")
    static var scenario: String { ProcessInfo.processInfo.environment["ELSEPIN_TEST_SCENARIO"] ?? "idle" }
    static var largeText: Bool { ProcessInfo.processInfo.arguments.contains("--large-text") }
    static var dark: Bool { ProcessInfo.processInfo.arguments.contains("--dark") }
    static var fallback: Bool { ProcessInfo.processInfo.arguments.contains("--accessibility-fallback") }
    static var routeIdentityScenario: Bool { scenario.hasPrefix("route-identity-") }
    static var bookmarkRecovery: Bool {
        enabled && scenario == "home-local-vpn-no-url" && ProcessInfo.processInfo.arguments.contains("--bookmark-recovery")
    }
    static var deferredBookmark: Bool {
        bookmarkRecovery && ProcessInfo.processInfo.arguments.contains("--defer-bookmark-library")
    }
    @MainActor private(set) static var seededRouteID: UUID?
    static var readRoutesAfterRelaunch: Bool {
        routeIdentityScenario && ProcessInfo.processInfo.arguments.contains("--read-saved-routes")
    }

    @MainActor static func storedRoutes() -> String {
        let library = TripLibrary()
        if let error = library.error { return "Library reload failed: \(error)" }
        do {
            let data = try JSONEncoder().encode(library.trips)
            // Never lay out 50 complete routes on top of the map or send
            // all that text uncompressed on every accessibility query.
            if scenario == "route-identity-full" {
                let compact = try (data as NSData).compressed(using: .lzfse) as Data
                return "lzfse:" + compact.base64EncodedString()
            }
            return String(decoding: data, as: UTF8.self)
        }
        catch { return "Library snapshot failed: \(error)" }
    }
    static var nativeGPXRoundTrip: Bool { scenario == "home-solid-gpx-round-trip" }
    static var directWiFiTest: Bool {
        ["direct-wifi-accepted", "direct-wifi-unavailable",
         "direct-wifi-no-reply", "direct-wifi-pairing-rejected"].contains(scenario)
    }
    static var nativeGPXFiles: ValidationNativeGPX.FileSet? {
        switch scenario {
        case "home-solid-gpx-sizes": .sizes
        case "home-solid-gpx-malformed": .malformed
        case "home-solid-gpx-generic-data": .genericData
        default: nil
        }
    }
    static var joystickViewport: Bool {
        scenario == "held-location" && ProcessInfo.processInfo.arguments.contains("--joystick-viewport")
    }
    static var firstLaunch: Bool { scenario == "first-launch" }
    static var drawnRoute: Bool { scenario == "drawn-route" }
    static var routeReconnect: Bool { scenario == "route-reconnect" }
    // The same drive exercises both existing observers. Neither changes the clock.
    static var routeSpeedChanges: Bool { scenario == "route-pace-speed-changes" }

    @MainActor private static func seedDriveSpeedChanges() {
        let latitudes = [40.7700, 40.7715, 40.7735, 40.7745, 40.7760, 40.7778]
        let points = latitudes.map { CLLocationCoordinate2D(latitude: $0, longitude: -73.981) }
        var route = makeRoute(points, start: "Museum Mile", end: "Riverside Park")
        let distances = route.track.cumulative
        let speeds = [35.0, 45, 25, 35, 45]
        let names = ["Garden", "Gallery", "Bridge", "Test four-second stop"]
        let stops = names.indices.map {
            RouteStop(name: names[$0], metres: distances[$0 + 1], waitSeconds: $0 == 3 ? 4 : 0)
        }
        route.stops = stops
        route.travelSections = speeds.indices.map {
            RouteTravelSection(id: $0 < stops.count ? stops[$0].id : RouteLegChoice.destinationID,
                               startMetres: distances[$0], endMetres: distances[$0 + 1],
                               mode: .drive, speedMPH: speeds[$0])
        }
        guard TripLibrary().save(route: route, name: paceTripName, mode: .drive,
                                 speed: speeds[0], smooth: true, favorite: true) else {
            preconditionFailure("Could not seed the saved drive with speed changes")
        }
    }

    static var routePace: Bool { scenario == "route-pace" || routePaceSteady || routePaceDwell || routeChain || routeLoop }
    static var routePaceSteady: Bool { scenario == "route-pace-steady" || routeHeld || routeSpeedChanges }
    static var routeHeld: Bool { scenario == "route-pace-held" }
    static var routePaceDwell: Bool { scenario == "route-pace-dwell" || routePausedStop || routeSpeedChanges }
    static var routePausedStop: Bool { scenario == "route-paused-stop" }
    static var routeLoop: Bool { scenario == "route-pace-loop" }
    static var routeChainOverlap: Bool { scenario == "route-pace-next-overlap" }
    // Touch-down alone does not prove that the button ran, or that the
    // confirmation appeared. Read this separately from adapter writes.
    @MainActor static let stopTrace = CurrentValueSubject<String, Never>("")
    @MainActor static func recordStop(_ stage: @autoclosure () -> String) {
        guard routeChainOverlap else { return }
        stopTrace.send(String((stopTrace.value + "/" + stage()).suffix(256)))
    }
    static var routeChain: Bool { scenario == "route-pace-next" || routeChainOverlap }
    static var tracksSessionScene: Bool {
        routePaceDwell || routeChain || routePaceSteady || tightTurns || joystickViewport || routeSeekResult != nil
            || ["moving", "paused", "route-search-coverage", "route-stop-loss",
                "map-pins", "route-camera"].contains(scenario)
    }
    static var routeSeekResult: String? { ProcessInfo.processInfo.environment["ELSEPIN_TEST_SEEK_RESULT"] }
    // Compare actions requested by SwiftUI with the independently sampled
    // MapKit viewport. Only the synthetic tight-turn route enables this trace.
    @MainActor private(set) static var cameraDecisions: [String] = []

    @MainActor static func recordCameraDecision(_ action: MapViewportSafety.RouteFollow, metres: Double, interval: Double) {
        guard cameraDecisions.count < 120, (0...5_000).contains(metres), tightTurns else { return }
        let kind = switch action {
        case .hold: "h"
        case .animate: "a"
        case .recenter: "r"
        }
        cameraDecisions.append("\(Int(metres.rounded()))\(kind)\(Int(interval))")
    }

    static var tightTurns: Bool { scenario == "route-tight-turns" }
    static var tightTurnSpeed: Double {
        let configured = ProcessInfo.processInfo.environment["ELSEPIN_TEST_TIGHT_TURN_MPH"].flatMap(Double.init)
        return configured.flatMap { [25.0, 45, 85, 90].contains($0) ? $0 : nil } ?? 90
    }
    static var tightTurnZoom: Double {
        switch ProcessInfo.processInfo.environment["ELSEPIN_TEST_TIGHT_TURN_CAMERA"] {
        case "wide": return 5000
        case "detail": return 170
        default: return 300
        }
    }
    static var tightTurnFollow: Bool { !ProcessInfo.processInfo.arguments.contains("--fixed-camera") }
    static var mapZoomWorkload: String? {
        let prefix = "home-map-zoom-"
        guard scenario.hasPrefix(prefix) else { return nil }
        return String(scenario.dropFirst(prefix.count))
    }
    static var mapZoomCenter: CLLocationCoordinate2D {
        switch mapZoomWorkload {
        case "pins": CLLocationCoordinate2D(latitude: 45.523, longitude: -122.676)
        case "route": CLLocationCoordinate2D(latitude: 39.742, longitude: -104.991)
        default: CLLocationCoordinate2D(latitude: 42.331, longitude: -83.046)
        }
    }
    static func mapZoomRoute() -> PlannedRoute {
        let center = mapZoomCenter
        let coordinates = (0..<80_000).map { index in
            CLLocationCoordinate2D(latitude: center.latitude + 0.046 + sin(Double(index) / 140) * 0.001,
                                   longitude: center.longitude - 0.04 + Double(index) * 0.000001)
        }
        let track = RouteTrack(coordinates.map { RoutePoint($0) })!
        return PlannedRoute(name: "Synthetic 80,000-point route",
            origin: RoutePlace(name: "Fixture start", coordinate: coordinates[0]),
            destination: RoutePlace(name: "Fixture end", coordinate: coordinates[coordinates.count - 1]),
            coordinates: coordinates, track: track, source: .drawn, distance: track.length,
            notices: [], appleTravelTime: nil, instructions: [], calculatedAt: Date())
    }
    static var stopNetworkPath: StopNetworkPath? {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--stop-cellular") {
            return StopNetworkPath(status: .satisfied, usesCellular: true, usesWiFi: false, usesEthernet: false)
        }
        if arguments.contains("--stop-wifi") {
            return StopNetworkPath(status: .satisfied, usesCellular: false, usesWiFi: true, usesEthernet: false)
        }
        return nil
    }
    static let reconnectTripName = "Test park loop"
    static let paceTripName = "Test straight drive"
    static let routeReplacementRequest = Notification.Name("com.n3mostudio.elsepin.validation.replace-route")
    static let expireRouteRequest = Notification.Name("com.n3mostudio.elsepin.validation.expire-route")
    static let insertBoundaryStop = Notification.Name("com.n3mostudio.elsepin.validation.insert-boundary-stop")
    static let unreadableTrips = Data("corrupt disposable trips".utf8)
    static var unreadableListKey: String? {
        switch scenario {
        case "backup-unreadable-areas": return StoredAreas.storageKey
        case "backup-unreadable-pins": return StoredPins.storageKey
        default: return nil
        }
    }
    static let unreadableList = Data("[{\"name\":\"Original\"},".utf8)
    static let longName = ProcessInfo.processInfo.arguments.contains("--short-sample") ? "Riverside Walk" : "Test botanical garden walking route beside the riverside observatory and community orchard"
    static let updatedPinAddress = "12 Main Street, New York, NY 10019"
    static let shortPinLayoutAddress = "12 Oak Street"
    static let longPinLayoutAddress = "1842 North Observatory Promenade, Riverside Botanical Garden, West Conservatory Entrance, Lower Hudson River Waterfront, New York, NY 10019"
    static let addressOnlyPinLayoutPoint = CLLocationCoordinate2D(latitude: 40.761, longitude: -73.990)
    static let addressOnlyPinLayoutAddress = "940 North Observatory Promenade, Riverside Botanical Garden, Lower Hudson Waterfront, Reservoir Service Trail, North Arboretum Conservatory, Garden Education Annex, North River Research Campus, Manhattan Waterfront District, New York, NY 10019, Wren Gate"
    static let points = [CLLocationCoordinate2D(latitude: 40.768, longitude: -73.981),
                         CLLocationCoordinate2D(latitude: 40.770, longitude: -73.975),
                         CLLocationCoordinate2D(latitude: 40.779, longitude: -73.970)]
    static let searchCorridorPoints = [-73.981, -73.791, -73.601].map {
        CLLocationCoordinate2D(latitude: 40.770, longitude: $0)
    }
    static var speedResetScope: Bool {
        scenario == "paused" && ProcessInfo.processInfo.arguments.contains("--speed-reset-scope")
    }
    static var liveBoundaryStop: Bool {
        speedResetScope && ProcessInfo.processInfo.arguments.contains("--speed-restore-boundary")
    }

    // A reproducible, synthetic path for UI tests only. The approach starts
    // at the real simulated session sample and ends at the retained join.
    @MainActor static func travelDirections(_ start: RoutePlace, _ end: RoutePlace, _ stops: [TripWaypoint],
                                           _ mode: TravelMode, _ walking: Bool,
                                           _ choices: [UUID: RouteLegChoice], _ speed: Double) async throws -> [PlannedRoute] {
        guard enabled, ["route-identity-travel", "studio-waits", "studio-search"].contains(scenario), stops.isEmpty else { throw TravelEditError.invalidPath }
        let middle = -73.979
        let points = [start.coordinate,
                      CLLocationCoordinate2D(latitude: start.coordinate.latitude, longitude: middle),
                      CLLocationCoordinate2D(latitude: end.coordinate.latitude, longitude: middle), end.coordinate]
        return [makeRoute(points, start: start.name, end: end.name)]
    }

    static var route: PlannedRoute {
        if scenario == "route-identity-travel" {
            return makeRoute([.init(latitude: 40.774, longitude: -73.983),
                              .init(latitude: 40.777, longitude: -73.981),
                              .init(latitude: 40.778, longitude: -73.979)],
                             start: "Westside", end: "Museum Mile")
        }
        if speedResetScope {
            var plan = makeRoute(points, start: "Test garden entrance", end: longName)
            let boundary = plan.track.cumulative[1]
            let length = plan.track.length
            if liveBoundaryStop {
                plan.travelSections = [RouteTravelSection(id: RouteLegChoice.destinationID,
                    startMetres: 0, endMetres: length, mode: .drive, speedMPH: 42)]
                plan.roadLimits = RoadSpeedProfile(date: 20260810, zones: [
                    .init(start: 0, end: length / 2, metresPerSecond: SpeedConversion.metresPerSecond(mph: 25)),
                    .init(start: length / 2, end: length, metresPerSecond: SpeedConversion.metresPerSecond(mph: 35))
                ])
                return plan
            }
            let stop = RouteStop(name: "Intermediate stop", metres: boundary, waitSeconds: 0)
            plan.stops = [stop]
            plan.travelSections = [
                RouteTravelSection(id: stop.id, startMetres: 0, endMetres: boundary, mode: .drive, speedMPH: 42),
                RouteTravelSection(id: RouteLegChoice.destinationID, startMetres: boundary, endMetres: length,
                                   mode: .drive, speedMPH: 51)
            ]
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--speed-restore-legs") { return plan }
            // Keep the original reset fixture at 25 mph until the first stop.
            // The street restoration case changes limits within that same leg.
            let split = arguments.contains("--speed-restore-street") ? boundary / 2 : boundary
            var zones: [RoadSpeedProfile.Zone] = [
                .init(start: 0, end: split, metresPerSecond: SpeedConversion.metresPerSecond(mph: 25))
            ]
            if split < boundary {
                zones.append(.init(start: split, end: boundary, metresPerSecond: SpeedConversion.metresPerSecond(mph: 29)))
            }
            let limits = RoadSpeedProfile(date: 20260810, zones: zones)
            let gap = RoadSpeedProfile.Span(start: boundary, end: length, metresPerSecond: nil)
            guard let edited = limits.settingStretchMPH(19, for: gap, length: length),
                  edited.isValid(length: length) else { preconditionFailure("Invalid drive reset fixture") }
            plan.roadLimits = edited
            return plan
        }
        if tightTurns {
            let locations = [
                CLLocationCoordinate2D(latitude: 40.77, longitude: -73.981),
                CLLocationCoordinate2D(latitude: 40.77, longitude: -73.980855),
                CLLocationCoordinate2D(latitude: 40.77015, longitude: -73.980855),
                CLLocationCoordinate2D(latitude: 40.77015, longitude: -73.955)
            ]
            return makeRoute(locations, start: "Tight turns start", end: "Tight turns destination")
        }
        if scenario == "route-search-coverage" {
            return makeRoute(searchCorridorPoints, start: "Test search start", end: "Test search destination")
        }
        if scenario == "route-directions-step" || scenario == "route-directions-demo" {
            let firstLeg = RoutePoint(points[0]).distance(to: RoutePoint(points[1]))
            let end = firstLeg + RoutePoint(points[1]).distance(to: RoutePoint(points[2]))
            let demo = scenario == "route-directions-demo"
            var route = makeRoute(points, start: demo ? "Riverside Park" : "Test garden entrance",
                             end: demo ? "Hudson Greenway" : longName,
                             source: .apple(.walking), instructions: [
                                RouteInstruction(id: 0, text: "Turn left onto Riverside Walk", endDistance: firstLeg,
                                    isTurnByTurn: true, maneuver: .init(metres: 0, point: RoutePoint(points[0]))),
                                RouteInstruction(id: 1, text: "Turn right onto Observatory Path", endDistance: end,
                                    isTurnByTurn: true, maneuver: .init(metres: firstLeg, point: RoutePoint(points[1]))),
                                RouteInstruction(id: 2, text: "Arrive at the orchard", endDistance: end,
                                    isTurnByTurn: true, maneuver: .init(metres: end, point: RoutePoint(points[2])))
                             ])
            if demo { route.name = "Riverside Walk" }
            return route
        }
        return makeRoute(points, start: "Test garden entrance", end: longName)
    }
    static var replacementRoute: PlannedRoute {
        makeRoute(Array(points.reversed()), start: longName, end: "Test replacement destination")
    }
    @MainActor static func nextRoutePlanner() -> RoutePlanner {
        guard routeChain else { return RoutePlanner() }
        // The synthetic stop and endpoints are off the road network. Keep the
        // editor's actual endpoints and let the normal continuity checks run.
        return RoutePlanner { start, end, stops, _, _, _, _ in
            guard stops.isEmpty else { throw URLError(.badServerResponse) }
            return [makeRoute([start.coordinate, end.coordinate], start: start.name, end: end.name)]
        }
    }
    fileprivate static func makeRoute(_ points: [CLLocationCoordinate2D], start: String, end: String,
                                  source: RoutePathSource = .drawn, instructions: [RouteInstruction] = []) -> PlannedRoute {
        let track = RouteTrack(points.map { RoutePoint($0) })!
        return PlannedRoute(name: end,
            origin: RoutePlace(name: start, coordinate: points[0]),
            destination: RoutePlace(name: end, coordinate: points[points.count - 1]),
            coordinates: points, track: track, source: source, distance: track.length,
            notices: ["Synthetic test path only. These are not verified walking directions."],
            appleTravelTime: nil, instructions: instructions, calculatedAt: Date())
    }
    static var readPinsAfterRelaunch: Bool {
        ["home-solid-pin-layout", "route-search-coverage"].contains(scenario)
            && ProcessInfo.processInfo.arguments.contains("--read-saved-pins")
    }
    static var recentRouteDeletion: Bool {
        scenario == "home-professional-demo" && ProcessInfo.processInfo.arguments.contains("--recent-route-delete")
    }

    /// Make the real history file unavailable for one swipe only. Moving it back
    /// will fail if the app replaced missing history with an unverified payload.
    @MainActor static func interruptRecentRouteAccess(_ session: SpoofSession) async {
        guard recentRouteDeletion else { return }
        precondition(Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation")
        let visits = session.recentRoutes
        precondition(visits.count == 2)
        let file = AppDataWorkspace.file(RecentRouteStore.relativePath)
        let held = file.appendingPathExtension("held")
        do {
            try FileManager.default.moveItem(at: file, to: held)
            for await failed in session.$failedRecentRoute.values where failed != nil {
                precondition(failed == visits.first && session.recentRoutes == visits)
                try FileManager.default.moveItem(at: held, to: file)
                return
            }
        } catch { preconditionFailure("Could not stage history interruption: \(error)") }
    }

    @MainActor static func prepare() {
        guard enabled, Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation" else {
            preconditionFailure("Disposable validation app must be launched explicitly by UI tests")
        }
        if scenario == "map-share" { try? SharedMapInbox.current?.clear() }
        if ProcessInfo.processInfo.arguments.contains("--pending-google-share"),
           let inbox = SharedMapInbox.current {
            let link = SharedMapLink("https://www.google.com/maps/dir/?api=1&origin=40.765,-73.976&destination=40.776,-73.981&travelmode=walking")!
            do {
                try inbox.clear()
                try inbox.save(link)
            } catch { preconditionFailure("Could not prepare the temporary Maps inbox") }
        }
        if readPinsAfterRelaunch || readRoutesAfterRelaunch { return }
        if ProcessInfo.processInfo.arguments.contains("--reset-welcome-installation-lock") {
            do { try WelcomeUseRestriction.resetForValidation() }
            catch { preconditionFailure("Could not reset the disposable welcome lock: \(error)") }
        }
        guard !WelcomeUseRestriction.hasPersistedLock else { return }
        // Only the isolated performance fixture may preserve its seeded sandbox.
        // This avoids counting synthetic data creation as app launch work.
        if scenario == "home-professional-demo",
           ProcessInfo.processInfo.arguments.contains("--preserve-performance-fixture") { return }
        if scenario == "held-location", ProcessInfo.processInfo.arguments.contains("--inspect-pending-clear") {
            // The safety sheet covers the host. Release the adapter from the runner.
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in LocationEngine.releasePendingClear() }
            }, "com.n3mostudio.elsepin.validation.release-clear" as CFString, nil, .deliverImmediately)
        }
        if liveBoundaryStop {
            // Keep Mode & speed open so a second presentation cannot mask stale state.
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in
                    NotificationCenter.default.post(name: ValidationFixture.insertBoundaryStop, object: nil)
                }
            }, insertBoundaryStop.rawValue as CFString, nil, .deliverImmediately)
        }
        if scenario == "route-search-replacement" {
            // The test runner requests the transition while the native dialog is on screen.
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in
                    NotificationCenter.default.post(name: ValidationFixture.routeReplacementRequest, object: nil)
                }
            }, routeReplacementRequest.rawValue as CFString, nil, .deliverImmediately)
        }
        if routeChainOverlap {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in LocationEngine.routeSeekWrite.armDeparture(cancel: false) }
            }, "com.n3mostudio.elsepin.validation.arm-departure" as CFString, nil, .deliverImmediately)
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in LocationEngine.routeSeekWrite.armDeparture(cancel: true) }
            }, "com.n3mostudio.elsepin.validation.arm-cancel" as CFString, nil, .deliverImmediately)
        }
        if scenario == "route-stop-loss" {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                Task { @MainActor in
                    NotificationCenter.default.post(name: ValidationFixture.expireRouteRequest, object: nil)
                }
            }, expireRouteRequest.rawValue as CFString, nil, .deliverImmediately)
        }
        if scenario == "home-solid", ProcessInfo.processInfo.arguments.contains("--preserve-panel-shortcuts") { return }
        // Recreating the Weekend fixture assigns new IDs to a layout that is
        // already installed on the Home Screen.
        if scenario == "widget-home-screen", ProcessInfo.processInfo.arguments.contains("--preserve-widget-test-data") { return }
        if scenario == "backup-settings", ProcessInfo.processInfo.arguments.contains("--preserve-backup-test-data") { return }
        if scenario == "home-backup-legacy-area" || unreadableListKey != nil {
            // Keep the same source identities on relaunch. Only the real import
            // and Recently Deleted actions may write these items to the library.
            let boundary = points.map { RoutePoint($0) }
            let area = NamedArea(id: UUID(uuidString: "F0400000-0000-4000-8000-000000000001")!,
                                 name: "Riverside Gardens and East Gate", points: boundary)
            let date = Date(timeIntervalSince1970: 1_700_000_000)
            let trip = SavedTrip(id: UUID(uuidString: "F0400000-0000-4000-8000-000000000002")!,
                                 name: "Orchard path", mode: .walk, speedMPH: 3, smoothMovement: false,
                                 originName: "South lawn", destinationName: "East gate", points: boundary,
                                 source: .drawn, instructions: [], stops: [], calculatedAt: date, savedAt: date)
            let places = ProcessInfo.processInfo.arguments.contains("--include-review-pin") || unreadableListKey == StoredPins.storageKey
                ? [BackupPlace(name: "New backup pin", latitude: points[2].latitude, longitude: points[2].longitude)] : []
            let backup = LibraryBackup(createdAt: date, places: places, trips: [trip], preferences: nil, areas: [area])
                .selecting([.places, .trips])
            precondition(area.name.count == 31 && backup.isValid)
            do { UIPasteboard.general.string = try String(decoding: backup.encoded(), as: UTF8.self) }
            catch { preconditionFailure("Could not prepare the mixed backup: \(error)") }
            if ProcessInfo.processInfo.arguments.contains("--preserve-backup-test-data") { return }
        }
        if let files = nativeGPXFiles {
            if ProcessInfo.processInfo.arguments.contains("--preserve-gpx-test-data") { return }
            do { try ValidationNativeGPX.prepare(files) }
            catch { preconditionFailure("Could not seed disposable Files GPX: \(error)") }
        }
        if firstLaunch || drawnRoute || scenario == "hold-relaunch", ProcessInfo.processInfo.arguments.contains("--preserve-everyday-test-data") { return }
        // Keep the interrupted route. This scenario also supplies synthetic Wi-Fi for manual Resume.
        if bookmarkRecovery { return }
        // The validation bundle has its own sandbox and no App Group entitlement.
        // Each launch resets fixture data, except when a relaunch checks a saved preference.
        if scenario == "home-professional-demo", ProcessInfo.processInfo.arguments.contains("--preserve-favorites") { return }
        if ProcessInfo.processInfo.arguments.contains("--fresh-local-library-export") {
            // Separate tests and XCTest retries share this disposable app container.
            precondition(Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation")
            for name in ["Elsepin-Library.json", "Elsepin-Library 2.json"] {
                let file = URL.documentsDirectory.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: file.path) {
                    do { try FileManager.default.removeItem(at: file) }
                    catch { preconditionFailure("Could not reset disposable export: \(error)") }
                }
            }
        }
        if scenario == "backup-settings" {
            let manager = FileManager.default
            // A retry must open Files again, even if the previous attempt
            // saved in this disposable app's folder before it failed.
            precondition(Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation")
            for file in [ValidationBackupHarness.observedExportURL,
                         URL.documentsDirectory.appendingPathComponent("Elsepin-Settings.json"),
                         URL.documentsDirectory.appendingPathComponent("Malformed-Validation-Backup.json")]
                where manager.fileExists(atPath: file.path) {
                do { try manager.removeItem(at: file) }
                catch { preconditionFailure("Could not clear the disposable settings export: \(error)") }
            }
            do { try ValidationBackupHarness.prepareMalformedBackup() }
            catch { preconditionFailure("Could not stage malformed backup: \(error)") }
        }
        let defaults = UserDefaults.standard
        let domain = Bundle.main.bundleIdentifier!
        let preserveMapInterface = scenario == "home-solid-pin-layout"
            && ProcessInfo.processInfo.arguments.contains("--preserve-map-interface")
        let savedMapInterface = preserveMapInterface ? defaults.data(forKey: MapInterfacePreferences.defaultsKey) : nil
        if scenario == "home-professional-demo", ProcessInfo.processInfo.arguments.contains("--preserve-interface-scale") {
            if let keys = defaults.persistentDomain(forName: domain)?.keys {
                for key in keys where key != InterfaceScale.defaultsKey {
                    defaults.removeObject(forKey: key)
                }
            }
        } else {
            defaults.removePersistentDomain(forName: domain)
        }
        if wireGuardSetup {
            defaults.set(DevelopmentProvider.wireGuard.rawValue, forKey: DevelopmentProvider.selectionKey)
        } else if localVPNSetup || directWiFiTest || scenario == "hold-relaunch" {
            defaults.set(DevelopmentProvider.localDevVPN.rawValue, forKey: DevelopmentProvider.selectionKey)
        }
        if let savedMapInterface { defaults.set(savedMapInterface, forKey: MapInterfacePreferences.defaultsKey) }
        if ProcessInfo.processInfo.arguments.contains("--afterhours-review") {
            defaults.set(ElsepinVisualStyle.afterhours.rawValue, forKey: ElsepinAppearanceSelection.styleKey)
        }
        if ProcessInfo.processInfo.arguments.contains("--check-in-with-limit") {
            defaults.set(120, forKey: SessionSafety.nextLimitKey)
        }
        if ProcessInfo.processInfo.arguments.contains("--tour-simple") {
            var layout = MapInterfacePreferences()
            layout.mode = .simple
            defaults.set(try? JSONEncoder().encode(layout), forKey: MapInterfacePreferences.defaultsKey)
        }
        if scenario.hasPrefix("home-solid") { defaults.set(false, forKey: "locus.glassPanel") }
        if joystickViewport { defaults.set([TravelMode.drive.rawValue: 90.0], forKey: UsualSpeedRules.preferenceKey) }
        if speedResetScope { defaults.set([TravelMode.drive.rawValue: 31.0], forKey: UsualSpeedRules.preferenceKey) }
        if routeChain {
            // The independent return planner should use Run, not the saved 90 mph drive.
            defaults.set(TravelMode.run.rawValue, forKey: NewRouteDefaults.movementKey)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: support.appendingPathComponent("Locus"))
        try? FileManager.default.removeItem(at: support.appendingPathComponent("SessionState/location-may-remain"))
        UserDefaults.standard.set(false, forKey: "locus.liveActivities")
        UserDefaults.standard.set(false, forKey: "locus.connectionAlerts")
        if mapZoomWorkload == "pins" {
            let center = mapZoomCenter
            // Put all 18 columns and 10 rows in the wide portrait viewport.
            // Offset them north so their symbols stay out of the sampled center crop.
            let pins = (0..<180).map { index in
                SavedPlace(name: "Fixture pin \(index)",
                    latitude: center.latitude + 0.022 + Double(index / 18) * 0.00065,
                    longitude: center.longitude + (Double(index % 18) - 8.5) * 0.002)
            }
            SavedPlace.save(pins, key: "locus.favorites")
        }
        // Zoom workloads use only their own disposable fixtures. The generic
        // map demo seed would put a pin on the empty map and replace all 180
        // benchmark pins. The active route is started after the host appears.
        if mapZoomWorkload != nil || ValidationRecoveryTrace.seeding || scenario == "library-rename-latency" { return }
        if scenario == "deleted-selection" {
            for index in (1...40).reversed() {
                _ = RecentlyDeletedStore.shared.keep(.place(BackupPlace(name: String(format: "Test deleted pin %02d", index),
                    latitude: points[1].latitude, longitude: points[1].longitude)))
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--retained-library-item") {
            // Restoring a pin requires a coordinate that the saved fixtures do not occupy.
            let deletedPoint = points[2]
            guard RecentlyDeletedStore.shared.keep(.place(BackupPlace(name: "Old pin",
                latitude: deletedPoint.latitude, longitude: deletedPoint.longitude))) != nil else {
                preconditionFailure("Could not seed a deleted place for the Library navigation journey")
            }
        }
        if nativeGPXRoundTrip {
            do { guard try ValidationNativeGPX.seedRoundTrip() else { preconditionFailure("Could not save disposable GPX export route") } }
            catch { preconditionFailure("Could not seed disposable GPX export route: \(error)") }
        } else if routeReconnect {
            guard TripLibrary().save(route: route, name: reconnectTripName, mode: .walk,
                                     speed: 1.4, smooth: false, favorite: true) else {
                preconditionFailure("Could not seed the disposable reconnect route")
            }
        } else if routeSpeedChanges {
            seedDriveSpeedChanges()
        } else if routePace {
            // Give the steady fixture time for the 23-second pace window
            // and native Pause/Resume interactions before arrival.
            let steadyLatitudes = routePaceSteady ? [40.770, 40.815, 40.860] : [40.770, 40.785, 40.800]
            var pacePoints = routePaceDwell || routeChain || routeLoop ? [
                CLLocationCoordinate2D(latitude: 40.7700, longitude: -73.981),
                CLLocationCoordinate2D(latitude: 40.7705, longitude: -73.981),
                CLLocationCoordinate2D(latitude: 40.7705, longitude: -73.9802)
            ] : steadyLatitudes.map {
                CLLocationCoordinate2D(latitude: $0, longitude: -73.981)
            }
            if routePausedStop && ProcessInfo.processInfo.arguments.contains("--long-museum-approach") {
                // 278 m at 1 mph keeps the off-route cancellation on the moving
                // leg for the entire 420 s test. Keep the stop and turn fixed.
                pacePoints[0].latitude = 40.7680
            }
            let simple = ProcessInfo.processInfo.arguments.contains("--tour-simple")
            if routePaceSteady && simple {
                switch ProcessInfo.processInfo.environment["ELSEPIN_PREVIEW_DIRECTION"] {
                case "south": pacePoints.reverse()
                case "east":
                    pacePoints = [-74.03, -73.98, -73.93].map {
                        CLLocationCoordinate2D(latitude: 40.77, longitude: $0)
                    }
                default: break
                }
            }
            if routeLoop { pacePoints.append(pacePoints[0]) }
            var paceRoute = makeRoute(pacePoints, start: "Museum Mile", end: routeLoop ? "Museum Mile" : "Riverside Park")
            if ProcessInfo.processInfo.arguments.contains("--download-drive-preview") {
                // Public California road segment from the recorded data, not a phone trace.
                paceRoute = makeRoute([
                    CLLocationCoordinate2D(latitude: 36.227477, longitude: -119.336133),
                    CLLocationCoordinate2D(latitude: 36.232461, longitude: -119.339798)
                ], start: "California sample start", end: "California sample end")
                try? RoadLimitFiles(workspace: AppDataWorkspace.shared.context).clear()
            }
            if ProcessInfo.processInfo.arguments.contains("--drive-limit-fixture") { ValidationDriveLimits.seed() }
            if routePaceDwell || routeChain {
                paceRoute.stops = [RouteStop(name: routePausedStop ? "Museum stop" : "Test four-second stop",
                    metres: paceRoute.track.cumulative[1], waitSeconds: routePausedStop ? 45 : 4)]
            }
            guard TripLibrary().save(route: paceRoute, name: routeLoop ? "Museum loop" : paceTripName, mode: .drive,
                                     speed: simple ? 30 : 90, smooth: false, favorite: true) else {
                preconditionFailure("Could not seed the disposable pace route")
            }
        } else if scenario.hasPrefix("widget-") {
            let pins = ["Oak Terrace", "East Gate", "Cedar Point"].enumerated().map { index, name in
                SavedPlace(name: name, latitude: points[index].latitude, longitude: points[index].longitude, favorite: true)
            }
            SavedPlace.save(pins, key: "locus.favorites")
            // A successful Home Screen tap must be distinguishable from a
            // plain launch, or from selecting any of the three saved places.
            let home = scenario == "widget-home-screen"
            var path = points
            if home { path[0].latitude -= 0.002 }
            let route = makeRoute(path, start: home ? "River Landing" : "Oak Terrace", end: "Cedar Point")
            let library = TripLibrary()
            guard library.save(route: route, name: "Riverside Walk", mode: .walk, speed: 3, smooth: false, favorite: true),
                  let saved = library.trips.first else { preconditionFailure("Widget fixtures need a saved route") }
            if ["widget-saved-links", "widget-home-screen"].contains(scenario) {
                let catalog = HomeWidgetPublisher.choices(places: pins, trips: library.trips)
                var value = SavedWidget(name: "Weekend", theme: .lagoon)
                [catalog[0], catalog[3], catalog[2]].forEach { value.append($0) }
                value.arrange(.left)
                value.swap(0, 2)
                try! SavedWidgetStore.save([value], to: AppDataWorkspace.defaults)
                precondition(HomeWidgetPublisher.publish(places: pins, trips: library.trips) == nil)
            }
            if scenario == "widget-mine" {
                let loop = makeRoute(Array(points.reversed()), start: "Cedar Point", end: "Oak Terrace")
                precondition(library.save(route: loop, name: "Garden loop", mode: .walk, speed: 3, smooth: false, favorite: false))
                var first = SavedWidget(name: "Riverside Walk", theme: .dusk)
                first.append(.init(id: saved.id, title: saved.name, kind: "trip"))
                if ProcessInfo.processInfo.arguments.contains("--missing-widget-tile") {
                    first.append(.init(id: UUID(), title: "Deleted pin", kind: "place"))
                    first.arrange(.rows)
                }
                var second = SavedWidget(name: "Garden loop", theme: .lagoon)
                guard let garden = library.trips.first(where: { $0.name == "Garden loop" }) else { preconditionFailure() }
                second.append(.init(id: garden.id, title: garden.name, kind: "trip"))
                try! SavedWidgetStore.save([first, second], to: AppDataWorkspace.defaults)
            }
            if scenario == "widget-home-screen" {
                defaults.set("lagoon", forKey: HomeWidgetTheme.key)
                defaults.set("grid", forKey: HomeWidgetLayout.key)
            }
            let ids = pins.map { HomeWidgetPublisher.placeID($0).uuidString }
            defaults.set([ids[0], saved.id.uuidString, ids[1], ids[2]], forKey: "locus.widget.selected")
        } else if ["home-professional-demo", "home-library-loading", "home-native-library"].contains(scenario) {
            let testsFolders = scenario == "home-native-library"
            SavedPlace.save([
                SavedPlace(name: "Riverside Park", latitude: points[0].latitude, longitude: points[0].longitude,
                           icon: SavedPlaceSymbol.star.rawValue, color: "mint", favorite: true),
                SavedPlace(name: "Hudson Greenway", latitude: points[1].latitude, longitude: points[1].longitude,
                           folder: testsFolders ? "Weekend" : nil, favorite: true)
            ], key: "locus.favorites")
            let loop = makeRoute(points, start: "Riverside Park", end: "Hudson Greenway")
            let library = TripLibrary()
            guard library.save(route: loop, name: "Riverside walk", mode: .walk,
                               speed: 1.4, smooth: false, favorite: true) else {
                preconditionFailure("Could not seed the disposable gallery route")
            }
            if recentRouteDeletion {
                guard let saved = library.trips.first else { preconditionFailure("Missing saved route") }
                var second = saved
                second.id = UUID()
                second.favorite = false
                second.originName = "South Gate"
                second.destinationName = "Boathouse"
                let now = Date()
                let visits = [RecentRoute(trip: saved, visitedAt: now.addingTimeInterval(-30)),
                              RecentRoute(trip: second, visitedAt: now.addingTimeInterval(-60))]
                do { try RecentRouteStore.seed(visits, in: AppDataWorkspace.shared.context) }
                catch { preconditionFailure("Could not stage recent routes: \(error)") }
            }
            if testsFolders {
                guard let saved = library.trips.first else {
                    preconditionFailure("Could not read the saved route for the Library journey")
                }
                var deletedTrip = saved
                deletedTrip.id = UUID()
                deletedTrip.name = "Old route"
                let deletedArea = NamedArea(name: "Old area", points: points.map { RoutePoint($0) })
                guard RecentlyDeletedStore.shared.keep(.trip(deletedTrip)) != nil,
                      RecentlyDeletedStore.shared.keep(.area(deletedArea)) != nil else {
                    preconditionFailure("Could not seed deleted routes and areas for the Library journey")
                }
            }
            if scenario == "home-library-loading" {
                guard let saved = TripLibrary().trips.first else {
                    preconditionFailure("The deferred fixture requires its saved route")
                }
                UserDefaults.standard.set([saved.id.uuidString], forKey: "locus.widget.selected")
                UserDefaults.standard.set(saved.id.uuidString, forKey: "locus.widget.primary")
            }
        } else if scenario == "route-editing-saved-pins" {
            // Preserve library order, deliberately different from route order.
            let track = route.track
            func pin(_ name: String, at fraction: Double, favorite: Bool) -> SavedPlace {
                let point = track.point(at: track.length * fraction)
                return SavedPlace(name: name, latitude: point.latitude, longitude: point.longitude, favorite: favorite)
            }
            SavedPlace.save([
                pin("Cedar overlook", at: 0.85, favorite: true),
                pin("Willow arch", at: 0.5, favorite: false),
                pin("Birch bridge", at: 0.15, favorite: true),
                SavedPlace(name: "Distant station", latitude: 42.36, longitude: -71.06, favorite: false)
            ], key: "locus.favorites")
        } else if scenario != "empty" && !firstLaunch && !drawnRoute {
            SavedPlace.save([SavedPlace(name: longName, latitude: points[1].latitude,
                longitude: points[1].longitude, favorite: true)], key: "locus.favorites")
            let library = TripLibrary()
            library.save(route: route, name: ["route-identity-inspect", "route-identity-travel", "route-identity-glass"].contains(scenario) ? "Park loop" : longName,
                         mode: .walk, speed: 1.4, smooth: false, favorite: scenario != "route-identity-unstarred")
            // Generated titles can be shortened. Keep the identity returned by the actual save.
            if routeIdentityScenario { seededRouteID = library.lastSavedID }
        }
        if scenario == "pin-address-refresh" {
            SavedPlace.save([
                SavedPlace(name: "Neighboring pin", latitude: points[0].latitude + 0.00001, longitude: points[0].longitude,
                           address: "Neighbor's address"),
                SavedPlace(name: "My saved destination", latitude: points[0].latitude, longitude: points[0].longitude,
                           folder: "Trips", icon: SavedPlaceSymbol.star.rawValue, color: "mint", favorite: true, address: "Outdated address")
            ], key: "locus.favorites")
        }
        if scenario == "import-review" {
            let store = AppDataWorkspace.defaults
            if ProcessInfo.processInfo.arguments.contains("--expired-recent-recovery") {
                let now = Date()
                let live = SavedPlace(name: "Current recent", latitude: 41, longitude: -72, visitedAt: now)
                let old = SavedPlace(name: "Expired recent", latitude: 42, longitude: -72,
                                     visitedAt: now.addingTimeInterval(-2 * 86_400))
                store.set(true, forKey: "locus.saveRecentLocations")
                store.set(RecentHistoryRetention.oneDay.rawValue, forKey: "locus.recentHistoryRetention")
                do {
                    store.set(try JSONEncoder().encode([live]), forKey: "locus.recents")
                    store.set(try JSONEncoder().encode([old]), forKey: "locus.recents.recovery")
                } catch { preconditionFailure("Could not seed the disposable recent locations") }
            } else {
                store.set(Data("corrupt disposable pins".utf8), forKey: "locus.favorites")
            }
        }
        if scenario == "import-review", ProcessInfo.processInfo.arguments.contains("--validated-recovery") {
            let current = SavedPlace(name: "Current saved place", latitude: 41, longitude: -72)
            let invalid = SavedPlace(name: "Duplicate saved place", latitude: 42, longitude: -72)
            let valid = SavedPlace(name: "Validated recovery place", latitude: 43, longitude: -72)
            do {
                let defaults = AppDataWorkspace.defaults
                let encoder = JSONEncoder()
                defaults.set(try encoder.encode([current]), forKey: "locus.favorites")
                defaults.set(try encoder.encode([invalid, invalid]), forKey: "locus.favorites.recovery")
                defaults.set(try encoder.encode([encoder.encode([valid])]), forKey: "locus.favorites.recovery.history")
            } catch { preconditionFailure("Could not seed recovery fixtures: \(error)") }
        }
        if scenario == "backup-unreadable-trips" {
            do { try unreadableTrips.write(to: AppDataWorkspace.file("Trips.json")) }
            catch { preconditionFailure("Could not seed unreadable trips: \(error)") }
        }
        if let key = unreadableListKey {
            precondition(Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation")
            defaults.set(unreadableList, forKey: key)
            // Prime both backup destinations to exercise the real Replace
            // flow without making the test depend on a Files provider.
            let preferences = BackupPreferences(usualSpeeds: ["walk": 3], glassPanel: false, appearance: "system",
                smoothMovement: false, preferWalkingPaths: true, shortcuts: [.joystick])
            let backup = LibraryBackup(places: [BackupPlace(name: "Previous backup", latitude: 40, longitude: -73)],
                                       trips: [], preferences: preferences)
            do {
                for scope in [BackupExportScope.everything, .settings] {
                    let file = URL.documentsDirectory.appendingPathComponent(scope.filename)
                    try backup.selecting(scope.categories).encoded().write(to: file, options: .atomic)
                }
            } catch { preconditionFailure("Could not seed disposable backups: \(error)") }
        }
        if scenario == "backup-widget-review" {
            let pin = BackupPlace(name: "Orchard gate", latitude: points[2].latitude, longitude: points[2].longitude)
            var backup = LibraryBackup(places: [pin], trips: [], preferences: nil).selecting([.places, .trips])
            var ids = WidgetPlaceIDMap([:])
            var layout = SavedWidget(name: "Saturday", theme: .lagoon)
            layout.append(.init(id: ids.id(for: pin.id), title: pin.name, kind: "place"))
            var other = layout.duplicate(among: [layout])
            other.name = "Sunday"
            backup.includeWidgets([layout, other], placeIDs: ids)
            do { UIPasteboard.general.string = try String(decoding: backup.encoded(), as: UTF8.self) }
            catch { preconditionFailure("Could not prepare the widget backup fixture: \(error)") }
        }
        if scenario == "home-solid-backup" {
            let backup = LibraryBackup(places: [
                BackupPlace(name: "Incoming duplicate pin", latitude: points[1].latitude, longitude: points[1].longitude),
                BackupPlace(name: "New backup pin", latitude: points[2].latitude, longitude: points[2].longitude)
            ], trips: [], preferences: nil).selecting([.places])
            do { UIPasteboard.general.string = try String(decoding: backup.encoded(), as: UTF8.self) }
            catch { preconditionFailure("Could not encode disposable clipboard backup: \(error)") }
        }
        if routeIdentityScenario {
            let library = TripLibrary()
            guard let id = seededRouteID, let saved = library.trips.first(where: { $0.id == id }) else {
                preconditionFailure("Missing disposable route after saving")
            }
            library.move(saved, folder: "Route QA")
            guard library.trips.contains(where: { $0.id == id && $0.folder == "Route QA" }) else {
                preconditionFailure("Could not move the disposable route")
            }
            if ["route-identity-inspect", "route-identity-travel"].contains(scenario) {
                var target = makeRoute(points, start: "Columbus Circle", end: "Bow Bridge")
                if scenario == "route-identity-travel" {
                    target.stops = [RouteStop(name: "Lakeside Café", metres: target.track.length * 0.58, waitSeconds: 600)]
                }
                precondition(library.save(route: target, name: "Bow Bridge walk", mode: .walk,
                                          speed: 3, smooth: false, favorite: true))
            }
            if scenario == "route-identity-full" {
                let fillers = (1...49).map { index in
                    var trip = saved
                    trip.id = UUID(); trip.name = "Untouched route \(index)"
                    trip.favorite = index.isMultiple(of: 2); trip.folder = "Other routes"
                    return trip
                }
                do { guard try library.merge(fillers) else { preconditionFailure("Could not seed routes") } }
                catch { preconditionFailure("Invalid disposable routes: \(error)") }
            }
        }
    }
}

/// Count actual subscriptions in the logging scenario. Do not infer these
/// from the toggle's value or attach a second recognizer in production.
private struct ValidationRecordingProbe: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            let touches = windows.flatMap { $0.gestureRecognizers ?? [] }
                .filter { $0 is DeveloperTouchAnchor.PassiveTouches }.count
            let reports = SystemDiagnosticCollector.shared.collectingReports ? 1 : 0
            Text(windows.isEmpty ? "No window" : "\(touches)/\(reports)")
                .font(.caption2).accessibilityIdentifier("validation.diagnosticObservers")
        }
        .background(DeveloperTouchAnchor().frame(width: 0, height: 0))
        .onAppear { DeveloperLogObserver.shared.updateDiagnosticMonitors() }
        .allowsHitTesting(false)
    }
}

/// Simulator only. A single outstanding dispatch distinguishes a slow main
/// queue from a delayed worker without updating a view or querying accessibility.
/// Each line is due / worker sent / main ran / worker returned, in uptime ms.
private enum ValidationMapPulse {
    nonisolated static var milliseconds: Int { Int(ProcessInfo.processInfo.systemUptime * 1_000) }

    nonisolated static func start(at url: URL) {
        DispatchQueue.global(qos: .utility).async {
            guard FileManager.default.createFile(atPath: url.path, contents: nil),
                  let file = try? FileHandle(forWritingTo: url) else { return }
            tick(file, remaining: 1_800)
        }
    }

    nonisolated private static func tick(_ file: FileHandle, remaining: Int) {
        guard remaining > 0 else { return }
        let due = milliseconds + 500
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(500)) {
            let sent = milliseconds
            DispatchQueue.main.async {
                let ran = milliseconds
                DispatchQueue.global(qos: .utility).async {
                    let row = "\(due) \(sent) \(ran) \(milliseconds)\n"
                    do { try file.write(contentsOf: Data(row.utf8)) } catch { return }
                    tick(file, remaining: remaining - 1)
                }
            }
        }
    }
}

@main struct ValidationApp: App {
    @StateObject private var useRestriction = WelcomeUseRestriction()

    init() {
        ValidationFixture.prepare()
        if ValidationFixture.routeHeld || (ValidationFixture.joystickViewport &&
            !ProcessInfo.processInfo.arguments.contains("--prepare-held-session")),
           let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let area = ValidationFixture.routeHeld ? "pause" : "joystick"
            ValidationMapPulse.start(at: cache.appendingPathComponent("map-pulse-\(area).txt"))
        }
        if ProcessInfo.processInfo.arguments.contains("--seed-legacy-welcome-lock") {
            do { try WelcomeUseRestriction.seedLegacyLockForValidation() }
            catch { preconditionFailure("Could not stage the legacy onboarding marker: \(error)") }
        }
    }
    var body: some Scene {
        WindowGroup {
            if ValidationFixture.readRoutesAfterRelaunch {
                Text("Saved routes").accessibilityLabel(Text(verbatim: ValidationFixture.storedRoutes()))
                    .accessibilityIdentifier("validation.routeLibrarySnapshot")
            } else if ValidationFixture.readPinsAfterRelaunch {
                // Read the real archive in a fresh process before resetting any fixture data.
                let pins = SavedPlace.load(key: "locus.favorites")
                Text(pins.filter { $0.name != ValidationFixture.longName }.map { "\($0.name) " + String(format: "%.5f, %.5f", $0.latitude, $0.longitude) }
                    .joined(separator: " | ")).accessibilityIdentifier("validation.storedPins")
            } else if useRestriction.isLocked { WelcomeUseLockedView(restriction: useRestriction) }
            else if ValidationFixture.scenario == "system-live-activity" { ValidationLiveActivityHarness() }
            else if ValidationFixture.scenario == "live-cycling" { ValidationCyclingHarness() }
            else if ValidationFixture.scenario == "geometry-latency" { ValidationGeometryHarness() }
            else if ValidationFixture.scenario == "library-rename-latency" { ValidationLibraryRenameHarness() }
            else { ValidationHost().environmentObject(useRestriction) }
        }
    }
}

/// The test releases each response explicitly, including after cancellation.
@MainActor private final class PreviewDirections: ObservableObject {
    @Published private(set) var pending = false
    private var response: CheckedContinuation<Bool, Never>?
    lazy var planner = RoutePlanner { [weak self] start, end, _, _, _, _, _ in
        guard let self else { throw CancellationError() }
        let success = await withCheckedContinuation { continuation in
            self.response = continuation
            self.pending = true
        }
        guard success else { throw URLError(.notConnectedToInternet) }
        return [ValidationFixture.makeRoute([start.coordinate, end.coordinate], start: start.name, end: end.name)]
    }

    func finish(success: Bool) {
        pending = false
        response?.resume(returning: success)
        response = nil
    }
}

private struct ValidationRouteSeekRelease: View {
    @ObservedObject private var write = LocationEngine.routeSeekWrite

    var body: some View {
        if write.pending {
            Button { write.release() } label: {
                Text(ValidationFixture.routeChainOverlap ? "Finish held refresh" : "Finish route jump write").frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("validation.releaseRouteSeekWrite")
                .onAppear {
                    guard ValidationFixture.routeChainOverlap, write.pending else { return }
                    let event = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.departure-held" as CFString)
                    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), event, nil, nil, true)
                }
        }
    }
}

// Match ElsepinApp. The Welcome pages set their own scheme, including
// light status icons on the dark opening artwork.
private struct ValidationAppearance: ViewModifier {
    let welcome: Bool
    let scheme: ColorScheme?

    @ViewBuilder func body(content: Content) -> some View {
        if welcome { content }
        else { content.preferredColorScheme(scheme) }
    }
}

// With this fixture a second automatic request would show the release early.
// The manual request must be the second one. No network or shared app defaults.
private actor ValidationUpdateFeed {
    private var count = 0
    func fetch(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        count += 1
        guard count <= 2, let url = request.url else { throw URLError(.badServerResponse) }
        let json = """
        {"id":1,"tag_name":"v9.8.7","html_url":"https://github.com/N3moStudio/Elsepin/releases/tag/v9.8.7",
         "draft":false,"prerelease":false,"published_at":"2026-01-01T00:00:00Z"}
        """
        let response = HTTPURLResponse(url: url, statusCode: count == 1 ? 404 : 200,
                                       httpVersion: nil, headerFields: nil)!
        return (count == 1 ? Data() : Data(json.utf8), response)
    }

    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--offline-update-check") }

    @MainActor static func controller() -> AppUpdateController {
        guard enabled else { return AppUpdateController() }
        let name = "com.n3mostudio.elsepin.validation.update-check"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let feed = ValidationUpdateFeed()
        return AppUpdateController(checker: StableReleaseChecker(defaults: defaults) { try await feed.fetch($0) })
    }
}

/// Exercise the same native stop map and wait sheet without an active
/// session. This isolates wheel and camera regressions from session recovery.
private struct ValidationWaitEditor: View {
    @State private var workspace: TravelStopWorkspace?
    @State private var errorText: String?
    private let start = CLLocationCoordinate2D(latitude: 40.774, longitude: -73.983)

    var body: some View {
        if let workspace {
            if ValidationFixture.scenario == "studio-search" {
                TravelStopPicker(draft: workspace.routeDraft, currentPosition: start, onReview: {})
            } else {
                TravelStopMap(workspace: workspace, currentPosition: start, back: {}, review: {})
            }
        } else if let errorText {
            Text(errorText)
        } else {
            ProgressView().task {
                do {
                    let route = ValidationFixture.makeRoute([
                        .init(latitude: 40.771, longitude: -73.974),
                        .init(latitude: 40.775, longitude: -73.972)],
                        start: "Park entrance", end: "Bow Bridge walk")
                    let target = PreparedRoute.storedPath(route, mode: .walk, speedMPH: 3,
                        smoothMovement: false, arrival: .stay, editingTripID: nil)
                    let draft = try await TravelRouteDraft.plan(from: RoutePoint(start), to: target,
                        movement: RouteLegChoice(mode: .cycle, speedMPH: 10), automatically: true,
                        smoothMovement: false, preferWalkingPaths: false, build: ValidationFixture.travelDirections)
                    workspace = TravelStopWorkspace(draft, skipped: [])
                } catch {
                    errorText = error.localizedDescription
                }
            }
        }
    }
}

private struct ValidationHost: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var directions = PreviewDirections()
    @StateObject private var session = ValidationRecoveryTrace.makeSession()
    @StateObject private var pairing = PairingStore()
    @StateObject private var preferences = SessionPreferences.shared
    @StateObject private var privacy = AppPrivacyController()
    @StateObject private var updates = ValidationUpdateFeed.controller()
    @StateObject private var reset = AppResetController()
    @StateObject private var library = TripLibrary()
    @ObservedObject private var readyTrace = ValidationLibraryTrace.shared
    @State private var sharedFixtureSaved = false
    @State private var opensMapAfterWelcome = false
    @AppStorage(SetupGate.defaultsKey) private var setupComplete = false
    @AppStorage(SetupGate.deferredKey) private var setupDeferred = false
    @State private var shortcut: ElsepinShortcut?
    @State private var details = false
    @State private var showSearch = false
    @State private var searchProviderCount = 0
    @State private var started = false
    @State private var movingSeekReport = "pending"
    @State private var runSession = false
    @State private var routeIndexBackend = "pending"
    @State private var permissionStage = "Waiting for foreground"
    @State private var permissionsReady = false
    @State private var routeLibrarySnapshot = ""
    @State private var routePlaybackTrace = "[]"
    @State private var stopTrace = ""
    @State private var firstWaitTrace = ""
    @State private var speedSliderTrace = "[]"
    @State private var speedSweepReport = "ready"
    @State private var routeTurnPages: [String] = []
    @State private var routeTurnFailure: String?
    @State private var routeDwellTrace = "null"
    @State private var nativeGPXDiskReport = ""
    @State private var pinAddressReport = ""
    @State private var stalePinDraft: PinDraft?
    @State private var checkpointSeeded = false
    @State private var bookmarkOnDisk = "pending"
    private var bookmarkKey: String? {
        guard ValidationFixture.bookmarkRecovery else { return nil }
        return (session.activeSavedTripID?.uuidString ?? "-") + (session.routeActive ? "/active" : "/interrupted")
    }

    private var bannerValue: String {
        if ValidationFixture.bookmarkRecovery { return bookmarkOnDisk }
        if ValidationFixture.heartbeatCase != nil { return session.validationHeartbeatReport }
        if readyTrace.enabled { return readyTrace.reports.joined(separator: ",") }
        if ValidationRecoveryTrace.seeding { return checkpointSeeded ? "checkpoint saved" : "pending" }
        if ValidationFixture.speedResetScope || ValidationFixture.routePausedStop { return speedResetSnapshot }
        if ValidationFixture.scenario == "home-solid-pin-layout", let held = session.simulated {
            // The two places have the same name. Compare only synthetic fixture
            // points and expose a match, never raw location data.
            for index in [0, 2] {
                let point = ValidationFixture.points[index]
                if held.latitude == point.latitude && held.longitude == point.longitude {
                    return index == 0 ? "Holding first pin" : "Holding second pin"
                }
            }
        }
        return routeIndexBackend
    }

    private var speedResetSnapshot: String {
        guard let route = session.activeRoute else { return "Missing active route" }
        struct Snapshot: Encodable {
            let id: UUID
            let path: String
            let points: [RoutePoint]
            let stops: [RouteStop]
            let legs: [RouteTravelSection]
            let mapID: UUID?
            let mapped: Double?
            let laterMapped: Double?
            let gap: Double?
            let manual: Double?
            let effectiveSpeeds: [Double]
            let appliedMapID: UUID?
        }
        let laterPosition: Double? = ValidationFixture.liveBoundaryStop
            ? route.track.length * 0.75 : route.stops.first.map { $0.metres * 0.75 }
        let value = Snapshot(id: route.id, path: route.source.title, points: route.track.points,
                             stops: route.stops, legs: route.travelSections, mapID: route.roadLimits?.id,
                             mapped: route.roadLimits?.limit(at: 0),
                             laterMapped: laterPosition.flatMap { route.roadLimits?.limit(at: $0) },
                             gap: route.roadLimits?.stretchMPH(at: route.track.length - 1),
                             manual: route.manualDriveMPH, effectiveSpeeds: route.movementSections.map(\.speedMPH),
                             appliedMapID: route.appliedRoadLimits?.id)
        guard let data = try? JSONEncoder().encode(value) else { return "Could not read active route" }
        return String(decoding: data, as: UTF8.self)
    }

    // Exercise the production setter and worker without blocking them on
    // repeated accessibility queries. Count only acknowledged changes in position.
    @MainActor private func runSpeedSweep() async -> String {
        guard let id = session.activeRoute?.id, session.journey?.state == .paused,
              var previous = session.journey?.travelledMetres else { return "not paused" }
        // Share the same uptime clock as XCTest. Keep the loop free of
        // extra UI publications, logging and accessibility reads.
        let clock = ProcessInfo.processInfo
        let started = clock.systemUptime
        var resumeAt = 0.0, maxEdit = 0.0, maxWake = 0.0, firstAdvance = 0.0
        var advances = 0
        for index in 0..<48 {
            if index == 8 {
                resumeAt = clock.systemUptime
                session.applyRoutePause(session.routePauseRequest)
            }
            let target = Double(10 + index)
            let before = clock.systemUptime
            session.setManualDriveMPH(target, routeID: id)
            let after = clock.systemUptime
            maxEdit = max(maxEdit, after - before)
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return "cancelled" }
            maxWake = max(maxWake, clock.systemUptime - after)
            guard session.activeRoute?.id == id, session.isSpoofing, session.activeRoute?.manualDriveMPH == target,
                  let metres = session.journey?.travelledMetres else { return "lost drive or edit" }
            if index < 8 {
                guard session.routePaused, metres == previous else { return "moved while paused" }
            } else if metres > previous {
                if advances == 0 { firstAdvance = clock.systemUptime }
                advances += 1
            }
            previous = metres
        }
        return "\(advances)|started=\(started) resumed=\(resumeAt) first_advance=\(firstAdvance) " +
            "max_set=\(maxEdit) max_sleep_return=\(maxWake) finished=\(clock.systemUptime)"
    }

    private func checkSavedAddressRefresh() {
        let coordinate = ValidationFixture.points[0]
        let address = ValidationFixture.updatedPinAddress
        let saved = SavedPlace.load(key: "locus.favorites")
        let recents = SavedPlace.load(key: "locus.recents")
        let expected = SavedPlace(name: "My saved destination", latitude: coordinate.latitude, longitude: coordinate.longitude,
                                  folder: "Trips", icon: SavedPlaceSymbol.star.rawValue, color: "mint", favorite: true, address: address)
        guard session.previewSpotName == nil else { pinAddressReport = "The previous explicit label was retained"; return }
        guard saved.count == 2, saved.contains(expected) else { pinAddressReport = "Saved pin metadata changed"; return }
        guard saved.first(where: { $0.id != expected.id })?.address == "Neighbor's address" else {
            pinAddressReport = "Nearby pin address changed"; return
        }
        guard recents.first?.id == expected.id, recents.first?.address == address else { pinAddressReport = "Recent address is stale"; return }
        pinAddressReport = "Saved and recent addresses refreshed"
    }
    private var sessionScenario: Bool {
        ValidationFixture.routeIdentityScenario
            || ["moving", "paused", "connecting", "failed", "map-pins", "route-search-replacement",
                "route-search-coverage", "route-camera", "route-directions-step", "route-directions-demo",
                "route-tight-turns", "route-stop-loss"].contains(ValidationFixture.scenario)
    }

    private var showsWelcome: Bool { ValidationFixture.firstLaunch && !setupComplete && !setupDeferred }

    private var colorScheme: ColorScheme? {
        if ValidationFixture.firstLaunch { return preferences.colorScheme }
        return ValidationFixture.dark ? .dark : .light
    }

    private func replaceRoute() async {
        guard session.routeActive else { return }
        session.stopRoute()
        if session.journey != nil {
            // Let the production worker settle any pending location write.
            for await journey in session.$journey.values where journey == nil { break }
        }
        guard !Task.isCancelled else { return }
        session.followRoute(ValidationFixture.replacementRoute, pairing: pairing, smoothing: false)
    }

    var body: some View {
        if session.preparingRecovery {
            Color("LaunchBackground").ignoresSafeArea().accessibilityHidden(true)
        } else { loadedContent }
    }

    private var loadedContent: some View {
        Group {
            if ValidationFixture.scenario == "home-core-location-audit" { ValidationLocationAudit() }
            else if ValidationFixture.scenario == "home-screen-audit" { ValidationScreenCatalog(routes: false) }
            else if ValidationFixture.scenario == "home-route-audit" { ValidationScreenCatalog(routes: true) }
            else if ValidationFixture.scenario == "reset-review" { NavigationStack { List { AppResetSection() } } }
            else if ValidationFixture.scenario == "home-appearance-accessibility" { NavigationStack { AppearanceSettingsView() } }
            else if ValidationFixture.scenario == "widget-home-screen" {
                RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details)
                    .overlay(alignment: .center) { ValidationWidgetRegistration() }
                    .onOpenURL { shortcut = ElsepinShortcut(url: $0) }
            }
            else if ValidationFixture.scenario == "map-share" && !sharedFixtureSaved {
                let provider = ProcessInfo.processInfo.arguments.contains("--shared-text")
                    ? NSItemProvider(object: "Riverside Walk https://www.google.com/maps/search/?api=1&query=40.765,-73.976" as NSString)
                    : NSItemProvider(object: URL(string: "https://maps.apple.com/place?coordinate=40.765,-73.976")! as NSURL)
                MapShareCard(providers: [provider]) { saved in
                    sharedFixtureSaved = saved
                }.frame(maxHeight: 344).background(.background, in: RoundedRectangle(cornerRadius: 24)).padding()
            }
            else if ["widget-matrix", "widget-theme-matrix"].contains(ValidationFixture.scenario) { ValidationWidgetMatrix() }
            else if ["widget-settings", "widget-mine"].contains(ValidationFixture.scenario) { NavigationStack { HomeWidgetsSettingsView() } }
            else if ["widget-gallery", "widget-saved-links"].contains(ValidationFixture.scenario) {
                ValidationWidgetGallery(shortcut: $shortcut, details: $details)
            }
            else if ValidationFixture.scenario == "joystick-presets" { ValidationJoystickPresets() }
            else if ["route-editing", "route-editing-mixed", "route-editing-limits", "route-editing-saved-pins"].contains(ValidationFixture.scenario) { ValidationRouteHarness() }
            else if ValidationFixture.scenario == "import-review" { ValidationImportHarness() }
            else if ValidationFixture.scenario.hasPrefix("backup-") { ValidationBackupHarness() }
            else if ValidationFixture.scenario == "deleted-selection" { NavigationStack { RecentlyDeletedView() } }
            else if showsWelcome {
                FirstRunView { opensMapAfterWelcome = true }
            }
            else if readyTrace.enabled {
                ValidationWorkspaceRoot(shortcut: $shortcut, details: $details)
            }
            else if ValidationFixture.scenario == "home-library-loading" || ValidationFixture.deferredBookmark {
                ValidationDeferredLibraryRoot(incomingShortcut: $shortcut, incomingSessionDetails: $details)
            }
            else if ValidationFixture.scenario == "home-simple-preview" {
                RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details, planner: directions.planner)
            }
            else if ["studio-waits", "studio-search"].contains(ValidationFixture.scenario) { ValidationWaitEditor() }
            else if ValidationFixture.scenario == "route-identity-disconnected" {
                // Exercise the real stop picker, planner and recovery even on a
                // day when the live unsaved-trip test gets connected directions.
                RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details,
                         planner: RoutePlanner { _, _, stops, _, _, _, _ in
                    guard stops.count == 1, let stop = stops.first else { throw URLError(.badServerResponse) }
                    throw RouteBuilder.disconnectedStop(stop.name)
                })
            }
            else { RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details, opensMapAfterWelcome: $opensMapAfterWelcome) }
        }
            .modifier(AppearancePresentation())
            .frame(maxWidth: ProcessInfo.processInfo.arguments.contains("--narrow") ? 320 : .infinity)
            .overlay(alignment: .top) {
                let overlay = VStack(spacing: 0) {
                Text("SIMULATOR TEST DATA")
                    .accessibilityIdentifier("validation.banner")
                    .accessibilityValue(bannerValue)
                    .task(id: bookmarkKey) {
                        guard let bookmarkKey else { return }
                        // Read both files afresh. Neither the visible star nor an in-memory update proves durability.
                        await session.recovery.finishPendingWrites()
                        guard !Task.isCancelled else { return }
                        let checkpoint = TripRecoveryStore().validatedCheckpoint?.libraryID?.uuidString ?? "-"
                        let matches = TripLibrary().trips.filter { $0.name == "Riverside Walk" }
                        bookmarkOnDisk = bookmarkKey + "/" + checkpoint + "/" + matches.map { $0.id.uuidString }.joined(separator: ",")
                    }
                if ValidationFixture.routeIdentityScenario || ValidationFixture.routePausedStop {
                    Button("Read route library") {
                        routeLibrarySnapshot = ValidationFixture.storedRoutes()
                    }.accessibilityIdentifier("validation.readRouteLibrary")
                    Text("Saved routes").accessibilityLabel(Text(verbatim: routeLibrarySnapshot))
                        .accessibilityIdentifier("validation.routeLibrarySnapshot")
                }
                if ValidationFixture.speedResetScope && ProcessInfo.processInfo.arguments.contains("--live-speed-sweep") {
                    Button("Run speed sweep") {
                        speedSweepReport = "running"
                        Task { speedSweepReport = await runSpeedSweep() }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("validation.speedSweep")
                    .accessibilityValue(speedSweepReport)
                    .disabled(speedSweepReport != "ready" || session.journey?.state != .paused)
                }
                if ValidationSpeedSliderTrace.enabled {
                    Button {
                        speedSliderTrace = ValidationSpeedSliderTrace.drain()
                    } label: {
                        Text("Read speed slider trace").frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("validation.readSpeedSliderTrace")
                    Text("Speed slider samples")
                        .accessibilityLabel(speedSliderTrace)
                        .accessibilityIdentifier("validation.speedSliderTrace")
                }
                if ValidationFixture.routePace || ValidationFixture.tightTurns {
                    Button {
                        routePlaybackTrace = LocationEngine.playbackTrace()
                        if ValidationFixture.tightTurns {
                            let moving = session.validationSessionIsForeground && session.isSpoofing
                                && session.routeActive && session.journey?.state == .moving
                            firstWaitTrace = moving ? "moving" : "inactive"
                        } else if let wait = session.validationFirstWait {
                            firstWaitTrace = (wait.foreground ? "foreground/" : "background/") + String(wait.seconds)
                        }
                        if ValidationFixture.routePaceDwell { routeDwellTrace = LocationEngine.dwellDepartureTrace() }
                    } label: {
                        Text("Read playback trace").frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("validation.readPlaybackTrace")
                        .accessibilityValue(stopTrace)
                        .onReceive(ValidationFixture.stopTrace.debounce(for: .milliseconds(650), scheduler: RunLoop.main)) {
                            if !$0.isEmpty { stopTrace = $0 }
                        }
                    Text("Adapter confirmations")
                        .accessibilityLabel(routePlaybackTrace)
                        .accessibilityValue(firstWaitTrace)
                        .accessibilityIdentifier("validation.playbackTrace")
                    if ValidationFixture.routePaceDwell {
                        Text("Dwell clock")
                            .accessibilityLabel(routeDwellTrace)
                            .accessibilityValue(session.validationRefreshPhases)
                            .accessibilityIdentifier("validation.dwellClockTrace")
                            .onChange(of: session.journey?.state) { _, state in
                                guard ValidationFixture.routeSpeedChanges, let state,
                                      state == .waiting || state == .arrived else { return }
                                let event = CFNotificationName(rawValue:
                                    "com.n3mostudio.elsepin.validation.speed-\(state.rawValue)" as CFString)
                                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), event, nil, nil, true)
                            }
                    }
                    if ValidationFixture.tightTurns {
                        Text("Route capture").accessibilityLabel(routeTurnFailure ?? String(routeTurnPages.count))
                            .accessibilityValue(routeTurnPages.isEmpty ? "" : ValidationFixture.cameraDecisions.joined(separator: ","))
                            .accessibilityIdentifier("validation.turnCapture")
                            .onChange(of: !routeTurnPages.isEmpty || routeTurnFailure != nil) { _, finished in
                                // Wake the reader for either terminal outcome. Only
                                // complete, independently checked pages can pass.
                                guard finished else { return }
                                let event = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.turn-captured" as CFString)
                                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), event, nil, nil, true)
                            }
                        HStack(spacing: 0) {
                            ForEach(routeTurnPages.indices, id: \.self) { page in
                                Text(String(page + 1)).accessibilityLabel(routeTurnPages[page])
                                    .accessibilityValue(page == 0 ? ValidationFollowTrace.report : "")
                                    .accessibilityIdentifier("validation.turnPage.\(page)")
                            }
                        }
                    }
                }
                if ValidationFixture.scenario == "import-root" {
                    Button("Open validation GPX") {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("root-flow.gpx")
                        try? Data(ValidationImportHarness.valid.utf8).write(to:url)
                        NotificationCenter.default.post(name:.elsepinImportGPX,object:url)
                    }.accessibilityIdentifier("validation.openGPX")
                }
                if let files = ValidationFixture.nativeGPXFiles {
                    ValidationFixtureExporter(files: ValidationNativeGPX.exportableFiles(for: files),
                        onExported: ValidationNativeGPX.observeExport)
                }
                if ValidationFixture.nativeGPXRoundTrip || ValidationFixture.nativeGPXFiles == .sizes
                    || ValidationFixture.nativeGPXFiles == .genericData {
                    Button("Read GPX routes from disk") {
                        do {
                            if ValidationFixture.nativeGPXRoundTrip {
                                nativeGPXDiskReport = try ValidationNativeGPX.roundTripDiskReport()
                            } else if let files = ValidationFixture.nativeGPXFiles {
                                nativeGPXDiskReport = try ValidationNativeGPX.diskReport(for: files)
                            }
                        }
                        catch { nativeGPXDiskReport = error.localizedDescription }
                    }.accessibilityIdentifier("validation.readGPXDiskReport")
                    Text(nativeGPXDiskReport).lineLimit(1)
                        .accessibilityIdentifier("validation.gpxDiskReport")
                }
                if ValidationFixture.scenario == "held-location" {
                    Text("\(session.commandGeneration)")
                        .accessibilityIdentifier("validation.commandGeneration")
                }
                if ValidationFixture.scenario == "home-simple-preview" {
                    HStack {
                        Button("Origin") { session.selectPin(ValidationFixture.points[0], name: "Origin") }
                        Button("Point A") { session.selectPin(ValidationFixture.points[1], name: "Point A") }
                        Button("Point B") { session.selectPin(ValidationFixture.points[2], name: "Point B") }
                    }.buttonStyle(.bordered)
                    if directions.pending {
                        HStack {
                            Button("Return route") { directions.finish(success: true) }
                            Button("Fail route") { directions.finish(success: false) }
                        }.buttonStyle(.bordered)
                    }
                }
                if ValidationFixture.scenario == "home-solid-pin-layout" {
                    HStack {
                        Button("Select short address") { session.selectPin(ValidationFixture.points[0], name: "Oak entrance") }
                        Button("Select long address") { session.selectPin(ValidationFixture.points[2], name: "Oak entrance") }
                        if ValidationFixture.largeText {
                            Button("Select address only") { session.selectPin(ValidationFixture.addressOnlyPinLayoutPoint) }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                if ValidationFixture.scenario == "pin-address-refresh" {
                    HStack {
                        Button(action: checkSavedAddressRefresh) {
                            Text("Check saved address refresh").frame(minHeight: 44).contentShape(Rectangle())
                        }
                        Button {
                            guard var snapshot = session.savedPin(at: ValidationFixture.points[0]) else { return }
                            snapshot.address = "Outdated address"
                            pinAddressReport = ""
                            stalePinDraft = PinDraft(place: snapshot, center: snapshot.coordinate)
                        } label: {
                            Text("Edit pin from old snapshot").frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                    Text(pinAddressReport).accessibilityIdentifier("validation.pinAddressReport")
                }
                if ValidationFixture.scenario == "route-camera", let simulated = session.simulated {
                    Text(simulated.latitude < 40 ? "Previous location held" : "Route location accepted")
                        .accessibilityIdentifier("validation.routeCameraLocation")
                    if simulated.latitude < 40 {
                        if session.activeRoute == nil {
                            Button("Start route fixture") {
                                _ = session.followRoute(ValidationFixture.route, pairing: pairing, smoothing: false)
                            }.accessibilityIdentifier("validation.startCameraRoute").frame(minHeight: 44)
                        } else {
                            Button("Accept first route location") {
                                LocationEngine.releaseRouteCameraWrite()
                            }.accessibilityIdentifier("validation.releaseRouteCameraWrite").frame(minHeight: 44)
                        }
                    }
                }
                if ValidationFixture.routeChainOverlap || (ValidationFixture.scenario == "route-directions-step"
                    && ValidationFixture.routeSeekResult != nil && session.routeJumping) {
                    ValidationRouteSeekRelease()
                }
                if ValidationFixture.scenario == "route-directions-step", ValidationUndoEvidence.enabled {
                    ValidationUndoEvidence(session: session)
                }
                if MovingSeekBaseline.enabled {
                    Text(movingSeekReport == "pending" ? "pending" : "complete")
                        .accessibilityIdentifier("validation.movingSeekReport")
                        .accessibilityValue(movingSeekReport)
                }
                if sessionScenario && !runSession {
                    Button("Start validation session") { runSession = true }
                        .accessibilityIdentifier("validation.start")
                        .accessibilityValue(permissionStage)
                        .disabled(!permissionsReady || (ValidationFixture.tracksSessionScene && scenePhase != .active))
                        .frame(minHeight: 44)
                }
                }.font(.system(size: 9, weight: .bold))
                    .padding(2)
                    .background(.yellow, in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(.black)
                if !ProcessInfo.processInfo.arguments.contains("--guided-capture") || (sessionScenario && !runSession) {
                    overlay
                }
            }
            .sheet(isPresented: $showSearch) {
                RoutePlaceSearchSheet(title: "Test search",
                    nearbySearchRegion: ValidationFixture.scenario == "search-cache"
                        ? MKCoordinateRegion(center: ValidationFixture.points[0], latitudinalMeters: 12_000, longitudinalMeters: 12_000) : nil,
                    onPreviewTeleport: ValidationFixture.scenario == "search-cache" ? { _ in } : nil,
                    onChoose: { _ in showSearch = false })
                    .environmentObject(library)
                    #if !ELSEPIN_LIVE_SEARCH
                    .safeAreaInset(edge: .bottom) {
                        if ValidationFixture.scenario == "search-cache" {
                            HStack {
                                Button("Read search count") { searchProviderCount = PlaceSearchRequest.cacheProbeRequests }
                                Text(String(searchProviderCount)).accessibilityIdentifier("validation.searchProviderCount")
                            }
                        }
                    }
                    #endif
            }
            .sheet(item: $stalePinDraft) { draft in PinEditor(draft: draft) }
            .environmentObject(session).environmentObject(session.recovery)
            .environmentObject(session.reliability).environmentObject(pairing)
            .environmentObject(preferences).environmentObject(privacy)
            .background(PrivacyWindowAnchor(controller: privacy).frame(width: 0, height: 0))
            .overlay(alignment: .topTrailing) {
                if ProcessInfo.processInfo.arguments.contains("--observe-recording") { ValidationRecordingProbe() }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                privacy.sceneChanged(phase)
                // The session can be created before the app becomes active.
                // Mirror ElsepinApp, including the transition back from a
                // permission sheet, without triggering automatic recovery.
                guard ValidationFixture.tracksSessionScene else { return }
                switch phase {
                case .active:
                    guard !reset.isResetting, !DevModeController.shared.switching else { return }
                    session.becameActive(pairing: pairing)
                case .inactive:
                    session.becameInactive()
                case .background:
                    session.enteredBackground()
                @unknown default:
                    session.becameInactive()
                }
            }
            .environmentObject(updates).environmentObject(reset)
            .environmentObject(library)
            .environment(\.elsepinVisualStyle, preferences.visualStyle)
            .environment(\.elsepinIconDesign, preferences.iconSelection.design)
            .environment(\.stopNetworkPathOverride, ValidationFixture.stopNetworkPath)
            .environment(\.dynamicTypeSize, ValidationFixture.largeText ? .accessibility5 : .large)
            .modifier(ValidationAppearance(welcome: showsWelcome, scheme: colorScheme))
            .tint(ElsepinPalette.color(.accent, style: preferences.visualStyle))
            .onReceive(NotificationCenter.default.publisher(for: ValidationFixture.routeReplacementRequest)) { _ in
                Task { await replaceRoute() }
            }
            .onReceive(NotificationCenter.default.publisher(for: ValidationFixture.insertBoundaryStop)) { _ in
                guard ValidationFixture.liveBoundaryStop, session.journey?.state == .paused,
                      let route = session.activeRoute, route.manualDriveMPH != nil, route.stops.isEmpty else { return }
                if let error = session.addRouteStop(routeID: route.id, name: "Speed boundary", fraction: 0.5, wait: 0) {
                    preconditionFailure("Could not insert live boundary stop: \(error)")
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: ValidationFixture.expireRouteRequest)) { _ in
                guard session.validationExpireRouteEvidence() else { return }
                let reply = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.route-expired" as CFString)
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), reply, nil, nil, true)
            }
            .task { await ValidationFixture.interruptRecentRouteAccess(session) }
            .task {
                guard !started else { return }; started = true
                if ValidationRecoveryTrace.seeding {
                    await ValidationRecoveryTrace.seed(session.recovery)
                    checkpointSeeded = true
                    return
                }
                if ValidationUpdateFeed.enabled {
                    await updates.checkIfDue()
                    await updates.checkIfDue()
                }
                preferences.liveActivities = false; preferences.connectionAlerts = false
                if ValidationFixture.scenario == "route-identity-glass" { preferences.stopPauseFinish = .glass }
                if ValidationFixture.mapZoomWorkload == "route" {
                    _ = session.followRoute(ValidationFixture.mapZoomRoute(), pairing: pairing, smoothing: false)
                }
                // A cold SpringBoard prompt can consume the entire first-write
                // deadline. For held-session checks, prepare the pin only after
                // the system prompt finishes. Keep the real session timer intact.
                let preparingHold = ["hold-relaunch", "held-location"].contains(ValidationFixture.scenario) &&
                    ProcessInfo.processInfo.arguments.contains("--prepare-held-session")
                if sessionScenario || ValidationFixture.routeReconnect || ValidationFixture.routePace || preparingHold {
                    // Request system UI only once the new simulator app is active.
                    // The test still requires the real authorization callback.
                    while UIApplication.shared.applicationState != .active {
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                    guard !Task.isCancelled else { return }
                    permissionStage = "Waiting for notification authorization"
                    let allowed = await SessionNotifications.shared.requestPermission()
                    permissionStage = allowed ? "Authorized" : "Not authorized"
                    permissionsReady = true
                }
                if ValidationFixture.cellularHandoff {
                    session.selectPin(ValidationFixture.points[0], name: "Test garden entrance")
                }
                if ValidationFixture.scenario == "pin-address-refresh" {
                    let destination = ValidationFixture.points[0]
                    let adjacent = CLLocationCoordinate2D(latitude: destination.latitude + 0.00001, longitude: destination.longitude)
                    session.pushNamedRecent(name: "My saved destination", coordinate: destination)
                    session.selectPin(adjacent, name: "Explicit neighboring label")
                    session.selectPin(destination)
                } else if !sessionScenario && !session.reopenedWithoutConnection && !ValidationFixture.firstLaunch && !ValidationFixture.routeReconnect
                            && !ValidationFixture.routePace && !ValidationFixture.scenario.hasPrefix("home-")
                            && ValidationFixture.scenario != "widget-home-screen"
                            && !ProcessInfo.processInfo.arguments.contains("--start-spotlight") {
                    session.selectPin(ValidationFixture.points[0], name: "Test garden entrance")
                }
                if ValidationFixture.scenario == "pin-adjustment" {
                    preferences.mapPinSize = 48
                    session.selectPin(ValidationFixture.points[1], name: ValidationFixture.longName)
                }
                if ["search", "search-cache"].contains(ValidationFixture.scenario) { showSearch = true }
            }
            .task(id: session.activeRoute?.id) {
                guard ValidationFixture.scenario == "moving", let route = session.activeRoute,
                      let index = await route.prepareSnapIndex(), !Task.isCancelled,
                      session.activeRoute?.id == route.id else { return }
                // Observe the actual shared production cache and perform a query.
                // No parallel fixture index or runtime backend override is used.
                let copy = route
                let reused = await copy.prepareSnapIndex()
                guard !Task.isCancelled, session.activeRoute?.id == route.id else { return }
                let match = index.nearest(to: route.track.point(at: route.track.length * 0.4),
                                          preferredDistance: route.track.length * 0.4)
                routeIndexBackend = reused === index && match != nil ? index.backend.rawValue : "failed"
            }
            .task(id: runSession) {
                guard runSession else { return }
                if ValidationFixture.tracksSessionScene {
                    precondition(scenePhase == .active && session.validationSessionIsForeground,
                                 "The validation route must start in the active scene")
                }
                    if MovingSeekBaseline.enabled {
                        movingSeekReport = await MovingSeekBaseline.run(session: session, pairing: pairing)
                        return
                    }
                    if ValidationFixture.tightTurns {
                        session.changeTravelMode(.drive)
                        session.setSpeedMPH(ValidationFixture.tightTurnSpeed, for: .drive)
                        DeveloperLogStore.shared.setEnabled(true)
                        let log = Logger(subsystem: "com.n3mostudio.elsepin.validation", category: "RouteCapture")
                        ValidationFollowTrace.start()
                        guard DeveloperLogObserver.shared.startRouteTurnCapture(),
                              session.followRoute(ValidationFixture.route, pairing: pairing, smoothing: false) else {
                            routeTurnFailure = "Failed: could not start turn capture or route"
                            log.error("Could not begin turn capture or start the route")
                            return
                        }
                        // Collect independently of XCTest taps and accessibility snapshot latency.
                        log.notice("Observation started")
                        do {
                            try await Task.sleep(for: .seconds(12))
                            ValidationFollowTrace.finish()
                            DeveloperLogObserver.shared.finishRouteTurnCapture(reason: "validation_window")
                            log.notice("Observation finished. Export requested")
                            let data = try await DeveloperLogStore.shared.export()
                            let pages = currentTightTurnPages(in: data)
                            log.notice("Export finished with \(pages.count) pages")
                            if pages.isEmpty { routeTurnFailure = "Failed: no complete turn samples" }
                            else { routeTurnPages = pages }
                        } catch is CancellationError {
                            routeTurnFailure = "Failed: turn observation cancelled"
                            log.error("Observation cancelled")
                        } catch {
                            routeTurnFailure = "Failed: turn export failed"
                            log.error("Observation export failed")
                        }
                        return
                    }
                    if ValidationFixture.scenario == "route-camera" {
                        _ = session.teleport(to: CLLocationCoordinate2D(latitude: 37.779, longitude: -122.419), pairing: pairing)
                        return
                    }
                    if ValidationFixture.routeIdentityScenario,
                       !["route-identity-unsaved", "route-identity-disconnected"].contains(ValidationFixture.scenario) {
                        guard let id = ValidationFixture.seededRouteID,
                              let trip = library.trips.first(where: { $0.id == id }),
                              let route = trip.plannedRoute else {
                            preconditionFailure("Missing or unreadable saved-route fixture")
                        }
                        // Start through the saved-trip path so editing inherits
                        // the saved speed and arrival choice as well as the ID.
                        let planner = RoutePlanner()
                        planner.useSaved(trip, prepared: route)
                        guard planner.prepareSelectedRoute(mode: trip.mode, speedMPH: trip.speedMPH,
                                                           smoothMovement: trip.smoothMovement),
                              let prepared = planner.preparedRoute,
                              session.startPreparedRoute(prepared, pairing: pairing) else {
                            preconditionFailure("Could not start the saved-route fixture")
                        }
                        precondition(session.activeSavedTripID == id, "Lost the saved route before editing")
                    } else {
                        _ = session.followRoute(ValidationFixture.route, pairing: pairing, smoothing: false)
                    }
                    if ValidationFixture.scenario == "paused" {
                        for _ in 0..<50 where session.effectivePhase != .active {
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                        session.applyRoutePause(session.routePauseRequest)
                    }
            }
    }
}

private func currentTightTurnPages(in export: Data) -> [String] {
    let lines = String(decoding: export, as: UTF8.self).split(separator: "\n")
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let header = lines.first,
          let info = try? decoder.decode(DeveloperLogEvent.self, from: Data(header.utf8)),
          info.event == "export_information" else { return [] }

    var capture: String?
    var finished = false
    var pages: [String] = []
    for line in lines.dropFirst() where line.contains("\"event\":\"route_turn_capture_") {
        guard let record = try? decoder.decode(DeveloperLogEvent.self, from: Data(line.utf8)),
              record.process == info.process, let id = record.details["capture"] else { continue }
        if record.event == "route_turn_capture_started" {
            capture = id
            finished = false
            pages = []
        } else if id == capture, !finished {
            if record.event == "route_turn_capture_samples", let samples = record.details["samples"] {
                pages.append(samples)
            }
            if record.event == "route_turn_capture_finished" { finished = true }
        }
    }
    return finished ? pages : []
}
