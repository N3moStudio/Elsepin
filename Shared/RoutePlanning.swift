import Foundation

enum RouteNetwork: String, Codable {
    case walking, cycling, driving

    var title: String {
        switch self {
        case .walking: return "Walking paths"
        case .cycling: return "Cycling route"
        case .driving: return "Driving route"
        }
    }
}

/// New plans may use different presets for directions and movement. An unset
/// pair preserves the previous behavior, including the last active mode.
struct NewRouteDefaults: Equatable {
    static let pathKey = "shift.newRoutePath"
    static let movementKey = "shift.newRouteMovement"
    var path: RouteNetwork?
    var movement: TravelMode?

    func resolve(last: TravelMode) -> (directions: TravelMode, movement: TravelMode) {
        let directions: TravelMode
        switch path {
        case .walking: directions = .walk
        case .cycling: directions = .cycle
        case .driving: directions = .drive
        case nil: directions = last
        }
        return (directions, movement ?? directions)
    }
}

enum TravelMode: String, CaseIterable, Identifiable, Codable {
    case walk, run, cycle, eBike, drive

    var id: String { rawValue }
    var title: String {
        switch self {
        case .walk: return "Walk"
        case .run: return "Run"
        case .cycle: return "Cycle"
        case .eBike: return "E-bike"
        case .drive: return "Drive"
        }
    }
    var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .cycle, .eBike: return "bicycle"
        case .drive: return "car.fill"
        }
    }
    var routeNetwork: RouteNetwork {
        switch self {
        case .walk, .run: return .walking
        case .cycle, .eBike: return .cycling
        case .drive: return .driving
        }
    }
    var speedRangeMPH: ClosedRange<Double> {
        switch self {
        case .walk: return 1...6
        case .run: return 1...15
        case .cycle, .eBike: return 1...35
        case .drive: return 1...90
        }
    }
    /// Only speeds accepted by older builds are eligible for migration.
    func migratedStoredSpeed(_ value: Double) -> Double {
        self == .drive && (90...200).contains(value) ? min(value, speedRangeMPH.upperBound) : value
    }

    var defaultSpeedMPH: Double { self == .eBike ? EBikeSpeed.defaultMPH : (SpeedConversion.mph(metresPerSecond: baseSpeed) * 10).rounded() / 10 }
    func clampedSpeedMPH(_ value: Double) -> Double {
        guard value.isFinite else { return defaultSpeedMPH }
        return min(speedRangeMPH.upperBound, max(speedRangeMPH.lowerBound, value))
    }
    func needsRouteChoice(changingTo other: TravelMode) -> Bool {
        (self == .drive) != (other == .drive)
    }
    /// Metres per second; e-bike playback reads its adjustable speed separately.
    var baseSpeed: Double {
        switch self {
        case .walk: return 1.4
        case .run: return 3.3
        case .cycle: return 6.5
        case .eBike: return EBikeSpeed.metresPerSecond(EBikeSpeed.defaultMPH)
        case .drive: return 13.4
        }
    }
}

enum EBikeSpeed {
    static let range: ClosedRange<Double> = 1...35
    static let defaultMPH: Double = 20
    static let preferenceKey = "locus.eBikeSpeedMPH"

    static func clamped(_ mph: Double) -> Double {
        guard mph.isFinite else { return defaultMPH }
        return min(range.upperBound, max(range.lowerBound, mph))
    }
    static func metresPerSecond(_ mph: Double) -> Double { SpeedConversion.metresPerSecond(mph: clamped(mph)) }
}

/// Route provenance remains visible even when the user changes playback speed.
enum RoutePathSource: Equatable, Codable {
    case apple(RouteNetwork), walkingForCycling(fallback: Bool), mixedCyclingWalking, mixedModes, drawn, gpx

    var isAutomatic: Bool {
        switch self {
        case .apple, .walkingForCycling, .mixedCyclingWalking, .mixedModes: return true
        case .drawn, .gpx: return false
        }
    }
    func supports(_ mode: TravelMode) -> Bool {
        if case .apple(let network) = self { return network == mode.routeNetwork }
        if case .walkingForCycling = self { return mode != .drive }
        if self == .mixedCyclingWalking { return mode != .drive }
        if self == .mixedModes { return false }
        return true
    }
    var title: String {
        switch self {
        case .apple(let network): return "Apple Maps · \(network.title)"
        case .walkingForCycling(let fallback): return fallback ? "Walking path · no bike route found" : "Walking path · selected"
        case .mixedCyclingWalking: return "Cycling + walking paths"
        case .mixedModes: return "Directions for each travel mode"
        case .drawn: return "Drawn path"
        case .gpx: return "Imported GPX"
        }
    }
    var pathNetwork: RouteNetwork? {
        switch self {
        case .apple(let network): return network
        case .walkingForCycling: return .walking
        case .drawn, .gpx, .mixedCyclingWalking, .mixedModes: return nil
        }
    }
    var familyTitle: String {
        switch pathNetwork {
        case .walking: return "Walk/Run path"
        case .cycling: return "Cycle/E-bike path"
        case .driving: return "Drive path"
        case nil:
            switch self {
            case .drawn: return "Drawn path"
            case .gpx: return "Imported path"
            default: return "Mixed path"
            }
        }
    }
    var cyclingWarning: String? {
        switch self {
        case .walkingForCycling(let fallback):
            let reason = fallback ? "No bike route found." : "Walking path selected."
            return "\(reason) This walking path may include stairs or bike restrictions."
        case .mixedCyclingWalking:
            return "Parts of this route use walking paths. Check for stairs or bike restrictions."
        default: return nil
        }
    }
    func trayNote(mode: TravelMode) -> String? {
        if case .walkingForCycling = self {
            return mode.routeNetwork == .cycling ? "Walking path · \(mode.title) speed" : "Walking path"
        }
        if self == .mixedCyclingWalking { return "Includes walking paths" }
        return playbackNote(mode: mode)
    }
    /// The footer describes the whole plan. A first-leg edit must not imply
    /// that the same movement applies to every later section.
    func plannerNote(modes: [TravelMode], defaultMode: TravelMode) -> String? {
        if let cyclingWarning { return cyclingWarning }
        let first = modes.first ?? defaultMode
        if self == .apple(.walking),
           first.routeNetwork == .cycling || modes.contains(where: { $0.routeNetwork == .cycling }) {
            return "Bikes follow walking paths. Check for stairs or bike restrictions."
        }
        if let network = pathNetwork, modes.contains(where: { $0 != first }) {
            guard modes.contains(where: { $0.routeNetwork != network }) else { return nil }
            return "\(network.title) · Mode set by leg"
        }
        return playbackNote(mode: first)
    }
    func playbackNote(mode: TravelMode) -> String? {
        if let cyclingWarning { return cyclingWarning }
        if self == .mixedModes { return "This path includes sections with different travel modes." }
        if let network = pathNetwork, network != mode.routeNetwork {
            return "Keeping the \(network.title.lowercased()) at \(mode.title.lowercased()) speed."
        }
        return nil
    }
}

/// Provider geometry spans are independent of movement edits and stop names.
struct RoutePathSpan: Codable, Equatable {
    let startMetres: Double
    var endMetres: Double
    let source: RoutePathSource

    static func valid(_ spans: [Self], length: Double) -> Bool {
        guard (1...22).contains(spans.count), length.isFinite, length > 0 else { return false }
        var cursor = 0.0
        for span in spans {
            guard span.startMetres.isFinite, span.endMetres.isFinite,
                  abs(span.startMetres - cursor) <= 0.05, span.endMetres > span.startMetres,
                  span.endMetres <= length + 0.05 else { return false }
            cursor = span.endMetres
        }
        return abs(cursor - length) <= 0.05
    }

    /// Only add a caption when the movement label alone would be misleading.
    static func pathNote(in spans: [Self], from start: Double, to end: Double,
                         fallback: RoutePathSource, mode: TravelMode) -> String? {
        guard start.isFinite, end.isFinite, start >= 0, end > start else { return nil }
        let sources = spans.filter { $0.startMetres < end && $0.endMetres > start }.map(\.source)
        let path = sources.isEmpty ? fallback : RouteDirectionsPolicy.itinerarySource(sources)
        if path == .mixedCyclingWalking { return "Cycling and walking paths" }
        if path == .mixedModes { return sources.isEmpty ? nil : "Mixed paths" }
        guard let network = path.pathNetwork, network != mode.routeNetwork else { return nil }
        return network == .walking ? "Walking path" : network.title
    }

    static func familyTitle(in spans: [Self], for range: ClosedRange<Double>, fallback: RoutePathSource) -> String {
        let families = spans.filter { $0.startMetres < range.upperBound && $0.endMetres > range.lowerBound }
            .map { $0.source.familyTitle }
        guard let first = families.first else { return fallback.familyTitle }
        return families.allSatisfy { $0 == first } ? first : "Mixed path"
    }
}

enum RouteMovement {
    /// Bounded steps allow a speed edit to take effect without waiting for a
    /// whole polyline segment. Never advance using time spent suspended.
    static func step(remainingMetres: Double, metresPerSecond: Double) -> (metres: Double, seconds: Double)? {
        guard remainingMetres.isFinite, metresPerSecond.isFinite,
              remainingMetres > 0, metresPerSecond > 0 else { return nil }
        let seconds = min(0.5, remainingMetres / metresPerSecond)
        return (min(remainingMetres, metresPerSecond * seconds), seconds)
    }
}

/// A marker may expire while it is only a preview. An explicit tap accepts the
/// command once; waiting behind another write must not silently expire it.
struct AcceptedRouteSeek: Equatable {
    let routeID: UUID
    let metres: Double
    let direction: RouteSeekDirection?

    init?(_ preview: RouteSeek, routeID: UUID?, now: Date, direction: RouteSeekDirection? = nil) {
        guard preview.isValid(routeID: routeID, now: now) else { return nil }
        self.routeID = preview.routeID
        metres = preview.metres
        self.direction = direction
    }

    func belongs(to routeID: UUID?) -> Bool { self.routeID == routeID }

    func canDispatch(from travelledMetres: Double) -> Bool {
        direction?.allows(target: metres, from: travelledMetres) ?? true
    }
}

struct RouteSeekCompletion: Equatable {
    let attemptID: UUID
    let routeID: UUID
    let generation: Int
    let metres: Double

    func isCurrent(routeID: UUID?, generation: Int) -> Bool {
        self.routeID == routeID && self.generation == generation
    }
}

/// A direction-step review commits to the side of the route cursor the user chose.
enum RouteSeekDirection: Equatable {
    case forward, backward

    init?(target: Double, reviewedFrom: Double) {
        if RouteSeekDirection.forward.allows(target: target, from: reviewedFrom) { self = .forward }
        else if RouteSeekDirection.backward.allows(target: target, from: reviewedFrom) { self = .backward }
        else { return nil }
    }

    func allows(target: Double, from cursor: Double) -> Bool {
        guard target.isFinite, cursor.isFinite, target >= 0, cursor >= 0 else { return false }
        return self == .forward ? target > cursor + 0.01 : target < cursor - 0.01
    }
}

/// Capture the action the user saw. A repeated delivery can never undo the
/// first one, affect a replacement trip or win after a newer Resume.
struct RoutePauseRequest {
    let worker: UUID
    let revision: UInt64
    let pause: Bool

    func applies(to activeWorker: UUID, revision activeRevision: UInt64, paused: Bool) -> Bool {
        worker == activeWorker && revision == activeRevision && pause != paused
    }
}

enum RouteRefreshPolicy {
    /// Moving playback already sends locations. A separate heartbeat competes
    /// with Pause/Teleport, so refresh only held positions or stale evidence.
    static func shouldSend(workerActive: Bool, paused: Bool, waitingAtStop: Bool,
                           hasPendingSeek: Bool, phase: SessionPhase) -> Bool {
        switch phase {
        case .idle, .stopping, .disconnected: return false
        case .connecting, .reconnecting, .unverified: return true
        case .active:
            if hasPendingSeek { return false }
            return !workerActive || paused || waitingAtStop
        }
    }

    static func stateAfterPause(paused: Bool, writeInFlight: Bool, waitingAtStop: Bool) -> JourneyState {
        if paused { return writeInFlight ? .pausing : .paused }
        return waitingAtStop ? .waiting : .moving
    }
}

enum JourneyState: String, Codable, Hashable {
    case moving, waiting, pausing, paused, stopping, seeking, arrived, interrupted
    var title: String {
        switch self {
        case .moving: return "Following route"
        case .waiting: return "Waiting at stop"
        case .pausing: return "Pausing…"
        case .paused: return "Route paused"
        case .stopping: return "Stopping route…"
        case .seeking: return "Moving to selected point…"
        case .arrived: return "Arrived"
        case .interrupted: return "Journey interrupted"
        }
    }
}

/// Opening the joystick is a UI action, never permission to start a session.
enum JoystickAccess: Equatable {
    case ready, notStarted, needsConnection, routeInProgress, busy

    static func check(sessionRequested: Bool, hasLocation: Bool, phase: SessionPhase,
                      hasRoute: Bool, isBusy: Bool) -> JoystickAccess {
        if isBusy { return .busy }
        guard sessionRequested, hasLocation else { return .notStarted }
        guard phase == .active else { return .needsConnection }
        guard !hasRoute else { return .routeInProgress }
        return .ready
    }

    var message: String? {
        switch self {
        case .ready: return nil
        case .notStarted: return "Location hasn't been spoofed yet."
        case .needsConnection: return "Reconnect before using the joystick."
        case .routeInProgress: return "Stop the route before using the joystick."
        case .busy: return "Wait for the current location update to finish."
        }
    }
}

struct RouteInstruction: Identifiable, Codable, Equatable {
    static let suppliedPathText = "Follow the supplied path"

    let id: Int
    let text: String
    let endDistance: Double
    var isTurnByTurn: Bool? = nil
    var maneuver: RouteManeuverAnchor? = nil

    func usesStepDistance(routeSource: RoutePathSource) -> Bool {
        // Older saved repeats used a single mixed source for the connector and supplied path.
        isTurnByTurn ?? (routeSource.isAutomatic && text != Self.suppliedPathText)
    }

    func jumpAvailability(on track: RouteTrack, source: RoutePathSource, previousEnd: Double) -> RouteManeuverAvailability {
        guard source.isAutomatic, isTurnByTurn == true else { return .unavailable(.noTurn) }
        guard let maneuver else { return .unavailable(.missingAnchor) }
        if maneuver.metres == 0, previousEnd == 0, maneuver.point.isValid,
           maneuver.point.distance(to: track.points[0]) <= 1 { return .unavailable(.routeStart) }
        guard maneuver.metres >= previousEnd - 0.01, maneuver.matches(track, endingAt: endDistance) else {
            return .unavailable(.unverifiedAnchor)
        }
        return .available(maneuver)
    }

    func jumpAnchor(on track: RouteTrack, source: RoutePathSource, previousEnd: Double) -> RouteManeuverAnchor? {
        jumpAvailability(on: track, source: source, previousEnd: previousEnd).anchor
    }

    func rebased(id: Int, by offset: Double, limit: Double, from source: RoutePathSource) -> Self {
        Self(id: id, text: text, endDistance: min(limit, endDistance + offset),
             isTurnByTurn: usesStepDistance(routeSource: source),
             maneuver: maneuver.map { RouteManeuverAnchor(metres: $0.metres + offset, point: $0.point) })
    }

    static func forRepeat(original: [Self], source: RoutePathSource,
                          connector: (instructions: [Self], source: RoutePathSource)?,
                          initialGap: Double, offset: Double, totalDistance: Double) -> [Self] {
        var instructions: [Self] = []
        if let connector {
            instructions = connector.instructions.enumerated().map { index, step in
                step.rebased(id: index, by: initialGap, limit: offset, from: connector.source)
            }
            if offset > 0, instructions.last.map({ $0.endDistance < offset - 0.5 }) ?? true {
                instructions.append(Self(id: instructions.count, text: "Continue to the route start",
                                         endDistance: offset, isTurnByTurn: false))
            }
        }
        for step in original {
            instructions.append(step.rebased(id: instructions.count, by: offset, limit: totalDistance, from: source))
        }
        if original.isEmpty {
            instructions.append(Self(id: instructions.count,
                                     text: source.isAutomatic ? "Continue on the route" : suppliedPathText,
                                     endDistance: totalDistance, isTurnByTurn: false))
        }
        return instructions
    }
}

struct JourneyProgress: Equatable {
    let totalMetres: Double
    private(set) var travelledMetres: Double = 0
    var state: JourneyState = .moving

    var remainingMetres: Double { max(0, totalMetres - travelledMetres) }
    var fraction: Double { totalMetres > 0 ? min(1, max(0, travelledMetres / totalMetres)) : 0 }

    mutating func confirmMovement(_ metres: Double) {
        guard metres.isFinite, metres >= 0, totalMetres.isFinite else { return }
        travelledMetres = min(totalMetres, travelledMetres + metres)
    }

    /// Called only after a seek command succeeds; backwards jumps are explicit.
    mutating func confirmPosition(_ metres: Double) {
        guard metres.isFinite, totalMetres.isFinite else { return }
        travelledMetres = min(totalMetres, max(0, metres))
    }

    func remainingSeconds(speed: Double, fresh: Bool) -> TimeInterval? {
        guard state == .moving, fresh, speed.isFinite, speed > 0 else { return nil }
        return remainingMetres / speed
    }

    func instructionIndex(in steps: [RouteInstruction]) -> Int? {
        guard !steps.isEmpty else { return nil }
        return steps.firstIndex { $0.endDistance > travelledMetres + 0.5 } ?? steps.indices.last
    }
}

struct JourneyActivity: Codable, Hashable {
    let state: JourneyState
    let progress: Double
    let remainingMetres: Double
    let estimatedArrival: Date?
}

enum JourneyText {
    static func distance(_ metres: Double) -> String {
        guard metres.isFinite, metres >= 0 else { return "—" }
        return metres < 160.9344 ? String(format: "%.0f ft", metres * 3.28084) : String(format: "%.1f mi", metres / 1609.344)
    }
    static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "—" }
        let minutes = max(1, Int(min(seconds / 60, 525600).rounded(.up)))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) hr \(minutes % 60) min"
    }
}
