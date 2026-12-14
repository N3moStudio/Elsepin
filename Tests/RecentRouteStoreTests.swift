import XCTest
@testable import SessionPresentation

final class RecentRouteStoreTests: XCTestCase {
    private let legacyKey = "locus.recentRoutes"
    private let legacyAvailableKey = "locus.recentRoutesAvailable"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testCompletedTripIncludesWaitsButNeverCountsSeeksOrDoubleArrival() throws {
        let start = ContinuousClock().now
        var run = TripRun()
        run.advance(metres: 50)
        run.begin(now: start)
        run.advance(metres: 500)
        run.advance(metres: .nan)
        run.advance(metres: -100)
        // During a pause, seek or reconnection no ordinary writes are counted.
        run.begin(now: start.advanced(by: .seconds(150)))
        run.advance(metres: 500)
        let trip = try XCTUnwrap(run.finish(name: "Park", completedAt: now, now: start.advanced(by: .seconds(200))))
        XCTAssertEqual(trip.elapsed, 200)
        XCTAssertEqual(trip.metres, 1_000)
        XCTAssertEqual(trip.overallMPH, SpeedConversion.mph(metresPerSecond: 5), accuracy: 0.001)
        run.begin(now: start.advanced(by: .seconds(210)))
        run.advance(metres: 100)
        XCTAssertNil(run.finish(name: "Park", now: start.advanced(by: .seconds(240))))

        var empty = TripRun()
        empty.begin(now: start)
        XCTAssertNil(empty.finish(name: "Jump only", now: start.advanced(by: .seconds(1))))
        var unconfirmed = TripRun()
        XCTAssertNil(unconfirmed.finish(name: "Preview"))
    }

    func testCompletedTripHistoryHonorsRetentionPrivacyAndBound() {
        func trip(age: Double, elapsed: Double = 100) -> CompletedTrip {
            CompletedTrip(id: UUID(), name: "Same route", completedAt: now.addingTimeInterval(-age),
                          elapsed: elapsed, metres: 500)
        }
        let newest = trip(age: 0)
        let earlier = trip(age: 86_399)
        let input = [earlier, trip(age: 86_400), newest, newest, trip(age: -1), trip(age: 1, elapsed: 0)]
        XCTAssertEqual(CompletedTrip.kept(input, retention: .oneDay, enabled: true, now: now), [newest, earlier])
        XCTAssertEqual(CompletedTrip.kept(input, retention: .forever, enabled: false, now: now), [])
        let large = (0...CompletedTrip.limit).map { trip(age: Double($0)) }
        XCTAssertEqual(CompletedTrip.kept(Array(large.reversed()), retention: .forever, enabled: true, now: now),
                       Array(large.dropLast()))
    }

    func testDisablingHistoryExcludesTheWholeRunEvenAfterReconnecting() {
        let start = ContinuousClock().now
        for initiallyEnabled in [false, true] {
            var run = TripRun()
            run.begin(recording: initiallyEnabled, now: start)
            run.advance(metres: 100)
            if initiallyEnabled { run.stopRecording() }
            run.begin(recording: true, now: start.advanced(by: .seconds(5)))
            run.advance(metres: 200)
            XCTAssertNil(run.finish(name: "Private", now: start.advanced(by: .seconds(10))))
        }
    }

    func testCompletedTripStoreHasOnlySummariesAndHonorsClearAndWorkspace() throws {
        try withWorkspace { workspace in
            let personal = workspace.context
            let first = CompletedTrip(id: UUID(), name: "Park", completedAt: now, elapsed: 600, metres: 5_000)
            let second = CompletedTrip(id: UUID(), name: "Loop", completedAt: now, elapsed: 360, metres: 1_000)
            RecentRouteStore.saveCompleted([first, second], in: personal) { XCTFail("Summary write failed") }
            XCTAssertEqual(try RecentRouteStore.loadCompleted(in: personal), [first, second])
            let data = try Data(contentsOf: personal.file(RecentRouteStore.completedPath))
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            XCTAssertEqual(Set(json[0].keys), ["id", "name", "completedAt", "elapsed", "metres"])
            try RecentRouteStore.replaceCompleted([second], in: personal)
            try workspace.activateDemo { _ in }
            let demo = workspace.context
            XCTAssertTrue(try RecentRouteStore.loadCompleted(in: demo).isEmpty)
            RecentRouteStore.saveCompleted([first], in: demo) { XCTFail("Demo summary write failed") }
            try RecentRouteStore.replaceCompleted([], in: demo)
            XCTAssertTrue(try RecentRouteStore.loadCompleted(in: demo).isEmpty)
            workspace.deactivateDemo()
            XCTAssertEqual(try RecentRouteStore.loadCompleted(in: workspace.context), [second])
            try RecentRouteStore.replaceCompleted([], in: workspace.context)
            XCTAssertFalse(FileManager.default.fileExists(atPath: personal.file(RecentRouteStore.completedPath).path))
        }
    }

    func testPlannedTrackReuseRevalidatesEditsAndPreservesRecentLimits() throws {
        let recent = DevModeDataset.make(at: now).recentRoutes
        var item = try XCTUnwrap(recent.first)
        let track = try XCTUnwrap(item.trip.validatedTrack)
        XCTAssertEqual(item.trip.validatedTrack(reusing: track)?.points, track.points)
        var edited = item.trip
        edited.speedMPH = .infinity
        XCTAssertNil(edited.validatedTrack(reusing: track))
        edited = item.trip
        edited.points[0] = RoutePoint(latitude: 181, longitude: 0)
        XCTAssertNil(edited.validatedTrack(reusing: track))
        item.visitedAt = now
        XCTAssertEqual(RecentRoute.insertingValidated(item, into: recent, retention: .forever, enabled: true, now: now),
                       RecentRoute.kept([item] + recent, retention: .forever, enabled: true, now: now))
        XCTAssertTrue(RecentRoute.insertingValidated(item, into: recent, retention: .forever, enabled: false, now: now).isEmpty)
    }

    func testMigratesLegacyHistoryOnlyAfterWritingItsReplacement() throws {
        try withWorkspace { workspace in
            let context = workspace.context
            let routes = DevModeDataset.make(at: now).recentRoutes
            let legacy = try JSONEncoder().encode(routes)
            context.defaults.set(legacy, forKey: legacyKey)
            context.defaults.set(true, forKey: legacyAvailableKey)

            let file = context.file(RecentRouteStore.relativePath)
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: context.directory, withIntermediateDirectories: true)
            try Data("blocked".utf8).write(to: folder)

            let store = RecentRouteStore(workspace: workspace)
            XCTAssertEqual(store.load(), routes)
            XCTAssertEqual(context.defaults.data(forKey: legacyKey), legacy)
            XCTAssertTrue(context.defaults.bool(forKey: legacyAvailableKey))

            try FileManager.default.removeItem(at: folder)
            XCTAssertEqual(store.load(), routes)
            XCTAssertEqual(try Data(contentsOf: file), legacy)
            XCTAssertNil(context.defaults.object(forKey: legacyKey))
            XCTAssertNil(context.defaults.object(forKey: legacyAvailableKey))
            XCTAssertEqual(RecentRouteStore(workspace: workspace).load(), routes)
        }
    }

    func testClearDrainsEarlierWritesAndPreventsLegacyFallback() throws {
        try withWorkspace { workspace in
            let context = workspace.context
            let routes = DevModeDataset.make(at: now).recentRoutes
            let store = RecentRouteStore(workspace: workspace)
            store.save(routes)
            try store.clear()

            // Simulate legacy defaults surviving until after a successful clear.
            context.defaults.set(try JSONEncoder().encode(routes), forKey: legacyKey)
            context.defaults.set(true, forKey: legacyAvailableKey)

            XCTAssertEqual(RecentRouteStore(workspace: workspace).load(), [])
            XCTAssertEqual(try Data(contentsOf: context.file(RecentRouteStore.relativePath)), Data("[]".utf8))
            XCTAssertNil(context.defaults.object(forKey: legacyKey))
            XCTAssertNil(context.defaults.object(forKey: legacyAvailableKey))
        }
    }

    func testUnavailableLegacyHistoryStaysCleared() throws {
        try withWorkspace { workspace in
            let defaults = workspace.context.defaults
            defaults.set(try JSONEncoder().encode(DevModeDataset.make(at: now).recentRoutes), forKey: legacyKey)
            defaults.set(false, forKey: legacyAvailableKey)

            let store = RecentRouteStore(workspace: workspace)
            XCTAssertEqual(store.load(), [])
            XCTAssertNil(defaults.object(forKey: legacyKey))
            XCTAssertNil(defaults.object(forKey: legacyAvailableKey))
        }
    }

    func testFullSizeHistorySurvivesRelaunchAndDemoClear() throws {
        try withWorkspace { workspace in
            let personal = workspace.context
            let demoRoutes = DevModeDataset.make(at: now).recentRoutes
            var imported = try XCTUnwrap(demoRoutes.first)
            imported.trip.source = .gpx
            imported.trip.instructions = []
            imported.trip.stops = []
            imported.trip.travelSections = nil
            imported.trip.points = (0..<100_000).map {
                RoutePoint(latitude: 40, longitude: -74 + Double($0) / 100_000)
            }
            let routes = RecentRoute.kept([imported], retention: .forever, enabled: true, now: now)
            XCTAssertEqual(routes.first?.trip.points.count, 100_000)
            let store = RecentRouteStore(workspace: workspace)
            store.save(routes)

            try workspace.activateDemo { try RecentRouteStore.seed(demoRoutes, in: $0) }
            let demo = workspace.context
            XCTAssertEqual(store.load(), demoRoutes)
            XCTAssertNil(demo.defaults.object(forKey: legacyKey))
            try store.clear()
            XCTAssertEqual(store.load(), [])
            workspace.deactivateDemo()

            let reopened = AppDataWorkspace(personal: personal.defaults, directory: personal.directory)
            XCTAssertEqual(RecentRouteStore(workspace: reopened).load(), routes)
            XCTAssertNil(personal.defaults.object(forKey: legacyKey))
            XCTAssertNil(personal.defaults.object(forKey: legacyAvailableKey))
        }
    }

    private func withWorkspace(_ test: (AppDataWorkspace) throws -> Void) throws {
        let suite = "recent-route-store." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let workspace = AppDataWorkspace(personal: defaults, directory: directory, suitePrefix: suite)
        defer {
            workspace.deactivateDemo()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try test(workspace)
    }
}
