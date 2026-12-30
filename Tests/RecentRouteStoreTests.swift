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

    @MainActor
    func testDeleteRecentWaitsForSavesRebasesOnInsertAndProtectsRevisit() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let visits = DevModeDataset.make(at: now).recentRoutes
        var rows = [visits[1], visits[2]]
        store.save(rows)
        var reads = 0
        try await store.remove(visits[1], in: context, current: {
            reads += 1
            // Interleave the new visit after off-main preparation, before commit.
            if reads == 2 { rows.insert(visits[0], at: 0); store.save(rows) }
            return rows
        }, publish: { rows = $0 })
        XCTAssertEqual(rows, [visits[0], visits[2]])
        XCTAssertEqual(RecentRouteStore(workspace: workspace).load(), rows)

        var revisit = visits[0]
        revisit.visitedAt = now
        reads = 0
        try await store.remove(visits[0], in: context, current: {
            reads += 1
            if reads == 2 { rows[0] = revisit; store.save(rows) }
            return rows
        }, publish: { _ in XCTFail("A stale swipe deleted a newer visit") })
        XCTAssertEqual(store.load(), [revisit, visits[2]])
        for visit in rows {
            try await store.remove(visit, in: context, current: { rows }, publish: { rows = $0 })
        }
        XCTAssertTrue(rows.isEmpty)
        XCTAssertEqual(try Data(contentsOf: context.file(RecentRouteStore.relativePath)), Data("[]".utf8))
    }

    @MainActor
    func testDeleteRecentRejectsCorruptionAndLateReplacementThenAllowsRetry() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let file = context.file(RecentRouteStore.relativePath)
        let store = RecentRouteStore(workspace: workspace)
        let rows = DevModeDataset.make(at: now).recentRoutes
        let corrupt = Data("damaged".utf8)
        var changed = rows
        changed[0].trip.name = "A different saved route"
        let replacement = try JSONEncoder().encode(changed)
        for late in [false, true] {
            try RecentRouteStore.seed(rows, in: context)
            if !late { try corrupt.write(to: file, options: .atomic) }
            var reads = 0
            do {
                try await store.remove(rows[0], in: context, current: {
                    reads += 1
                    if late && reads == 2 {
                        do { try replacement.write(to: file, options: .atomic) }
                        catch { XCTFail("Failed to stage replacement: \(error)") }
                    }
                    return rows
                }, publish: { _ in XCTFail("Published a failed deletion") })
                XCTFail("Deletion concealed a storage conflict")
            } catch {
                XCTAssertEqual(try Data(contentsOf: file), late ? replacement : corrupt)
                XCTAssertFalse(store.hasPendingClear)
            }
        }
        try RecentRouteStore.seed(rows, in: context)
        var published: [RecentRoute]?
        try await store.remove(rows[0], in: context, current: { rows }, publish: { published = $0 })
        XCTAssertEqual(published, Array(rows.dropFirst()))
        XCTAssertEqual(RecentRouteStore(workspace: workspace).load(), Array(rows.dropFirst()))
    }

    @MainActor
    func testDeleteRecentYieldsToOptOutAndStaleWorkspace() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let rows = DevModeDataset.make(at: now).recentRoutes
        store.save(rows)
        var reads = 0
        try await store.remove(rows[0], in: context, current: {
            reads += 1
            if reads == 2 {
                do { try store.clearForOptOut(in: context) }
                catch { XCTFail("Opt-out failed: \(error)") }
                return nil
            }
            return rows
        }, publish: { _ in XCTFail("Restored opted-out history") })
        XCTAssertTrue(store.load().isEmpty)
        store.save(rows)
        await store.finishPendingWrites()
        try workspace.activateDemo { try RecentRouteStore.seed(rows, in: $0) }
        let demo = workspace.context
        XCTAssertThrowsError(try store.clearForOptOut(in: context))
        try await store.remove(rows[0], in: context, current: { rows }, publish: { _ in XCTFail("Edited demo") })
        XCTAssertEqual(store.load(), rows)
        workspace.deactivateDemo()
        for retired in [context, demo] {
            try await store.remove(rows[0], in: retired, current: { rows }, publish: { _ in XCTFail("Edited personal history") })
        }
        XCTAssertEqual(store.load(), rows)
        XCTAssertFalse(FileManager.default.fileExists(atPath: demo.directory.path))
    }

    func testHistoryOptOutRetriesOnlyFailedWorkAndDoesNotReadDamagedRoutes() throws {
        try withWorkspace { workspace in
            let context = workspace.context
            let store = RecentRouteStore(workspace: workspace)
            let file = context.file(RecentRouteStore.relativePath)
            let summary = context.file(RecentRouteStore.completedPath)
            let manager = FileManager.default
            try store.clearForOptOut(in: context)
            XCTAssertFalse(manager.fileExists(atPath: file.path))
            try manager.createDirectory(at: summary, withIntermediateDirectories: true)
            try Data("damaged".utf8).write(to: file)
            context.defaults.set(try JSONEncoder().encode(DevModeDataset.make(at: now).recentRoutes), forKey: legacyKey)
            context.defaults.set(true, forKey: legacyAvailableKey)
            XCTAssertThrowsError(try store.clearForOptOut(in: context))
            XCTAssertTrue(RecentRouteStore(workspace: workspace).hasPendingClear)
            XCTAssertEqual(try Data(contentsOf: file), Data("[]".utf8))
            XCTAssertNil(context.defaults.object(forKey: legacyKey))
            XCTAssertNil(context.defaults.object(forKey: legacyAvailableKey))
            try manager.removeItem(at: summary)
            try store.clearForOptOut(in: context)
            XCTAssertFalse(store.hasPendingClear)

            try manager.removeItem(at: file)
            try manager.createDirectory(at: file, withIntermediateDirectories: false)
            try Data("damaged summary".utf8).write(to: summary)
            XCTAssertThrowsError(try store.clearForOptOut(in: context))
            XCTAssertTrue(store.hasPendingClear)
            XCTAssertFalse(manager.fileExists(atPath: summary.path))
            try manager.removeItem(at: file)
            try store.clearForOptOut(in: context)
            XCTAssertFalse(store.hasPendingClear)
            XCTAssertTrue(store.load().isEmpty)
        }
    }

    @MainActor
    func testDeleteRecentAfterFailedLocalSaveRequiresSamePriorBytes() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let visits = DevModeDataset.make(at: now).recentRoutes
        let previous = [visits[1], visits[2]]
        let file = context.file(RecentRouteStore.relativePath)
        try RecentRouteStore.seed(previous, in: context)
        let prior = try Data(contentsOf: file)

        // Deterministically fail the queued save without relying on filesystem
        // permissions. Removing this one visit makes the list encodable again.
        var unsaved = visits[0]
        unsaved.trip.speedMPH = .infinity
        let visible = [unsaved] + previous
        store.save(visible, replacing: previous)
        await store.finishPendingWrites()
        XCTAssertEqual(try Data(contentsOf: file), prior)
        var published: [RecentRoute]?
        let differentBytes = prior + Data(" ".utf8)
        try differentBytes.write(to: file, options: .atomic)
        do {
            try await store.remove(unsaved, in: context, current: { visible }, publish: { published = $0 })
            XCTFail("Replacing a file after the failed save must block recovery")
        } catch {
            XCTAssertNil(published)
            XCTAssertEqual(try Data(contentsOf: file), differentBytes)
        }
        try prior.write(to: file, options: .atomic)
        try await store.remove(unsaved, in: context, current: { visible }, publish: { published = $0 })
        XCTAssertEqual(published, previous)
        XCTAssertEqual(RecentRouteStore(workspace: workspace).load(), previous)
    }

    @MainActor
    func testDeleteRecentFailedFirstSaveNeverReplacesNewlyAppearedHistory() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let visits = DevModeDataset.make(at: now).recentRoutes
        var unsaved = visits[0]
        unsaved.trip.speedMPH = .infinity
        store.save([unsaved], replacing: [])
        await store.finishPendingWrites()
        let file = context.file(RecentRouteStore.relativePath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try RecentRouteStore.seed([visits[1]], in: context)
        let appeared = try Data(contentsOf: file)
        do {
            try await store.remove(unsaved, in: context, current: { [unsaved] }, publish: { _ in XCTFail("Published stale rows") })
            XCTFail("Replacing an unexpected file must fail")
        } catch {
            XCTAssertEqual(try Data(contentsOf: file), appeared)
        }
        try FileManager.default.removeItem(at: file)
        var published: [RecentRoute]?
        try await store.remove(unsaved, in: context, current: { [unsaved] }, publish: { published = $0 })
        XCTAssertEqual(published, [])
        XCTAssertEqual(try Data(contentsOf: file), Data("[]".utf8))
    }

    @MainActor
    func testPendingRecentEditsCannotEraseMatchingRowsWithUnknownFields() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let visits = DevModeDataset.make(at: now).recentRoutes
        let previous = Array(visits.dropFirst())
        let file = context.file(RecentRouteStore.relativePath)
        try RecentRouteStore.seed(previous, in: context)
        var invalid = visits
        invalid[0].trip.speedMPH = .infinity
        store.save(invalid, replacing: previous)
        await store.finishPendingWrites()

        // Recover a valid draft while the prior file is changing. A different
        // writer may use future fields that this version of Elsepin ignores.
        let encoded = try JSONEncoder().encode(visits)
        var external = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        external[0]["futureField"] = "Keep"
        let newer = try JSONSerialization.data(withJSONObject: external)
        try newer.write(to: file, options: .atomic)
        XCTAssertEqual(try JSONDecoder().decode([RecentRoute].self, from: newer), visits)
        store.save(visits, replacing: invalid)
        await store.finishPendingWrites()
        do {
            try await store.remove(visits[0], in: context, current: { visits },
                                   publish: { _ in XCTFail("Published a conflicting edit") })
            XCTFail("Deletion must preserve unrecognized newer bytes")
        } catch {
            XCTAssertEqual(try Data(contentsOf: file), newer)
        }
        store.save([], replacing: visits)
        XCTAssertEqual(try Data(contentsOf: file), newer, "Pruning is not explicit consent to discard a conflicting file")
        try store.clear()
        XCTAssertEqual(try Data(contentsOf: file), Data("[]".utf8))
    }

    func testFailedReadAndLateCorruptionPreserveRouteHistoryUntilExplicitClear() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let file = context.file(RecentRouteStore.relativePath)
        let visits = DevModeDataset.make(at: now).recentRoutes
        let store = RecentRouteStore(workspace: workspace)
        try RecentRouteStore.seed(visits, in: context)
        let damaged = Data(try Data(contentsOf: file).dropLast())
        XCTAssertEqual(store.load(), visits)
        try damaged.write(to: file, options: .atomic)
        store.save([visits[0]], replacing: visits)
        await store.finishPendingWrites()
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        let fresh = RecentRouteStore(workspace: workspace)
        fresh.save([visits[0]], replacing: [])
        await fresh.finishPendingWrites()
        XCTAssertEqual(try Data(contentsOf: file), damaged)

        var failed = false
        XCTAssertTrue(store.load { failed = true }.isEmpty)
        XCTAssertTrue(failed)
        store.save([visits[1]], replacing: [])
        store.save([], replacing: [visits[1]])
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        try workspace.activateDemo { try RecentRouteStore.seed(visits, in: $0) }
        XCTAssertEqual(store.load(), visits)
        store.save([visits[0]], replacing: visits)
        await store.finishPendingWrites()
        XCTAssertEqual(store.load(), [visits[0]])
        workspace.deactivateDemo()
        XCTAssertTrue(store.load().isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), damaged)

        try store.clear()
        store.save([visits[2]], replacing: [])
        await store.finishPendingWrites()
        XCTAssertEqual(store.load(), [visits[2]])
    }

    func testUnreadableLegacyVisitsAreKeptUntilOptOut() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let store = RecentRouteStore(workspace: workspace)
        let original = Data("unfinished legacy array".utf8)
        context.defaults.set(original, forKey: legacyKey)
        context.defaults.set(true, forKey: legacyAvailableKey)
        XCTAssertTrue(store.load().isEmpty)
        store.save(DevModeDataset.make(at: now).recentRoutes, replacing: [])
        await store.finishPendingWrites()
        XCTAssertEqual(context.defaults.data(forKey: legacyKey), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: context.file(RecentRouteStore.relativePath).path))
        try store.clearForOptOut(in: context)
        XCTAssertNil(context.defaults.data(forKey: legacyKey))
        XCTAssertTrue(store.load().isEmpty)
    }

    func testAutomaticSummaryWritesDoNotEraseUnreadableHistory() async throws {
        let workspace = try deletionWorkspace()
        let context = workspace.context
        let file = context.file(RecentRouteStore.completedPath)
        let visit = CompletedTrip(id: UUID(), name: "West gate", completedAt: now, elapsed: 100, metres: 210)
        try RecentRouteStore.replaceCompleted([visit], in: context)
        let damaged = Data(try Data(contentsOf: file).dropLast())
        try damaged.write(to: file)
        XCTAssertThrowsError(try RecentRouteStore.loadCompleted(in: context))
        let blocked = expectation(description: "Arrival and pruning both report the unreadable file")
        blocked.expectedFulfillmentCount = 2
        RecentRouteStore.saveCompleted([visit], in: context) { blocked.fulfill() }
        RecentRouteStore.saveCompleted([], in: context) { blocked.fulfill() }
        await fulfillment(of: [blocked], timeout: 5)
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        try RecentRouteStore.replaceCompleted([], in: context)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        RecentRouteStore.saveCompleted([visit], in: context) { XCTFail("Clearing should allow new summaries") }
        XCTAssertEqual(try RecentRouteStore.loadCompleted(in: context), [visit])
    }

    private func deletionWorkspace() throws -> AppDataWorkspace {
        let suite = "recent-route-delete." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let workspace = AppDataWorkspace(personal: defaults, directory: directory, suitePrefix: suite)
        addTeardownBlock {
            workspace.deactivateDemo()
            workspace.context.defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        return workspace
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
