import Foundation
import XCTest
@testable import SessionPresentation

final class SavedWidgetTests: XCTestCase {
    private func fixture(_ i: Int, route: Bool = false) -> WidgetLibraryItem {
        .init(id: UUID(), title: "\(route ? "Route" : "Pin") \(i)", kind: route ? "trip" : "place")
    }

    func testConfiguredLayoutUsesItsUUIDAcrossPublicationAndRenaming() throws {
        let items = [fixture(1), fixture(2, route: true)]
        var first = SavedWidget(name: "Weekday")
        first.append(items[0])
        var selected = SavedWidget(name: "Weekend")
        selected.id = try XCTUnwrap(UUID(uuidString: "ABCDEF01-2345-6789-ABCD-EF0123456789"))
        selected.append(items[1])
        let library = WidgetLibrary(items: items, presets: [first, selected])
        let data = try JSONEncoder().encode(library)
        var snapshot = try JSONDecoder().decode(WidgetLibrary.self, from: data)
        XCTAssertTrue(snapshot.valid)
        let id = selected.id.uuidString
        XCTAssertEqual(snapshot.savedWidget(id: id), selected)
        XCTAssertEqual(snapshot.savedWidget(id: id.lowercased()), selected)
        selected.name = "Renamed"
        snapshot.presets = [selected, first]
        XCTAssertEqual(snapshot.savedWidget(id: id), selected)
        XCTAssertEqual(snapshot.savedWidget(id: id)?.slots(in: snapshot), [items[1]])
    }

    func testUnconfiguredMalformedAndDeletedLayoutIDsDoNotSelectAnotherWidget() {
        let item = fixture(1)
        var replacement = SavedWidget(name: "Weekend")
        replacement.append(item)
        let original = SavedWidget(name: "Weekend")
        let library = WidgetLibrary(items: [item], presets: [replacement])
        XCTAssertNil(library.savedWidget(id: nil))
        XCTAssertNil(library.savedWidget(id: ""))
        XCTAssertNil(library.savedWidget(id: "Weekend"))
        XCTAssertNil(library.savedWidget(id: original.id.uuidString))
        XCTAssertNil(library.savedWidget(id: "place:" + replacement.id.uuidString))
    }

    func testEveryKindOrderLayoutPositionAndDestination() throws {
        var combinations = 0, arrangements = 0, moves = 0
        for count in 1...4 {
            for mask in 0..<(1 << count) {
                combinations += 1
                let items = (0..<count).map { fixture($0, route: mask & (1 << $0) != 0) }
                let library = WidgetLibrary(items: [], availableItems: items.reversed())
                var model = SavedWidget(name: "Weekend")
                items.forEach { model.append($0) }
                for layout in WidgetArrangement.options(for: count) {
                    arrangements += 1
                    model.arrange(layout)
                    XCTAssertTrue(model.valid)
                    XCTAssertEqual(model.slots(in: library).compactMap { $0 }, items)
                    XCTAssertEqual(layout.positions.count, count)
                    XCTAssertEqual(Set(layout.positions).count, count)
                    for size in [CGSize(width: 260, height: 96), .init(width: 300, height: 103),
                                 .init(width: 318, height: 110), .init(width: 318, height: 275)] {
                        let frames = layout.frames(in: size)
                        XCTAssertEqual(frames.count, count)
                        for (i, frame) in frames.enumerated() {
                            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(frame))
                            XCTAssertGreaterThanOrEqual(frame.height, 44)
                            XCTAssertGreaterThanOrEqual(frame.width, 44)
                            for j in 0..<i { XCTAssertFalse(frame.intersects(frames[j])) }
                        }
                    }
                    for first in 0..<count {
                        for second in 0..<count {
                            var edited = model, expected = items
                            edited.swap(first, second)
                            expected.swapAt(first, second)
                            moves += 1
                            let restored = try JSONDecoder().decode(SavedWidget.self, from: JSONEncoder().encode(edited))
                            XCTAssertEqual(restored.arrangement, layout)
                            for (index, item) in restored.slots(in: library).enumerated() {
                                let destination = try XCTUnwrap(ElsepinShortcut(url: XCTUnwrap(item?.url)))
                                XCTAssertEqual(destination.id, expected[index].id)
                                XCTAssertEqual(destination.kind, expected[index].kind == "trip" ? .trip : .place)
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(combinations, 30)
        XCTAssertEqual(arrangements, 58)
        XCTAssertEqual(moves, 578)
    }

    func testAllDestinationPermutationsAndColorsAcrossSharedStorage() throws {
        func permutations(_ values: [Int]) -> [[Int]] {
            guard !values.isEmpty else { return [[]] }
            return values.flatMap { first in
                permutations(values.filter { $0 != first }).map { [first] + $0 }
            }
        }
        var total = 0
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        for count in 1...4 {
            let orders = permutations(Array(0..<count))
            for mask in 0..<(1 << count) {
                let items = (0..<count).map { fixture($0, route: mask & (1 << $0) != 0) }
                for layout in WidgetArrangement.options(for: count) {
                    for order in orders {
                        let wanted = order.map { items[$0] }
                        var model = SavedWidget(name: "Weekend")
                        items.forEach { model.append($0) }
                        model.arrange(layout)
                        for (slot, item) in wanted.enumerated() {
                            let key = try XCTUnwrap(WidgetPinDestination(item)?.id)
                            model.swap(slot, try XCTUnwrap(model.keys.firstIndex(of: key)))
                        }
                        let variants: [SavedWidget] = HomeWidgetTheme.allCases.map { theme in
                            var value = model
                            value.id = UUID()
                            value.name = theme.title
                            value.theme = theme
                            return value
                        }
                        let snapshot = WidgetLibrary(items: [], availableItems: items, presets: variants)
                        let restored = try decoder.decode(WidgetLibrary.self, from: encoder.encode(snapshot))
                        XCTAssertTrue(restored.valid)
                        XCTAssertEqual(restored.presets, variants)
                        for widget in try XCTUnwrap(restored.presets) {
                            XCTAssertEqual(widget.slots(in: restored).compactMap { $0 }, wanted)
                            XCTAssertEqual(widget.arrangement, layout)
                            total += 1
                        }
                    }
                }
            }
        }
        XCTAssertEqual(total, 594 * HomeWidgetTheme.allCases.count)
    }

    func testIndependentCopiesSurviveRenameDeletionAndReplacement() throws {
        let a = fixture(0), b = fixture(1, route: true), c = fixture(2), d = fixture(3)
        var model = SavedWidget(name: "My walks", theme: .lagoon)
        [a,b,c].forEach { model.append($0) }
        model.arrange(.right)
        var copy = model.duplicate(among: [model])
        XCTAssertNotEqual(model.id, copy.id)
        copy.swap(0, 2)
        copy.theme = .dusk
        let original = WidgetLibrary(items: [], availableItems: [a,b,c,d], presets: [model])
        var edited = original
        edited.presets = [model, copy]
        XCTAssertEqual(edited.affectedWidgetKinds(since: original), [SavedWidget.kind])
        XCTAssertEqual(copy.slots(in: edited), [c,b,a])
        XCTAssertEqual(model.slots(in: edited), [a,b,c])
        XCTAssertEqual(model.theme, .lagoon)
        XCTAssertEqual(edited.theme, .matchApp)
        let renamed = WidgetLibraryItem(id: c.id, title: "West gate", kind: c.kind)
        edited.availableItems = [a, renamed, d]
        XCTAssertEqual(model.slots(in: edited), [a,nil,renamed])
        XCTAssertEqual(copy.slots(in: edited), [renamed,nil,a])
        var removed = original
        removed.availableItems = [a,c,d]
        XCTAssertTrue(removed.affectedWidgetKinds(since: original).contains(SavedWidget.kind))
        var unrelated = original
        unrelated.availableItems = [a,b,c]
        XCTAssertFalse(unrelated.affectedWidgetKinds(since: original).contains(SavedWidget.kind))
        model.replace(1, with: d)
        XCTAssertEqual(model.arrangement, .right)
        XCTAssertEqual(model.slots(in: edited), [a,d,renamed])
        model.remove(0)
        XCTAssertEqual(model.arrangement, .columns)
        XCTAssertEqual(model.slots(in: edited), [d,renamed])
    }

    func testWorkspaceIsolationLegacyEmptyAndInvalidData() throws {
        let id = UUID().uuidString
        let original = try XCTUnwrap(UserDefaults(suiteName: id))
        let demo = try XCTUnwrap(UserDefaults(suiteName: id + ".demo"))
        defer { original.removePersistentDomain(forName: id); demo.removePersistentDomain(forName: id + ".demo") }
        let old = try JSONDecoder().decode(WidgetLibrary.self, from: Data(#"{"items":[]}"#.utf8))
        XCTAssertTrue(old.valid)
        XCTAssertNil(old.presets)
        var model = SavedWidget(name: String(repeating: "🦊", count: 30))
        XCTAssertFalse(model.valid)
        let item = fixture(0)
        model.append(item)
        model.append(item)
        XCTAssertEqual(model.keys.count, 1)
        XCTAssertNil(model.named("   ", among: []))
        XCTAssertNil(model.named(model.name + "a", among: []))
        XCTAssertNotNil(model.named("  Gate  ", among: []))
        let other = model.duplicate(among: [model])
        XCTAssertTrue(other.valid)
        XCTAssertNil(other.named(model.name, among: [model]))
        [1,2,3,4,5].forEach { model.append(fixture($0)) }
        XCTAssertEqual(model.keys.count, 4)
        model.arrange(.left)
        XCTAssertEqual(model.arrangement, .grid)
        model.remove(-1)
        model.swap(0, 8)
        model.replace(3, with: item)
        XCTAssertEqual(Set(model.keys).count, 4)
        try SavedWidgetStore.save([model, other], to: original)
        XCTAssertEqual(try SavedWidgetStore.load(from: demo), [])
        XCTAssertThrowsError(try SavedWidgetStore.save([model,model], to: original))
        XCTAssertEqual(try SavedWidgetStore.load(from: original), [model,other])
        original.set(Data([0x12]), forKey: SavedWidget.storageKey)
        XCTAssertThrowsError(try SavedWidgetStore.load(from: original))
    }
}
