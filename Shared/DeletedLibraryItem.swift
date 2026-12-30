import Foundation

enum DeletedPayload: Codable, Equatable {
    case place(BackupPlace), trip(SavedTrip), area(NamedArea)
    var name: String {
        switch self { case .place(let v): return v.name; case .trip(let v): return v.name; case .area(let v): return v.name }
    }
    var kind: String {
        switch self { case .place: return "Saved place"; case .trip: return "Saved trip"; case .area: return "Named area" }
    }
    var isValid: Bool {
        switch self { case .place(let v): return v.isValid; case .trip(let v): return v.isValid; case .area(let v): return v.isValid }
    }
}

struct DeletedLibraryItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var deletedAt = Date()
    var payload: DeletedPayload
    static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    var expiresAt: Date { deletedAt.addingTimeInterval(Self.lifetime) }
    /// For display and pruning only, on the store's already validated rows.
    func isUnexpired(at now: Date) -> Bool {
        deletedAt.timeIntervalSince1970.isFinite && expiresAt > now
    }
    func isRetained(at now: Date) -> Bool {
        isUnexpired(at: now) && payload.isValid
    }
}

struct DeletedItemsSelection: Equatable {
    var ids: Set<UUID> = []
    mutating func toggle(_ id: UUID) { if !ids.insert(id).inserted { ids.remove(id) } }
    mutating func reconcile(with items: [DeletedLibraryItem], now: Date) {
        ids.formIntersection(items.filter { $0.isRetained(at: now) }.map(\.id))
    }
    mutating func selectAll(_ items: [DeletedLibraryItem], now: Date) {
        ids = Set(items.filter { $0.isRetained(at: now) }.map(\.id))
    }
    func review(_ items: [DeletedLibraryItem], now: Date) -> DeletedItemsDeletion? {
        let chosen = items.filter { ids.contains($0.id) && $0.isRetained(at: now) }
        return chosen.isEmpty ? nil : DeletedItemsDeletion(items: chosen)
    }
}

/// A reversible sweep uses the starting selection, rather than toggling rows on
/// every touch sample. Re-entering a row never toggles it twice; reversing back
/// toward the anchor restores the rows no longer covered by the sweep.
struct DeletedItemsSelectionSweep: Equatable {
    private let orderedIDs: [UUID]
    private let anchorIndex: Int
    private let initialIDs: Set<UUID>
    private let selecting: Bool

    init?(anchor: UUID, orderedIDs: [UUID], selectedIDs: Set<UUID>) {
        guard Set(orderedIDs).count == orderedIDs.count,
              let index = orderedIDs.firstIndex(of: anchor) else { return nil }
        self.orderedIDs = orderedIDs
        anchorIndex = index
        initialIDs = selectedIDs.intersection(orderedIDs)
        selecting = !selectedIDs.contains(anchor)
    }

    func selection(through id: UUID) -> Set<UUID>? {
        guard let index = orderedIDs.firstIndex(of: id) else { return nil }
        let range = orderedIDs[min(anchorIndex, index)...max(anchorIndex, index)]
        return selecting ? initialIDs.union(range) : initialIDs.subtracting(range)
    }
}

/// Immutable confirmation scope. A newly deleted item is never added by Select All later.
struct DeletedItemsDeletion: Identifiable {
    let id = UUID()
    let items: [DeletedLibraryItem]
    var summary: String {
        let counts = Dictionary(grouping: items, by: { $0.payload.kind })
        return ["Saved place", "Saved trip", "Named area"].compactMap { kind -> String? in
            guard let count = counts[kind]?.count else { return nil }
            return "\(count) \(kind.lowercased())\(count == 1 ? "" : "s")"
        }.joined(separator: ", ")
    }
    func commit(current: [DeletedLibraryItem], now: Date,
                save: (Data) throws -> Void) throws -> [DeletedLibraryItem] {
        let ids = Set(items.map(\.id))
        let indexed = Dictionary(grouping: current, by: \.id)
        guard !items.isEmpty, ids.count == items.count,
              items.allSatisfy({ $0.isRetained(at: now) && indexed[$0.id] == [$0] }) else {
            throw DeletionError.changed
        }
        let remaining = current.filter { !ids.contains($0.id) }
        let data = try JSONEncoder().encode(remaining)
        guard data.count <= LibraryBackup.maximumBytes else { throw BackupError.tooLarge }
        try save(data) // One atomic save; callers update memory only after success.
        return remaining
    }
    enum DeletionError: LocalizedError {
        case changed
        var errorDescription: String? { "The selected items changed or expired. Nothing was deleted. Review your selection and try again." }
    }
}

/// Restore in selection order, once per destination list. Report only rows
/// committed to the live library as safe to remove from Recently Deleted.
struct DeletedItemsRestore {
    static let exists = "An item with this identity is already saved. Keep it, or delete it before restoring the older version."
    let items: [DeletedLibraryItem]

    func failures(current: [DeletedLibraryItem], now: Date, savedPins: [SavedPlace], savedTrips: [SavedTrip],
                  restorePins: ([BackupPlace]) -> String?, restoreTrips: ([SavedTrip]) -> String?,
                  restoreArea: (NamedArea) -> String?) -> [UUID: String] {
        let indexed = Dictionary(grouping: current, by: \.id)
        var pinIDs = Set(savedPins.map(\.id))
        var tripIDs = Set(savedTrips.map(\.id))
        var pins: [(UUID, BackupPlace)] = []
        var trips: [(UUID, SavedTrip)] = []
        var failures: [UUID: String] = [:]
        for item in items {
            guard indexed[item.id] == [item], item.isRetained(at: now) else {
                failures[item.id] = "This item has expired or changed. Review Recently Deleted and try again."
                continue
            }
            switch item.payload {
            case .place(let place):
                if pinIDs.contains(place.id) { failures[item.id] = Self.exists }
                else if pinIDs.count >= 1_000 { failures[item.id] = "Remove a saved pin before restoring another." }
                else {
                    pinIDs.insert(place.id)
                    pins.append((item.id, place))
                }
            case .trip(let trip):
                if tripIDs.contains(trip.id) { failures[item.id] = Self.exists }
                else if tripIDs.count >= 50 { failures[item.id] = "Remove a saved route before restoring another." }
                else {
                    tripIDs.insert(trip.id)
                    trips.append((item.id, trip))
                }
            case .area(let area):
                // A conflict can depend on an earlier successful restoration.
                failures[item.id] = restoreArea(area)
            }
        }
        if !pins.isEmpty, let error = restorePins(pins.map(\.1)) {
            for (id, _) in pins { failures[id] = error }
        }
        if !trips.isEmpty, let error = restoreTrips(trips.map(\.1)) {
            for (id, _) in trips { failures[id] = error }
        }
        return failures
    }
}
