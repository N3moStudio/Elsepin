import XCTest
@testable import SessionPresentation

final class PersonalizationTests: XCTestCase {
    func testOldPlaceBackupDecodesWithoutAppearanceFields() throws {
        let data = Data(#"{"name":"Home","latitude":40,"longitude":-75,"folder":"Weekdays"}"#.utf8)
        let place = try JSONDecoder().decode(BackupPlace.self, from: data)
        XCTAssertTrue(place.isValid)
        XCTAssertNil(place.icon)
        XCTAssertNil(place.color)
        XCTAssertEqual(place.folder, "Weekdays")
    }

    func testStyledPlacesSurviveBackupAndRecentlyDeleted() throws {
        let place = BackupPlace(name: "School", latitude: 40, longitude: -75,
            folder: "Weekdays", icon: SavedPlaceSymbol.school.rawValue, color: SavedPlaceTint.purple.rawValue)
        let backup = LibraryBackup(places: [place], trips: [], preferences: nil).selecting([.places])
        XCTAssertEqual(try LibraryBackup.decode(backup.encoded()).places, [place])
        let deleted = DeletedLibraryItem(payload: .place(place))
        XCTAssertEqual(try JSONDecoder().decode(DeletedLibraryItem.self, from: JSONEncoder().encode(deleted)), deleted)
        var older = place
        older.icon = nil; older.color = nil
        XCTAssertEqual(try LibraryMerge.places(local: [place], incoming: [older]), [place])
    }

    func testAppearanceMetadataIsBoundedBeforeImport() {
        var place = BackupPlace(name: "Home", latitude: 40, longitude: -75)
        place.icon = String(repeating: "x", count: 65)
        XCTAssertFalse(place.isValid)
        place.icon = nil
        place.color = String(repeating: "x", count: 33)
        XCTAssertFalse(place.isValid)
    }

    func testDuplicateKeepsTheWholeTripAndLeavesOriginalIndependent() throws {
        var original = fixtureTrip()
        original.name = "School ride"
        original.folder = "Weekdays"
        original.arrival = .stay
        let track = try XCTUnwrap(RouteTrack(original.points))
        original.stops = [RouteStop(name: "Meet here", metres: track.length / 2, waitSeconds: 90)]
        original.travelSections = [RouteTravelSection(id: UUID(), startMetres: 0,
            endMetres: track.length, mode: original.mode, speedMPH: original.speedMPH)]
        let now = Date(timeIntervalSince1970: 9000)
        var copy = original.duplicated(existingNames: [original.name], now: now)
        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertEqual(copy.savedAt, now)
        XCTAssertEqual(copy.name, "School ride (copy)")
        var comparison = copy
        comparison.id = original.id; comparison.name = original.name; comparison.savedAt = original.savedAt
        XCTAssertEqual(comparison, original)
        XCTAssertTrue(copy.isValid)
        copy.stops[0].name = "Changed copy"
        copy.points[0] = RoutePoint(latitude: 1, longitude: 1)
        XCTAssertEqual(original.stops[0].name, "Meet here")
        XCTAssertNotEqual(original.points[0], copy.points[0])
    }

    func testDuplicateNamesAreDistinctAndFitTheLibraryLimit() {
        var trip = fixtureTrip()
        trip.name = "Ride"
        XCTAssertEqual(trip.duplicated(existingNames: ["Ride", "RIDE (COPY)", "Ride (copy 2)"]).name, "Ride (copy 3)")
        trip.name = String(repeating: "a", count: 120)
        let copy = trip.duplicated(existingNames: [trip.name])
        XCTAssertLessThanOrEqual(copy.name.count, 120)
        XCTAssertTrue(copy.isValid)
    }

    func testSearchFindsNewScreensAndInlineControls() {
        XCTAssertTrue(MovementSettingSearch.undo("UNDO tele"))
        XCTAssertTrue(MovementSettingSearch.power("battery"))
        XCTAssertTrue(MovementSettingSearch.power("low power"))
        XCTAssertFalse(MovementSettingSearch.power("power shortcut"))
        XCTAssertFalse(MovementSettingSearch.undo(" "))
        XCTAssertEqual(SettingsDestination.results(for: "widget backup"), [.backup])
        XCTAssertEqual(SettingsDestination.results(for: "repair widget"), [.widgets])
        XCTAssertEqual(SettingsDestination.results(for: "trip history"), [.privacy])
        XCTAssertEqual(SettingsDestination.results(for: "reconnect"), [.connection])
    }

    func testSettingsSearchFindsEverydayAliasesAndMultipleWords() {
        XCTAssertEqual(SettingsDestination.results(for: "LOCK SCREEN"), [.activity])
        XCTAssertEqual(SettingsDestination.results(for: "Hide location name"), [.activity])
        XCTAssertEqual(SettingsDestination.results(for: "dynamic island"), [.activity])
        XCTAssertEqual(SettingsDestination.results(for: "developer logs"), [.diagnostics])
        XCTAssertEqual(SettingsDestination.results(for: "liquid glass"), [.appearance])
        XCTAssertEqual(SettingsDestination.results(for: "face id"), [.privacy])
        XCTAssertEqual(SettingsDestination.results(for: "App Lock"), [.privacy])
        XCTAssertEqual(SettingsDestination.results(for: "life360"), [.remoteFindMy])
        XCTAssertEqual(SettingsDestination.results(for: "demo data"), [.demo])
        XCTAssertTrue(SettingsDestination.results(for: "experimental").isEmpty)
        XCTAssertTrue(SettingsDestination.results(for: "remote find my").contains(.remoteFindMy))
        XCTAssertTrue(SettingsDestination.results(for: "   ").isEmpty)
        XCTAssertTrue(SettingsDestination.results(for: "no such preference").isEmpty)
    }

    func testSigningHelpUsesConnectionWithoutAddingItToUnrelatedAppSearches() {
        for query in ["Signing", "EXTENSIONS", "extension", "App Group", "app groups", "App Gr", "signing extensions"] {
            XCTAssertEqual(SettingsDestination.results(for: query), [.connection], query)
        }
        XCTAssertEqual(SettingsDestination.results(for: "App"), [.appearance, .privacy, .remoteFindMy])
        XCTAssertEqual(SettingsDestination.results(for: "App Lock"), [.privacy])
        XCTAssertEqual(SettingsDestination.results(for: "Apple"), [.remoteFindMy])
        XCTAssertTrue(SettingsDestination.results(for: "app group lock").isEmpty)
    }

    func testSettingsSearchKeepsDirectoryOrderAsTheQueryChanges() {
        for item in SettingsDestination.allCases {
            XCTAssertTrue(SettingsDestination.results(for: item.title).contains(item), item.title)
        }
        XCTAssertEqual(SettingsDestination.results(for: "WÍDG"), [.widgets, .backup])
        XCTAssertEqual(SettingsDestination.results(for: "wídg \t\n rép"), [.widgets])
        XCTAssertTrue(SettingsDestination.results(for: "idgets").isEmpty)
        XCTAssertTrue(SettingsDestination.results(for: "\t\n").isEmpty)
        XCTAssertEqual(SettingsDestination.results(for: "widg"), [.widgets, .backup])
    }

    func testGroupedSettingsKeepTheirDirectSearchResults() {
        XCTAssertEqual(SettingsDestination.results(for: "auto-stop"), [.sessionSafety])
        XCTAssertEqual(SettingsDestination.results(for: "check-in"), [.sessionSafety])
        XCTAssertEqual(SettingsDestination.results(for: "safety notice"), [.safetyNotice])
        XCTAssertEqual(SettingsDestination.results(for: "trip recovery"), [.recovery])
        XCTAssertTrue(MovementSettingSearch.undo("session undo"))
        XCTAssertEqual(SettingsDestination.results(for: "WireGuard"), [.connection])
        XCTAssertEqual(SettingsDestination.results(for: "connection doctor"), [.connection])
        XCTAssertEqual(SettingsDestination.results(for: "replay tutorial"), [.tutorial])
    }
}
