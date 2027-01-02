import XCTest
@testable import SessionPresentation

final class AppResetTests: XCTestCase {
    private func storage() throws -> UserDefaults {
        let name = "Shift-reset-tests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
    @MainActor func testSettingsOnlyPreservesLibrarySetupHelpersAndDailyUpdateGate() async throws {
        let defaults = try storage()
        let kept = Array(AppResetRules.setupKeys) + ["locus.favorites", "locus.recents", "locus.namedAreas", "locus.checkpointAvailable", StableReleaseChecker.defaultsKey, ElsepinAppearanceSelection.iconKey, "unrelated.app.setting"]
        for key in kept { defaults.set("keep", forKey: key) }
        for key in AppResetRules.settingKeys { defaults.set("changed", forKey: key) }
        let mapLayerKeys = ["locus.showSavedPinsOnMap", "locus.showNamedAreasOnMap", "locus.mapPinVisibilityMiles", "locus.mapStyle"]
        for key in mapLayerKeys { defaults.set(false, forKey: key) }
        AppResetRules.clearPreferences(in: defaults, scope: .settings)
        for key in mapLayerKeys { XCTAssertNil(defaults.object(forKey: key), key) }
        for key in kept { XCTAssertEqual(defaults.string(forKey: key), "keep", key) }
        for key in AppResetRules.settingKeys { XCTAssertNil(defaults.object(forKey: key), key) }
    }
    func testResetClearsWidgetChoicesButOnlyWipesRemoveLayoutsAndPinIdentities() throws {
        for scope in AppResetScope.allCases {
            let defaults = try storage()
            defaults.set(HomeWidgetTheme.lagoon.rawValue, forKey: HomeWidgetTheme.key)
            defaults.set(HomeWidgetLayout.grid.rawValue, forKey: HomeWidgetLayout.key)
            defaults.set(["pin"], forKey: "locus.widget.selected")
            defaults.set("pin", forKey: "locus.widget.primary")
            defaults.set(["place": "pin"], forKey: "locus.widget.placeIDs")
            defaults.set(Data("[]".utf8), forKey: SavedWidget.storageKey)
            AppResetRules.clearPreferences(in: defaults, scope: scope)
            for key in [HomeWidgetTheme.key, HomeWidgetLayout.key, "locus.widget.selected", "locus.widget.primary"] {
                XCTAssertNil(defaults.object(forKey: key), key)
            }
            XCTAssertEqual(defaults.data(forKey: SavedWidget.storageKey), scope.wipesData ? nil : Data("[]".utf8))
            XCTAssertEqual(defaults.dictionary(forKey: "locus.widget.placeIDs") as? [String: String],
                           scope.wipesData ? nil : ["place": "pin"])
        }
    }
    func testDataWipesPreserveSetupAndIconUntilTheirSeparateFinalStages() throws {
        for scope in [AppResetScope.keepSetup, .full] {
            let defaults = try storage()
            let kept = Array(AppResetRules.setupKeys) + [ElsepinAppearanceSelection.iconKey, "NSAppSleepDisabled", "other.preference"]
            let erased = ["locus.favorites", "locus.recents", "locus.namedAreas", "locus.unfinishedSession", "shift.updates.stable.v1", "shift.futureSetting"]
            for key in kept + erased { defaults.set("value", forKey: key) }
            AppResetRules.clearPreferences(in: defaults, scope: scope)
            for key in kept { XCTAssertEqual(defaults.string(forKey: key), "value", key) }
            for key in erased { XCTAssertNil(defaults.object(forKey: key), key) }
        }
    }
    func testSmoothMovementChoiceMadeAfterResetSurvivesRelaunch() throws {
        for scope in AppResetScope.allCases {
            let defaults = try storage()
            _ = MovementDefaults.loadSmoothMovement(from: defaults)
            defaults.set(true, forKey: MovementDefaults.smoothKey)

            AppResetRules.clearPreferences(in: defaults, scope: scope)
            XCTAssertFalse(defaults.bool(forKey: MovementDefaults.smoothKey), scope.rawValue)
            defaults.set(true, forKey: MovementDefaults.smoothKey)

            XCTAssertTrue(MovementDefaults.loadSmoothMovement(from: defaults), scope.rawValue)
        }
    }
    func testRouteControlsStaySeparateFromMapAppearanceAndReset() throws {
        let personal = try storage(), demo = try storage()
        personal.set(true, forKey: "locus.glassPanel")
        XCTAssertEqual(StopPauseFinish.stored(in: personal), .solid)
        personal.set("unknown", forKey: StopPauseFinish.key)
        XCTAssertEqual(StopPauseFinish.stored(in: personal), .solid)
        for scope in AppResetScope.allCases {
            personal.set("glass", forKey: StopPauseFinish.key)
            let choice = StopPauseFinish.stored(in: personal)
            XCTAssertEqual(choice, .glass)
            XCTAssertEqual(choice.resolved(supportsGlass: false, reduceTransparency: false, increasedContrast: false), .solid)
            XCTAssertEqual(choice.resolved(supportsGlass: true, reduceTransparency: true, increasedContrast: false), .solid)
            XCTAssertEqual(choice.resolved(supportsGlass: true, reduceTransparency: false, increasedContrast: true), .solid)
            XCTAssertEqual(StopPauseFinish.stored(in: personal), .glass)
            XCTAssertEqual(StopPauseFinish.stored(in: demo), .solid)
            AppResetRules.clearPreferences(in: personal, scope: scope)
            XCTAssertEqual(StopPauseFinish.stored(in: personal), .solid)
        }
    }

    func testInterfaceScaleLoadsFromItsWorkspaceAndResetsToUltraCompact() throws {
        let personal = try storage()
        let demo = try storage()
        personal.set(Data(#"{"material":"solid","textSize":"large"}"#.utf8), forKey: AppearanceOverrides.defaultsKey)
        XCTAssertEqual(InterfaceScale.stored(in: personal), .ultraCompact)

        XCTAssertEqual(InterfaceScale.allCases, [.ultraCompact, .extraCompact, .smallest, .small, .standard, .large, .largest])
        XCTAssertEqual(InterfaceScale.allCases.map(\.rawValue), Array(-2...4))
        for scale in InterfaceScale.allCases {
            personal.set(scale.rawValue, forKey: InterfaceScale.defaultsKey)
            XCTAssertEqual(InterfaceScale.stored(in: personal), scale)
        }
        XCTAssertEqual(InterfaceScale.stored(in: demo), .ultraCompact)

        AppResetRules.clearPreferences(in: personal, scope: .settings)
        XCTAssertNil(personal.object(forKey: InterfaceScale.defaultsKey))
        XCTAssertEqual(InterfaceScale.stored(in: personal), .ultraCompact)
        personal.set(100, forKey: InterfaceScale.defaultsKey)
        XCTAssertEqual(InterfaceScale.stored(in: personal), .ultraCompact)
    }
    func testSettingsScopeDoesNotDeleteAnyDataOrPairing() {
        XCTAssertEqual(AppResetScope.settings.stages, [.settings, .icon])
        XCTAssertFalse(AppResetScope.keepSetup.stages.contains(.pairingAndSetup))
        XCTAssertEqual(AppResetScope.full.stages.last, .pairingAndSetup)
    }

    func testTurnJumpLeadIsBoundedPerWorkspaceAndResets() throws {
        let personal = try storage(), demo = try storage()
        XCTAssertEqual(TurnJumpLead.stored(in: personal), 4)
        personal.set(10, forKey: TurnJumpLead.defaultsKey)
        XCTAssertEqual(TurnJumpLead.stored(in: personal), 8)
        demo.set(1, forKey: TurnJumpLead.defaultsKey)
        XCTAssertEqual(TurnJumpLead.stored(in: demo), 2)
        AppResetRules.clearPreferences(in: personal, scope: .settings)
        XCTAssertEqual(TurnJumpLead.stored(in: personal), 4)
        XCTAssertEqual(TurnJumpLead.stored(in: demo), 2)
    }
    func testEveryBusyConditionIndependentlyBlocksReset() {
        XCTAssertTrue(AppResetRules.canReset(hasSession: false, pendingClear: false, busy: false, setupWorkerRunning: false, iconChanging: false))
        for n in 0..<5 {
            XCTAssertFalse(AppResetRules.canReset(hasSession: n == 0, pendingClear: n == 4,
                busy: n == 1, setupWorkerRunning: n == 2, iconChanging: n == 3))
        }
    }
    @MainActor func testEveryFailureStopsLaterStagesAndReportsWhatAlreadyCompleted() async {
        enum Failure: Error { case disk }
        for stage in AppResetScope.full.stages {
            var attempted: [AppResetStage] = []
            let result = await AppResetRules.execute(.full) {
                attempted.append($0)
                if $0 == stage { throw Failure.disk }
            }
            XCTAssertFalse(result.succeeded)
            XCTAssertEqual(result.failed, stage)
            XCTAssertEqual(result.completed, Array(attempted.dropLast()))
            XCTAssertEqual(attempted, Array(AppResetScope.full.stages.prefix(attempted.count)))
            XCTAssertTrue(result.message.contains("may be partly cleared"))
            if stage != .pairingAndSetup { XCTAssertFalse(attempted.contains(.pairingAndSetup)) }
        }
    }
    @MainActor func testSuccessfulResetRunsEachStageOnce() async {
        var stages: [AppResetStage] = []
        let result = await AppResetRules.execute(.full) { stages.append($0) }
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(stages, AppResetScope.full.stages)
        XCTAssertEqual(result.completed, stages)
    }
    func testNativeWorkerGateRejectsASecondWorkerUntilFirstEnds() {
        let gate = AppResetWorkGate()
        XCTAssertFalse(gate.isBusy)
        XCTAssertTrue(gate.begin()); XCTAssertTrue(gate.isBusy)
        XCTAssertFalse(gate.begin()); XCTAssertTrue(gate.isBusy)
        gate.end(); XCTAssertFalse(gate.isBusy)
        XCTAssertTrue(gate.begin()); gate.end()
    }
    func testResetSearchIsDiscoverable() {
        for query in ["reset", "wipe", "restore defaults", "erase data"] {
            XCTAssertEqual(SettingsDestination.results(for: query), [.privacy])
        }
    }
}
