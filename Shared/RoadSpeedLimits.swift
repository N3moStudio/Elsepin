import Foundation
#if canImport(ElsepinRouteIndexC)
import ElsepinRouteIndexC
#endif

/// A route's immutable, non-overlapping runs in distance order. Unknown gaps
/// have no limit. No geographic lookup or file access during playback.
struct RoadSpeedProfile: Codable, Equatable, Sendable {
    static let maximumZones = 40_000

    struct Zone: Codable, Equatable, Sendable {
        let start: Double
        var end: Double
        let metresPerSecond: Double
        // Optional storage keeps checkpoints written before estimates readable.
        private let estimated: Bool?
        var isEstimate: Bool { estimated == true }

        init(start: Double, end: Double, metresPerSecond: Double, isEstimate: Bool = false) {
            self.start = start
            self.end = end
            self.metresPerSecond = metresPerSecond
            estimated = isEstimate ? true : nil
        }
    }

    private(set) var id: UUID
    let date: Int
    let zones: [Zone]
    // The route summary is redrawn while the target slider moves.
    // Never rescan a potentially 40,000-zone drive in a view update.
    let coveredMetres: Double

    // Distance intervals are half-open. A turn may divide one unmapped
    // gap into several independent speeds without creating fake map data.
    private struct StretchSpeed: Codable, Equatable, Sendable {
        static let rangeMPH: ClosedRange<Double> = 1...90
        let start, end, mph: Double
        var metresPerSecond: Double { mph * 0.44704 }
    }
    private struct LegacySpeed: Decodable { let end, mph: Double }
    private var parts: [StretchSpeed]?
    private var editedLength: Double?
    private enum CodingKeys: String, CodingKey { case id, date, zones, parts, editedLength }
    private enum LegacyKeys: String, CodingKey { case stretchSpeeds }

    init(date: Int, zones: [Zone]) {
        self.init(id: UUID(), date: date, zones: zones)
    }

    private init(id: UUID, date: Int, zones: [Zone]) {
        self.id = id
        self.date = date
        self.zones = zones.contains(where: \.isEstimate) ? zones.filter { !$0.isEstimate } : zones
        coveredMetres = self.zones.reduce(0) { $0 + ($1.end - $1.start) }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id),
                  date: try values.decode(Int.self, forKey: .date),
                  zones: try values.decode([Zone].self, forKey: .zones))
        parts = try values.decodeIfPresent([StretchSpeed].self, forKey: .parts)
        editedLength = try values.decodeIfPresent(Double.self, forKey: .editedLength)
        // Previous checkpoints used the index of the zone after each gap.
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        if parts == nil, let speeds = try legacy.decodeIfPresent([Int: LegacySpeed].self, forKey: .stretchSpeeds),
           !speeds.isEmpty {
            var converted: [StretchSpeed] = []
            for index in speeds.keys.sorted() {
                guard (0...zones.count).contains(index), let speed = speeds[index],
                      index == zones.count || speed.end == zones[index].start else {
                    throw DecodingError.dataCorruptedError(forKey: .stretchSpeeds, in: legacy,
                        debugDescription: "Invalid saved road gap")
                }
                let start = index == 0 ? 0 : zones[index - 1].end
                converted.append(StretchSpeed(start: start, end: speed.end, mph: speed.mph))
                if index == zones.count { editedLength = speed.end }
            }
            parts = converted
        }
    }

    struct Span: Equatable, Sendable {
        let start: Double
        let end: Double
        let metresPerSecond: Double?
    }

    /// A nil speed means no mapped limit, even when a stretch has a target.
    func spans(length: Double) -> [Span] {
        var result: [Span] = []
        var end = 0.0
        for zone in zones {
            if zone.start > end { result.append(Span(start: end, end: zone.start, metresPerSecond: nil)) }
            result.append(Span(start: zone.start, end: zone.end, metresPerSecond: zone.metresPerSecond))
            end = zone.end
        }
        if end < length { result.append(Span(start: end, end: length, metresPerSecond: nil)) }
        return result
    }

    // No downloaded map. Only an explicit edit creates a stored profile.
    static let unmapped = Self(date: 0, zones: [])
    var hasCustomSpeeds: Bool { parts?.isEmpty == false }

    private func gap(before index: Int, length: Double) -> Span? {
        if zones.isEmpty, date == 0, index == 0, length.isFinite, length > 0 {
            return Span(start: 0, end: length, metresPerSecond: nil)
        }
        guard !zones.isEmpty, (0...zones.count).contains(index) else { return nil }
        let start = index == 0 ? 0 : zones[index - 1].end
        let end = index == zones.count ? length : zones[index].start
        guard end - start > 0.001, end <= length else { return nil }
        return Span(start: start, end: end, metresPerSecond: nil)
    }

    func missingStretches(length: Double) -> [Span] {
        (0...zones.count).compactMap { gap(before: $0, length: length) }
    }

    /// Adjacent recorded values are context for the editor only. In particular
    /// agreement across an intersection does not turn a gap into a match.
    func borderingLimits(for span: Span, length: Double) -> (before: Double, after: Double)? {
        guard span.end - span.start <= 250,
              gap(before: firstIndex(after: span.start), length: length) == span,
              let before = limit(at: span.start.nextDown), let after = limit(at: span.end) else { return nil }
        return (before, after)
    }

    /// A suggestion only. Never count it as a measurement or apply it during
    /// playback unless the user chooses it. A split gap has no two-sided evidence.
    func suggestedMPH(for span: Span, length: Double) -> Double? {
        guard let nearby = borderingLimits(for: span, length: length), nearby.before == nearby.after else { return nil }
        let mph = nearby.before / 0.44704
        guard StretchSpeed.rangeMPH.contains(mph) else { return nil }
        // Drop file rounding noise when the source value is a whole mph.
        return abs(mph - mph.rounded()) < 0.005 ? mph.rounded() : mph
    }

    func settingStretchMPH(_ mph: Double?, for stretch: Span, length: Double) -> Self? {
        guard gap(before: firstIndex(after: stretch.start), length: length) == stretch else { return nil }
        return settingPartMPH(mph, for: stretch, length: length)
    }

    /// Replace just this portion of a gap. Preserve both sides when editing
    /// or resetting a smaller piece of a speed set by an older version.
    func settingPartMPH(_ mph: Double?, for span: Span, length: Double) -> Self? {
        guard span.metresPerSecond == nil, span.start.isFinite, span.end.isFinite,
              span.end > span.start, let gap = gap(before: firstIndex(after: span.start), length: length),
              gap.start <= span.start, span.end <= gap.end,
              mph.map(StretchSpeed.rangeMPH.contains) != false else { return nil }
        if let old = stretchSpeed(at: span.start), old.end >= span.end, old.mph == mph { return self }
        var edits: [StretchSpeed] = []
        for old in parts ?? [] {
            if old.end <= span.start || old.start >= span.end { edits.append(old); continue }
            if old.start < span.start {
                edits.append(StretchSpeed(start: old.start, end: span.start, mph: old.mph))
            }
            if old.end > span.end {
                edits.append(StretchSpeed(start: span.end, end: old.end, mph: old.mph))
            }
        }
        if let mph {
            let index = edits.firstIndex { $0.start >= span.end } ?? edits.count
            edits.insert(StretchSpeed(start: span.start, end: span.end, mph: mph), at: index)
        }
        guard edits.count <= Self.maximumZones else { return nil }
        guard edits != (parts ?? []) else { return self }
        var result = self
        result.parts = edits.isEmpty ? nil : edits
        result.editedLength = edits.isEmpty ? nil : length
        result.id = UUID()
        return result
    }

    /// New maps take precedence only where a limit was actually recorded.
    func preservingTargets(from old: Self?, length: Double) -> Self {
        guard let old, let previous = old.parts, old.editedLength == nil || old.editedLength == length else { return self }
        var edits: [StretchSpeed] = []
        var index = 0
        for gap in missingStretches(length: length) {
            while index < previous.count, previous[index].end <= gap.start { index += 1 }
            while index < previous.count, previous[index].start < gap.end {
                let part = previous[index]
                edits.append(StretchSpeed(start: max(part.start, gap.start), end: min(part.end, gap.end), mph: part.mph))
                if part.end > gap.end { break }
                index += 1
            }
        }
        guard !edits.isEmpty, edits.count <= Self.maximumZones else { return self }
        var result = self
        result.parts = edits
        result.editedLength = length
        result.id = UUID()
        return result
    }

    mutating func clearStretchSpeeds() {
        guard parts != nil else { return }
        parts = nil
        editedLength = nil
        id = UUID()
    }

    var customEdges: [Double] { parts?.flatMap { [$0.start, $0.end] } ?? [] }

    private func firstPart(after position: Double, in parts: [StretchSpeed]) -> Int {
        var low = 0, high = parts.count
        while low < high {
            let mid = (low + high) / 2
            if parts[mid].end <= position { low = mid + 1 } else { high = mid }
        }
        return low
    }

    private func stretchSpeed(at position: Double) -> StretchSpeed? {
        guard let parts else { return nil }
        let index = firstPart(after: position, in: parts)
        guard index < parts.count, parts[index].start <= position else { return nil }
        return parts[index]
    }

    func stretchMPH(at position: Double) -> Double? { stretchSpeed(at: position)?.mph }

    func cruise(at position: Double, fallback: Double) -> Double {
        stretchSpeed(at: position)?.metresPerSecond ?? fallback
    }

    var fastestStretch: Double {
        parts?.lazy.map(\.metresPerSecond).max() ?? 0
    }

    func isValid(length: Double) -> Bool {
        if zones.isEmpty {
            guard date == 0, hasCustomSpeeds, editedLength == length else { return false }
        } else {
            guard (20000101...29991231).contains(date), zones.count <= Self.maximumZones else { return false }
        }
        var edge = 0.0
        for zone in zones {
            guard zone.start >= edge, zone.end - zone.start >= 25, zone.end <= length + 0.001,
                  (300.0 / 360...25_000.0 / 360).contains(zone.metresPerSecond) else { return false }
            edge = zone.end
        }
        if let editedLength, editedLength != length { return false }
        if let parts {
            guard parts.count <= Self.maximumZones else { return false }
            var previous = 0.0
            for speed in parts {
                guard speed.start >= previous, speed.end > speed.start,
                      let span = gap(before: firstIndex(after: speed.start), length: length),
                      span.start <= speed.start, speed.end <= span.end,
                      StretchSpeed.rangeMPH.contains(speed.mph) else { return false }
                previous = speed.end
            }
        }
        return true
    }

    func summary(length: Double) -> String {
        zones.isEmpty ? "No data" : "\(coverageLabel(length: length)) mapped"
    }
    var mapDate: String { String(format: "%04d-%02d-%02d", date / 10_000, date / 100 % 100, date % 100) }

    func coverageLabel(length: Double) -> String {
        guard length.isFinite, length > 0, !zones.isEmpty else { return "0%" }
        let fraction = coveredMetres / length
        if fraction >= 1 - 1e-9 { return "100%" }
        return fraction < 0.01 ? "<1%" : "\(Int(fraction * 100))%"
    }

    private func firstIndex(after position: Double) -> Int {
        var low = 0, high = zones.count
        while low < high {
            let mid = (low + high) / 2
            if zones[mid].end <= position { low = mid + 1 } else { high = mid }
        }
        return low
    }

    func limit(at position: Double) -> Double? {
        let i = firstIndex(after: position)
        guard i < zones.count, zones[i].start <= position else { return nil }
        return zones[i].metresPerSecond
    }

    func nextChange(after position: Double) -> Double {
        let i = firstIndex(after: position)
        let edge = i < zones.count ? (zones[i].start > position ? zones[i].start : zones[i].end) : .infinity
        guard let parts else { return edge }
        let j = firstPart(after: position, in: parts)
        guard j < parts.count else { return edge }
        return min(edge, parts[j].start > position ? parts[j].start : parts[j].end)
    }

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
        if !sections.isEmpty {
            return sections.contains { section in
                section.mode == .drive && varies(section.startMetres, section.endMetres, section.metresPerSecond)
            }
        }
        let cruise = SpeedConversion.metresPerSecond(mph: fallbackMPH)
        var start = 0.0
        for stop in stops where stop > start && stop < length {
            if varies(start, stop, cruise) { return true }
            start = stop
        }
        return varies(start, length, cruise)
    }

    func target(from position: Double, through end: Double, cruise: Double,
                allowance: (Double, Double) -> Double) -> Double {
        var target = self.cruise(at: position, fallback: cruise)
        for index in firstIndex(after: position)..<zones.count {
            let zone = zones[index]
            if zone.start > end { break }
            // Leaving a faster custom stretch restores the planned target,
            // even if the next mapped cap is higher. These edges are not stops.
            let cap = min(cruise, zone.metresPerSecond)
            if cap < target {
                let speed = zone.start <= position ? cap : allowance(zone.start - position, cap)
                target = min(target, speed)
            }
        }
        if let parts {
            for index in firstPart(after: position, in: parts)..<parts.count {
                let part = parts[index]
                if part.start > end { break }
                if part.start > position, part.metresPerSecond < target {
                    target = min(target, allowance(part.start - position, part.metresPerSecond))
                }
                // A custom speed may exceed the driving speed. Do not brake
                // to that fallback if another custom speed immediately follows.
                let nextIsCustom = index + 1 < parts.count && parts[index + 1].start == part.end
                if !nextIsCustom, part.end <= end, cruise < target {
                    target = min(target, allowance(part.end - position, cruise))
                }
            }
        }
        return target
    }
}

/// Offline, user-selected OpenStreetMap extract. See scripts/build_road_limits.py.
/// Little-endian header (magic/date/cell count), sorted (key, record offset)
/// pairs, then 12-byte segments relative to the southwest corner of each cell.
struct RoadLimitMap: Sendable {
    enum Problem: LocalizedError {
        case invalidFile, tooLong, tooDense, estimatesOnly
        var errorDescription: String? {
            switch self {
            case .invalidFile: return "Choose a valid Elsepin road limits file (.elspeeds) up to 256 MB."
            case .estimatesOnly: return "This file contains estimates only. Choose a map with recorded speed limits."
            case .tooLong: return "Road limits support trips up to 10,000 km. Split this drive into shorter routes."
            case .tooDense: return "This map is too detailed to match reliably. Try a smaller extract."
            }
        }
    }

    static let maximumBytes = 256 * 1024 * 1024
    static let maximumRouteMetres = 10_000_000.0
    private let data: Data
    private let count: Int
    private let records: Int
    let date: Int

    struct Extent: Codable, Sendable {
        let south, north, west, east: Int
    }
    let extent: Extent

    // Compare the complete header and directory before reusing a validation.
    // Copy only these bytes so no mapped segment file stays open between drives.
    struct CheckedIndex: Sendable {
        fileprivate let prefix: Data
        fileprivate let size: Int
        fileprivate let extent: Extent

        fileprivate init(_ map: RoadLimitMap) {
            size = map.data.count
            extent = map.extent
            prefix = map.data.withUnsafeBytes { Data($0.prefix(16 + map.count * 8)) }
        }

        var byteCount: Int { prefix.count }
        fileprivate func matches(_ data: Data) -> Bool {
            size == data.count && data.prefix(prefix.count) == prefix
        }
    }

    func checkedIndex(upTo bytes: Int) -> CheckedIndex? {
        guard 16 + count * 8 <= bytes else { return nil }
        return CheckedIndex(self)
    }

    init(data: Data, previouslyChecked: CheckedIndex? = nil) throws {
        if data.prefix(8) == Data("ELSEST01".utf8) { throw Problem.estimatesOnly }
        guard (36...Self.maximumBytes).contains(data.count), data.prefix(8) == Data("ELSPRD01".utf8) else {
            throw Problem.invalidFile
        }
        let (date, count, records, extent) = try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> (Int, Int, Int, Extent) in
            let date = bytes.roadUInt32(8), count = bytes.roadUInt32(12)
            let size = bytes.count - 16 - count * 8
            guard (20000101...29991231).contains(date), count > 0, size >= count * 12, size % 12 == 0 else {
                throw Problem.invalidFile
            }
            if let previous = previouslyChecked, previous.matches(data) {
                return (date, count, size / 12, previous.extent)
            }
            var west = 72_000, east = 0
            var lastKey = -1, lastOffset = -1
            for i in 0..<count {
                if i.isMultiple(of: 4096) { try Task.checkCancellation() }
                let key = bytes.roadUInt32(16 + i * 8), offset = bytes.roadUInt32(20 + i * 8)
                guard key > lastKey, key < 2_592_000_000, offset > lastOffset, offset < size / 12,
                      i != 0 || offset == 0 else { throw Problem.invalidFile }
                let column = key % 72_000
                west = min(west, column)
                east = max(east, column)
                lastKey = key
                lastOffset = offset
            }
            let extent = Extent(south: bytes.roadUInt32(16) / 72_000, north: lastKey / 72_000,
                                west: west, east: east)
            return (date, count, size / 12, extent)
        }
        self.extent = extent
        self.data = data
        self.date = date
        self.count = count
        self.records = records
    }

    enum Backend { case swift, rust }
    private struct RustUnavailable: Error {}
    #if canImport(ElsepinRouteIndexC)
    static let hasRust = true
    #else
    static let hasRust = false
    #endif

    func match(_ track: RouteTrack) throws -> RoadSpeedProfile {
        #if canImport(ElsepinRouteIndexC)
        do { return try match(track, backend: .rust) }
        catch is RustUnavailable { /* Retry with the portable engine only on an ABI error. */ }
        #endif
        return try match(track, backend: .swift)
    }

    // Explicit selection never falls back. Benchmarks must verify the actual backend.
    func match(_ track: RouteTrack, backend: Backend) throws -> RoadSpeedProfile {
        guard backend == .swift || Self.hasRust else { throw RustUnavailable() }
        guard track.length <= Self.maximumRouteMetres else { throw Problem.tooLong }
        return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var zones: [RoadSpeedProfile.Zone] = []
            let samples = max(1, Int(ceil(track.length / 10)))
            let stride = track.length / Double(samples)
            var previousKey = -1, range = 0..<0
            // Carry a single pending run across window and tile boundaries.
            // Drop short spurs only once a run ends, before storing the result.
            var pending: RoadSpeedProfile.Zone?
            func finishRun() throws {
                guard let run = pending, run.end - run.start >= 25 else { return }
                guard zones.count < RoadSpeedProfile.maximumZones else { throw Problem.tooDense }
                zones.append(run)
            }
            func append(_ i: Int, _ speed: Double) throws {
                let start = Double(i) * stride, end = Double(i + 1) * stride
                if let last = pending, last.end == start, last.metresPerSecond == speed {
                    pending?.end = end
                } else {
                    try finishRun()
                    pending = .init(start: start, end: end, metresPerSecond: speed)
                }
            }
            #if canImport(ElsepinRouteIndexC)
            var queries: [EPRoadQuery] = []
            var first = 0
            func flush() throws {
                guard !queries.isEmpty else { return }
                let offset = 16 + count * 8 + range.lowerBound * 12
                let size = range.count * 12
                guard offset + size <= bytes.count, let base = bytes.baseAddress else { throw Problem.invalidFile }
                try withUnsafeTemporaryAllocation(of: UInt16.self, capacity: 64) { output in
                    let status = ep_road_match(base.advanced(by: offset).assumingMemoryBound(to: UInt8.self),
                                               size, queries, queries.count, output.baseAddress)
                    guard status == EP_ROUTE_OK else { throw RustUnavailable() }
                    for j in queries.indices where output[j] != 0 {
                        try append(first + j, Double(output[j]) / 360)
                    }
                }
                queries.removeAll(keepingCapacity: true)
            }
            #endif
            var work = 0
            var previousEnd = track.points[0]
            var cursor = 0
            while cursor < samples {
                let i = cursor
                if i.isMultiple(of: 64) { try Task.checkCancellation() }
                // Preserve the work budget for each 1,000 km. All maps share
                // the same sample grid, including across state boundaries.
                if i.isMultiple(of: 100_000) { work = 0 }
                if samples > 1_000, i.isMultiple(of: 1_000) {
                    try Task.checkCancellation()
                    let next = min(i + 1_000, samples)
                    let endpoint = track.point(at: Double(next) * stride)
                    if try !intersects(track, from: previousEnd, to: endpoint,
                                       start: Double(i) * stride, end: Double(next) * stride) {
                        previousEnd = endpoint
                        cursor = next
                        continue
                    }
                }
                cursor += 1
                let start = Double(i) * stride, end = Double(i + 1) * stride
                let a = previousEnd, b = track.point(at: end)
                previousEnd = b
                let mid = track.point(at: (start + end) / 2)
                guard abs(mid.latitude) < 85, abs(mid.longitude) < 180 else { continue }
                let x = Int(floor(mid.longitude * 200)), y = Int(floor(mid.latitude * 200))
                let key = (y + 18000) * 72000 + x + 36000
                if key != previousKey {
                    #if canImport(ElsepinRouteIndexC)
                    try flush()
                    #endif
                    range = cell(key, in: bytes)
                    previousKey = key
                }
                if range.isEmpty { continue }
                work += range.count
                guard work <= 20_000_000 else { throw Problem.tooDense }
                let xScale = 0.111195 * cos(mid.latitude * .pi / 180)
                let dx = RoutePoint.longitudeDelta(b.longitude - a.longitude) * 1e6 * xScale
                let dy = (b.latitude - a.latitude) * 111_195
                guard hypot(dx, dy) > 0.8 * stride else { continue }
                let px = mid.longitude * 1e6 - Double(5000 * x)
                let py = mid.latitude * 1e6 - Double(5000 * y)
                guard range.count <= 10_000 else { throw Problem.tooDense }
                #if canImport(ElsepinRouteIndexC)
                if backend == .rust {
                    // One tile, at most 64 consecutive samples. Never bridge
                    // a skipped midpoint or mix records from different tiles.
                    if queries.count == 64 || first + queries.count != i { try flush() }
                    if queries.isEmpty { first = i }
                    queries.append(EPRoadQuery(x: px, y: py, x_scale: xScale, dx: dx, dy: dy))
                    continue
                }
                #endif
                if let speed = self.speed(in: bytes, range: range, dx: dx, dy: dy, xScale: xScale, px: px, py: py) {
                    try append(i, speed)
                }
            }
            #if canImport(ElsepinRouteIndexC)
            try flush()
            #endif
            try finishRun()
            return RoadSpeedProfile(date: date, zones: zones)
        }
    }

    // Exclude whole 10 km windows outside this file before interpolating
    // 1,000 midpoints. Include every turn between the two shared endpoints.
    // Mercator segments are monotonic except for date-line wrap, where an
    // apparent longitude span of 180° or more disables longitude rejection.
    private func intersects(_ track: RouteTrack, from a: RoutePoint, to b: RoutePoint,
                            start: Double, end: Double) throws -> Bool {
        var south = min(a.latitude, b.latitude), north = max(a.latitude, b.latitude)
        var west = min(a.longitude, b.longitude), east = max(a.longitude, b.longitude)
        for index in track.firstVertex(after: start)..<track.firstVertex(after: end) {
            if index.isMultiple(of: 4_096) { try Task.checkCancellation() }
            let point = track.points[index]
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
        guard Int(floor(south * 200)) + 17_999 <= extent.north,
              Int(floor(north * 200)) + 18_001 >= extent.south else { return false }
        return east - west >= 180 || (Int(floor(west * 200)) + 35_999 <= extent.east
            && Int(floor(east * 200)) + 36_001 >= extent.west)
    }

    private func cell(_ key: Int, in bytes: UnsafeRawBufferPointer) -> Range<Int> {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if bytes.roadUInt32(16 + mid * 8) < key { low = mid + 1 } else { high = mid }
        }
        guard low < count, bytes.roadUInt32(16 + low * 8) == key else { return 0..<0 }
        let start = bytes.roadUInt32(20 + low * 8)
        return start..<(low + 1 == count ? records : bytes.roadUInt32(28 + low * 8))
    }

    private func speed(in bytes: UnsafeRawBufferPointer, range: Range<Int>, dx: Double, dy: Double,
                       xScale: Double, px: Double, py: Double) -> Double? {
        var found: UInt16?
        let baseline = (dx * dx + dy * dy) * 0.88302222 // cos²(20 degrees)
        for i in range {
            let offset = 16 + count * 8 + i * 12
            let a = bytes.roadCoord(offset), b = bytes.roadCoord(offset + 2)
            let u = (bytes.roadCoord(offset + 4) - a) * xScale
            let v = (bytes.roadCoord(offset + 6) - b) * 0.111195
            let length2 = u * u + v * v, dot = u * dx + v * dy
            guard length2 > 0.25, dot * dot >= length2 * baseline else { continue }
            let x = (px - a) * xScale, y = (py - b) * 0.111195
            let t = (x * u + y * v) / length2
            guard (0...1).contains(t) else { continue }
            let distance = x * v - y * u
            guard distance * distance <= 49 * length2 else { continue }
            let speed = UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + (dot > 0 ? 8 : 10), as: UInt16.self))
            guard (300...25_000).contains(speed), found == nil || found == speed else { return nil }
            found = speed
        }
        return found.map { Double($0) / 360 }
    }
}

private extension UnsafeRawBufferPointer {
    func roadUInt32(_ offset: Int) -> Int {
        Int(UInt32(littleEndian: loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
    }

    func roadCoord(_ offset: Int) -> Double {
        Double(Int16(littleEndian: loadUnaligned(fromByteOffset: offset, as: Int16.self)))
    }
}
