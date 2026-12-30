import Foundation

enum FavoriteOrder {
    static let key = "locus.favoriteOrder"

    /// A moved favorite keeps its place, even when an older favorite at
    /// the destination left behind an unused entry in the custom order.
    static func relocate(from oldID: String, to newID: String, in defaults: UserDefaults) {
        guard oldID != newID, let data = defaults.data(forKey: key),
              let order = try? JSONDecoder().decode([String].self, from: data), order.contains(oldID) else { return }
        let updated = order.filter { $0 != newID }.map { $0 == oldID ? newID : $0 }
        if let encoded = try? JSONEncoder().encode(updated) { defaults.set(encoded, forKey: key) }
    }

    /// Ignore deleted entries, tolerate an old duplicate and append new favorites
    /// in their normal library order. Only stable identifiers are persisted.
    static func applying<Item: Identifiable>(_ order: [String], to items: [Item]) -> [Item] where Item.ID == String {
        guard !order.isEmpty else { return items }
        let entries = items.map { ($0.id, $0) }
        var unseen = Dictionary(entries, uniquingKeysWith: { first, _ in first })
        var ordered = order.compactMap { unseen.removeValue(forKey: $0) }
        if !unseen.isEmpty {
            ordered.append(contentsOf: entries.compactMap { unseen.removeValue(forKey: $0.0) })
        }
        return ordered
    }
}
