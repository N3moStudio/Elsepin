import XCTest
@testable import SessionPresentation

final class MapInterfacePreferencesTests: XCTestCase {
    func testBuiltInCopyNamedCRUDAndSelectionSurviveDisableAndEnable() throws {
        var layout = MapInterfacePreferences()
        XCTAssertEqual(layout.selection, .minimal)
        layout.set(.follow, visible: false)
        XCTAssertTrue(layout.presets.isEmpty)
        layout.set(.follow, visible: true)
        let first = layout.selection
        XCTAssertNotEqual(first.id, MapLayoutPreset.minimal.id)
        XCTAssertEqual(first.controls, ["follow"])

        layout.renameSelection(" \n ")
        XCTAssertEqual(layout.selection, first)
        layout.renameSelection(" Evening run ")
        XCTAssertEqual(layout.selection.id, first.id)
        XCTAssertEqual(layout.selection.name, "Evening run")
        layout.addPreset(named: " ")
        XCTAssertEqual(layout.presets.count, 1)
        layout.addPreset(named: " Bike route ")
        let second = layout.selection.id
        XCTAssertNotEqual(second, first.id)
        XCTAssertEqual(layout.selection.name, "Bike route")
        layout.set(.follow, visible: false)
        layout.set(.overview, visible: true)
        XCTAssertEqual(layout.selection.controls, ["overview"])

        layout.selectedID = first.id
        XCTAssertEqual(layout.selection.controls, ["follow"])
        layout.isMinimized = false
        XCTAssertTrue(layout.shows(.overview))
        layout.isMinimized = true
        XCTAssertFalse(layout.shows(.overview))
        XCTAssertEqual(layout.selection.id, first.id)

        layout.selectedID = second
        layout.deleteSelection()
        XCTAssertEqual(layout.selection, .minimal)
        XCTAssertEqual(layout.presets.map(\.id), [first.id])
        XCTAssertTrue(layout.isMinimized)
        XCTAssertFalse(layout.shows(.follow))
    }

    func testEveryGroupCombinationAndIndividualControls() {
        let groups = MapControlGroup.allCases
        XCTAssertEqual(groups.flatMap(\.controls).count, OptionalMapControl.allCases.count)
        XCTAssertEqual(Set(groups.flatMap(\.controls)), Set(OptionalMapControl.allCases))
        for mask in 0..<(1 << groups.count) {
            let visibleGroups = Set(groups.enumerated().compactMap { index, group in
                mask & (1 << index) == 0 ? nil : group
            })
            let visibleControls = visibleGroups.flatMap(\.controls)
            var layout = MapInterfacePreferences()
            layout.isMinimized = true
            layout.addPreset(named: "Combination")
            for control in visibleControls { layout.set(control, visible: true) }
            for control in OptionalMapControl.allCases {
                XCTAssertEqual(layout.shows(control), visibleGroups.contains(control.group), "\(mask), \(control)")
            }
            layout.isMinimized = false
            XCTAssertTrue(OptionalMapControl.allCases.allSatisfy { layout.shows($0) })
        }
        var individual = MapInterfacePreferences()
        individual.isMinimized = true
        individual.set(.follow, visible: true)
        individual.set(.jumpHint, visible: true)
        XCTAssertTrue(individual.shows(.follow) && individual.shows(.jumpHint))
        XCTAssertFalse(individual.shows(.overview) || individual.shows(.jump))
    }

    func testPreparedRoutePermitsAnOverviewOnlyPresetWithFollowHidden() {
        var layout = MapInterfacePreferences()
        layout.isMinimized = true
        layout.set(.overview, visible: true)
        let enabled = OptionalMapControl.allCases.filter { control in
            layout.shows(control) && MapInterfaceContext.prepared.permits(control, vpnShortcut: true)
        }
        XCTAssertEqual(enabled, [.overview])
        XCTAssertFalse(MapInterfaceContext.idle.permits(.overview, vpnShortcut: true))
    }

    func testMapContextUsesTheSamePhaseAndVPNRulesForEachPresetControl() {
        let cases: [(MapInterfaceContext, Set<OptionalMapControl>)] = [
            (.idle, [.edit, .directions, .overview, .jump, .jumpHint, .details, .progress]),
            (.prepared, [.directions, .draw, .jump, .jumpHint, .details, .progress]),
            (.running, [.draw, .search]),
            (.paused, [.draw, .search]),
            (.recentJump, [.draw, .search])
        ]
        for (context, excluded) in cases {
            for control in OptionalMapControl.allCases {
                XCTAssertEqual(context.permits(control, vpnShortcut: true), !excluded.contains(control),
                               "\(context): \(control)")
                XCTAssertEqual(context.permits(control, vpnShortcut: false),
                               control != .vpn && !excluded.contains(control), "\(context): \(control)")
            }
        }
    }

    func testDecodingRepairsMissingCorruptAndUnknownSelections() throws {
        let defaults = try JSONDecoder().decode(MapInterfacePreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(defaults, MapInterfacePreferences())
        for selection in ["null", "42", #""missing""#] {
            let json = """
            {"isMinimized":true,"selectedID":\(selection),"presets":[
              {"id":"minimal","name":"Invalid built-in","controls":["follow"]},
              {"id":"","name":"Missing ID","controls":[]},
              {"id":"empty","name":" ","controls":[]},
              {"id":"custom","name":"Kept","controls":["follow","futureControl"]},
              {"id":"custom","name":"Duplicate","controls":["directions"]}
            ]}
            """
            var layout = try JSONDecoder().decode(MapInterfacePreferences.self, from: Data(json.utf8))
            XCTAssertTrue(layout.isMinimized)
            XCTAssertEqual(layout.selectedID, MapLayoutPreset.minimal.id)
            XCTAssertEqual(layout.selection, .minimal)
            XCTAssertEqual(layout.presets.map(\.name), ["Kept"])
            layout.selectedID = "custom"
            XCTAssertEqual(layout.selection.controls, ["follow", "futureControl"])
            layout.set(.follow, visible: false)
            XCTAssertEqual(layout.selection.controls, ["futureControl"])
            let encoded = try JSONEncoder().encode(layout)
            XCTAssertEqual(try JSONDecoder().decode(MapInterfacePreferences.self, from: encoded), layout)
        }

        var layout = MapInterfacePreferences()
        layout.selectedID = "missing"
        layout.set(.overview, visible: true)
        XCTAssertEqual(layout.selection.controls, ["overview"])
        XCTAssertNil(OptionalMapControl(rawValue: "scale"))
        XCTAssertEqual(layout.presets.count, 1)
    }

    func testPresetBackupRoundTripAndSelectiveLegacyImport() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/Shift-Settings-Test.json")
        let legacy = try BackupImportReader.file(file).backup
        var current = try XCTUnwrap(legacy.preferences)
        _ = try XCTUnwrap(current.display)
        var personal = MapInterfacePreferences()
        personal.set(.details, visible: true)
        current.display?.mapInterface = personal
        current.usualSpeeds["walk"] = 2
        let context = BackupImportContext(preferences: current, places: [], trips: [], areas: [])
        let legacyReview = BackupImportReview(backup: legacy, current: context)
        XCTAssertFalse(legacyReview.changes.contains { $0.key == .mapInterface })
        let mergedLegacy = try XCTUnwrap(
            legacyReview.plan(BackupImportSelection(settings: [.mapInterface, .walkSpeed])).preferences
        )
        XCTAssertEqual(mergedLegacy.display?.mapInterface, personal)

        var incomingLayout = MapInterfacePreferences()
        incomingLayout.isMinimized = true
        incomingLayout.addPreset(named: "Bike route")
        incomingLayout.set(.progress, visible: true)
        var incoming = legacy
        incoming.preferences?.display?.mapInterface = incomingLayout
        var portable = try LibraryBackup.decode(incoming.encoded())
        XCTAssertEqual(portable.preferences?.display?.mapInterface, incomingLayout)
        let review = BackupImportReview(backup: portable, current: context)
        XCTAssertTrue(review.changedSettings.contains(.mapInterface))
        XCTAssertFalse(review.defaultSelection.settings.contains(.mapInterface))
        let onlyPreset = try XCTUnwrap(review.plan(BackupImportSelection(settings: [.mapInterface])).preferences)
        var expected = current
        expected.display?.mapInterface = incomingLayout
        XCTAssertEqual(onlyPreset, expected)
        let onlySpeed = try XCTUnwrap(review.plan(BackupImportSelection(settings: [.walkSpeed])).preferences)
        XCTAssertEqual(onlySpeed.display?.mapInterface, personal)

        portable.preferences?.display?.mapInterface = MapInterfacePreferences()
        let resetReview = BackupImportReview(backup: portable, current: context)
        let reset = try XCTUnwrap(resetReview.plan(BackupImportSelection(settings: [.mapInterface])).preferences)
        XCTAssertEqual(reset.display?.mapInterface, MapInterfacePreferences())
    }

    func testWorkspaceSettingsResetOnlyClearsTheSelectedWorkspacePreset() throws {
        let personal = try workspace()
        let demo = try workspace()
        let key = MapInterfacePreferences.defaultsKey
        XCTAssertTrue(AppResetRules.settingKeys.contains(key))
        var layout = MapInterfacePreferences()
        layout.isMinimized = true
        layout.set(.search, visible: true)
        let data = try JSONEncoder().encode(layout)
        personal.set(data, forKey: key)
        XCTAssertNil(demo.data(forKey: key))
        demo.set(data, forKey: key)
        AppResetRules.clearPreferences(in: personal, scope: .settings)
        XCTAssertNil(personal.data(forKey: key))
        XCTAssertEqual(demo.data(forKey: key), data)
    }

    func testSimpleAndAdvancedAreSeparateFromSurfaceMaterialAndDefaultToAdvanced() throws {
        let defaults = try JSONDecoder().decode(MapInterfacePreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(defaults.mode, .advanced)
        XCTAssertFalse(defaults.isSimple)
        for raw in ["missing", "guided", "SIMPLE"] {
            let json = #"{"mode":"\#(raw)"}"#
            let decoded = try JSONDecoder().decode(MapInterfacePreferences.self, from: Data(json.utf8))
            XCTAssertEqual(decoded.mode, .advanced, raw)
        }
        let simple = try JSONDecoder().decode(MapInterfacePreferences.self,
            from: Data(#"{"mode":"simple"}"#.utf8))
        XCTAssertTrue(simple.isSimple)
        XCTAssertEqual(try JSONDecoder().decode(MapInterfacePreferences.self,
            from: JSONEncoder().encode(simple)), simple)
    }

    func testCoordinatesAreOptInAndIndependentOfMode() throws {
        var settings = try JSONDecoder().decode(MapInterfacePreferences.self, from: Data("{}".utf8))
        XCTAssertFalse(settings.showCoordinates)
        settings.showCoordinates = true
        settings.mode = .simple
        let data = try JSONEncoder().encode(settings)
        XCTAssertTrue(try JSONDecoder().decode(MapInterfacePreferences.self, from: data).showCoordinates)
    }

    func testSimpleAllowsOnlyEssentialControlsAndAdvancedKeepsEveryChoice() {
        let allowed: Set<OptionalMapControl> = [.search, .directions, .follow]
        for control in OptionalMapControl.allCases {
            XCTAssertEqual(MapViewMode.simple.permits(control), allowed.contains(control), "\(control)")
            XCTAssertTrue(MapViewMode.advanced.permits(control), "\(control)")
        }
    }

    func testSwitchingViewsNeverEditsTheSavedPresetOrMinimizedChoice() throws {
        var layout = MapInterfacePreferences()
        layout.isMinimized = true
        layout.addPreset(named: "Bike route")
        layout.set(.jump, visible: true)
        layout.set(.progress, visible: true)
        let preset = layout.selection
        let minimized = layout.isMinimized

        layout.mode = .simple
        XCTAssertFalse(layout.shows(.jump, context: .running, vpnShortcut: true))
        XCTAssertFalse(layout.shows(.progress, context: .running, vpnShortcut: true))
        XCTAssertTrue(layout.shows(.directions, context: .running, vpnShortcut: true))
        XCTAssertFalse(layout.shows(.draw, context: .running, vpnShortcut: true))
        XCTAssertEqual(layout.selection, preset)
        XCTAssertEqual(layout.isMinimized, minimized)

        layout.mode = .advanced
        XCTAssertTrue(layout.shows(.jump, context: .running, vpnShortcut: true))
        XCTAssertTrue(layout.shows(.progress, context: .running, vpnShortcut: true))
        XCTAssertEqual(layout.selection, preset)
        XCTAssertEqual(layout.isMinimized, minimized)
    }

    func testSimpleKeepsContextAndVPNRulesForAllowedControls() {
        var layout = MapInterfacePreferences()
        layout.mode = .simple
        XCTAssertFalse(layout.shows(.edit, context: .idle, vpnShortcut: true))
        XCTAssertFalse(layout.shows(.edit, context: .running, vpnShortcut: true))
        XCTAssertFalse(layout.shows(.vpn, context: .idle, vpnShortcut: true))
        XCTAssertFalse(layout.shows(.search, context: .running, vpnShortcut: false))
        // A restored, encoded value keeps the explicit view choice.
        let restored = try? JSONDecoder().decode(MapInterfacePreferences.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(restored?.mode, .simple)
    }

    func testUnknownModeInAStoredPreferenceKeepsEveryPreset() throws {
        var layout = MapInterfacePreferences()
        layout.addPreset(named: "Evening run")
        layout.set(.follow, visible: true)
        let data = try JSONEncoder().encode(layout)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["mode"] = "future-view"
        let decoded = try JSONDecoder().decode(MapInterfacePreferences.self,
            from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.mode, .advanced)
        XCTAssertEqual(decoded.presets, layout.presets)
        XCTAssertEqual(decoded.selectedID, layout.selectedID)
    }

    private func workspace() throws -> UserDefaults {
        let name = "Elsepin-map-interface-tests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
}
