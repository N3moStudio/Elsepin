import XCTest
@testable import SessionPresentation

final class WidgetPlaceIDMapTests: XCTestCase {
    private let firstID = UUID(uuidString: "B9CD6A01-0AD1-4502-BB53-F9FB9E918D01")!
    private let secondID = UUID(uuidString: "B9CD6A02-0AD1-4502-BB53-F9FB9E918D02")!
    private let thirdID = UUID(uuidString: "B9CD6A03-0AD1-4502-BB53-F9FB9E918D03")!

    func testExistingIdentifiersKeepTheirStoredRepresentationWithoutChanges() {
        let stored = ["first": firstID.uuidString.lowercased(), "second": secondID.uuidString,
                      "unrelated": "preserve until publication trims it"]
        var ids = WidgetPlaceIDMap(stored)
        var generated = 0
        let resolved = ["second", "first", "second"].map {
            ids.id(for: $0) { generated += 1; return self.thirdID }
        }
        XCTAssertEqual(resolved, [secondID, firstID, secondID])
        XCTAssertEqual(ids.values, stored)
        XCTAssertFalse(ids.hasChanges)
        XCTAssertEqual(generated, 0)
    }

    func testMissingAndMalformedIdentifiersAreGeneratedOncePerPlace() {
        var ids = WidgetPlaceIDMap(["existing": firstID.uuidString, "malformed": "not-a-uuid"])
        var generated = 0
        let resolved = ["missing", "existing", "malformed", "missing", "malformed"].map {
            ids.id(for: $0) {
                generated += 1
                return generated == 1 ? self.secondID : self.thirdID
            }
        }
        XCTAssertEqual(resolved, [secondID, firstID, thirdID, secondID, thirdID])
        XCTAssertEqual(generated, 2)
        XCTAssertEqual(ids.values, ["existing": firstID.uuidString, "missing": secondID.uuidString,
                                    "malformed": thirdID.uuidString])
        XCTAssertTrue(ids.hasChanges)
    }

    func testLargeBatchCanBeReloadedWithoutReassigningOrDirtyingIDs() {
        let places = (0..<1000).map { "place-\($0)" }
        var first = WidgetPlaceIDMap([:])
        let original = places.map { first.id(for: $0) }
        XCTAssertEqual(first.values.count, 1000)
        XCTAssertEqual(Set(original).count, 1000)
        XCTAssertTrue(first.hasChanges)

        var reloaded = WidgetPlaceIDMap(first.values)
        var generated = 0
        let repeated = places.reversed().map {
            reloaded.id(for: $0) { generated += 1; return self.firstID }
        }
        XCTAssertEqual(repeated, Array(original.reversed()))
        XCTAssertEqual(reloaded.values, first.values)
        XCTAssertEqual(generated, 0)
        XCTAssertFalse(reloaded.hasChanges)
    }

    func testRelocationKeepsConfiguredShortcutAndOverwritesDestinationMapping() {
        let stored = firstID.uuidString.lowercased()
        let shortcut = ElsepinShortcut(kind: .place, id: firstID)
        var ids = WidgetPlaceIDMap(["old-coordinate": stored, "new-coordinate": secondID.uuidString,
                                   "unrelated": thirdID.uuidString])
        ids.relocate(from: "old-coordinate", to: "new-coordinate")
        XCTAssertNil(ids.values["old-coordinate"])
        XCTAssertEqual(ids.values["new-coordinate"], stored)
        XCTAssertEqual(ids.values["unrelated"], thirdID.uuidString)
        XCTAssertEqual(ElsepinShortcut(kind: .place, id: ids.id(for: "new-coordinate")).url, shortcut.url)
        XCTAssertTrue(ids.hasChanges)
    }

    func testNoOpRelocationAndRetentionDoNotRequestPersistence() {
        let stored = ["kept": firstID.uuidString]
        var ids = WidgetPlaceIDMap(stored)
        ids.relocate(from: "kept", to: "kept")
        ids.relocate(from: "missing", to: "kept")
        ids.retain(["kept", "not-yet-assigned"])
        XCTAssertEqual(ids.values, stored)
        XCTAssertFalse(ids.hasChanges)
    }

    func testTrimAndResolveShareOneFinalMappingWithoutChangingRetainedIDs() {
        var ids = WidgetPlaceIDMap(["kept": firstID.uuidString, "removed": secondID.uuidString])
        ids.retain(["kept", "new"])
        XCTAssertEqual(ids.values, ["kept": firstID.uuidString])
        XCTAssertTrue(ids.hasChanges)
        XCTAssertEqual(ids.id(for: "new", makeID: { self.thirdID }), thirdID)
        XCTAssertEqual(ids.id(for: "kept"), firstID)
        XCTAssertEqual(ids.values, ["kept": firstID.uuidString, "new": thirdID.uuidString])
    }

    func testEmptyBatchCanTrimWithoutCreatingAnyIdentifier() {
        var empty = WidgetPlaceIDMap([:])
        empty.retain([])
        XCTAssertTrue(empty.values.isEmpty)
        XCTAssertFalse(empty.hasChanges)

        var stale = WidgetPlaceIDMap(["removed": firstID.uuidString])
        stale.retain([])
        XCTAssertTrue(stale.values.isEmpty)
        XCTAssertTrue(stale.hasChanges)
    }
}
