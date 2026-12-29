import Foundation

enum MovementDefaults {
    static let smoothKey = "locus.smoothMovement"
    static let migrationKey = "locus.smoothDefaultOff.v1"

    static func loadSmoothMovement(from defaults: UserDefaults) -> Bool {
        // Apply the requested new default once to upgrades as well as installs.
        // Later explicit choices, including a saved trip's setting, are retained.
        if !defaults.bool(forKey: migrationKey) {
            defaults.set(false, forKey: smoothKey)
            defaults.set(true, forKey: migrationKey)
        }
        return defaults.bool(forKey: smoothKey)
    }
}

struct TripWaypoint: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var point: RoutePoint
    var waitSeconds: Double = 60
}

struct RouteStop: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var metres: Double
    var waitSeconds: Double

    func isValid(length: Double) -> Bool {
        metres.isFinite && metres >= 0 && metres <= length && StopDuration.isValid(waitSeconds)
    }
}

/// Countdown advances only while the route worker is awake, fresh, and unpaused.
/// A resume after suspension must never silently consume the whole stop.
struct RouteStopProgress: Equatable, Codable {
    private(set) var completed: Set<UUID> = []
    private(set) var currentID: UUID?
    private(set) var remainingSeconds: Double = 0

    func isValid(for stops: [RouteStop], at metres: Double) -> Bool {
        let ids = Set(stops.map(\.id))
        guard completed.isSubset(of: ids), remainingSeconds.isFinite, remainingSeconds >= 0,
              stops.filter({ completed.contains($0.id) }).allSatisfy({ $0.metres <= metres + 0.05 }) else { return false }
        if let currentID {
            guard !completed.contains(currentID), let stop = stops.first(where: { $0.id == currentID }) else { return false }
            return abs(stop.metres - metres) <= 0.05 && remainingSeconds <= stop.waitSeconds
        }
        return remainingSeconds == 0
    }

    func next(in stops: [RouteStop]) -> RouteStop? { stops.first { !completed.contains($0.id) } }

    // A waypoint can shape the road without interrupting movement. Mark it
    // complete only after the phone accepts a point at or beyond it.
    func nextMovementBoundary(in stops: [RouteStop]) -> RouteStop? {
        stops.first { $0.waitSeconds > 0 && !completed.contains($0.id) }
    }

    mutating func passThroughStops(in stops: [RouteStop], through metres: Double) {
        for stop in stops where stop.metres <= metres && stop.waitSeconds == 0 && !completed.contains(stop.id) {
            completed.insert(stop.id)
        }
    }

    mutating func arrive(_ stop: RouteStop) {
        guard currentID != stop.id, !completed.contains(stop.id) else { return }
        currentID = stop.id
        remainingSeconds = stop.waitSeconds
        if remainingSeconds <= 0 { finish() }
    }

    typealias WaitInterval = (id: UUID, start: TimeInterval, scheduled: TimeInterval, foreground: Bool)

    /// The worker and an interrupting action share one interval. Whichever
    /// settles it first consumes it, even when that wait is being removed.
    mutating func settleInterval(_ interval: inout WaitInterval?, now: TimeInterval,
                                 canCount: Bool, foreground: Bool, removing delays: [RouteStop] = []) {
        discardDelays(delays)
        guard let pending = interval else { return }
        interval = nil
        guard canCount, currentID == pending.id else { return }
        settleWait(elapsed: now - pending.start, scheduled: pending.scheduled,
                   stayedForeground: pending.foreground && foreground)
    }

    /// A late foreground wake still completed the scheduled wait. Never
    /// credit the excess delay or count a suspension as time spent waiting.
    mutating func settleWait(elapsed: Double, scheduled: Double, stayedForeground: Bool) {
        guard scheduled.isFinite, scheduled > 0, elapsed.isFinite, elapsed > 0 else { return }
        let budget = scheduled + 0.25
        if elapsed <= budget {
            tick(elapsed, maximumElapsed: budget)
        } else if stayedForeground && elapsed - scheduled <= 1.5 {
            // Dropping a whole tick here could repeat a short final wait forever.
            tick(scheduled, maximumElapsed: scheduled)
        }
    }

    mutating func tick(_ seconds: Double, maximumElapsed: Double = 0.5) {
        guard currentID != nil, seconds.isFinite, seconds > 0,
              maximumElapsed.isFinite, maximumElapsed > 0 else { return }
        // Legacy callers retain their half-second cap. The route worker may
        // supply its known sleep budget after checking lifecycle/revision state.
        remainingSeconds = max(0, remainingSeconds - min(maximumElapsed, seconds))
        if remainingSeconds <= 0 { finish() }
    }
    mutating func finish() {
        if let currentID { completed.insert(currentID) }
        currentID = nil
        remainingSeconds = 0
    }
    mutating func seek(to metres: Double, stops: [RouteStop]) {
        completed = Set(stops.filter { $0.metres < metres - 0.01 }.map(\.id))
        currentID = nil
        remainingSeconds = 0
    }
    /// Undo returns to the acknowledged position without undoing live route edits.
    /// Compare the final plan with the original once, even after multiple edits.
    mutating func restore(_ undo: RouteJumpUndo, in stops: [RouteStop]) {
        self = undo.stops
        guard stops != undo.playbackStops else { return }

        // A live insertion can displace simulated waits. Forget their IDs too.
        let remainingIDs = Set(stops.map(\.id))
        discardDelays(undo.playbackStops.filter { !remainingIDs.contains($0.id) })
        let originalIDs = Set(undo.playbackStops.map(\.id))
        let waiting = stops.first { $0.id == currentID }
        // Use seek's tolerance, but never interrupt a partial wait with a new
        // stop just before it. A new stop at the same point remains pending.
        let boundary = max(undo.metres - 0.01, waiting?.metres ?? 0)
        for stop in stops where stop.metres < boundary && !originalIDs.contains(stop.id) {
            completed.insert(stop.id)
        }
        if let waiting, let original = undo.playbackStops.first(where: { $0.id == waiting.id }),
           original.waitSeconds != waiting.waitSeconds {
            let elapsed = max(0, original.waitSeconds - remainingSeconds)
            remainingSeconds = max(0, waiting.waitSeconds - elapsed)
            if remainingSeconds == 0 { finish() }
        }
    }
    mutating func discardDelays(_ delays: [RouteStop]) {
        for delay in delays {
            if currentID == delay.id { finish() }
            completed.remove(delay.id)
        }
    }
    func remainingWait(in stops: [RouteStop]) -> Double {
        stops.reduce(0) { sum, stop in
            if completed.contains(stop.id) { return sum }
            return sum + (stop.id == currentID ? remainingSeconds : stop.waitSeconds)
        }
    }
}

// Decode-only compatibility. A retired light's saved duration was the editor's
// inactive fallback, often a minute. Keep its geometry without inventing a stop.
private enum LegacyStopKey: CodingKey { case signal, signalWaits }

private func decodedWait(_ seconds: Double, from decoder: Decoder) throws -> Double {
    let legacy = try decoder.container(keyedBy: LegacyStopKey.self)
    guard let value = try legacy.decodeIfPresent(String.self, forKey: .signal) else { return seconds }
    guard value == "enabled", StopDuration.isValid(seconds) else {
        throw DecodingError.dataCorruptedError(forKey: .signal, in: legacy, debugDescription: "Invalid legacy stop")
    }
    return 0
}

extension TripWaypoint {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        point = try values.decode(RoutePoint.self, forKey: .point)
        waitSeconds = try decodedWait(values.decode(Double.self, forKey: .waitSeconds), from: decoder)
    }
}

extension RouteStop {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        metres = try values.decode(Double.self, forKey: .metres)
        waitSeconds = try decodedWait(values.decode(Double.self, forKey: .waitSeconds), from: decoder)
    }
}

extension RouteStopProgress {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        completed = try values.decode(Set<UUID>.self, forKey: .completed)
        currentID = try values.decodeIfPresent(UUID.self, forKey: .currentID)
        remainingSeconds = try values.decode(Double.self, forKey: .remainingSeconds)
        if let currentID {
            let legacy = try decoder.container(keyedBy: LegacyStopKey.self)
            let waits = try legacy.decodeIfPresent([UUID: Double].self, forKey: .signalWaits)
            if waits?[currentID] != nil { finish() }
        }
    }
}

/// One in-memory return to the last accepted Teleport. A held location from a
/// route, joystick, recovery or previous process never becomes an undo target.
struct TeleportUndo: Equatable, Identifiable {
    static let key = "locus.teleportUndoSeconds"
    static let defaultSeconds = 5
    static let choices = [5, 10, 15, 30]
    static func seconds(_ value: Int) -> Int { choices.contains(value) ? value : defaultSeconds }

    let id = UUID()
    let session: UUID
    let from: RoutePoint
    let to: RoutePoint
    let expires: ContinuousClock.Instant

    init?(session: UUID, from: RoutePoint, to: RoutePoint, seconds: Int, now: ContinuousClock.Instant = .now) {
        guard from.isValid, to.isValid, from != to else { return nil }
        self.session = session
        self.from = from
        self.to = to
        self.expires = now.advanced(by: .seconds(Self.seconds(seconds)))
    }
    func available(session: UUID, point: RoutePoint?, now: ContinuousClock.Instant = .now) -> Bool {
        session == self.session && point == to && now < expires
    }
}

struct RouteJumpUndo: Equatable {
    static let duration: TimeInterval = 10
    let routeID: UUID
    let metres: Double
    let wasPaused: Bool
    let stops: RouteStopProgress
    let playbackStops: [RouteStop]
    let expiresAt: Date

    func isValid(routeID current: UUID?, now: Date) -> Bool {
        routeID == current && metres.isFinite && metres >= 0 && now < expiresAt
    }
}

struct RouteMotion {
    struct Turn {
        let metres: Double
        let angle: Double
        let radius: Double
    }
    let turns: [Turn]

    init(track: RouteTrack) {
        // Centre each probe on a real vertex. A fixed distance grid splits or
        // misses corners that land halfway between two samples.
        var result: [Turn] = []
        var lastProbe = -Double.infinity
        for i in 1..<(track.points.count - 1) {
            let distance = track.cumulative[i]
            // Bound the number of bends in a braking window by distance.
            // Index strides can skip an isolated corner on long sparse paths.
            if distance - lastProbe < 2 {
                // A nearby point on the approach must not hide the apex.
                guard track.turnAngle(atVertex: i) >= RouteTrack.sharpTurnDegrees else { continue }
            } else {
                lastProbe = distance
            }
            let span = min(10, distance, track.length - distance)
            guard span >= 0.5 else { continue }
            let a = track.point(at: distance - span), b = track.points[i], c = track.point(at: distance + span)
            let scale = max(0.000001, cos(b.latitude * .pi / 180))
            let ax = RoutePoint.longitudeDelta(b.longitude - a.longitude) * scale, ay = b.latitude - a.latitude
            let bx = RoutePoint.longitudeDelta(c.longitude - b.longitude) * scale, by = c.latitude - b.latitude
            let denominator = hypot(ax, ay) * hypot(bx, by)
            guard denominator > 0 else { continue }
            let cosine = min(1, max(-1, (ax * bx + ay * by) / denominator))
            let angle = acos(cosine)
            // Ignore nearly straight geometry. A 10 m probe smooths tiny map segments.
            guard angle > 0.01 else { continue }
            let approach = distance - track.cumulative[i - 1]
            let departure = track.cumulative[i + 1] - distance
            let radius: Double
            if angle < .pi / 6, min(approach, departure) >= span {
                // On a sparse arc the two edges can have different lengths.
                // Use the circle through all three vertices. The chord across
                // the turn subtends an interior angle of pi - angle.
                let across = sqrt(approach * approach + departure * departure + 2 * approach * departure * cosine)
                radius = across / (2 * sin(angle))
            } else {
                // Retain the local probe for sharp corners and dense geometry.
                radius = span / (2 * sin(angle / 2))
            }
            let turn = Turn(metres: distance, angle: angle, radius: radius)
            if let previous = result.last, previous.metres >= lastProbe {
                if radius < previous.radius { result[result.count - 1] = turn }
            } else {
                result.append(turn)
            }
        }
        turns = result
    }

    static func lookAhead(cruise: Double, mode: TravelMode) -> Double {
        max(25, cruise * cruise / (2 * braking(for: mode)) + 10 + cruise * MovementPlaybackClock.routeInterval)
    }

    func target(cruise: Double, position: Double, stopAt: Double, mode: TravelMode,
                speed: Double = 0, seconds: Double = MovementPlaybackClock.routeInterval,
                limits: RoadSpeedProfile? = nil, pace: DriveTraffic.Pace? = nil,
                sections: [RouteTravelSection] = []) -> Double {
        let braking = Self.braking(for: mode)
        let dt = MovementPlaybackClock.travelTime(for: seconds, interval: MovementPlaybackClock.routeInterval)
        // Choose a speed for the END of this tick. Include distance travelled
        // during this tick before reserving the remaining braking distance.
        func allowance(to distance: Double, at limit: Double) -> Double {
            let d = max(0, distance)
            let half = braking * dt / 2
            // A late reset can leave the edge inside even our shortest
            // possible step. Aim for its target now. step still bounds braking.
            if d <= (speed - half) * dt { return limit }
            let square = limit * limit + 2 * braking * d
            return max(limit, sqrt(max(0, square + half * half - braking * dt * speed)) - half)
        }
        let local = mode == .drive ? limits?.cruise(at: position, fallback: cruise) ?? cruise : cruise
        var target = min(local, allowance(to: stopAt - position, at: 0))
        let lookAhead = max(Self.lookAhead(cruise: local, mode: mode), local * local / (2 * braking) + 10 + local * dt)
        let through = min(stopAt, position + lookAhead)
        // Speed-only edges are rolling targets. Look through short legs so a
        // later, lower target can also be reached without abrupt braking.
        for (section, next) in zip(sections, sections.dropFirst()) {
            let edge = section.endMetres
            if edge > through || edge >= stopAt { break }
            guard edge > position + 0.001, next.mode == mode, section.speedMPH != next.speedMPH else { continue }
            var cap = next.metresPerSecond
            if mode == .drive {
                let planned = limits?.cruise(at: edge, fallback: cap) ?? cap
                let limit = limits?.limit(at: edge)
                cap = pace?.speed(at: edge, cruise: planned, limit: limit) ?? min(planned, limit ?? planned)
            }
            if cap < target { target = min(target, allowance(to: edge - position, at: cap)) }
        }
        if mode == .drive, let limits {
            target = min(target, limits.target(from: position, through: through, cruise: cruise,
                upcomingCruise: { edge in
                    guard edge < stopAt, let section = RouteTravelSection.current(in: sections, at: edge),
                          section.mode == .drive else { return nil }
                    return section.metresPerSecond
                }, allowance: allowance))
        }
        if mode == .drive, let pace {
            target = min(target, pace.speed(at: position, cruise: local, limit: limits?.limit(at: position)))
        }
        var low = 0, high = turns.count
        while low < high {
            let mid = (low + high) / 2
            if turns[mid].metres < position - 10 { low = mid + 1 } else { high = mid }
        }
        for turn in turns.dropFirst(low) {
            if turn.metres > min(stopAt, position + lookAhead) { break }
            let cornerSpeed: Double
            if mode == .drive {
                // A simulated comfort target in m/s², not a posted road speed.
                cornerSpeed = sqrt(2.5 * turn.radius)
            } else {
                guard turn.angle > .pi / 7 else { continue }
                cornerSpeed = cruise * max(0.15, 1 - turn.angle / .pi * 0.85)
            }
            if cornerSpeed < target {
                target = min(target, allowance(to: turn.metres - position - 10, at: cornerSpeed))
            }
        }
        return target
    }

    static func braking(for mode: TravelMode) -> Double { mode == .drive ? 3 : mode == .walk ? 1 : 1.8 }
    static func step(speed: Double, target: Double, remaining: Double, mode: TravelMode,
                     smooth: Bool, seconds: Double = MovementPlaybackClock.routeInterval) -> (speed: Double, metres: Double) {
        guard speed.isFinite, target.isFinite, remaining.isFinite, seconds.isFinite,
              speed >= 0, target >= 0, remaining > 0, seconds > 0 else { return (0, 0) }
        // Ordinary command latency counts toward travel time. A long sleep or
        // stalled connection gets only one normal step, never a catch-up leap.
        let dt = MovementPlaybackClock.travelTime(for: seconds, interval: MovementPlaybackClock.routeInterval)
        let acceleration = mode == .drive ? 2.2 : mode == .walk ? 0.8 : 1.3
        let next = smooth ? (target >= speed ? min(target, speed + acceleration * dt) : max(target, speed - braking(for: mode) * dt)) : target
        let movement = smooth ? (speed + next) * 0.5 * dt : next * dt
        let metres = min(remaining, max(0, movement))
        return (metres >= remaining ? 0 : next, metres)
    }
}

struct MovementPlaybackClock {
    static let routeInterval = 0.5
    static let minimumRouteInterval = routeInterval / 2
    static let joystickInterval = 0.25
    private static let maximumGap = 1.5
    private static let maximumWriteTime = 1.0
    private let interval: Double
    private var lastDispatch: Double
    private var mayShorten = false

    init(now: Double, interval: Double = MovementPlaybackClock.routeInterval) {
        self.interval = interval
        lastDispatch = now
    }
    mutating func reset(now: Double) {
        lastDispatch = now
        mayShorten = false
    }
    func delay(now: Double) -> Double {
        max(0, lastDispatch + interval - now)
    }
    /// A partial step at a corner should not cost a whole tick. Plan only
    /// from immutable geometry. Stop and section decisions still run at dispatch.
    func routeStep(now: Double, track: RouteTrack, from start: Double,
                   cruise: Double, smooth: Bool, speedChange: Double = .infinity) -> (delay: Double, limit: Double) {
        let endMetres = !smooth && speedChange > start ? min(speedChange, track.length) : track.length
        let ordinary = (delay(now: now), endMetres)
        guard mayShorten, !smooth, interval == Self.routeInterval,
              cruise.isFinite, cruise > 0, start >= 0, start < track.length else { return ordinary }
        let full = cruise * interval
        let minimum = Self.minimumRouteInterval
        let first = track.firstVertex(after: start)
        guard min(track.cumulative[first], endMetres) < start + 2 * full else { return ordinary }
        let end = track.nextWrite(from: start, toward: min(start + full, endMetres))
        let boundary: Double
        if end - start < full - 0.000001 {
            boundary = end
        } else {
            let next = track.nextWrite(from: end, toward: min(end + full, endMetres))
            // Split a tiny final remainder across two steps, keeping each
            // dispatch at least 250 ms apart. Re-evaluate after every reply.
            guard next > end, next - end < cruise * minimum else { return ordinary }
            boundary = (start + next) / 2
        }
        let due = max(minimum, (boundary - start) / cruise)
        return (max(0, lastDispatch + due - now), boundary)
    }
    mutating func advance(now: Double) -> Double {
        guard now.isFinite, now >= lastDispatch else { return 0 }
        let elapsed = Self.travelTime(for: now - lastDispatch, interval: interval)
        lastDispatch = now
        return elapsed
    }
    mutating func confirm(now: Double) {
        // Ordinary writes consume part of the interval between dispatches.
        // After a stall, wait a full tick and drop accumulated travel time.
        let duration = now - lastDispatch
        let ordinaryLimit = Self.maximumWriteTime / 2
        mayShorten = duration.isFinite && duration >= 0 && duration <= ordinaryLimit
        guard now.isFinite, duration > ordinaryLimit else { return }
        // Gradually discard timing debt as a write approaches a stall.
        // This avoids a full second of catch-up immediately after a slow write.
        let retained = max(0, Self.maximumWriteTime - duration)
        lastDispatch = now - retained
    }
    static func travelTime(for elapsed: Double, interval: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return elapsed > maximumGap ? interval : elapsed
    }
}

/// Only accepted positions from one uninterrupted movement belong in a window.
/// Use route distance so turning or looping never cancels forward progress.
struct RouteSpeedSamples {
    private struct Point { let metres: Double; let time: TimeInterval }
    private var points: [Point] = []
    static let freshness: TimeInterval = 1.5
    private(set) var metresPerSecond: Double?
    var expiresAt: TimeInterval? {
        guard metresPerSecond != nil, let last = points.last else { return nil }
        return last.time + Self.freshness
    }

    mutating func reset() {
        points.removeAll(keepingCapacity: true)
        metresPerSecond = nil
    }

    mutating func accept(metres: Double, at time: TimeInterval) {
        guard metres.isFinite, metres >= 0, time.isFinite else { reset(); return }
        if let last = points.last, time <= last.time || time - last.time > Self.freshness || metres < last.metres {
            reset()
        }
        points.append(Point(metres: metres, time: time))
        while points.count > 7 || time - points[0].time > 3.5 { points.removeFirst() }
        guard points.count >= 3, time - points[0].time >= 0.75 else {
            metresPerSecond = nil
            return
        }
        // Median pairwise slope (Theil–Sen), at most 21 values. A single late
        // acknowledgement cannot dominate the estimate as it can with two endpoints.
        var rates = [Double]()
        rates.reserveCapacity(21)
        for i in 1..<points.count {
            for j in 0..<i {
                let rate = (points[i].metres - points[j].metres) / (points[i].time - points[j].time)
                guard rate.isFinite else { reset(); return }
                rates.append(rate)
            }
        }
        rates.sort()
        metresPerSecond = rates[(rates.count - 1) / 2] / 2 + rates[rates.count / 2] / 2
    }

    func reading(at now: TimeInterval, state: JourneyState, connected: Bool) -> Double? {
        guard connected else { return nil }
        switch state {
        case .paused, .waiting, .arrived: return 0
        case .moving:
            guard let expiresAt, let last = points.last, now >= last.time, now < expiresAt else { return nil }
            return metresPerSecond
        case .pausing, .stopping, .seeking, .interrupted: return nil
        }
    }
}

struct SavedTrip: Identifiable, Codable, Equatable {
    var version = 1
    var id = UUID()
    var name: String
    var mode: TravelMode
    var speedMPH: Double
    var smoothMovement: Bool
    var originName: String
    var destinationName: String
    var points: [RoutePoint]
    var source: RoutePathSource
    var instructions: [RouteInstruction]
    var stops: [RouteStop]
    var calculatedAt: Date
    var savedAt = Date()
    var travelSections: [RouteTravelSection]? = nil
    var folder: String? = nil
    var arrival: ArrivalChoice? = nil
    var favorite: Bool? = nil
    var pathSpans: [RoutePathSpan]? = nil
    var isFavorite: Bool { favorite ?? false }

    /// A saved leg can change movement without replacing the original path
    /// or default mode. Show what the route will actually use.
    var movementTitle: String {
        guard let sections = travelSections, let first = sections.first else { return mode.title }
        return sections.dropFirst().allSatisfy { $0.mode == first.mode } ? first.mode.title : "Mixed"
    }

    func duplicated(existingNames: Set<String>, now: Date = Date()) -> Self {
        var copy = self
        copy.id = UUID()
        copy.savedAt = now
        // A duplicate is a generated new name, so it must fit the current cap.
        // Keep the marker intact and shorten only the generated copy, never a
        // grapheme; the original keeps its full legacy name.
        func copyTitle(_ marker: String) -> String {
            let room = max(0, NameLimit.route.maximumCharacters - marker.count)
            let base = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(room))
            return (base + marker).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let used = Set(existingNames.map { $0.lowercased() })
        var title = copyTitle(" (copy)")
        var number = 2
        while used.contains(title.lowercased()) {
            title = copyTitle(" (copy \(number))")
            number += 1
        }
        copy.name = title
        return copy
    }

    var isValid: Bool { validatedTrack != nil }

    /// Opening a saved trip consumes the same track used to validate its stops and instructions.
    var validatedTrack: RouteTrack? { validatedTrack(reusing: nil) }

    /// A planner snapshot usually shares the selected track's immutable point
    /// buffer. Recheck edited metadata even when the geometry is unchanged.
    func validatedTrack(reusing existing: RouteTrack?) -> RouteTrack? {
        guard version == 1, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 120, (folder.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 60 } ?? true),
              points.count <= 100_000, speedMPH.isFinite, mode.speedRangeMPH.contains(speedMPH), stops.count <= 20,
              Set(stops.map(\.id)).count == stops.count,
              let track = (existing?.points == points ? existing : RouteTrack(points)),
              stops.allSatisfy({ $0.isValid(length: track.length) }),
              zip(stops, stops.dropFirst()).allSatisfy({ pair in pair.0.metres <= pair.1.metres }),
              Set(instructions.map(\.id)).count == instructions.count,
              instructions.allSatisfy({ $0.endDistance.isFinite && $0.endDistance >= 0 && $0.endDistance <= track.length + 1 }) else { return nil }
        if let travelSections, !RouteTravelSection.valid(travelSections, length: track.length) { return nil }
        if let pathSpans, !RoutePathSpan.valid(pathSpans, length: track.length) { return nil }
        return track
    }
}

extension SavedTrip {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        version = try fields.decode(Int.self, forKey: .version)
        id = try fields.decode(UUID.self, forKey: .id)
        name = try fields.decode(String.self, forKey: .name)
        mode = try fields.decode(TravelMode.self, forKey: .mode)
        speedMPH = mode.migratedStoredSpeed(try fields.decode(Double.self, forKey: .speedMPH))
        smoothMovement = try fields.decode(Bool.self, forKey: .smoothMovement)
        originName = try fields.decode(String.self, forKey: .originName)
        destinationName = try fields.decode(String.self, forKey: .destinationName)
        points = try fields.decode([RoutePoint].self, forKey: .points)
        source = try fields.decode(RoutePathSource.self, forKey: .source)
        instructions = try fields.decode([RouteInstruction].self, forKey: .instructions)
        stops = try fields.decode([RouteStop].self, forKey: .stops)
        calculatedAt = try fields.decode(Date.self, forKey: .calculatedAt)
        savedAt = try fields.decode(Date.self, forKey: .savedAt)
        travelSections = try fields.decodeIfPresent([RouteTravelSection].self, forKey: .travelSections)
        folder = try fields.decodeIfPresent(String.self, forKey: .folder)
        arrival = try fields.decodeIfPresent(ArrivalChoice.self, forKey: .arrival)
        favorite = try fields.decodeIfPresent(Bool.self, forKey: .favorite)
        pathSpans = try fields.decodeIfPresent([RoutePathSpan].self, forKey: .pathSpans)
    }
}
