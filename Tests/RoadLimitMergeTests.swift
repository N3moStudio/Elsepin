import Foundation
import XCTest
@testable import SessionPresentation

final class RoadLimitMergeTests: XCTestCase {
    private typealias Zone = RoadSpeedProfile.Zone

    private func zone(_ start: Double, _ end: Double, _ speed: Double) -> Zone {
        Zone(start: start, end: end, metresPerSecond: speed)
    }

    private func merged(_ maps: [[Zone]]) -> RoadSpeedProfile? {
        var merge = RoadLimitMerge()
        for map in maps { merge.add(.init(date: 20261212, zones: map)) }
        return merge.profile
    }

    func testCoalescesEqualAdjacentAndOverlappingSegmentsWithoutDoubleCounting() throws {
        let first = [zone(0, 100, 10), zone(170, 200, 12)]
        let second = [zone(35, 140, 10), zone(140, 170, 12)]
        let profile = try XCTUnwrap(merged([first, second, first]))
        XCTAssertEqual(profile.zones, [zone(0, 140, 10), zone(140, 200, 12)])
        XCTAssertEqual(profile.coveredMetres, 200)
        XCTAssertEqual(profile.coverageLabel(length: 200), "100%")
        XCTAssertTrue(profile.isValid(length: 200))
        XCTAssertEqual(merged([second, first])?.zones, profile.zones)
    }

    func testConflictsStayUnknownEvenWhenThirdMapAgreesWithOneSide() {
        let a = [zone(0, 140, 12)]
        let b = [zone(70, 200, 10)]
        let c = [zone(30, 130, 12)]
        let expected = [zone(0, 70, 12), zone(140, 200, 10)]
        for maps in [[a, b, c], [a, c, b], [b, c, a], [b, a, c], [c, a, b], [c, b, a]] {
            XCTAssertEqual(merged(maps)?.zones, expected)
        }
        XCTAssertNil(merged([a, [zone(0, 140, 11)], a]))
    }

    func testPresentationIncludesLeadingInteriorAndTrailingUnknownsWithoutPersistingThem() throws {
        let limits = try XCTUnwrap(merged([[zone(20, 80, 10), zone(130, 180, 12), zone(180, 230, 9)]]))
        let spans = limits.spans(length: 300)
        XCTAssertEqual(spans.map(\.start), [0, 20, 80, 130, 180, 230])
        XCTAssertEqual(spans.map(\.end), [20, 80, 130, 180, 230, 300])
        XCTAssertEqual(spans.map(\.metresPerSecond), [nil, 10, nil, 12, 9, nil])
        XCTAssertEqual(limits.coveredMetres, 160)
        XCTAssertEqual(limits.summary(length: 300), "53% mapped")
        XCTAssertEqual(limits.zones.count, 3)
        XCTAssertEqual(limits.limit(at: 79.99), 10)
        XCTAssertNil(limits.limit(at: 80))
        XCTAssertEqual(limits.target(from: 80, through: 100, cruise: 17) { _, cap in cap }, 17)
        XCTAssertEqual(limits.target(from: 80, through: 100, cruise: 22) { _, cap in cap }, 22)
        XCTAssertEqual(limits.target(from: 130, through: 131, cruise: 22) { _, cap in cap }, 12)
    }

    func testRecoveredGuessesDoNotConstrainTravelOrContributeToCoverage() throws {
        let data = Data("""
        {"id":"11E8F655-C226-472C-8459-4E451568AD81","date":20261212,"zones":[
        {"start":0,"end":120,"metresPerSecond":10,"estimated":true},
        {"start":120,"end":160,"metresPerSecond":9}]}
        """.utf8)
        let limits = try JSONDecoder().decode(RoadSpeedProfile.self, from: data)
        XCTAssertNil(limits.limit(at: 40))
        XCTAssertEqual(limits.zones, [zone(120, 160, 9)])
        XCTAssertEqual(limits.summary(length: 160), "25% mapped")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(limits), as: UTF8.self).contains("estimated"))
    }

    func testWholeKilometreRoundingKeepsPreciseSpeedButNearbyConflictsAreUnknown() {
        let base = [zone(0, 100, 40.0 / 3.6)]
        let precise = [zone(0, 100, 4023.0 / 360)]
        let different = [zone(0, 100, 4024.0 / 360)]
        XCTAssertEqual(merged([base, precise])?.zones, precise)
        XCTAssertEqual(merged([precise, base])?.zones, precise)
        XCTAssertNil(merged([base, precise, different]))
        XCTAssertNil(merged([different, precise, base]))
        XCTAssertNil(merged([base, [zone(0, 100, 4050.0 / 360)]]))
    }

    func testShortRemnantsDiscardedOnlyAfterMergingAndGapsRemain() {
        let a = [zone(0, 120, 12), zone(220, 300, 14)]
        let b = [zone(20, 105, 10)]
        XCTAssertEqual(merged([a, b])?.zones, [zone(220, 300, 14)])
        let c = [zone(120, 150, 12)]
        XCTAssertEqual(merged([a, b, c])?.zones, [zone(105, 150, 12), zone(220, 300, 14)])
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func map(_ folder: URL, _ name: String, start: Int, end: Int,
                     speed: Int, key: UInt32 = 1_296_036_000, date: UInt32 = 20261212,
                     estimated: Bool = false) throws -> URL {
        var data = Data((estimated ? "ELSEST01" : "ELSPRD01").utf8)
        for field in [date, 1, key, 0] {
            withUnsafeBytes(of: field.littleEndian) { data.append(contentsOf: $0) }
        }
        for field in [start, 1000, end, 1000, speed, speed] {
            withUnsafeBytes(of: UInt16(truncatingIfNeeded: field).littleEndian) { data.append(contentsOf: $0) }
        }
        let url = folder.appendingPathComponent(name + ".elspeeds")
        try data.write(to: url)
        return url
    }

    private func route() throws -> RouteTrack {
        try XCTUnwrap(RouteTrack([.init(latitude: 0.001, longitude: 0.0001),
                                  .init(latitude: 0.001, longitude: 0.0039)]))
    }

    func testFilesAcrossBorderMatchThenReloadWithoutOriginalsAndDoNotLeakToDemo() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = AppDataWorkspace(personal: .standard, directory: root, key: UUID().uuidString)
        let store = RoadLimitFiles(workspace: workspace.context, directory: root)
        let demo = AppDataWorkspace.Context(id: UUID(), defaults: .standard, directory: root)
        let a = try map(root, "first", start: 0, end: 2000, speed: 3600)
        let b = try map(root, "next", start: 2000, end: 4000, speed: 7200, date: 20260201)
        let outside = try map(root, "elsewhere", start: 0, end: 4000, speed: 5400, key: 50, date: 20180101)
        let result = try await store.match(route(), importing: [outside, b, a])
        let profile = try XCTUnwrap(result)
        XCTAssertEqual(profile.date, 20260201)
        XCTAssertEqual(profile.zones.count, 2)
        XCTAssertEqual(profile.limit(at: 5), 10)
        XCTAssertEqual(profile.limit(at: 410), 20)
        XCTAssertEqual(store.savedCount, 3)
        for file in [outside, b, a] { try FileManager.default.removeItem(at: file) }
        let reused = try await store.match(route(), importing: nil)
        XCTAssertEqual(reused?.zones, profile.zones)
        XCTAssertEqual(RoadLimitFiles(workspace: demo, directory: root).savedCount, 0)
        try store.clear()
        XCTAssertEqual(store.savedCount, 0)
    }

    @MainActor
    func testLeavingDemoRemovesOnlyItsCopiesAndRejectsLatePickerResults() async throws {
        let root = try folder()
        let suite = "road-workspace." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let workspace = AppDataWorkspace(personal: defaults, directory: root, suitePrefix: suite)
        defer {
            workspace.deactivateDemo()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let personal = RoadLimitFiles(workspace: workspace.context, directory: root)
        let track = try route()
        let a = try map(root, "personal-file", start: 0, end: 4000, speed: 3600)
        let b = try map(root, "demo-file", start: 0, end: 4000, speed: 7200)
        let personalLimits = try await personal.match(track, importing: [a])
        XCTAssertEqual(personalLimits?.limit(at: 20), 10)
        let downloads = root.appendingPathComponent("RoadMaps")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let region = try map(downloads, "region", start: 0, end: 4000, speed: 5400)
        let original = try Data(contentsOf: b)
        try workspace.activateDemo { _ in }
        let demo = workspace.context
        let stem = "Elsepin-Roads-" + (try XCTUnwrap(demo.id)).uuidString
        let demoFiles = RoadLimitFiles(workspace: demo, directory: root)
        let demoLimits = try await demoFiles.match(track, importing: [b])
        XCTAssertEqual(demoLimits?.limit(at: 20), 20)
        let legacy = try map(root, stem, start: 0, end: 4000, speed: 7200)

        let blocked = try await workspace.deactivateDemoIfSafe(cacheDirectory: root) { false }
        XCTAssertFalse(blocked)
        XCTAssertEqual(workspace.context.id, demo.id)
        let kept = try await demoFiles.match(track, importing: nil)
        XCTAssertEqual(kept?.zones, demoLimits?.zones)

        let switched = try await workspace.deactivateDemoIfSafe(cacheDirectory: root) { true }
        XCTAssertTrue(switched)
        XCTAssertFalse(workspace.isDemo)
        // A dismissed picker may build a new store from its captured context.
        do {
            _ = try await RoadLimitFiles(workspace: demo, directory: root).match(track, importing: [b])
            XCTFail("A late import must not recreate the retired demo cache")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(stem).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(try Data(contentsOf: b), original)
        XCTAssertEqual(try RoadLimitFiles.matchDownloads(track, urls: [region])?.limit(at: 20), 15)
        let relaunched = AppDataWorkspace(personal: defaults, directory: root, suitePrefix: suite)
        XCTAssertFalse(relaunched.isDemo)
        let reopened = try await RoadLimitFiles(workspace: relaunched.context, directory: root).match(track, importing: nil)
        XCTAssertEqual(reopened?.zones, personalLimits?.zones)
    }

    func testSavedMatchReclaimsOnlyAbandonedCopiesWithAValidManifest() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = AppDataWorkspace(personal: .standard, directory: root, key: UUID().uuidString)
        let store = RoadLimitFiles(workspace: workspace.context, directory: root)
        let original = try map(root, "source", start: 0, end: 4000, speed: 3600)
        let track = try route()
        let expected = try await store.match(track, importing: [original])
        XCTAssertEqual(expected?.limit(at: 20), 10)
        let cache = root.appendingPathComponent("Elsepin-Roads-personal")
        let manifest = cache.appendingPathComponent("selected.json")
        let saved = try Data(contentsOf: manifest)
        let legacy = try map(root, "Elsepin-Roads-personal", start: 0, end: 4000, speed: 5400)
        let abandoned = cache.appendingPathComponent(UUID().uuidString)
        let unknown = cache.appendingPathComponent(UUID().uuidString)
        let link = cache.appendingPathComponent(UUID().uuidString)
        let files = FileManager.default
        try files.createDirectory(at: abandoned, withIntermediateDirectories: false)
        try files.createDirectory(at: unknown, withIntermediateDirectories: false)
        try files.copyItem(at: original, to: abandoned.appendingPathComponent("0.elspeeds"))
        let other = try map(unknown, "other", start: 0, end: 4000, speed: 7200)
        try files.createSymbolicLink(at: link, withDestinationURL: unknown)

        try Data("broken".utf8).write(to: manifest)
        do {
            _ = try await store.match(track, importing: nil)
            XCTFail("A damaged manifest cannot identify the active selection")
        } catch is DecodingError {}
        XCTAssertTrue(files.fileExists(atPath: abandoned.path))
        try saved.write(to: manifest)
        let matched = try await store.match(track, importing: nil)
        XCTAssertEqual(matched?.zones, expected?.zones)
        XCTAssertFalse(files.fileExists(atPath: abandoned.path))
        for protected in [original, legacy, link, other] {
            XCTAssertTrue(files.fileExists(atPath: protected.path))
        }
        XCTAssertEqual(try Data(contentsOf: manifest), saved)
        let reloaded = try await store.match(track, importing: nil)
        XCTAssertEqual(reloaded?.zones, expected?.zones)
    }

    func testCrossCountryDriveKeepsBothDistantRegionsWhenReopenedOffline() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        let track = try XCTUnwrap(RouteTrack([.init(latitude: 0.001, longitude: 0.0001),
                                              .init(latitude: 0.001, longitude: 45.0049)]))
        XCTAssertGreaterThan(track.length, 5_000_000)
        let west = try map(root, "west", start: 0, end: 5000, speed: 3600)
        let east = try map(root, "east", start: 0, end: 5000, speed: 7200, key: 1_296_045_000)
        let matched = try await store.match(track, importing: [east, west])
        let result = try XCTUnwrap(matched)
        XCTAssertTrue(result.isValid(length: track.length))
        XCTAssertEqual(result.zones.count, 2)
        XCTAssertEqual(result.limit(at: 100), 10)
        XCTAssertEqual(result.limit(at: track.length - 100), 20)
        XCTAssertNil(result.limit(at: track.length / 2))
        XCTAssertEqual(result.missingStretches(length: track.length).count, 1)
        XCTAssertEqual(result.coverageLabel(length: track.length), "<1%")
        for url in [west, east] { try FileManager.default.removeItem(at: url) }
        let reopened = try await store.match(track, importing: nil)
        XCTAssertEqual(reopened?.zones, result.zones)
    }

    func testOfflineLibraryRematchesSavedDriveAndRecoveryKeepsLimitsAfterMapsAreRemoved() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = AppDataWorkspace.shared.context
        let maps = RoadLimitFiles(workspace: workspace, directory: root)
        let west = try map(root, "west", start: 0, end: 5000, speed: 3600)
        let east = try map(root, "east", start: 0, end: 5000, speed: 7200, key: 1_296_036_002)
        // A bend in the unmapped gap makes a straight-line replacement detectable.
        let track = try XCTUnwrap(RouteTrack([.init(latitude: 0.001, longitude: 0.0001),
                                              .init(latitude: 0.001, longitude: 0.0049),
                                              .init(latitude: 0.003, longitude: 0.0075),
                                              .init(latitude: 0.001, longitude: 0.0101),
                                              .init(latitude: 0.001, longitude: 0.0149)]))
        let stop = RouteStop(name: "Bend", metres: track.cumulative[2], waitSeconds: 45)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let trip = SavedTrip(name: "Across regions", mode: .drive, speedMPH: 35, smoothMovement: true,
            originName: "West", destinationName: "East", points: track.points, source: .apple(.driving),
            instructions: [], stops: [stop], calculatedAt: date, savedAt: date)
        let limits = try XCTUnwrap(RoadLimitFiles.matchDownloads(track, urls: [west, east]))
        XCTAssertEqual(limits.limit(at: 100), 10)
        XCTAssertNil(limits.limit(at: stop.metres))
        XCTAssertEqual(limits.limit(at: track.length - 100), 20)
        let imported = try await maps.match(track, importing: [west, east])
        XCTAssertEqual(imported?.zones, limits.zones)

        let file = root.appendingPathComponent("Trips.json")
        var gate = TripLibraryLoadGate(workspaceGeneration: workspace.generation, file: file)
        let load = try XCTUnwrap(gate.begin(currentWorkspace: workspace.generation))
        XCTAssertNil(try TripLibraryDocument.read(from: file))
        XCTAssertTrue(gate.finish(load, loaded: try TripFileRevision.at(file), currentWorkspace: workspace.generation))
        try gate.persist(TripLibraryDocument(trips: [trip]), currentWorkspace: workspace.generation)
        for url in [west, east] { try FileManager.default.removeItem(at: url) }

        // The library stores the path and waits. Matching the saved path uses local copies.
        let saved = try XCTUnwrap(TripLibraryDocument.read(from: file)?.trips.first)
        XCTAssertEqual(saved, trip)
        let reopened = try XCTUnwrap(saved.validatedTrack)
        let local = RoadLimitFiles(workspace: workspace, directory: root)
        let rematched = try await local.match(reopened, importing: nil)
        XCTAssertEqual(rematched?.zones, limits.zones)
        var progress = RouteStopProgress()
        progress.arrive(stop)
        progress.tick(0.5)
        let recovery = root.appendingPathComponent("Checkpoint.json")
        let checkpoint = TripCheckpoint(trip: saved, metres: stop.metres, stops: progress,
            confirmedAt: date, savedAt: date, arrival: .stay, roadLimits: rematched)
        try JSONEncoder().encode(checkpoint).write(to: recovery, options: .atomic)
        try local.clear()
        XCTAssertEqual(local.savedCount, 0)

        // Only the interrupted journey carries its own matched speed profile.
        let restored = try JSONDecoder().decode(TripCheckpoint.self, from: Data(contentsOf: recovery))
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.trip, trip)
        XCTAssertEqual(restored.roadLimits?.zones, limits.zones)
        XCTAssertEqual(restored.stops.currentID, stop.id)
        XCTAssertEqual(restored.stops.remainingSeconds, 44.5)
        var requests = [RouteNetwork]()
        do {
            let _: [RoutePoint] = try await RouteDirectionsPolicy.calculate(mode: saved.mode,
                preferWalkingPaths: false, isMissingPath: { _ in false }) { network, _ in
                requests.append(network)
                throw URLError(.notConnectedToInternet)
            }
            XCTFail("Unavailable directions must not supply a replacement path")
        } catch let failure as URLError {
            XCTAssertEqual(failure.code, .notConnectedToInternet)
        }
        XCTAssertEqual(requests, [.driving])
        XCTAssertEqual(try TripLibraryDocument.read(from: file)?.trips, [trip])
    }

    func testFailedSelectionKeepsPreviousMapAndLeavesNoPartialCache() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        let a = try map(root, "first", start: 0, end: 4000, speed: 3600)
        let b = try map(root, "next", start: 0, end: 4000, speed: 7200)
        let bad = root.appendingPathComponent("broken")
        try Data(repeating: 2, count: 40).write(to: bad)
        let previous = try await store.match(route(), importing: [a])
        let conflict = try await store.match(route(), importing: [b, a])
        XCTAssertNil(conflict)
        do {
            _ = try await store.match(route(), importing: [b, bad])
            XCTFail("Should reject corrupt files")
        } catch RoadLimitMap.Problem.invalidFile {}
        do {
            _ = try await store.match(route(), importing: Array(repeating: a, count: 129))
            XCTFail("Should reject too many files")
        } catch RoadLimitFiles.Problem.selectionSize {}
        let reloaded = try await store.match(route(), importing: nil)
        XCTAssertEqual(reloaded?.zones, previous?.zones)
        XCTAssertEqual(store.savedCount, 1)
        let copyCount = FileManager.default.enumerator(atPath: root.path)?.allObjects
            .compactMap { $0 as? String }.filter { $0.hasSuffix(".elspeeds") }.count
        XCTAssertEqual(copyCount, 3)
        try store.clear()
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
    }

    func testCancellationAndAggregateSizeLimitLeaveTheCacheUnchanged() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        let a = try map(root, "first", start: 0, end: 4000, speed: 3600)
        let b = try map(root, "second", start: 0, end: 4000, speed: 7200)
        let track = try route()
        let expected = try await store.match(track, importing: [a])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.match(track, importing: [b])
        }
        do {
            _ = try await task.value
            XCTFail("A canceled import should not publish")
        } catch is CancellationError {}
        let sparse = try FileHandle(forWritingTo: b)
        try sparse.truncate(atOffset: UInt64(RoadLimitMap.maximumBytes))
        try sparse.close()
        do {
            _ = try await store.match(track, importing: Array(repeating: b, count: 17))
            XCTFail("Selections above 4 GiB must be rejected before copying")
        } catch RoadLimitFiles.Problem.selectionSize {}
        let reloaded = try await store.match(track, importing: nil)
        XCTAssertEqual(reloaded?.zones, expected?.zones)
    }

    func testMixedSelectionCachesOnlyRecordedSpeedsAndRejectsEstimatesAlone() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        let a = try map(root, "mapped", start: 1000, end: 3000, speed: 3600)
        let b = try map(root, "estimated", start: 0, end: 4000, speed: 7200, estimated: true)
        let track = try route()
        let first = try await store.match(track, importing: [b, a])
        let profile = try XCTUnwrap(first)
        XCTAssertEqual(store.savedCount, 1)
        XCTAssertNil(profile.limit(at: 10))
        XCTAssertEqual(profile.limit(at: 200), 10)
        XCTAssertNil(profile.limit(at: 400))
        XCTAssertTrue(profile.isValid(length: track.length))
        do {
            _ = try await store.match(track, importing: [b])
            XCTFail("Guesses cannot replace a usable selection")
        } catch RoadLimitMap.Problem.estimatesOnly {}
        let reloaded = try await store.match(track, importing: nil)
        XCTAssertEqual(reloaded?.zones, profile.zones)
    }

    func testSavedExtentsSkipDistantFilesAndLegacyManifestRevalidates() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = AppDataWorkspace(personal: .standard, directory: root, key: UUID().uuidString)
        let store = RoadLimitFiles(workspace: workspace.context, directory: root)
        let local = try map(root, "near", start: 0, end: 4000, speed: 3600)
        let distant = try map(root, "far", start: 0, end: 4000, speed: 7200, key: 1_296_037_000)
        let first = try await store.match(route(), importing: [local, distant])
        let cache = root.appendingPathComponent("Elsepin-Roads-personal")
        let manifest = cache.appendingPathComponent("selected.json")
        var selection = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
        let id = try XCTUnwrap(selection["id"] as? String)
        let second = cache.appendingPathComponent(id).appendingPathComponent("1.elspeeds")
        try FileManager.default.removeItem(at: second)
        let orphan = cache.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: false)
        let copy = orphan.appendingPathComponent("0.elspeeds")
        try FileManager.default.copyItem(at: distant, to: copy)
        let nearby = try await store.match(route(), importing: nil)
        XCTAssertEqual(first?.zones, nearby?.zones)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path),
                      "Incomplete selections must leave other copies untouched")
        let far = try XCTUnwrap(RouteTrack([.init(latitude: 0.001, longitude: 5.0001),
                                            .init(latitude: 0.001, longitude: 5.0039)]))
        do {
            _ = try await store.match(far, importing: nil)
            XCTFail("A missing relevant file must be detected")
        } catch RoadLimitFiles.Problem.missingMap {}
        try FileManager.default.copyItem(at: distant, to: second)
        selection.removeValue(forKey: "extents")
        try JSONSerialization.data(withJSONObject: selection).write(to: manifest)
        let legacy = try await store.match(far, importing: nil)
        XCTAssertEqual(legacy?.limit(at: 30), 20)
    }

    func testFiftyStateSelectionReloadsOnlyRelevantMatches() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        var maps = try (0..<49).map { i in
            try map(root, "other-\(i)", start: 0, end: 4000, speed: 3600, key: UInt32(1000 + i))
        }
        maps.append(try map(root, "first", start: 0, end: 4000, speed: 7200))
        let result = try await store.match(route(), importing: maps)
        XCTAssertEqual(result?.limit(at: 40), 20)
        XCTAssertEqual(store.savedCount, 50)
        let reloaded = try await store.match(route(), importing: nil)
        XCTAssertEqual(reloaded?.zones, result?.zones)
    }

    func testLegacySingleCacheLoadsAndIsRetiredOnlyAfterSuccessfulReplacement() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = AppDataWorkspace(personal: .standard, directory: root, key: UUID().uuidString)
        let store = RoadLimitFiles(workspace: workspace.context, directory: root)
        let original = try map(root, "Elsepin-Roads-personal", start: 0, end: 4000, speed: 3600)
        let old = try await store.match(route(), importing: nil)
        XCTAssertEqual(old?.limit(at: 40), 10)
        XCTAssertEqual(store.savedCount, 1)
        let replacement = try map(root, "second", start: 0, end: 4000, speed: 7200)
        let updated = try await store.match(route(), importing: [replacement])
        XCTAssertEqual(updated?.limit(at: 40), 20)
        XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
        let reload = try await store.match(route(), importing: nil)
        XCTAssertEqual(reload?.limit(at: 40), 20)
    }

    func testCrossingInternationalDateLineStillMatchesBothSides() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RoadLimitFiles(workspace: AppDataWorkspace.shared.context, directory: root)
        let track = try XCTUnwrap(RouteTrack([.init(latitude: 0.001, longitude: 179.998),
                                              .init(latitude: 0.001, longitude: -179.998)]))
        let a = try map(root, "east", start: 3000, end: 5000, speed: 3600, key: 1_296_071_999)
        let b = try map(root, "west", start: 0, end: 2000, speed: 7200, key: 1_296_000_000)
        let result = try await store.match(track, importing: [a, b])
        XCTAssertEqual(result?.limit(at: 10), 10)
        XCTAssertEqual(result?.limit(at: 430), 20)
    }
}
