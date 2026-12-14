import Foundation

/// A single workspace's widget identities for one synchronous update.
/// Callers read preferences once, then persist values only when hasChanges is true.
struct WidgetPlaceIDMap {
    private(set) var values: [String: String]
    private(set) var hasChanges = false

    init(_ values: [String: String]) {
        self.values = values
    }

    mutating func id(for placeID: String, makeID: () -> UUID = { UUID() }) -> UUID {
        if let stored = values[placeID], let id = UUID(uuidString: stored) { return id }
        let id = makeID()
        values[placeID] = id.uuidString
        hasChanges = true
        return id
    }

    /// Relocation follows collision validation in the pin editor.
    mutating func relocate(from oldID: String, to newID: String) {
        guard oldID != newID, let id = values.removeValue(forKey: oldID) else { return }
        values[newID] = id
        hasChanges = true
    }

    mutating func retain(_ placeIDs: Set<String>) {
        let retained = values.filter { placeIDs.contains($0.key) }
        guard retained.count != values.count else { return }
        values = retained
        hasChanges = true
    }
}
