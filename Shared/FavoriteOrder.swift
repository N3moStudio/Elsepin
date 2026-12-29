import Foundation

enum FavoriteOrder {
    static let key = "locus.favoriteOrder"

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
