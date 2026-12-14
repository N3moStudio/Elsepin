import XCTest
@testable import SessionPresentation

final class FavoriteOrderTests: XCTestCase {
    struct Item: Identifiable { let id: String }
    private let entries = ["pin:A", "pin:B", "route:A", "area:A"].map(Item.init(id:))

    func testManualOrderCrossesTypesAndIgnoresDeletedOrRepeatedIDs() {
        let order = ["route:A", "pin:B", "missing", "route:A", "area:A"]
        XCTAssertEqual(FavoriteOrder.applying(order, to: entries).map(\.id), ["route:A", "pin:B", "area:A", "pin:A"])
    }

    func testEmptyOrderUsesOriginalGroupsAndResetClearsPreference() {
        XCTAssertEqual(FavoriteOrder.applying([], to: entries).map(\.id), entries.map(\.id))
        XCTAssertTrue(AppResetRules.settingKeys.contains(FavoriteOrder.key))
    }
}
