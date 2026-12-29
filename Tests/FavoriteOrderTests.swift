import XCTest
@testable import SessionPresentation

final class FavoriteOrderTests: XCTestCase {
    struct Item: Identifiable { let id: String }
    private let entries = ["pin:A", "pin:B", "route:A", "area:A"].map(Item.init(id:))

    func testManualOrderCrossesTypesAndIgnoresDeletedOrRepeatedIDs() {
        let order = ["route:A", "pin:B", "missing", "route:A", "area:A"]
        XCTAssertEqual(FavoriteOrder.applying(order, to: entries).map(\.id), ["route:A", "pin:B", "area:A", "pin:A"])
    }

    func testEachFavoriteIdentityIsReadOnceEvenWhenOnlyPartOfTheOrderSurvives() {
        final class Favorite: Identifiable {
            private let key: String
            private(set) var reads = 0
            init(_ key: String) { self.key = key }
            var id: String { reads += 1; return key }
        }
        for order in [["route:A", "missing"], ["route:A", "pin:A", "area:A"]] {
            let entries = ["pin:A", "area:A", "pin:A", "route:A"].map(Favorite.init)
            let result = FavoriteOrder.applying(order, to: entries)
            XCTAssertEqual(result.map(ObjectIdentifier.init), [entries[3], entries[0], entries[1]].map(ObjectIdentifier.init))
            XCTAssertEqual(entries.map(\.reads), [1, 1, 1, 1])
        }
    }

    func testEmptyOrderUsesOriginalGroupsAndResetClearsPreference() {
        XCTAssertEqual(FavoriteOrder.applying([], to: entries).map(\.id), entries.map(\.id))
        XCTAssertTrue(AppResetRules.settingKeys.contains(FavoriteOrder.key))
    }
}
