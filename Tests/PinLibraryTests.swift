import XCTest
@testable import SessionPresentation

final class PinLibraryTests: XCTestCase {
    func testLegacyPlacesStayFavoritesAndNewPinsRoundTripIndependently() throws {
        let old = Data(#"{"name":"Home","latitude":33.7,"longitude":-117.8}"#.utf8)
        var pin = try JSONDecoder().decode(BackupPlace.self, from: old)
        XCTAssertTrue(pin.isFavorite)
        pin.favorite = false
        // A library-only backup must explicitly omit the settings category.
        let backup = LibraryBackup(places: [pin], trips: [], preferences: nil).selecting([.places])
        XCTAssertTrue(backup.isValid)
        let restored = try LibraryBackup.decode(backup.encoded())
        XCTAssertFalse(restored.places[0].isFavorite)
        XCTAssertEqual(restored.places[0].id, pin.id)
    }

    func testOlderRoutesAreSavedButNotFavorited() throws {
        var trip = fixtureTrip()
        let legacy = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(trip))
        XCTAssertFalse(legacy.isFavorite)
        trip.favorite = true
        let restored = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(trip))
        XCTAssertTrue(restored.isFavorite)
        XCTAssertEqual(restored.points, trip.points)
        XCTAssertEqual(restored.stops, trip.stops)
    }

    func testRecentRoutesHonorPrivacyAndDoNotDuplicateAnIdentity() {
        let now = Date()
        let item = RecentRoute(trip: fixtureTrip(), visitedAt: now)
        XCTAssertTrue(RecentRoute.kept([item], retention: .forever, enabled: false, now: now).isEmpty)
        XCTAssertEqual(RecentRoute.kept([item, item], retention: .forever, enabled: true, now: now).count, 1)
        let many = (0..<15).map { _ in RecentRoute(trip: fixtureTrip(), visitedAt: now) }
        XCTAssertEqual(RecentRoute.kept(many, retention: .forever, enabled: true, now: now).count, 10)
        let expired = RecentRoute(trip: fixtureTrip(), visitedAt: now.addingTimeInterval(-172_800))
        XCTAssertTrue(RecentRoute.kept([expired], retention: .oneDay, enabled: true, now: now).isEmpty)
        let future = RecentRoute(trip: fixtureTrip(), visitedAt: now.addingTimeInterval(20))
        XCTAssertTrue(RecentRoute.kept([future], retention: .forever, enabled: true, now: now).isEmpty)
    }
    func testValidatedHistoryRefreshAfterRetentionChangeClockRollbackAndOptOut() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let today = RecentRoute(trip: fixtureTrip(), visitedAt: now)
        let yesterday = RecentRoute(trip: fixtureTrip(), visitedAt: now.addingTimeInterval(-86_400))
        var malformed = yesterday
        malformed.trip.id = UUID()
        malformed.trip.points = []
        let admitted = RecentRoute.kept([yesterday, today, malformed, today], retention: .forever, enabled: true, now: now)
        XCTAssertEqual(admitted, [today, yesterday])
        XCTAssertEqual(RecentRoute.pruningValidated(admitted, retention: .oneDay, enabled: true, now: now), [today])
        XCTAssertEqual(RecentRoute.pruningValidated(admitted, retention: .forever, enabled: true,
            now: now.addingTimeInterval(-1)), [yesterday])
        XCTAssertTrue(RecentRoute.pruningValidated(admitted, retention: .forever, enabled: false, now: now).isEmpty)
    }

    func testLargeValidatedHistoryRefreshMatchesFullValidation() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let entries = (0..<10).map { routeIndex -> RecentRoute in
            var trip = fixtureTrip()
            let latitude = 40.72 + Double(routeIndex) / 100
            trip.points = (0..<10_000).map { index in
                RoutePoint(latitude: latitude, longitude: -74 + Double(index) / 100_000)
            }
            return RecentRoute(trip: trip, visitedAt: now.addingTimeInterval(-Double(routeIndex)))
        }
        let admitted = RecentRoute.kept(entries, retention: .oneDay, enabled: true, now: now)
        XCTAssertEqual(admitted.count, 10)
        let start = ProcessInfo.processInfo.systemUptime
        let revalidated = RecentRoute.kept(admitted, retention: .oneDay, enabled: true, now: now)
        let middle = ProcessInfo.processInfo.systemUptime
        let refreshed = RecentRoute.pruningValidated(admitted, retention: .oneDay, enabled: true, now: now)
        let end = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(refreshed, revalidated)
        print(String(format: "RECENT_HISTORY_REFRESH routes=10 points=100000 full_validation_ms=%.3f retention_ms=%.3f",
                     (middle - start) * 1000, (end - middle) * 1000))
    }

    func testCategorySearchPreservesSpecificAddresses() {
        XCTAssertEqual(PlaceSearchIntent.category(for: "  Fast Foods "), .food)
        XCTAssertEqual(PlaceSearchIntent.query("fast food"), "fast food restaurants")
        XCTAssertNil(PlaceSearchIntent.category(for: "3901 Parkview Lane Irvine"))
        XCTAssertEqual(PlaceSearchIntent.query("3901 Parkview Lane Irvine"), "3901 Parkview Lane Irvine")
    }
    func testEnergyPolicyDoesNotOvershootShortWaits() {
        XCTAssertEqual(DisplayEnergyPolicy.stopWaitInterval(remaining: 0.3, foreground: false, constrained: true), 0.3)
        XCTAssertEqual(DisplayEnergyPolicy.stopWaitInterval(remaining: 3600, foreground: false, constrained: false), 5)
        XCTAssertEqual(DisplayEnergyPolicy.stopWaitInterval(remaining: 3600, foreground: true, constrained: false), 1)
        XCTAssertEqual(DisplayEnergyPolicy.cameraInterval(lowPower: false, thermallyLimited: true), 3)
    }
    func testResourcePressureOnlyReducesOptionalCameraUpdates() {
        XCTAssertEqual(DisplayEnergyPolicy.cameraInterval(lowPower: false, thermallyLimited: false, reducedResources: true), 2)
        XCTAssertEqual(DisplayEnergyPolicy.cameraInterval(lowPower: false, thermallyLimited: false, reducedResources: false), 1)
        XCTAssertEqual(DisplayEnergyPolicy.cameraInterval(lowPower: true, thermallyLimited: true, reducedResources: true), 3)
    }

    func testPlannedRecentKeepsEditedLegsAndUpdatesOneHistoryItem() throws {
        var trip = fixtureTrip()
        let length = try XCTUnwrap(RouteTrack(trip.points)).length
        trip.travelSections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: length / 2, mode: .walk, speedMPH: 3),
            RouteTravelSection(id: RouteLegChoice.destinationID, startMetres: length / 2, endMetres: length, mode: .eBike, speedMPH: 10)]
        let old = RecentRoute(trip: trip, visitedAt: Date(timeIntervalSince1970: 1000))
        trip.travelSections?[1].speedMPH = 12
        let recent = RecentRoute(trip: trip, visitedAt: Date(timeIntervalSince1970: 1100))
        let stored = try JSONDecoder().decode(RecentRoute.self, from: JSONEncoder().encode(recent))
        let kept = RecentRoute.kept([old, stored], retention: .forever, enabled: true, now: Date(timeIntervalSince1970: 1200))
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept.first?.trip.travelSections?.map(\.speedMPH), [3, 12])
        XCTAssertEqual(kept.first?.trip.points, trip.points)
    }
    func testLongerStopSleepConsumesActualAwakeTimeWithoutStretchingStop() {
        var progress = RouteStopProgress()
        progress.arrive(RouteStop(name: "Wait", metres: 0, waitSeconds: 10))
        progress.tick(5, maximumElapsed: 5.25)
        XCTAssertEqual(progress.remainingSeconds, 5)
        progress.tick(5, maximumElapsed: 5.25)
        XCTAssertNil(progress.currentID)
        XCTAssertEqual(progress.remainingSeconds, 0)
    }
    func testLegacyWaitCapAndInvalidBudgetsRemainSafe() {
        var progress = RouteStopProgress()
        progress.arrive(RouteStop(name: "Wait", metres: 0, waitSeconds: 10))
        progress.tick(300)
        XCTAssertEqual(progress.remainingSeconds, 9.5)
        progress.tick(1, maximumElapsed: .nan)
        XCTAssertEqual(progress.remainingSeconds, 9.5)
    }
}
