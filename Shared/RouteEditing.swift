import Foundation

enum PlannerPreviewScale {
    /// The former 1,000 map point minimum on each edge hid short drawings under a single flag.
    /// Keep that margin on long routes and when every point is the same.
    static func padding(width: Double, height: Double) -> (x: Double, y: Double) {
        let span = max(width, height)
        let margin = span > 0 ? min(1000, max(20, span * 0.22)) : 1000
        return (max(width * 0.18, margin), max(height * 0.39, margin))
    }

    static func focusMetres(around point: RoutePoint, places: [RoutePoint]) -> Double {
        let distances = places.map { point.distance(to: $0) }
        guard let nearest = distances.filter({ $0 > 0 }).min() else { return 850 }
        return max(25, min(850, nearest * 2))
    }
}

/// Use a verified instruction or a named stop for context. The distance
/// into the trip and the length of this stretch are different measurements.
struct RoadStretchLabel {
    enum Landmark {
        case origin(String), stop(String), direction(String)

        func text(before: Bool) -> String {
            switch self {
            case .origin(let name): return "From " + name
            case .stop(let name): return (before ? "Before " : "After ") + name
            case .direction(let text):
                let instruction = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                let normalized = instruction.lowercased().replacingOccurrences(of: "‑", with: "-")
                    .replacingOccurrences(of: "‐", with: "-").replacingOccurrences(of: "u turn", with: "u-turn")
                if ["make a u-turn", "make a uturn", "u-turn", "uturn"].contains(normalized) {
                    return before ? "Before the U-turn" : "After the U-turn"
                }
                return before ? "Next · " + text : text
            }
        }
    }

    let title: String
    let length: String
    let position: String?

    init(_ span: RoadSpeedProfile.Span, landmarks: [Double: Landmark], unit: SpeedUnit) {
        let metric = unit == .kilometersPerHour
        func distance(_ metres: Double) -> String {
            let value = metres / (metric ? 1000 : 1609.344)
            if value < 0.01 {
                let amount = metric ? metres : metres / 0.3048
                return (amount < 1 ? "Under 1" : String(format: "%.0f", amount)) + (metric ? " m" : " ft")
            }
            return String(format: "%.2f", value) + (metric ? " km" : " mi")
        }
        let start = span.start == 0 ? "Route start" : "Starts \(distance(span.start)) into the trip"
        let name = landmarks[span.start]?.text(before: false) ?? landmarks[span.end]?.text(before: true)
        title = name ?? start
        position = name != nil && span.start > 0 ? start : nil
        length = distance(span.end - span.start) + " long"
    }
}

/// One override for this drive. Keep the original sections so switching back
/// restores each custom target. Project only on edits, never per movement tick.
struct ManualDriveSpeed: Equatable {
    let mph: Double
    let sections: [RouteTravelSection]

    init?(mph: Double?, sections: [RouteTravelSection]) {
        guard let mph, mph.isFinite else { return nil }
        let target = TravelMode.drive.clampedSpeedMPH(mph)
        self.mph = target
        self.sections = sections.map { section in
            guard section.mode == .drive else { return section }
            var updated = section
            updated.speedMPH = target
            return updated
        }
    }

    func speed(fallback: Double, mode: TravelMode) -> Double {
        mode == .drive ? SpeedConversion.metresPerSecond(mph: mph) : fallback
    }
}

/// A choice belongs to the place being travelled to, so reordering stops keeps
/// their incoming choices. A leg editor creates overrides without a hidden toggle.
struct RouteLegChoice: Codable, Equatable {
    var mode: TravelMode
    var speedMPH: Double
    /// A draft can have a temporary driving target even before it has any
    /// explicit sections. Editors still read speedMPH to preserve the plan.
    func displayedMPH(manualDrive: ManualDriveSpeed?) -> Double {
        mode == .drive ? manualDrive?.mph ?? speedMPH : speedMPH
    }
    var isValid: Bool { speedMPH.isFinite && mode.speedRangeMPH.contains(speedMPH) }
    static let destinationID = UUID(uuidString: "A6000000-0000-0000-0000-000000000001")!
}

struct RouteTravelSection: Identifiable, Codable, Equatable {
    var id: UUID
    var startMetres: Double
    var endMetres: Double
    var mode: TravelMode
    var speedMPH: Double
    var metresPerSecond: Double { SpeedConversion.metresPerSecond(mph: mode.clampedSpeedMPH(speedMPH)) }

    /// Explicit legs supersede the mode that was active when planning began.
    static func hasDrivingLeg(_ sections: [Self], fallback: TravelMode) -> Bool {
        sections.isEmpty ? fallback == .drive : sections.contains { $0.mode == .drive }
    }

    static func valid(_ sections: [Self], length: Double) -> Bool {
        guard !sections.isEmpty, sections.count <= 21, length.isFinite, length > 0,
              Set(sections.map(\.id)).count == sections.count else { return false }
        var cursor = 0.0
        for section in sections {
            guard section.startMetres.isFinite, section.endMetres.isFinite,
                  abs(section.startMetres - cursor) <= 0.05, section.endMetres > section.startMetres,
                  section.endMetres <= length + 0.05,
                  RouteLegChoice(mode: section.mode, speedMPH: section.speedMPH).isValid else { return false }
            cursor = section.endMetres
        }
        return abs(cursor - length) <= 0.05
    }
    static func current(in sections: [Self], at metres: Double) -> Self? {
        guard let index = currentIndex(in: sections, at: metres) else { return nil }
        return sections[index]
    }
    private static func currentIndex(in sections: [Self], at metres: Double) -> Int? {
        guard metres.isFinite else { return nil }
        return sections.firstIndex { metres < $0.endMetres - 0.001 } ?? sections.indices.last
    }
    func hasSameMovement(as other: Self) -> Bool {
        mode == other.mode && speedMPH == other.speedMPH
    }
    /// A speed change can end a constant-speed interval without requiring a stop.
    static func movementEnd(in sections: [Self], at metres: Double, length: Double) -> Double {
        guard let current = currentIndex(in: sections, at: metres) else { return length }
        for index in current..<(sections.count - 1) {
            let section = sections[index]
            if !section.hasSameMovement(as: sections[index + 1]) { return min(length, section.endMetres) }
        }
        // Saved sections allow a small rounding difference at the destination.
        return length
    }
    static func modeEnd(in sections: [Self], at metres: Double, length: Double) -> Double {
        guard let current = currentIndex(in: sections, at: metres) else { return length }
        for index in current..<(sections.count - 1) where sections[index].mode != sections[index + 1].mode {
            return min(length, sections[index].endMetres)
        }
        return length
    }

    /// Editors describe the incoming fragment of a leg, not the fragment that
    /// playback will enter after crossing its endpoint.
    static func incoming(in sections: [Self], endingAt metres: Double) -> Self? {
        guard metres.isFinite, metres > 0 else { return nil }
        return sections.last { $0.startMetres < metres }
    }
    static func remainingSeconds(_ sections: [Self], from metres: Double,
                                 overrides: [UUID: Double] = [:]) -> Double {
        sections.reduce(0) { total, section in
            let remaining = max(0, section.endMetres - max(section.startMetres, metres))
            let speed = SpeedConversion.metresPerSecond(mph: section.mode.clampedSpeedMPH(overrides[section.id] ?? section.speedMPH))
            return total + remaining / speed
        }
    }
}

extension RoadSpeedProfile {
    /// Describe what restoring the plan will do, not whether map files exist.
    /// A limit at a stop starts the next leg. Equal effective speeds, including
    /// two limits above the planned target, do not split the current one.
    func variesWithinDrivingLeg(sections: [RouteTravelSection], stops: [Double],
                                length: Double, fallbackMPH: Double) -> Bool {
        func varies(_ start: Double, _ end: Double, _ cruise: Double) -> Bool {
            guard end > start else { return false }
            func speed(_ x: Double) -> Double {
                min(self.cruise(at: x, fallback: cruise), limit(at: x) ?? .infinity)
            }
            let initial = speed(start)
            var position = start
            while position < end {
                let next = nextChange(after: position)
                guard next > position, next < end else { break }
                if abs(speed(next) - initial) > 0.0001 { return true }
                position = next
            }
            return false
        }
        // Live stops can split a leg without changing the saved travel sections.
        // Only compare speeds within each resulting stop-to-stop interval.
        func variesBetweenStops(from start: Double, to end: Double, cruise: Double) -> Bool {
            var cursor = start
            for stop in stops where stop > cursor && stop < end {
                if varies(cursor, stop, cruise) { return true }
                cursor = stop
            }
            return varies(cursor, end, cruise)
        }
        if sections.isEmpty {
            return variesBetweenStops(from: 0, to: length, cruise: SpeedConversion.metresPerSecond(mph: fallbackMPH))
        }
        return sections.contains { section in
            section.mode == .drive && variesBetweenStops(from: section.startMetres,
                to: section.endMetres, cruise: section.metresPerSecond)
        }
    }

    struct DrivingRange: Equatable {
        let span: Span
        let legMPH: Double

        func plannedMPH(in profile: RoadSpeedProfile, manual: Double?) -> Double {
            if let manual { return manual }
            if let limit = span.metresPerSecond {
                return min(legMPH, SpeedConversion.mph(metresPerSecond: limit))
            }
            return profile.stretchMPH(at: span.start) ?? legMPH
        }
    }

    /// Split only unknown roads at real stops and verified maneuver positions.
    /// A curve in the polyline alone says nothing about a road change.
    func roadSections(length: Double, sections: [RouteTravelSection], fallbackMPH: Double,
                      boundaries: [Double]) -> [DrivingRange] {
        let cuts = Array(Set((boundaries + customEdges).filter { $0 > 0 && $0 < length })).sorted()
        var cursor = 0
        var output: [DrivingRange] = []
        for range in drivingRanges(length: length, sections: sections, fallbackMPH: fallbackMPH) {
            guard range.span.metresPerSecond == nil else { output.append(range); continue }
            var start = range.span.start
            while cursor < cuts.count, cuts[cursor] < range.span.end {
                let cut = cuts[cursor]
                if cut > start {
                    output.append(DrivingRange(span: Span(start: start, end: cut, metresPerSecond: nil), legMPH: range.legMPH))
                    start = cut
                }
                cursor += 1
            }
            output.append(DrivingRange(span: Span(start: start, end: range.span.end, metresPerSecond: nil), legMPH: range.legMPH))
        }
        return output
    }

    /// Exclude walking and riding, even if a driving gap overlaps them.
    func drivingRanges(length: Double, sections: [RouteTravelSection], fallbackMPH: Double) -> [DrivingRange] {
        let ranges = spans(length: length)
        guard !sections.isEmpty else {
            return ranges.map { DrivingRange(span: $0, legMPH: fallbackMPH) }
        }
        var result: [DrivingRange] = []
        var index = 0
        for leg in sections where leg.mode == .drive {
            while index < ranges.count, ranges[index].end <= leg.startMetres { index += 1 }
            while index < ranges.count, ranges[index].start < leg.endMetres {
                let range = ranges[index]
                let clipped = Span(start: max(range.start, leg.startMetres), end: min(range.end, leg.endMetres),
                                   metresPerSecond: range.metresPerSecond)
                result.append(DrivingRange(span: clipped, legMPH: leg.speedMPH))
                if range.end > leg.endMetres { break }
                index += 1
            }
        }
        return result
    }
}

/// A drag is only a proposed permutation. Resolve the IDs against the latest
/// draft so a stale sheet cannot replace names, waits, coordinates or endpoints.
enum RouteStopOrder {
    static func applying(_ order: [UUID], to stops: [TripWaypoint]) -> [TripWaypoint]? {
        guard (2...8).contains(stops.count), order.count == stops.count,
              Set(order).count == order.count, Set(order) == Set(stops.map(\.id)),
              order != stops.map(\.id) else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: stops.map { ($0.id, $0) })
        return order.compactMap { byID[$0] }
    }
}

/// UI-only rehearsal. It has no device engine, connection, or session dependency.
/// Explicit time steps make pausing/background behavior independent of wall time.
struct RouteRehearsal {
    private(set) var metres = 0.0
    private(set) var waitingSeconds = 0.0
    private(set) var completedStops: Set<UUID> = []
    private(set) var waitingID: UUID?
    var isPlaying = false
    var rate = 10.0

    mutating func reset() { self = RouteRehearsal() }
    /// Seeking is a rehearsal-only action and always pauses playback. Stops
    /// before the cursor are complete; landing on a stop restores its full wait.
    mutating func seek(to requestedMetres: Double, length: Double, stops: [RouteStop]) {
        guard requestedMetres.isFinite, length.isFinite, length > 0 else { return }
        metres = min(length, max(0, requestedMetres))
        isPlaying = false
        completedStops = Set(stops.filter { $0.metres < metres - 0.001 }.map(\.id))
        waitingID = nil
        waitingSeconds = 0
        for stop in stops where abs(stop.metres - metres) <= 0.001 {
            arrive(stop)
            if waitingID != nil { break }
        }
    }
    private mutating func arrive(_ stop: RouteStop) {
        waitingSeconds = stop.waitSeconds
        if waitingSeconds > 0 {
            waitingID = stop.id
        } else {
            completedStops.insert(stop.id)
        }
    }
    mutating func skipWait() {
        if let waitingID { completedStops.insert(waitingID) }
        waitingID = nil
        waitingSeconds = 0
    }
    mutating func advance(seconds: Double, length: Double, speed: Double,
                          sections: [RouteTravelSection], stops: [RouteStop],
                          mode: TravelMode? = nil, limits: RoadSpeedProfile? = nil,
                          timing: RouteTimingProfile? = nil) {
        guard isPlaying, seconds.isFinite, seconds > 0, length.isFinite, length > 0,
              speed.isFinite, speed > 0, rate.isFinite else { return }
        // Never fast-forward through time spent backgrounded or suspended.
        var remainingTime = min(0.25, seconds) * min(100, max(1, rate))
        for _ in 0..<64 {
            if let waitingID {
                let consumed = min(waitingSeconds, remainingTime)
                waitingSeconds -= consumed
                remainingTime -= consumed
                if waitingSeconds <= 0 {
                    completedStops.insert(waitingID)
                    self.waitingID = nil
                } else { return }
            }
            if let stop = stops.first(where: { !completedStops.contains($0.id) }), stop.metres <= metres + 0.001 {
                arrive(stop)
                continue
            }
            if metres >= length - 0.001 { metres = length; isPlaying = false; return }
            guard remainingTime > 0 else { return }
            if let timing {
                // The timing curve already includes turns, acceleration, section
                // speeds and limit changes. Split only at waits to avoid counting
                // dwell twice, even at 100× or when stops share a coordinate.
                let stop = stops.first { !completedStops.contains($0.id) }
                let boundary = min(length, stop?.metres ?? length)
                let remaining = timing.remaining(from: metres)
                let toBoundary = max(0, remaining - timing.remaining(from: boundary))
                if toBoundary > remainingTime {
                    metres = min(boundary, timing.position(atMovingTime: timing.seconds - remaining + remainingTime))
                    return
                }
                metres = boundary
                remainingTime -= toBoundary
                continue
            }
            let section = RouteTravelSection.current(in: sections, at: metres)
            let road = (section?.mode ?? mode) == .drive ? limits : nil
            let boundary = min(length, stops.first(where: { !completedStops.contains($0.id) })?.metres ?? length,
                               RouteTravelSection.movementEnd(in: sections, at: metres, length: length),
                               road?.nextChange(after: metres) ?? length)
            let fallback = section?.metresPerSecond ?? speed
            let velocity = min(road?.cruise(at: metres, fallback: fallback) ?? fallback, road?.limit(at: metres) ?? .infinity)
            let movement = min(boundary - metres, remainingTime * velocity)
            guard movement > 0 else { return }
            metres += movement
            remainingTime -= movement / velocity
        }
    }
}

extension RouteLegChoice {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        mode = try fields.decode(TravelMode.self, forKey: .mode)
        speedMPH = mode.migratedStoredSpeed(try fields.decode(Double.self, forKey: .speedMPH))
    }
}

extension RouteTravelSection {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(UUID.self, forKey: .id)
        startMetres = try fields.decode(Double.self, forKey: .startMetres)
        endMetres = try fields.decode(Double.self, forKey: .endMetres)
        mode = try fields.decode(TravelMode.self, forKey: .mode)
        speedMPH = mode.migratedStoredSpeed(try fields.decode(Double.self, forKey: .speedMPH))
    }
}
