import XCTest
@testable import SessionPresentation

final class TripRecoveryTests: XCTestCase {
    func testCheckpointRoundTripRetainsRemainingWaitAndSettings() throws {
        var trip = fixtureTrip()
        trip.mode = .drive
        trip.speedMPH = 90
        let stop = RouteStop(name: "Wait", metres: 10, waitSeconds: 60)
        trip.stops = [stop]
        var progress = RouteStopProgress()
        progress.arrive(stop)
        progress.tick(0.5)
        let date = Date(timeIntervalSince1970: 1000)
        let checkpoint = TripCheckpoint(trip: trip, metres: 10, stops: progress, confirmedAt: date, savedAt: date, arrival: .repeatTrip)
        XCTAssertTrue(checkpoint.isValid)
        let decoded = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        XCTAssertEqual(decoded, checkpoint)
        XCTAssertEqual(decoded.stops.remainingSeconds, 59.5)
        XCTAssertEqual(decoded.trip.speedMPH, 90)
        let history = [RecentRoute(trip: trip, visitedAt: date)]
        let restoredHistory = try JSONDecoder().decode([RecentRoute].self, from: JSONEncoder().encode(history))
        XCTAssertEqual(RecentRoute.kept(restoredHistory, retention: .forever, enabled: true, now: date), history)
    }
    func testRecoveredTripLinksDoNotTurnUnsavedRoutesIntoDeletedTargets() throws {
        let date = Date(timeIntervalSince1970: 1000)
        let trip = fixtureTrip()
        let original = TripCheckpoint(trip: trip, metres: 0, stops: RouteStopProgress(),
                                      confirmedAt: date, savedAt: date, arrival: .stay)
        func reopen(_ linked: Bool?) throws -> TripCheckpoint {
            var value = original
            value.linkedToLibrary = linked
            let data = try JSONEncoder().encode(value)
            return try JSONDecoder().decode(TripCheckpoint.self, from: data)
        }
        for legacy in [true, false] {
            var unsaved = try reopen(legacy ? nil : false)
            unsaved.resolveLegacyLink(in: [fixtureTrip()])
            XCTAssertNil(unsaved.libraryID)
            XCTAssertEqual(unsaved.trip, trip)
            var linked = try reopen(legacy ? nil : true)
            linked.resolveLegacyLink(in: [trip])
            XCTAssertEqual(linked.libraryID, trip.id)
            linked.resolveLegacyLink(in: [])
            XCTAssertEqual(linked.libraryID, trip.id, "Removing a saved row must not turn a replacement into a new route")
            unsaved.resolveLegacyLink(in: [trip])
            XCTAssertNil(unsaved.libraryID)
        }
        var pending = try reopen(nil)
        pending.captureLibraryLink(trip.id, previous: original)
        XCTAssertNil(pending.linkedToLibrary)
        pending.resolveLegacyLink(in: [])
        XCTAssertNil(pending.libraryID)
        var fresh = original
        fresh.captureLibraryLink(nil, previous: nil)
        XCTAssertEqual(fresh.linkedToLibrary, false)
        fresh.captureLibraryLink(trip.id, previous: nil)
        XCTAssertEqual(fresh.linkedToLibrary, true)
        var removed = try reopen(true)
        removed.resolveLegacyLink(in: [])
        XCTAssertEqual(removed.libraryID, trip.id)
    }

    func testRejectsProgressOffRouteAndUnknownStop() {
        let date = Date(timeIntervalSince1970: 1000)
        var checkpoint = TripCheckpoint(trip: fixtureTrip(), metres: -1, stops: RouteStopProgress(), confirmedAt: date, savedAt: date, arrival: .stay)
        XCTAssertFalse(checkpoint.isValid)
        checkpoint.metres = 1_000_000
        XCTAssertFalse(checkpoint.isValid)
        checkpoint.metres = 10
        checkpoint.stops.arrive(RouteStop(name: "Unknown", metres: 10, waitSeconds: 0))
        XCTAssertFalse(checkpoint.isValid)
    }
    func testRejectsWaitAtDifferentPositionAndCompletedFutureStop() {
        let stop = RouteStop(name: "Wait", metres: 10, waitSeconds: 60)
        var progress = RouteStopProgress()
        progress.arrive(stop)
        XCTAssertFalse(progress.isValid(for: [stop], at: 11))
        progress.finish()
        XCTAssertFalse(progress.isValid(for: [stop], at: 9))
        XCTAssertTrue(progress.isValid(for: [stop], at: 10))
    }
    func testOldTripsWithoutNewFieldsStillDecode() throws {
        let data = try JSONEncoder().encode(fixtureTrip())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "folder")
        json.removeValue(forKey: "arrival")
        let decoded = try JSONDecoder().decode(SavedTrip.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(decoded.isValid)
        XCTAssertNil(decoded.arrival)
        XCTAssertNil(decoded.folder)
    }
    func testPanelNormalizationRemovesDuplicatesAndKeepsThree() {
        XCTAssertEqual(PanelShortcut.normalized([]), PanelShortcut.defaults)
        XCTAssertEqual(PanelShortcut.normalized([.speed, .pause, .speed, .saved, .settings]), [.speed, .pause])
    }
    func testRemovedSaverNeverAppearsInPanelChoices() {
        XCTAssertFalse(PanelShortcut.allCases.contains(.batterySaver))
        XCTAssertEqual(PanelShortcut.normalized([.saved, .batterySaver, .settings]), PanelShortcut.defaults)
        XCTAssertEqual(PanelShortcut.normalized([.batterySaver]), PanelShortcut.defaults)
        XCTAssertFalse(PanelShortcut.allCases.contains(.settings))
        XCTAssertEqual(PanelShortcut.normalized([.settings]), PanelShortcut.defaults)
    }
    func testLegacySettingsShortcutStillDecodesBeforeNormalization() throws {
        let previous = try JSONDecoder().decode([PanelShortcut].self, from: Data(#"["saved","settings","joystick"]"#.utf8))
        XCTAssertEqual(PanelShortcut.normalized(previous), [.joystick])
    }
}

func fixtureTrip() -> SavedTrip {
    SavedTrip(name: "Example", mode: .eBike, speedMPH: 15, smoothMovement: false,
        originName: "A", destinationName: "B",
        points: [RoutePoint(latitude: 40, longitude: -75), RoutePoint(latitude: 40.01, longitude: -75)],
        source: .drawn, instructions: [], stops: [], calculatedAt: Date(timeIntervalSince1970: 1000))
}
