import Foundation

/// Moving time only. Waits are added from RouteStopProgress so a seek, skipped
/// stop or partially completed wait cannot be counted twice. Uses the same
/// acceleration/corner rules as playback; actual trip time also depends on device replies.
struct RouteTimingProfile {
    struct Sample { let metres: Double; let seconds: Double }
    let samples: [Sample]
    let approximatedTail: Bool
    fileprivate let sharpCorners: [Double]?
    private let restart: RestartApproach?
    fileprivate var motion: RouteMotion? { restart?.motion }
    var seconds: Double { samples.last?.seconds ?? 0 }

    init(track: RouteTrack, mode: TravelMode, speed: Double, smooth: Bool,
         stops: [RouteStop], sections: [RouteTravelSection], limits: RoadSpeedProfile? = nil, pace: DriveTraffic.Pace? = nil,
         preparedMotion: RouteMotion? = nil, preparedCorners: [Double]? = nil) {
        let speed = speed.isFinite && speed > 0 ? speed : mode.baseSpeed
        let sections = RouteTravelSection.valid(sections, length: track.length) ? sections : []
        var modeChanges: [Double] = [], speedChanges: [Double] = []
        for (section, next) in zip(sections, sections.dropFirst()) {
            if section.mode != next.mode { modeChanges.append(section.endMetres) }
            else if section.speedMPH != next.speedMPH { speedChanges.append(section.endMetres) }
        }
        let boundaries = Array(Set(stops.filter { $0.waitSeconds > 0 && $0.isValid(length: track.length) }.map(\.metres)
            + modeChanges + [track.length])).filter { $0 > 0 && $0 <= track.length }.sorted()
        // Speed changes are not stops. Split only the constant-speed estimates
        // at these edges. Smooth playback brakes before a lower limit.
        func cruise(at distance: Double) -> Double {
            let section = RouteTravelSection.current(in: sections, at: distance)
            let fallback = section?.metresPerSecond ?? speed
            guard (section?.mode ?? mode) == .drive else { return fallback }
            let target = limits?.cruise(at: distance, fallback: fallback) ?? fallback
            let limit = limits?.limit(at: distance)
            return pace?.speed(at: distance, cruise: target, limit: limit) ?? min(target, limit ?? target)
        }
        func intervals() -> [Double] {
            if limits == nil && speedChanges.isEmpty { return boundaries }
            var edges = boundaries + speedChanges
            if let limits { edges += limits.customEdges + limits.zones.flatMap { [$0.start, $0.end] } }
            return Array(Set(edges))
                .filter { $0 > 0 && $0 <= track.length }.sorted()
        }
        var output = [Sample(metres: 0, seconds: 0)]
        if !smooth && pace == nil {
            restart = nil
            let corners = preparedCorners ?? track.sharpCornerDistances
            sharpCorners = corners
            // Cruise is normally exact. Closely spaced mandatory writes can
            // take longer than distance / speed even on a perfect connection.
            var distance = 0.0, seconds = 0.0, vertex = 0
            for boundary in intervals() {
                let cruise = cruise(at: distance)
                var lastCorner = distance
                while vertex < corners.count, corners[vertex] < boundary {
                    defer { vertex += 1 }
                    let corner = corners[vertex]
                    guard corner > distance else { continue }
                    let duration = (corner - lastCorner) / cruise
                    let floor = lastCorner == 0 ? MovementPlaybackClock.routeInterval : MovementPlaybackClock.minimumRouteInterval
                    if duration < floor {
                        seconds += (lastCorner - distance) / cruise + floor
                        if lastCorner > distance { output.append(Sample(metres: lastCorner, seconds: seconds - floor)) }
                        output.append(Sample(metres: corner, seconds: seconds))
                        distance = corner
                    }
                    lastCorner = corner
                }
                seconds += (lastCorner - distance) / cruise + max(MovementPlaybackClock.minimumRouteInterval, (boundary - lastCorner) / cruise)
                output.append(Sample(metres: boundary, seconds: seconds))
                distance = boundary
            }
            samples = output; approximatedTail = false
            return
        }
        sharpCorners = nil
        let motion = preparedMotion ?? RouteMotion(track: track)
        restart = RestartApproach(track: track, motion: motion, mode: mode, cruise: speed, sections: sections, boundaries: boundaries, limits: limits, pace: pace)
        var position = 0.0, elapsed = 0.0, velocity = 0.0
        var boundaryIndex = 0, turnIndex = 0
        // Bound work for pathological imported paths. Long straight sections
        // are integrated analytically; only acceleration/corners need ticks.
        for _ in 0..<12_000 {
            guard position < track.length - 0.001 else { break }
            while boundaryIndex < boundaries.count - 1, boundaries[boundaryIndex] <= position + 0.001 { boundaryIndex += 1 }
            let end = boundaries[boundaryIndex]
            let section = RouteTravelSection.current(in: sections, at: position)
            let currentMode = section?.mode ?? mode, fallback = section?.metresPerSecond ?? speed
            let local = currentMode == .drive ? limits?.cruise(at: position, fallback: fallback) ?? fallback : fallback
            while turnIndex < motion.turns.count, motion.turns[turnIndex].metres < position - 10 { turnIndex += 1 }
            let lookAhead = RouteMotion.lookAhead(cruise: local, mode: currentMode)
            let nextTurn = turnIndex < motion.turns.count ? motion.turns[turnIndex].metres : end
            let change = currentMode == .drive
                ? min(limits?.nextChange(after: position) ?? end, pace?.nextChange(after: position) ?? end) : end
            let nextSpeed = speedChanges.first { $0 > position + 0.001 } ?? end
            let straight = min(end, nextTurn, change, nextSpeed) - lookAhead - position
            let capped = cruise(at: position)
            if abs(velocity - capped) < 0.000001, straight > capped {
                elapsed += straight / capped
                position += straight
            } else {
                let target = motion.target(cruise: fallback, position: position, stopAt: end, mode: currentMode,
                                           speed: velocity, limits: limits, pace: pace, sections: sections)
                let step = RouteMotion.step(speed: velocity, target: target, remaining: end - position,
                                            mode: currentMode, smooth: true)
                guard step.metres > 0 else { break }
                elapsed += MovementPlaybackClock.routeInterval
                position = track.nextWrite(from: position, toward: min(end, position + step.metres))
                velocity = step.speed
            }
            output.append(Sample(metres: position, seconds: elapsed))
        }
        let tail = position < track.length - 0.001
        if tail {
            let edges = intervals()
            var cursor = 0.0, cruiseElapsed = 0.0
            for edge in edges where cursor < position {
                let distance = min(edge, position)
                cruiseElapsed += (distance - cursor) / cruise(at: cursor)
                cursor = distance
            }
            let ratio = cruiseElapsed > 0 ? max(1, elapsed / cruiseElapsed) : 1
            for boundary in edges where boundary > position {
                elapsed += (boundary - position) / cruise(at: position) * ratio
                output.append(Sample(metres: boundary, seconds: elapsed))
                position = boundary
            }
        }
        samples = output; approximatedTail = tail
    }

    func remaining(from metres: Double) -> Double {
        guard metres.isFinite, let end = samples.last else { return seconds }
        if metres <= 0 { return seconds }
        if metres >= end.metres { return 0 }
        let upper = upperSample(at: metres, by: \.metres)
        let a = samples[upper - 1], b = samples[upper]
        let fraction = (metres - a.metres) / (b.metres - a.metres)
        return max(0, seconds - (a.seconds + (b.seconds - a.seconds) * fraction))
    }

    /// Invert the same moving-time profile used for the route estimate. Stop
    /// waits are independent. A short approach is clamped to the route start.
    func metres(before maneuver: Double, leadSeconds: Int) -> Double? {
        guard maneuver.isFinite, maneuver > 0, let end = samples.last,
              maneuver <= end.metres + 0.001, TurnJumpLead.range.contains(leadSeconds) else { return nil }
        if let restart { return restart.start(before: maneuver, seconds: leadSeconds) }
        let elapsed = seconds - remaining(from: maneuver) - Double(leadSeconds)
        return position(atMovingTime: elapsed)
    }

    /// Inverse of remaining(from:). Preview time excludes dwell, which
    /// RouteRehearsal counts separately when the cursor reaches a stop.
    func position(atMovingTime elapsed: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        guard elapsed < seconds else { return samples.last?.metres ?? 0 }
        let upper = upperSample(at: elapsed, by: \.seconds)
        let a = samples[upper - 1], b = samples[upper]
        guard b.seconds > a.seconds else { return a.metres }
        return a.metres + (b.metres - a.metres) * (elapsed - a.seconds) / (b.seconds - a.seconds)
    }

    enum Pace: Equatable { case accelerating, steady, braking, finished }

    /// Local slope of the same distance-time curve used by the ETA. This is
    /// estimated movement, independent of how fast the preview is being played.
    func previewPace(at metres: Double) -> (speed: Double, state: Pace) {
        guard metres.isFinite, samples.count >= 2, let end = samples.last, metres < end.metres else {
            return (0, .finished)
        }
        // The incoming sample averages the final braking tick. At the
        // actual restart point the speed is zero, even after a short tick.
        if let restart, metres <= 0 || restart.boundaries.contains(metres) { return (0, .accelerating) }
        func velocity(endingAt index: Int) -> Double {
            let a = samples[index - 1], b = samples[index]
            guard b.seconds > a.seconds else { return 0 }
            return max(0, (b.metres - a.metres) / (b.seconds - a.seconds))
        }
        let index = upperSample(at: max(0, metres), by: \.metres)
        let speed = velocity(endingAt: index)
        guard restart != nil else { return (speed, .steady) }
        let prior = index > 1 ? velocity(endingAt: index - 1) : 0
        // Tiny timing differences on a straight should not toggle the label.
        if speed > prior + 0.04 { return (speed, .accelerating) }
        if speed < prior - 0.04 { return (speed, .braking) }
        return (speed, .steady)
    }

    private func upperSample(at value: Double, by field: KeyPath<Sample, Double>) -> Int {
        var low = 1, high = samples.count - 1
        while low < high {
            let middle = (low + high) / 2
            if samples[middle][keyPath: field] < value { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Playback resets velocity to zero after a confirmed seek. Reusing the
    /// cruising velocity from the middle of the profile would place a smooth
    /// highway approach much too far from the turn.
    private final class RestartApproach {
        let track: RouteTrack
        let motion: RouteMotion
        let mode: TravelMode
        let cruise: Double
        let sections: [RouteTravelSection]
        let boundaries: [Double]
        let limits: RoadSpeedProfile?
        let pace: DriveTraffic.Pace?
        private let lock = NSLock()
        private var last: (maneuver: Double, seconds: Int, start: Double)?

        init(track: RouteTrack, motion: RouteMotion, mode: TravelMode, cruise: Double, sections: [RouteTravelSection], boundaries: [Double], limits: RoadSpeedProfile?, pace: DriveTraffic.Pace?) {
            self.track = track
            self.motion = motion
            self.mode = mode
            self.cruise = cruise
            self.sections = sections
            self.boundaries = boundaries
            self.limits = limits
            self.pace = pace
        }

        func start(before maneuver: Double, seconds: Int) -> Double {
            lock.lock()
            defer { lock.unlock() }
            if let last, last.maneuver == maneuver, last.seconds == seconds { return last.start }
            let fastest = max(cruise, sections.map(\.metresPerSecond).max() ?? 0, limits?.fastestStretch ?? 0)
            var lower = max(0, maneuver - Double(seconds) * fastest)
            var upper = maneuver
            let ticks = Int(Double(seconds) / MovementPlaybackClock.routeInterval)
            while upper - lower > 0.005 {
                let trial = (lower + upper) / 2
                var position = trial, velocity = 0.0
                for _ in 0..<ticks {
                    guard position < maneuver,
                          let end = boundaries.first(where: { $0 > position }) else { break }
                    let section = RouteTravelSection.current(in: sections, at: position)
                    let mode = section?.mode ?? self.mode
                    let target = motion.target(cruise: section?.metresPerSecond ?? cruise,
                                               position: position, stopAt: end, mode: mode, speed: velocity, limits: limits,
                                               pace: pace, sections: sections)
                    let step = RouteMotion.step(speed: velocity, target: target, remaining: end - position,
                                                mode: mode, smooth: true)
                    position = track.nextWrite(from: position, toward: min(end, position + step.metres))
                    velocity = step.speed
                }
                if position >= maneuver { upper = trial } else { lower = trial }
            }
            last = (maneuver, seconds, lower)
            return lower
        }
    }
}

/// One entry per immutable PlannedRoute. Repeated UI/Activity updates only do
/// a key comparison and binary lookup, not a simulation on every refresh.
final class RouteTimingCache {
    private struct Key: Equatable {
        let routeID: UUID
        let limitsID: UUID?
        let pace: DriveTraffic.Pace?
        let mode: TravelMode
        let speed: Double
        let smooth: Bool
        let stops: [RouteStop]
        let sections: [RouteTravelSection]
    }
    private var stored: (key: Key, profile: RouteTimingProfile)?
    private let lock = NSLock()

    // A plan's track is immutable. Speeds, traffic and stops change the ETA,
    // but the same geometric turns also drive live playback.
    func preparedMotion(for routeID: UUID) -> RouteMotion? {
        lock.withLock { stored?.key.routeID == routeID ? stored?.profile.motion : nil }
    }

    func profile(routeID: UUID, track: RouteTrack, mode: TravelMode, speed: Double,
                 smooth: Bool, stops: [RouteStop], sections: [RouteTravelSection],
                 limits: RoadSpeedProfile? = nil, pace: DriveTraffic.Pace? = nil) -> RouteTimingProfile {
        let key = Key(routeID: routeID, limitsID: limits?.id, pace: pace, mode: mode, speed: speed, smooth: smooth, stops: stops, sections: sections)
        let previous = lock.withLock { stored }
        if let previous, previous.key == key { return previous.profile }
        let profile = RouteTimingProfile(track: track, mode: mode, speed: speed, smooth: smooth,
            stops: stops, sections: sections, limits: limits, pace: pace,
            preparedMotion: previous?.key.routeID == routeID ? previous?.profile.motion : nil,
            preparedCorners: previous?.key.routeID == routeID ? previous?.profile.sharpCorners : nil)
        lock.lock(); stored = (key, profile); lock.unlock()
        return profile
    }
}
