import XCTest
@testable import SessionPresentation

final class LibraryBackupTests: XCTestCase {
    private func fixture() -> LibraryBackup {
        LibraryBackup(places: [BackupPlace(name: "Example", latitude: 40, longitude: -75, folder: "Trips")], trips: [fixtureTrip()],
            preferences: BackupPreferences(usualSpeeds: ["eBike": 20], glassPanel: true, appearance: "dark", smoothMovement: false,
                preferWalkingPaths: true, shortcuts: [.joystick, .speed, .pause]))
    }

    private func withExportFolder(_ check: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(folder)
    }

    func testLocalReplacementReopensOnlyTheChangedBackupForEveryScope() throws {
        try withExportFolder { folder in
            for scope in BackupExportScope.allCases {
                let first = fixture().selecting(scope.categories)
                let url = folder.appendingPathComponent(scope.filename)
                let initial = try PreparedBackupExport(first, scope: scope, workspace: AppDataWorkspace.shared.context, folder: folder)
                XCTAssertEqual(initial.suggestedName, scope.filename)
                XCTAssertFalse(initial.canReplace)
                XCTAssertThrowsError(try initial.replace())
                XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
                try initial.data.write(to: url)
                var changed = first
                if changed.preferences != nil { changed.preferences?.usualSpeeds["walk"] = 6 }
                if !changed.places.isEmpty { changed.places[0].name = "Changed" }
                let second = try PreparedBackupExport(changed, scope: scope, workspace: AppDataWorkspace.shared.context, folder: folder)
                XCTAssertTrue(second.canReplace)
                XCTAssertNotEqual(second.data, initial.data)
                XCTAssertNotEqual(second.suggestedName, scope.filename)
                // Merely offering the replacement cannot touch the existing file.
                XCTAssertEqual(try Data(contentsOf: url), initial.data)
                try second.replace()
                XCTAssertEqual(try Data(contentsOf: url), second.data)
                let reopened = try BackupImportReader.file(url).backup
                XCTAssertEqual(reopened.preferences, changed.preferences)
                XCTAssertEqual(reopened.places, changed.places)
                XCTAssertEqual(reopened.included, scope.categories)
                XCTAssertThrowsError(try second.replace(), "The old confirmation is stale")
            }
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(),
                           BackupExportScope.allCases.map(\.filename).sorted())
        }
    }

    func testReplacementRejectsDeletedEditedAndSubstitutedFiles() throws {
        try withExportFolder { folder in
            let url = folder.appendingPathComponent("Elsepin-Library.json")
            let backup = fixture()
            let first = try backup.encoded()
            try first.write(to: url)
            let export = try PreparedBackupExport(fixture(), scope: .everything, workspace: AppDataWorkspace.shared.context, folder: folder)
            XCTAssertTrue(export.canReplace)
            var edit = first
            edit[0] = 0
            try edit.write(to: url, options: .atomic)
            XCTAssertThrowsError(try export.replace())
            XCTAssertEqual(try Data(contentsOf: url), edit)
            try FileManager.default.removeItem(at: url)
            XCTAssertThrowsError(try export.replace())
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            let other = folder.appendingPathComponent("unrelated.json")
            try first.write(to: other)
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: other)
            XCTAssertThrowsError(try export.replace())
            XCTAssertEqual(try Data(contentsOf: other), first)
            XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: url.path), other.path)
        }
    }

    func testDamagedAndDifferentBackupsGetFreshNamesOnly() throws {
        try withExportFolder { folder in
            let file = folder.appendingPathComponent("Elsepin-Settings.json")
            let second = folder.appendingPathComponent("Elsepin-Settings 2.json")
            let data = Data("not a backup".utf8)
            try data.write(to: second)
            for bytes in [data, try fixture().encoded()] {
                try bytes.write(to: file)
                let export = try PreparedBackupExport(fixture().selecting([.settings]), scope: .settings,
                                                      workspace: AppDataWorkspace.shared.context, folder: folder)
                XCTAssertEqual(export.suggestedName, "Elsepin-Settings 3.json")
                XCTAssertFalse(export.canReplace)
                XCTAssertThrowsError(try export.replace())
                XCTAssertEqual(try Data(contentsOf: file), bytes)
                XCTAssertEqual(try Data(contentsOf: second), data)
            }
            XCTAssertThrowsError(try PreparedBackupExport(fixture(), scope: .settings,
                                                          workspace: AppDataWorkspace.shared.context, folder: folder))
        }
    }

    func testWorkspaceChangeInvalidatesReplacementAndDemoCannotTargetPersonalFile() throws {
        try withExportFolder { folder in
            let suite = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let workspace = AppDataWorkspace(personal: defaults, directory: folder, suitePrefix: suite)
            let url = folder.appendingPathComponent("Elsepin-Library.json")
            let bytes = try fixture().encoded()
            try bytes.write(to: url)
            let export = try PreparedBackupExport(fixture(), scope: .everything, workspace: workspace.context, folder: folder)
            XCTAssertTrue(export.canReplace)
            try workspace.activateDemo { _ in }
            defer { workspace.deactivateDemo() }
            XCTAssertThrowsError(try export.replace(in: workspace))
            let demo = try PreparedBackupExport(fixture(), scope: .everything, workspace: workspace.context, folder: folder)
            XCTAssertFalse(demo.canReplace)
            XCTAssertThrowsError(try demo.replace(in: workspace))
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testRoundTripPreservesLibraryAndPreferences() throws {
        let backup = fixture()
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertEqual(restored.trips, backup.trips)
        XCTAssertEqual(restored.preferences, backup.preferences)
    }
    func testDriveMaximumRoundTripsInSettingsTripAndLeg() throws {
        var backup = fixture()
        backup.preferences?.usualSpeeds["drive"] = 200
        backup.preferences?.speedUnit = .kilometersPerHour
        backup.trips[0].mode = .drive
        backup.trips[0].speedMPH = 200
        let track = try XCTUnwrap(RouteTrack(backup.trips[0].points))
        backup.trips[0].travelSections = [.init(id: RouteLegChoice.destinationID, startMetres: 0,
            endMetres: track.length, mode: .drive, speedMPH: 200)]
        let restored = try LibraryBackup.decode(JSONEncoder().encode(backup))
        XCTAssertEqual(restored.preferences?.usualSpeeds["drive"], 90)
        XCTAssertEqual(restored.trips[0].speedMPH, 90)
        XCTAssertEqual(restored.trips[0].travelSections?[0].speedMPH, 90)
        XCTAssertTrue(restored.isValid)

        var invalid = backup
        invalid.preferences?.usualSpeeds["drive"] = 200.01
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(invalid)))
        invalid = backup
        invalid.trips[0].speedMPH = 200.01
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(invalid)))
        invalid = backup
        invalid.trips[0].travelSections?[0].speedMPH = 200.01
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(invalid)))
    }
    func testFavoriteTripRoundTripsPathFamiliesIndependentlyOfMovement() throws {
        var backup = fixture()
        let track = try XCTUnwrap(RouteTrack(backup.trips[0].points))
        let middle = track.length / 2
        backup.trips[0].favorite = true
        backup.trips[0].source = .mixedModes
        backup.trips[0].pathSpans = [
            .init(startMetres: 0, endMetres: middle, source: .walkingForCycling(fallback: true)),
            .init(startMetres: middle, endMetres: track.length, source: .apple(.driving))
        ]
        let trip = try XCTUnwrap(LibraryBackup.decode(backup.encoded()).trips.first)
        let spans = try XCTUnwrap(trip.pathSpans)
        XCTAssertTrue(trip.isFavorite)
        XCTAssertEqual(trip.mode, .eBike)
        XCTAssertEqual(trip.stops, backup.trips[0].stops)
        XCTAssertEqual(trip.points, backup.trips[0].points)
        XCTAssertEqual(RoutePathSpan.familyTitle(in: spans, for: 0...middle, fallback: trip.source), "Walk/Run path")
        XCTAssertEqual(RoutePathSpan.familyTitle(in: spans, for: middle...track.length, fallback: trip.source), "Drive path")
        XCTAssertEqual(RoutePathSpan.familyTitle(in: spans, for: 0...track.length, fallback: trip.source), "Mixed path")
        backup.trips[0].pathSpans = nil
        let legacy = try LibraryBackup.decode(backup.encoded()).trips[0]
        XCTAssertNil(legacy.pathSpans)
        XCTAssertEqual(legacy.source.familyTitle, "Mixed path")
    }
    func testLegacySettingsShortcutImportsWithoutRestoringRetiredButton() throws {
        var backup = fixture()
        backup.preferences?.shortcuts = [.saved, .settings, .joystick]
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.preferences?.shortcuts, [.joystick])
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertEqual(restored.trips, backup.trips)
        XCTAssertEqual(try LibraryBackup.decode(restored.encoded()).preferences, restored.preferences)
        backup.preferences?.shortcuts = [.settings, .settings]
        XCTAssertFalse(backup.isValid)
    }
    func testRetiredAppearanceBackupKeepsLibraryAndMapsAbyssToBloom() throws {
        var backup = fixture()
        backup.preferences?.visualStyle = .bloom
        backup.preferences?.font = .serif
        backup.preferences?.textSize = .large
        let legacy = String(decoding: try backup.encoded(), as: UTF8.self)
            .replacingOccurrences(of: "\"bloom\"", with: "\"abyss\"")
        let restored = try LibraryBackup.decode(Data(legacy.utf8))
        XCTAssertEqual(restored.preferences?.visualStyle, .bloom)
        XCTAssertEqual(restored.preferences?.font, .serif) // Decodes for old-file compatibility only.
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertEqual(restored.trips, backup.trips)
        XCTAssertEqual(restored.areas, backup.areas)
        XCTAssertEqual(try LibraryBackup.decode(restored.encoded()).preferences, restored.preferences)
    }
    func testUnitPreferenceRoundTripsWithoutReinterpretingLegacySpeeds() throws {
        var backup = fixture()
        XCTAssertNil(try LibraryBackup.decode(backup.encoded()).preferences?.speedUnit)
        backup.preferences?.speedUnit = .kilometersPerHour
        backup.trips[0].stops = [RouteStop(name: "Quick stop", metres: 100, waitSeconds: 15)]
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.preferences?.speedUnit, .kilometersPerHour)
        XCTAssertEqual(restored.preferences?.usualSpeeds, backup.preferences?.usualSpeeds)
        XCTAssertEqual(restored.trips, backup.trips)
    }
    func testLegacyThemeSurfaceBackupRestoresFrostedWhenSelected() throws {
        var backup = fixture()
        backup.preferences?.material = .solid
        let legacy = String(decoding: try backup.encoded(), as: UTF8.self)
            .replacingOccurrences(of: "\"solid\"", with: "\"theme\"")
        let restored = try LibraryBackup.decode(Data(legacy.utf8))
        XCTAssertEqual(restored.preferences?.material, .solid)
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertEqual(restored.trips, backup.trips)
        var current = try XCTUnwrap(backup.preferences)
        current.material = .glass
        try BackupSettingKey.material.applying(from: XCTUnwrap(restored.preferences), to: &current)
        XCTAssertEqual(current.material, .solid)
        XCTAssertEqual(try LibraryBackup.decode(restored.encoded()).preferences?.material, .solid)
    }
    func testShiftExportsKeepOlderLibraryFilesReadable() throws {
        var backup = fixture()
        XCTAssertEqual(backup.format, "Shift library")
        backup.format = "Locus library"
        XCTAssertEqual(try LibraryBackup.decode(JSONEncoder().encode(backup)).places, backup.places)
    }
    func testFullDayStopsSurviveBackupAndRejectOutOfRangeImports() throws {
        var backup = fixture()
        backup.trips[0].stops = [RouteStop(name: "Long stop", metres: 100, waitSeconds: 86_400)]
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.trips[0].stops, backup.trips[0].stops)
        backup.trips[0].stops[0].waitSeconds = 86_401
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(backup)))
    }
    func testRepeatedImportPreservesLocalChangesWithoutDuplicates() throws {
        var local = fixtureTrip()
        var incoming = local
        local.name = "My local edit"
        incoming.name = "Old backup"
        XCTAssertEqual(try LibraryMerge.trips(local: [local], incoming: [incoming, incoming]), [local])
        let place = fixture().places[0]
        XCTAssertEqual(try LibraryMerge.places(local: [place], incoming: [place]), [place])
    }
    func testRejectsInvalidCoordinatesVersionAndSpeed() throws {
        var backup = fixture()
        backup.places[0].latitude = 95
        XCTAssertThrowsError(try backup.encoded())
        backup = fixture(); backup.version = 99
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(backup)))
        backup = fixture(); backup.preferences?.usualSpeeds = ["eBike": 200]
        XCTAssertFalse(backup.isValid)
        backup = fixture(); backup.preferences?.usualSpeeds = ["not-a-mode": 5]
        XCTAssertFalse(backup.isValid)
    }
    func testRejectsDuplicateIDsAndCorruptInput() throws {
        var backup = fixture()
        backup.trips.append(backup.trips[0])
        XCTAssertFalse(backup.isValid)
        XCTAssertThrowsError(try LibraryBackup.decode(Data("not json".utf8)))
    }
    func testRejectsMergeOverCapacityBeforeWriting() {
        let trips = (0..<50).map { _ in fixtureTrip() }
        XCTAssertThrowsError(try LibraryMerge.trips(local: trips, incoming: [fixtureTrip()]))
    }
    func testBackupHasOnlyExplicitTopLevelFields() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture().encoded()) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(["format", "version", "createdAt", "places", "trips", "preferences"]))
        let preferences = try XCTUnwrap(object["preferences"] as? [String: Any])
        XCTAssertEqual(Set(preferences.keys), Set(["usualSpeeds", "glassPanel", "appearance", "smoothMovement", "preferWalkingPaths", "shortcuts"]))
    }

    func testSettingsOnlyContainsNoLocationData() throws {
        var backup = fixture()
        backup.areas = [NamedArea(name: "Campus", points: [RoutePoint(latitude: 0, longitude: 0), RoutePoint(latitude: 0, longitude: 1), RoutePoint(latitude: 1, longitude: 0)])]
        let selected = backup.selecting([.settings])
        let restored = try LibraryBackup.decode(selected.encoded())
        XCTAssertEqual(restored.included, [.settings])
        XCTAssertTrue(restored.places.isEmpty)
        XCTAssertTrue(restored.trips.isEmpty)
        XCTAssertNil(restored.areas)
        let text = String(decoding: try selected.encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("latitude"))
        XCTAssertFalse(text.contains("Campus"))
    }

    func testPlacesOnlyKeepsAreaNamesButOmitsPreferencesAndTrips() throws {
        var backup = fixture()
        let area = NamedArea(name: "Campus", points: [RoutePoint(latitude: 0, longitude: 0), RoutePoint(latitude: 0, longitude: 1), RoutePoint(latitude: 1, longitude: 0)])
        backup.areas = [area]
        let restored = try LibraryBackup.decode(backup.selecting([.places]).encoded())
        XCTAssertEqual(restored.areas, [area])
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertTrue(restored.trips.isEmpty)
        XCTAssertNil(restored.preferences)
        XCTAssertEqual(try LibraryMerge.areas(local: [area], incoming: [area]), [area])
    }

    func testReadsVersionOneAndRejectsContradictorySelections() throws {
        var legacy = fixture()
        legacy.version = 1
        let restored = try LibraryBackup.decode(legacy.encoded())
        XCTAssertEqual(restored.included, Set(BackupCategory.allCases))
        XCTAssertNil(restored.areas)
        var contradictory = fixture()
        contradictory.categories = [.settings]
        XCTAssertThrowsError(try contradictory.encoded())
        XCTAssertThrowsError(try fixture().selecting([]).encoded())
    }

    func testLegacySaverBackupPreservesChoicesAndDropsRemovedShortcut() throws {
        var backup = fixture()
        backup.preferences?.display = displayFixture()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        var settings = try XCTUnwrap(object["preferences"] as? [String: Any])
        var display = try XCTUnwrap(settings["display"] as? [String: Any])
        settings["shortcuts"] = ["saved", "batterySaver", "settings"]
        display["strongBatterySaver"] = true
        display["skipBatterySaverPrompt"] = true
        display["batterySaverExceptions"] = ["liveActivities", "glass"]
        display["activityBatterySaver"] = true
        display["activityBatteryThreshold"] = 80
        settings["display"] = display
        object["preferences"] = settings
        let restored = try LibraryBackup.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(restored.preferences?.shortcuts, PanelShortcut.defaults)
        XCTAssertEqual(restored.preferences?.glassPanel, true)
        XCTAssertEqual(restored.preferences?.display?.liveActivities, true)
        XCTAssertEqual(restored.preferences?.display?.mapStyle, 2)
        XCTAssertEqual(restored.places, backup.places)
        XCTAssertEqual(restored.trips, backup.trips)
        let reexport = String(decoding: try restored.encoded(), as: UTF8.self)
        XCTAssertFalse(reexport.contains("batterySaver"))
        XCTAssertFalse(reexport.contains("BatterySaver"))
        XCTAssertFalse(reexport.contains("activityBatteryThreshold"))
    }

    func testDisplayExportContainsOnlyCurrentControls() throws {
        let original = displayFixture()
        let data = try JSONEncoder().encode(original)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(fields["strongBatterySaver"])
        XCTAssertNil(fields["skipBatterySaverPrompt"])
        XCTAssertNil(fields["batterySaverExceptions"])
        XCTAssertNil(fields["activityBatterySaver"])
        XCTAssertNil(fields["activityBatteryThreshold"])
        let restored = try JSONDecoder().decode(BackupDisplayPreferences.self, from: data)
        XCTAssertEqual(restored, original)
    }

    func testSaverOnlyLegacyPanelFallsBackToNormalControls() throws {
        var backup = fixture()
        backup.preferences?.shortcuts = [.batterySaver]
        backup.preferences?.glassPanel = false
        backup.preferences?.display = displayFixture()
        backup.preferences?.display?.liveActivities = false
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.preferences?.shortcuts, PanelShortcut.defaults)
        XCTAssertEqual(restored.preferences?.glassPanel, false)
        XCTAssertEqual(restored.preferences?.display?.liveActivities, false)
    }

    func testLegacyShortcutDoesNotBypassDuplicateValidation() throws {
        var backup = fixture()
        backup.preferences?.shortcuts = [.batterySaver, .saved, .saved]
        XCTAssertThrowsError(try LibraryBackup.decode(JSONEncoder().encode(backup)))
    }

    func testLegacyOverLimitNamesRoundTripInFullWithoutMutation() throws {
        let legacy = String(repeating: "🏡", count: 100)
        var backup = fixture()
        backup.places[0].name = legacy
        backup.trips[0].name = legacy
        backup.areas = [NamedArea(name: legacy, points: [RoutePoint(latitude: 0, longitude: 0),
            RoutePoint(latitude: 0, longitude: 1), RoutePoint(latitude: 1, longitude: 0)])]
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertEqual(restored.places[0].name, legacy)
        XCTAssertEqual(restored.trips[0].name, legacy)
        XCTAssertEqual(restored.areas?.first?.name, legacy)
        // The user-facing cap is lower, but an unchanged legacy value stays legal.
        XCTAssertFalse(NameLimit.pin.acceptsNewName(legacy))
        XCTAssertTrue(NameLimit.pin.acceptsSave(legacy, replacing: legacy))
        let secondPass = try LibraryBackup.decode(restored.encoded())
        XCTAssertEqual(secondPass.places[0].name, legacy)
        XCTAssertEqual(secondPass.trips[0].name, legacy)
        XCTAssertEqual(secondPass.areas?.first?.name, legacy)
    }

    private func legacyArea(_ count: Int, longitude: Double = 0) -> NamedArea {
        NamedArea(name: String(repeating: "🏡", count: count), points: [
            RoutePoint(latitude: 0, longitude: longitude), RoutePoint(latitude: 0, longitude: longitude + 1),
            RoutePoint(latitude: 1, longitude: longitude)], favorite: true)
    }

    func testMixedBackupPersistsLegacyAreasAlongsideTripAndReopensWithoutDuplicates() throws {
        try withExportFolder { folder in
            let suite = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let workspace = AppDataWorkspace(personal: defaults, directory: folder)
            let generation = workspace.context.generation
            let file = workspace.context.file("Trips.json")
            var gate = TripLibraryLoadGate(workspaceGeneration: generation, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: generation))
            XCTAssertTrue(gate.finish(request, loaded: try TripFileRevision.at(file), currentWorkspace: generation))
            let expected = [legacyArea(31), legacyArea(120, longitude: 2)]
            var backup = fixture()
            backup.places = []
            backup.areas = expected
            let source = try LibraryBackup.decode(backup.encoded())
            var context = BackupImportContext(preferences: try XCTUnwrap(source.preferences), places: [], trips: [], areas: [])
            let review = BackupImportReview(backup: source, current: context)
            let plan = try review.plan(review.defaultSelection)
            XCTAssertTrue(try plan.mergeTripsAndAreas(localAreas: [], workspace: workspace.context, mergeTrips: { trips in
                XCTAssertNil(defaults.data(forKey: "locus.namedAreas"))
                let merged = try LibraryMerge.trips(local: [], incoming: trips)
                try gate.persist(TripLibraryDocument(trips: merged), currentWorkspace: generation)
                return true
            }, restoreAreas: { $0.commit(replacing: [], in: workspace) }))

            context.trips = try XCTUnwrap(TripLibraryDocument.read(from: file)).trips
            let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
            let data = try XCTUnwrap(reopened.data(forKey: "locus.namedAreas"))
            context.areas = try JSONDecoder().decode([NamedArea].self, from: data)
            XCTAssertEqual(context.areas, expected)
            XCTAssertEqual(context.trips, source.trips)
            let retry = BackupImportReview(backup: source, current: context)
            XCTAssertEqual(try retry.plan(review.defaultSelection).count, 0)
            XCTAssertFalse(NameLimit.area.acceptsSave(expected[0].name, replacing: nil))
            XCTAssertFalse(NameLimit.area.acceptsSave(expected[0].name, replacing: expected[1].name))
        }
    }

    func testAreaValidationPrecedesTripWritesAndFailedTripLeavesAreasAlone() throws {
        let context = AppDataWorkspace.shared.context
        let area = legacyArea(31)
        var plan = BackupImportPlan(places: [], trips: [fixtureTrip()], areas: [], preferences: nil, settingKeys: [])
        var malformed = area
        malformed.points.removeLast()
        for areas in [[legacyArea(121)], [area, legacyArea(120)], [area, area], [malformed]] {
            plan.areas = areas
            XCTAssertThrowsError(try plan.mergeTripsAndAreas(localAreas: [], workspace: context, mergeTrips: { _ in
                XCTFail("An invalid area must block every trip write")
                return true
            }, restoreAreas: { _ in XCTFail("Invalid areas reached storage"); return true }))
        }
        plan.areas = [area]
        XCTAssertFalse(try plan.mergeTripsAndAreas(localAreas: [], workspace: context, mergeTrips: { _ in false },
            restoreAreas: { _ in XCTFail("The trip write failed"); return true }))
    }

    func testDeletedAreaRestoresStoredNameAndRejectsChangedLibraryOrWorkspace() throws {
        try withExportFolder { folder in
            let suite = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let workspace = AppDataWorkspace(personal: defaults, directory: folder, suitePrefix: suite)
            let item = DeletedLibraryItem(payload: .area(legacyArea(120)))
            XCTAssertTrue(item.isRetained(at: Date()))
            guard case .area(let area) = item.payload else { return XCTFail("Expected an area") }
            let restore = try PreparedAreaRestore(local: [], incoming: [area], workspace: workspace.context)
            XCTAssertFalse(restore.commit(replacing: [legacyArea(30)], in: workspace))
            XCTAssertNil(defaults.data(forKey: "locus.namedAreas"))
            try workspace.activateDemo { _ in }
            defer { workspace.deactivateDemo() }
            XCTAssertFalse(restore.commit(replacing: [], in: workspace))
            XCTAssertNil(defaults.data(forKey: "locus.namedAreas"))
            let demo = workspace.context
            XCTAssertNil(demo.defaults.data(forKey: "locus.namedAreas"))
            let active = try PreparedAreaRestore(local: [], incoming: [area], workspace: demo)
            XCTAssertTrue(active.commit(replacing: [], in: workspace))
            let data = try XCTUnwrap(demo.defaults.data(forKey: "locus.namedAreas"))
            XCTAssertEqual(try JSONDecoder().decode([NamedArea].self, from: data), [area])
            XCTAssertNil(defaults.data(forKey: "locus.namedAreas"))
        }
    }

    private func displayFixture() -> BackupDisplayPreferences {
        BackupDisplayPreferences(liveActivities: true, hideLocation: false, hideIslandLocation: false,
            lockScreenProgress: true, islandProgress: true, islandTimer: true,
            connectionAlerts: true, reminderMinutes: 0, saveRecentLocations: true,
            recentHistoryRetention: .forever, mapStyle: 2)
    }
}
