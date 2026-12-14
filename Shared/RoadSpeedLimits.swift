import Foundation
#if canImport(ElsepinRouteIndexC)
import ElsepinRouteIndexC
#endif

/// A route's immutable, non-overlapping runs in distance order. Unknown gaps
/// have no limit. No geographic lookup or file access during playback.
struct RoadSpeedProfile: Codable, Equatable, Sendable {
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

    let id: UUID
    let date: Int
    let zones: [Zone]
    // The route summary is redrawn while the target slider moves.
    // Never rescan a potentially 40,000-zone drive in a view update.
    let coveredMetres: Double

    private enum CodingKeys: String, CodingKey { case id, date, zones }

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
    }

    struct Span: Equatable, Sendable {
        let start: Double
        let end: Double
        let metresPerSecond: Double?
    }

    /// Presentation only. A nil speed means the user's target applies.
    /// No filler zones enter the matcher, braking engine or checkpoints.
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

    func isValid(length: Double) -> Bool {
        guard (20000101...29991231).contains(date), (1...40_000).contains(zones.count) else { return false }
        var edge = 0.0
        for zone in zones {
            guard zone.start >= edge, zone.end - zone.start >= 25, zone.end <= length + 0.001,
                  (300.0 / 360...25_000.0 / 360).contains(zone.metresPerSecond) else { return false }
            edge = zone.end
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
        guard i < zones.count else { return .infinity }
        return zones[i].start > position ? zones[i].start : zones[i].end
    }

    func target(from position: Double, through end: Double, cruise: Double,
                allowance: (Double, Double) -> Double) -> Double {
        var target = cruise
        for zone in zones.dropFirst(firstIndex(after: position)) {
            if zone.start > end { break }
            if zone.metresPerSecond < target {
                let speed = zone.start <= position ? zone.metresPerSecond
                    : allowance(zone.start - position, zone.metresPerSecond)
                target = min(target, speed)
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
            case .tooLong: return "Use a shorter route to match road limits."
            case .tooDense: return "This map is too detailed to match reliably. Try a smaller extract."
            }
        }
    }

    static let maximumBytes = 256 * 1024 * 1024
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
        guard track.length <= 1_000_000 else { throw Problem.tooLong }
        return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var zones: [RoadSpeedProfile.Zone] = []
            let samples = max(1, Int(ceil(track.length / 10)))
            let stride = track.length / Double(samples)
            var previousKey = -1, range = 0..<0
            func append(_ i: Int, _ speed: Double) {
                let start = Double(i) * stride, end = Double(i + 1) * stride
                if let last = zones.last, last.end == start, last.metresPerSecond == speed {
                    zones[zones.count - 1].end = end
                } else {
                    zones.append(.init(start: start, end: end, metresPerSecond: speed))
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
                        append(first + j, Double(output[j]) / 360)
                    }
                }
                queries.removeAll(keepingCapacity: true)
            }
            #endif
            var work = 0
            var previousEnd = track.points[0]
            for i in 0..<samples {
                if i.isMultiple(of: 64) { try Task.checkCancellation() }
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
                    append(i, speed)
                }
            }
            #if canImport(ElsepinRouteIndexC)
            try flush()
            #endif
            // Isolated crossings and short spurs are too easy to misidentify.
            zones.removeAll { $0.end - $0.start < 25 }
            return RoadSpeedProfile(date: date, zones: zones)
        }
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
