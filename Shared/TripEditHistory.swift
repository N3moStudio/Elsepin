import Foundation

enum TripEditReason: String, Codable {
    case route, path, name, labels, folder, restore
    var title: String {
        switch self {
        case .route: return "Before saving route changes"
        case .path: return "Before editing the drawn path"
        case .name: return "Before renaming"
        case .labels: return "Before changing place names"
        case .folder: return "Before moving folders"
        case .restore: return "Before restoring an earlier version"
        }
    }
}

struct TripRevision: Identifiable, Codable, Equatable {
    var id = UUID()
    let replacedAt: Date
    let reason: TripEditReason
    let trip: SavedTrip
    var isValid: Bool { replacedAt.timeIntervalSince1970.isFinite && trip.isValid }
}

/// Current trips and previous versions are committed in ONE atomic file, so a
/// failed save cannot leave the new path without its corresponding old version.
struct TripLibraryDocument: Codable, Equatable {
    static let historyLimit = 3
    static let maximumBytes = 128 * 1024 * 1024
    var format = 1
    var trips: [SavedTrip] = []
    var revisions: [TripRevision] = []

    var isValid: Bool {
        guard format == 1, trips.count <= 50, trips.allSatisfy(\.isValid),
              Set(trips.map(\.id)).count == trips.count,
              revisions.count <= 50 * Self.historyLimit,
              Set(revisions.map(\.id)).count == revisions.count,
              revisions.allSatisfy(\.isValid) else { return false }
        let ids = Set(trips.map(\.id))
        let grouped = Dictionary(grouping: revisions, by: { $0.trip.id })
        return grouped.allSatisfy { ids.contains($0.key) && $0.value.count <= Self.historyLimit }
    }

    /// Legacy arrays and versioned documents share one parse of the input.
    private struct StoredDocument: Decodable {
        let value: TripLibraryDocument
        init(from decoder: Decoder) throws {
            let root = try decoder.singleValueContainer()
            if let legacy = try? root.decode([SavedTrip].self) {
                value = TripLibraryDocument(trips: legacy)
            } else {
                value = try root.decode(TripLibraryDocument.self)
            }
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        let value = try JSONDecoder().decode(StoredDocument.self, from: data).value
        guard value.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    struct Snapshot: Sendable {
        let document: TripLibraryDocument?
        let revision: TripFileRevision
    }

    static func read(from file: URL) throws -> Self? { try snapshot(from: file).document }

    static func snapshot(from file: URL) throws -> Snapshot {
        let revision = try TripFileRevision.at(file)
        guard case .file(let stamp, _, _) = revision else { return Snapshot(document: nil, revision: .missing) }
        guard stamp.size <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard try TripFileRevision.of(handle) == revision else { throw TripLibraryLoadGate.AccessError.fileChanged }
        var data = Data()
        data.reserveCapacity(Int(stamp.size))
        while data.count <= maximumBytes {
            let length = min(1_048_576, maximumBytes + 1 - data.count)
            guard let chunk = try handle.read(upToCount: length), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count == stamp.size else { throw TripLibraryLoadGate.AccessError.fileChanged }
        let document = try decode(data)
        guard try TripFileRevision.of(handle) == revision, revision.matches(file) else {
            throw TripLibraryLoadGate.AccessError.fileChanged
        }
        return Snapshot(document: document, revision: revision)
    }

    func updating(to updated: [SavedTrip], reason: TripEditReason, now: Date = Date()) throws -> Self {
        guard isValid, now.timeIntervalSince1970.isFinite,
              updated.count <= 50, updated.allSatisfy(\.isValid), Set(updated.map(\.id)).count == updated.count else {
            throw CocoaError(.fileWriteUnknown)
        }
        let previous = Dictionary(uniqueKeysWithValues: trips.map { ($0.id, $0) })
        var kept: [TripRevision] = []
        for trip in updated {
            var history = revisions.filter { $0.trip.id == trip.id && !$0.trip.hasSameSavedContent(as: trip) }
            if let old = previous[trip.id], !old.hasSameSavedContent(as: trip) {
                history.insert(TripRevision(replacedAt: now, reason: reason, trip: old), at: 0)
            }
            kept.append(contentsOf: history.prefix(Self.historyLimit))
        }
        return Self(trips: updated, revisions: kept)
    }

    func restoring(_ revisionID: UUID, tripID: UUID, expected: SavedTrip, now: Date = Date()) throws -> Self {
        guard let index = trips.firstIndex(where: { $0.id == tripID }), trips[index] == expected,
              let revision = revisions.first(where: { $0.id == revisionID && $0.trip.id == tripID }) else {
            throw CocoaError(.fileReadUnknown)
        }
        var changed = trips
        changed[index] = revision.trip
        changed[index].savedAt = now
        return try updating(to: changed, reason: .restore, now: now)
    }

    func encoded() throws -> Data {
        guard isValid else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        return data
    }
}

extension SavedTrip {
    func hasSameSavedContent(as other: SavedTrip) -> Bool {
        var value = self
        value.savedAt = other.savedAt
        return value == other
    }
}

enum SavedNameSearch {
    /// Prepare once per list evaluation; matching keeps the existing local,
    /// case/diacritic-insensitive substring semantics across all fields.
    struct Query {
        private let tokens: [String]
        init(_ query: String) {
            tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        }

        func matches(fields: [String]) -> Bool {
            guard !tokens.isEmpty else { return true }
            return tokens.allSatisfy { token in
                fields.contains { $0.range(of: token, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) != nil }
            }
        }

        func matches(trip: SavedTrip) -> Bool {
            matches(fields: [trip.name, trip.originName, trip.destinationName, trip.folder ?? ""] + trip.stops.map(\.name))
        }
    }

    static func matches(_ query: String, fields: [String]) -> Bool {
        Query(query).matches(fields: fields)
    }

    static func matches(_ query: String, trip: SavedTrip) -> Bool {
        Query(query).matches(trip: trip)
    }
}
