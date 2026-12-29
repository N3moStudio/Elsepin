import XCTest
@testable import SessionPresentation

final class WidgetLocationTests: XCTestCase {
    func testLocationShortcutFollowsRenamesWithoutChangingItsPreviewOrReusingDeletedNames() throws {
        for kind in ["place", "trip"] {
            let original = WidgetLibraryItem(id: UUID(), title: "Home", kind: kind)
            let selected = try XCTUnwrap(WidgetPinDestination(original))
            let renamed = WidgetLibraryItem(id: original.id, title: "Riverside Park West", kind: kind)
            let other = WidgetLibraryItem(id: UUID(), title: original.title, kind: kind)
            var updated = WidgetLibrary(items: [other], availableItems: [other, renamed])
            let destination = try XCTUnwrap(updated.pinDestination(id: selected.id))
            XCTAssertEqual(destination.title, renamed.title)
            XCTAssertEqual(destination.url, selected.url)
            XCTAssertEqual(ElsepinShortcut(url: destination.url),
                           ElsepinShortcut(kind: kind == "trip" ? .tripStart : .place, id: original.id))
            updated.availableItems = [other]
            XCTAssertNil(updated.pinDestination(id: selected.id))
        }
    }

    func testEachWidgetCanResolveItsOwnLocationBeyondSharedFour() throws {
        let all = (0..<8).map { WidgetLibraryItem(id: UUID(), title: "Place \($0)", kind: "place") }
        let value = WidgetLibrary(items: Array(all.prefix(4)), availableItems: all)
        XCTAssertTrue(value.valid)
        let a = try XCTUnwrap(WidgetPinDestination(all[1])), b = try XCTUnwrap(WidgetPinDestination(all[6]))
        XCTAssertEqual(value.pinDestination(id: a.id), a)
        XCTAssertEqual(value.pinDestination(id: b.id), b)
        XCTAssertNotEqual(a.url, b.url)
        XCTAssertNil(value.pinDestination(id: "removed"))
        XCTAssertNil(value.pinDestination(id: nil))
    }
    func testRouteStartLinkOnlyPreparesPinAndRejectsAutomaticActions() throws {
        let item = WidgetLibraryItem(id: UUID(), title: "Route", kind: "trip")
        let pin = try XCTUnwrap(WidgetPinDestination(item))
        let link = try XCTUnwrap(ElsepinShortcut(url: pin.url))
        XCTAssertEqual(link.kind, .tripStart)
        XCTAssertEqual(link.id, item.id)
        for action in ["start=true", "teleport=true", "action=start", "confirm=false"] {
            XCTAssertNil(ElsepinShortcut(url: URL(string: pin.url.absoluteString + "?" + action)!))
        }
        XCTAssertNil(WidgetPinDestination(WidgetLibraryItem(id: UUID(), title: "Unsafe", kind: "teleport")))
    }
    func testOldSnapshotDecodesAndDeletedTargetsNeverFallBackToAnotherPlace() throws {
        let item = WidgetLibraryItem(id: UUID(), title: "Old favorite", kind: "place")
        let legacy = WidgetLibrary(items: [item])
        let restored = try JSONDecoder().decode(WidgetLibrary.self, from: JSONEncoder().encode(legacy))
        XCTAssertTrue(restored.valid)
        XCTAssertEqual(restored.pinDestinations.count, 1)
        let removedID = try XCTUnwrap(restored.pinDestinations.first).id
        let newSnapshot = WidgetLibrary(items: [item], availableItems: [])
        XCTAssertNil(newSnapshot.pinDestination(id: removedID))
    }
    func testCatalogRejectsUnknownActionsAndUnboundedEntries() {
        let invalid = WidgetLibraryItem(id: UUID(), title: "Bad", kind: "teleport")
        XCTAssertFalse(WidgetLibrary(items: [], availableItems: [invalid]).valid)
        let items = (0..<1051).map { WidgetLibraryItem(id: UUID(), title: "Place \($0)", kind: "place") }
        XCTAssertFalse(WidgetLibrary(items: [], availableItems: items).valid)
    }
    func testWidgetHandlerHasNoLocationCommandOrAutomaticSessionMutation() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Elsepin/Features/Map/RootView.swift"), encoding: .utf8)
        let handler = try XCTUnwrap(source.components(separatedBy: "private func openShortcutIfAllowed()").dropFirst().first)
            .components(separatedBy: "private func publishWidgets()")[0]
        for call in ["session.teleport(", "session.startPreparedRoute(", "session.startJoystick(", "session.stop(", "session.cancelRoute(", "session.beginSession(", "session.apply("] {
            XCTAssertFalse(handler.contains(call), "Widget handling must require the separate manual control: \(call)")
        }
        let widget = try String(contentsOf: root.appendingPathComponent("ElsepinActivity/ElsepinHomeWidgets.swift"), encoding: .utf8)
        XCTAssertFalse(widget.contains("Button(intent:"), "Location widgets only open preview URLs")
    }
}

final class WidgetStyleTests: XCTestCase {
    func testEveryThemeMatchesItsPaletteAndAnOverrideIsLocal() throws {
        var library = WidgetLibrary(items: [])
        library.themeName = HomeWidgetTheme.lagoon.rawValue
        XCTAssertEqual(library.resolvedTheme(override: nil), .lagoon)
        XCTAssertEqual(library.resolvedTheme(override: .dusk), .dusk)
        XCTAssertEqual(library.resolvedTheme(override: .matchApp), .matchApp)
        XCTAssertEqual(library.theme, .lagoon)
        XCTAssertEqual(HomeWidgetTheme.allCases.filter(\.exclusive), [.lagoon,.dusk,.apricot])
        for style in ElsepinVisualStyle.allCases {
            let color = try XCTUnwrap(HomeWidgetTheme(rawValue: style.rawValue))
            for dark in [true, false] {
                let ink = color.colors(app: .porcelain, dark: dark)
                XCTAssertEqual(ink, HomeWidgetTheme.matchApp.colors(app: style, dark: dark))
                let useDark: Bool
                switch style {
                case .afterhours, .ion, .ember, .titanium: useDark = true
                case .porcelain, .sand, .bloom, .blueprint: useDark = false
                case .glacier: useDark = dark
                }
                XCTAssertEqual(ink.onAccent, style.hex(.onAccent, dark: useDark))
                XCTAssertEqual(ink.canvas, style.hex(.canvas, dark: useDark))
                XCTAssertEqual(ink.text, style.hex(.text, dark: useDark))
                XCTAssertEqual(ink.accent, style.hex(.accent, dark: useDark))
            }
        }
    }

    func testExistingWidgetKeepsOrderAndIndependentGridUsesFourLinks() throws {
        let items = (0..<4).map { WidgetLibraryItem(id: UUID(), title: "Item \($0)", kind: $0 == 1 ? "trip" : "place") }
        let decoder = JSONDecoder()
        var library = try decoder.decode(WidgetLibrary.self, from: JSONEncoder().encode(WidgetLibrary(items: items)))
        XCTAssertEqual(library.visibleItems(large: false), Array(items.prefix(2)))
        XCTAssertEqual(library.visibleItems(large: true), items)
        XCTAssertEqual(library.visibleItems(layout: .grid, large: false), items)
        XCTAssertEqual(library.theme, .matchApp)
        library.themeName = "unrecognized"
        library.layoutName = "unknown"
        XCTAssertEqual(library.layout, .rows)
        XCTAssertEqual(library.theme, .matchApp)
        library.layoutName = "grid"
        library.themeName = "apricot"
        let reopened = try decoder.decode(WidgetLibrary.self, from: JSONEncoder().encode(library))
        XCTAssertEqual(reopened.visibleItems(large: false), items)
        XCTAssertEqual(reopened.theme, .apricot)
        let route = try XCTUnwrap(WidgetPinDestination(items[1]))
        XCTAssertEqual(ElsepinShortcut(url: route.url), ElsepinShortcut(kind: .tripStart, id: items[1].id))
        let review = try XCTUnwrap(route.item.url)
        XCTAssertEqual(ElsepinShortcut(url: review), ElsepinShortcut(kind: .trip, id: items[1].id))
    }
}
