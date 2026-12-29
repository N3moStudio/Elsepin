import Foundation

/// Sorted, disjoint intervals on one route. Keep conflicts until every map
/// has been examined, so a third map cannot reinstate a disputed speed.
struct RoadLimitMerge {
    private typealias Zone = RoadSpeedProfile.Zone
    private var mapped: [Zone] = []
    private var oldestDate: Int?

    mutating func add(_ map: RoadSpeedProfile) {
        guard !map.zones.isEmpty else { return }
        oldestDate = min(oldestDate ?? map.date, map.date)
        mapped = Self.combine(mapped, map.zones)
    }

    private static func combine(_ first: [Zone], _ second: [Zone]) -> [Zone] {
        guard let start = first.first else { return second }
        guard let other = second.first else { return first }
        var a = first[...], b = second[...]
        var combined: [Zone] = []
        var cursor = min(start.start, other.start)
        while !a.isEmpty || !b.isEmpty {
            let left = a.first, right = b.first
            let x = left.flatMap { $0.start <= cursor ? $0.metresPerSecond : nil }
            let y = right.flatMap { $0.start <= cursor ? $0.metresPerSecond : nil }
            let end = min((x == nil ? left?.start : left?.end) ?? .infinity,
                          (y == nil ? right?.start : right?.end) ?? .infinity)
            if let limit = agreement(x, y) {
                if let previous = combined.last, previous.end == cursor, previous.metresPerSecond == limit {
                    combined[combined.count - 1].end = end
                } else {
                    combined.append(Zone(start: cursor, end: end, metresPerSecond: limit))
                }
            }
            if left?.end == end { a = a.dropFirst() }
            if right?.end == end { b = b.dropFirst() }
            cursor = end
        }
        return combined
    }

    /// Some regional files round converted mph to whole km/h. Accept the
    /// precise match only if the other value is that same rounded integer.
    /// Any other disagreement stays blocked (zero) until the final filter.
    private static func agreement(_ left: Double?, _ right: Double?) -> Double? {
        guard let x = left, let y = right, x != y else { return left ?? right }
        let a = Int((x * 360).rounded()), b = Int((y * 360).rounded())
        guard a > 0, b > 0, abs(a - b) < 50 else { return 0 }
        if a.isMultiple(of: 100) { return y }
        if b.isMultiple(of: 100) { return x }
        return 0
    }

    var profile: RoadSpeedProfile? {
        guard let oldestDate else { return nil }
        let zones = mapped.filter { $0.metresPerSecond > 0 && $0.end - $0.start >= 25 }
        return zones.isEmpty ? nil : RoadSpeedProfile(date: oldestDate, zones: zones)
    }
}

/// Cheap exclusion for distant maps. Only consult a validated road map
/// index. A cell in this envelope still requires the normal road matcher.
private struct RoadCellEnvelope {
    private let rows: ClosedRange<Int>
    private let columns: ClosedRange<Int>

    init(_ track: RouteTrack) {
        var south = 90.0, north = -90.0, west = 180.0, east = -180.0
        for point in track.points {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
        // Pad for Mercator interpolation at cell edges and never exclude
        // longitudes along a short crossing of the international date line.
        rows = max(0, Int(floor(south * 200)) + 17_999)...min(35_999, Int(floor(north * 200)) + 18_001)
        columns = east - west >= 180 ? 0...71_999
            : max(0, Int(floor(west * 200)) + 35_999)...min(71_999, Int(floor(east * 200)) + 36_001)
    }

    func intersects(_ extent: RoadLimitMap.Extent) -> Bool {
        // An invalid hint must fall back to checking the actual file.
        guard extent.south >= 0, extent.north < 36_000, extent.south <= extent.north,
              extent.west >= 0, extent.east < 72_000, extent.west <= extent.east else { return true }
        return rows.overlaps(extent.south...extent.north) && columns.overlaps(extent.west...extent.east)
    }

    func intersects(_ data: Data) -> Bool {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            func uint(_ offset: Int) -> Int {
                Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
            }
            let count = uint(12)
            var row = rows.lowerBound, low = 0
            while row <= rows.upperBound {
                let key = row * 72_000 + columns.lowerBound
                var high = count
                while low < high {
                    let middle = (low + high) / 2
                    if uint(16 + middle * 8) < key { low = middle + 1 } else { high = middle }
                }
                guard low < count else { break }
                let found = uint(16 + low * 8)
                if found <= row * 72_000 + columns.upperBound { return true }
                row = max(row + 1, found / 72_000)
            }
            return false
        }
    }
}

/// Replacing a selection commits one small manifest only after all the
/// snapshots load successfully. Originals in Files are never modified.
struct RoadLimitFiles: Sendable {
    static let maximumFiles = 128
    static let maximumBytes = 4 * 1024 * 1024 * 1024

    enum Problem: LocalizedError {
        case selectionSize, missingMap
        var errorDescription: String? {
            switch self {
            case .selectionSize: return "Choose up to 128 road maps totaling 4 GB or less."
            case .missingMap: return "A saved map is missing. Choose your maps again from Files."
            }
        }
    }

    private struct Selection: Codable {
        let id: UUID
        let count: Int
        var extents: [RoadLimitMap.Extent]?
    }

    private let root: URL
    private let legacy: URL
    private let reader: Reader
    private var manifest: URL { root.appendingPathComponent("selected.json") }

    init(workspace: AppDataWorkspace.Context,
         directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]) {
        let stem = "Elsepin-Roads-\(workspace.id?.uuidString ?? "personal")"
        reader = workspace.id == nil ? Reader.shared : workspace.demoRoadReader
        root = directory.appendingPathComponent(stem, isDirectory: true)
        legacy = directory.appendingPathComponent(stem + ".elspeeds")
    }

    private func savedSelection() throws -> Selection? {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return nil }
        let entry = try JSONDecoder().decode(Selection.self, from: Data(contentsOf: manifest))
        guard (1...Self.maximumFiles).contains(entry.count) else { throw Problem.missingMap }
        return entry
    }

    var savedCount: Int {
        if let selected = try? savedSelection() { return selected.count }
        return FileManager.default.fileExists(atPath: legacy.path) ? 1 : 0
    }

    func clear() throws {
        let files = FileManager.default
        for url in [legacy, root] where files.fileExists(atPath: url.path) {
            try files.removeItem(at: url)
        }
    }

    /// Bounded directory copies owned exclusively by Reader.
    private final class Indexes {
        static let budget = 12 * 1024 * 1024
        var recent: [URL: RoadLimitMap.CheckedIndex] = [:]
        var checkedSelection: URL?

        func remember(_ map: RoadLimitMap, at url: URL) {
            guard let index = map.checkedIndex(upTo: Self.budget) else { return }
            if recent.count >= 6 || recent.values.reduce(0, { $0 + $1.byteCount }) + index.byteCount > Self.budget {
                recent.removeAll()
            }
            recent[url] = index
        }
    }

    /// Serialize writers off the main actor. A canceled import from an old
    /// view cannot publish after a newer selection or delete its snapshots.
    actor Reader {
        private let indexes = Indexes()
        fileprivate static let shared = Reader()
        private var retiring = false

        // read() has no suspension points. Reaching this barrier means
        // any in-flight staging and manifest writes have finished.
        func setRetiring(_ value: Bool) { retiring = value }

        fileprivate func match(_ store: RoadLimitFiles, track: RouteTrack, sources: [URL]?) throws -> RoadSpeedProfile? {
            try Task.checkCancellation()
            guard !retiring else { throw CancellationError() }
            return try store.read(track, importing: sources, indexes: indexes)
        }
    }

    func match(_ track: RouteTrack, importing sources: [URL]?) async throws -> RoadSpeedProfile? {
        try await reader.match(self, track: track, sources: sources)
    }

    /// A downloaded region is already an immutable, verified local file.
    /// Match in place without copying the files or replacing manual imports.
    static func matchDownloads(_ track: RouteTrack, urls: [URL]) throws -> RoadSpeedProfile? {
        guard track.length <= RoadLimitMap.maximumRouteMetres else { throw RoadLimitMap.Problem.tooLong }
        guard urls.count <= maximumFiles else { throw Problem.selectionSize }
        let envelope = RoadCellEnvelope(track)
        let indexes = Indexes()
        var merge = RoadLimitMerge()
        var remaining = maximumBytes
        for url in urls {
            try Task.checkCancellation()
            remaining -= try size(of: url, remaining: remaining)
            let (_, result) = try readOne(url, track: track, envelope: envelope, indexes: indexes)
            if let result { merge.add(result) }
        }
        try Task.checkCancellation()
        guard let profile = merge.profile else { return nil }
        guard profile.isValid(length: track.length) else { throw RoadLimitMap.Problem.tooDense }
        return profile
    }

    private func read(_ track: RouteTrack, importing sources: [URL]?, indexes: Indexes) throws -> RoadSpeedProfile? {
        guard track.length <= RoadLimitMap.maximumRouteMetres else { throw RoadLimitMap.Problem.tooLong }
        let files = FileManager.default
        var selection: Selection?
        var sources = sources
        if let urls = sources {
            // Look at the header before copying. Skip legacy estimates even
            // when they were selected together with a usable state file.
            guard (1...Self.maximumFiles).contains(urls.count) else { throw Problem.selectionSize }
            var recorded = [URL]()
            var available = Self.maximumBytes
            for url in urls {
                try Task.checkCancellation()
                try Self.withAccess(url) {
                    let bytes = try Self.size(of: url, remaining: Self.maximumBytes)
                    guard try !Self.isEstimateFile(url) else { return }
                    guard bytes <= available else { throw Problem.selectionSize }
                    available -= bytes
                    recorded.append(url)
                }
            }
            guard !recorded.isEmpty else { throw RoadLimitMap.Problem.estimatesOnly }
            sources = recorded
            selection = Selection(id: UUID(), count: recorded.count)
        } else {
            selection = try savedSelection()
        }
        let directory = selection.map { root.appendingPathComponent($0.id.uuidString, isDirectory: true) }
        if sources != nil, let directory {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        var published = false
        defer {
            if sources != nil, !published, let directory { try? files.removeItem(at: directory) }
        }
        var remaining = Self.maximumBytes
        var merge = RoadLimitMerge()
        let envelope = RoadCellEnvelope(track)
        var extents: [RoadLimitMap.Extent] = []
        let saved = selection?.extents
        for index in 0..<(selection?.count ?? 1) {
            try Task.checkCancellation()
            // The manifest belongs to a unique immutable set of private copies.
            // Old manifests have no spatial hints, so validate them as before.
            if sources == nil, let saved, saved.count == selection?.count,
               !envelope.intersects(saved[index]) { continue }
            let local = directory?.appendingPathComponent("\(index).elspeeds") ?? legacy
            if let source = sources?[index] {
                try Self.withAccess(source) {
                    _ = try Self.size(of: source, remaining: remaining)
                    try files.copyItem(at: source, to: local)
                }
            }
            guard files.fileExists(atPath: local.path) else { throw Problem.missingMap }
            let bytes = try Self.size(of: local, remaining: remaining)
            remaining -= bytes
            // A pre-upgrade cache may still contain separate estimate files.
            do {
                let (extent, profile) = try Self.readOne(local, track: track, envelope: envelope, indexes: indexes)
                extents.append(extent)
                if let profile { merge.add(profile) }
            } catch RoadLimitMap.Problem.estimatesOnly where sources == nil {
                continue
            }
        }
        try Task.checkCancellation()
        guard let profile = merge.profile else { return nil }
        guard profile.isValid(length: track.length) else { throw RoadLimitMap.Problem.tooDense }
        if sources != nil { selection?.extents = extents }
        if sources != nil, let selection {
            try Task.checkCancellation()
            try JSONEncoder().encode(selection).write(to: manifest, options: .atomic)
            published = true
            reclaimAbandonedCopies(keeping: selection)
            try? files.removeItem(at: legacy)
        } else if let selection, let directory, indexes.checkedSelection != directory {
            // A killed process skips defer. The first successful saved match
            // can recover abandoned copies even without another import.
            reclaimAbandonedCopies(keeping: selection)
            indexes.checkedSelection = directory
        }
        return profile
    }

    /// Called only inside the serialized reader. Leave an ambiguous cache
    /// alone, including symlinks, unknown contents and legacy single files.
    private func reclaimAbandonedCopies(keeping selection: Selection) {
        let files = FileManager.default
        func isType(_ url: URL, _ type: FileAttributeType) -> Bool {
            (try? files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == type
        }
        let selected = root.appendingPathComponent(selection.id.uuidString)
        guard isType(root, .typeDirectory), isType(manifest, .typeRegular),
              isType(selected, .typeDirectory),
              selection.extents == nil || selection.extents?.count == selection.count,
              let names = try? files.contentsOfDirectory(atPath: root.path) else { return }
        let candidates = names.filter { name in
            guard let id = UUID(uuidString: name) else { return false }
            return id.uuidString == name && id != selection.id
        }
        // Spatial hints let a match skip distant files. A missing one still
        // makes the selection too uncertain to delete any other copy.
        guard !candidates.isEmpty, (0..<selection.count).allSatisfy({
            isType(selected.appendingPathComponent("\($0).elspeeds"), .typeRegular)
        }) else { return }
        for name in candidates {
            let folder = root.appendingPathComponent(name)
            guard isType(folder, .typeDirectory),
                  let copies = try? files.contentsOfDirectory(atPath: folder.path),
                  copies.allSatisfy({ file in
                      guard let index = Int((file as NSString).deletingPathExtension),
                            (0..<Self.maximumFiles).contains(index), file == "\(index).elspeeds" else { return false }
                      return isType(folder.appendingPathComponent(file), .typeRegular)
                  }) else { continue }
            try? files.removeItem(at: folder)
        }
    }

    private static func isEstimateFile(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: 8) == Data("ELSEST01".utf8)
    }

    private static func withAccess<T>(_ source: URL, _ action: () throws -> T) rethrows -> T {
        #if canImport(Darwin)
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        #endif
        return try action()
    }

    private static func size(of url: URL, remaining: Int) throws -> Int {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
              (36...RoadLimitMap.maximumBytes).contains(size) else { throw RoadLimitMap.Problem.invalidFile }
        guard size <= remaining else { throw Problem.selectionSize }
        return size
    }

    /// Keep the lifetime of each mapping confined to this call. Only matched
    /// intervals and a bounded copy of the cell directory can be reused.
    private static func readOne(_ url: URL, track: RouteTrack, envelope: RoadCellEnvelope, indexes: Indexes)
        throws -> (RoadLimitMap.Extent, RoadSpeedProfile?) {
        func load() throws -> (RoadLimitMap.Extent, RoadSpeedProfile?) {
            let data = try Data(contentsOf: url, options: .alwaysMapped)
            let prior = indexes.recent[url]
            let map = try RoadLimitMap(data: data, previouslyChecked: prior)
            guard envelope.intersects(map.extent), envelope.intersects(data) else { return (map.extent, nil) }
            if prior == nil { indexes.remember(map, at: url) }
            return (map.extent, try map.match(track))
        }
        #if canImport(Darwin)
        return try autoreleasepool(invoking: load)
        #else
        return try load()
        #endif
    }
}
