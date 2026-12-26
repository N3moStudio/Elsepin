import Foundation
import XCTest
@testable import SessionPresentation

final class CheckpointValidationTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1000)

    private func checkpoint(_ trip: SavedTrip = fixtureTrip()) -> TripCheckpoint {
        TripCheckpoint(trip: trip, metres: 0, stops: RouteStopProgress(),
                       confirmedAt: date, savedAt: date, arrival: .stay)
    }

    func testFixedDriveWithoutMapPreservesThePlanAndLegacyValidation() throws {
        var value = checkpoint()
        value.trip.mode = .drive
        value.trip.speedMPH = 31
        let original = value.trip
        var cache = TripCheckpoint.ValidationCache()
        XCTAssertTrue(cache.accepts(value))
        value.manualDriveMPH = 47
        XCTAssertFalse(cache.accepts(value), "The original field requires mapped limits")
        value.activeDriveMPH = 47
        XCTAssertTrue(cache.accepts(value))
        XCTAssertNil(value.manualDriveMPH)
        XCTAssertEqual(value.unmappedDriveMPH, 47)
        var restored = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(value))
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.activeDriveMPH, 47)
        restored.activeDriveMPH = nil
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.trip, original)
        XCTAssertNil(restored.activeDriveMPH)
        for invalid in [0.0, 91, .nan, .infinity] {
            value.unmappedDriveMPH = invalid
            XCTAssertFalse(cache.accepts(value))
        }
        value.unmappedDriveMPH = 47
        value.roadLimits = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 0, end: 35, metresPerSecond: 10)
        ])
        XCTAssertFalse(cache.accepts(value), "A map-backed drive must use the original field")
        value.manualDriveMPH = 47
        XCTAssertFalse(cache.accepts(value), "Conflicting fields cannot be recovered")
        value.activeDriveMPH = 47
        XCTAssertTrue(cache.accepts(value))
        XCTAssertEqual(value.manualDriveMPH, 47)
        XCTAssertNil(value.unmappedDriveMPH)
    }

    func testFixedDriveSurvivesWalkingLegWithoutReplacingCustomGapOrSectionSpeeds() throws {
        var value = checkpoint()
        value.activeDriveMPH = 43
        XCTAssertFalse(value.isValid, "No driving leg")
        let length = try XCTUnwrap(value.trip.validatedTrack?.length)
        let sections: [RouteTravelSection] = [
            .init(id: UUID(), startMetres: 0, endMetres: 100, mode: .walk, speedMPH: 3),
            .init(id: UUID(), startMetres: 100, endMetres: 200, mode: .drive, speedMPH: 31),
            .init(id: UUID(), startMetres: 200, endMetres: length, mode: .drive, speedMPH: 51)
        ]
        value.trip.mode = .walk
        value.trip.speedMPH = 3
        value.trip.travelSections = sections
        value.roadLimits = try XCTUnwrap(RoadSpeedProfile.unmapped.settingPartMPH(
            19, for: .init(start: 120, end: 150, metresPerSecond: nil), length: length))
        let data = try JSONEncoder().encode(value)
        var restored = try JSONDecoder().decode(TripCheckpoint.self, from: data)
        XCTAssertTrue(restored.isValid)
        let planned = try XCTUnwrap(restored.trip.travelSections)
        let fixed = try XCTUnwrap(ManualDriveSpeed(mph: restored.activeDriveMPH, sections: planned))
        XCTAssertEqual(fixed.sections.map(\.speedMPH), [3, 43, 43])
        restored.activeDriveMPH = nil
        XCTAssertEqual(restored.trip.travelSections, sections)
        XCTAssertEqual(restored.roadLimits?.stretchMPH(at: 130), 19)
        XCTAssertTrue(restored.isValid)
    }

    func testCheckpointStillRequiresTheCompleteSavedTripValidation() {
        let invalidTrips: [(String, (inout SavedTrip) -> Void)] = [
            ("version", { $0.version = 2 }),
            ("blank name", { $0.name = "  " }),
            ("invalid folder", { $0.folder = "" }),
            ("nonfinite speed", { $0.speedMPH = .nan }),
            ("speed outside mode", { $0.speedMPH = 90 }),
            ("invalid point", { $0.points[0] = RoutePoint(latitude: .infinity, longitude: 0) }),
            ("degenerate path", { $0.points = Array(repeating: $0.points[0], count: 2) }),
            ("stop beyond route", { $0.stops = [RouteStop(name: "Wait", metres: 100_000, waitSeconds: 10)] }),
            ("unordered stops", { $0.stops = [RouteStop(name: "Later", metres: 20, waitSeconds: 10),
                                              RouteStop(name: "Earlier", metres: 10, waitSeconds: 10)] }),
            ("duplicate stops", {
                let stop = RouteStop(name: "Wait", metres: 10, waitSeconds: 10)
                $0.stops = [stop, stop]
            }),
            ("instruction beyond route", {
                $0.instructions = [RouteInstruction(id: 0, text: "Continue", endDistance: 100_000)]
            })
        ]
        XCTAssertTrue(checkpoint().isValid)
        for (label, invalidate) in invalidTrips {
            var trip = fixtureTrip()
            invalidate(&trip)
            XCTAssertFalse(checkpoint(trip).isValid, label)
        }
    }

    func testMovingCheckpointsReuseBoundsUntilTheTripChanges() throws {
        var cache = TripCheckpoint.ValidationCache()
        var value = checkpoint()
        let length = try XCTUnwrap(value.trip.validatedTrack?.length)
        XCTAssertNil(cache.cachedLength(for: value.trip))
        XCTAssertTrue(cache.accepts(value))
        for step in 1...30 {
            value.metres = length * (Double(step) / 30)
            value.confirmedAt = date.addingTimeInterval(10 * Double(step))
            value.savedAt = value.confirmedAt
            value.trip.savedAt = value.savedAt
            value.trip.id = UUID()
            XCTAssertEqual(cache.cachedLength(for: value.trip), length)
            XCTAssertTrue(cache.accepts(value))
        }

        let original = value.trip
        value.trip.speedMPH = .infinity
        XCTAssertNil(cache.cachedLength(for: value.trip))
        XCTAssertFalse(cache.accepts(value))
        value.trip = original
        value.trip.points[1] = RoutePoint(latitude: 40.001, longitude: -75)
        XCTAssertNil(cache.cachedLength(for: value.trip))
        XCTAssertFalse(cache.accepts(value), "The old distance exceeds the edited route")
        value.metres = 5
        XCTAssertTrue(cache.accepts(value))
        XCTAssertNil(cache.cachedLength(for: original), "Only the current route is retained")
        XCTAssertEqual(cache.cachedLength(for: value.trip), value.trip.validatedTrack?.length)
    }

    func testCachedRouteStillValidatesEachProgressSnapshot() {
        var cache = TripCheckpoint.ValidationCache()
        let baseline = checkpoint()
        XCTAssertTrue(cache.accepts(baseline))
        let changes: [(inout TripCheckpoint) -> Void] = [
            { $0.version = 2 },
            { $0.metres = .nan },
            { $0.metres = -1 },
            { $0.confirmedAt = $0.savedAt.addingTimeInterval(1) },
            { $0.savedAt = Date(timeIntervalSince1970: .infinity) },
            { $0.stops.arrive(RouteStop(name: "Unknown", metres: 0, waitSeconds: 5)) },
            { $0.manualDriveMPH = 40 },
            { $0.roadLimits = RoadSpeedProfile(date: 20261212, zones: [
                .init(start: 0, end: 1e8, metresPerSecond: 10)
            ]) }
        ]
        for change in changes {
            var value = baseline
            change(&value)
            XCTAssertNotNil(cache.cachedLength(for: value.trip))
            XCTAssertFalse(value.isValid)
            XCTAssertFalse(cache.accepts(value))
        }
        XCTAssertTrue(cache.accepts(baseline))
    }

    func testCleanedTrackBoundsAndCheckpointDatesStayStrict() throws {
        var trip = fixtureTrip()
        trip.points.insert(trip.points[0], at: 0)
        let track = try XCTUnwrap(trip.validatedTrack)
        var value = checkpoint(trip)
        XCTAssertTrue(value.isValid)
        value.metres = track.length
        XCTAssertTrue(value.isValid)
        for metres in [-Double.leastNonzeroMagnitude, track.length.nextUp, .nan, .infinity] {
            value.metres = metres
            XCTAssertFalse(value.isValid)
        }
        value = checkpoint(trip)
        value.version = 2
        XCTAssertFalse(value.isValid)
        value = checkpoint(trip)
        value.confirmedAt = date.addingTimeInterval(1)
        XCTAssertFalse(value.isValid)
        value = checkpoint(trip)
        value.confirmedAt = Date(timeIntervalSince1970: .infinity)
        XCTAssertFalse(value.isValid)
        value = checkpoint(trip)
        value.savedAt = Date(timeIntervalSince1970: .nan)
        XCTAssertFalse(value.isValid)
    }

    func testMatchedCheckpointValidationBenchmark() throws {
        // Same immutable input and process; alternate order to limit warm-up/order bias.
        // These timings are diagnostics, not a device launch or battery claim.
        for count in [2_000, 80_000] {
            var trip = fixtureTrip()
            trip.points = (0..<count).map { index in
                RoutePoint(latitude: 40.77 + sin(Double(index) * 0.015) * 0.0001,
                           longitude: -73.98 + Double(index) * 0.000001)
            }
            let track = try XCTUnwrap(trip.validatedTrack)
            var value = checkpoint(trip)
            for _ in 0..<3 {
                XCTAssertTrue(legacyValidation(value))
                XCTAssertTrue(currentValidation(value))
            }
            var legacy: [Double] = [], current: [Double] = []
            var accepted = 0
            for sample in 0..<31 {
                value.metres = track.length * Double(sample) / 31
                func collectLegacy() {
                    let result = timed { legacyValidation(value) }
                    legacy.append(result.microseconds)
                    accepted += result.accepted ? 1 : 0
                }
                func collectCurrent() {
                    let result = timed { currentValidation(value) }
                    current.append(result.microseconds)
                    accepted += result.accepted ? 1 : 0
                }
                if sample.isMultiple(of: 2) {
                    collectLegacy(); collectCurrent()
                } else {
                    collectCurrent(); collectLegacy()
                }
            }
            XCTAssertEqual(accepted, 62)
            legacy.sort(); current.sort()
            func format(_ value: Double) -> String { String(format: "%.3f", value) }
            print("RESPONSIVENESS_BENCHMARK checkpoint points=\(count) samples=31 legacy_p50_us=\(format(legacy[15])) current_p50_us=\(format(current[15])) legacy_p95_us=\(format(legacy[29])) current_p95_us=\(format(current[29]))")
        }
    }

    private func timed(_ validation: () -> Bool) -> (microseconds: Double, accepted: Bool) {
        let start = ProcessInfo.processInfo.systemUptime
        let accepted = validation()
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        return (elapsed * 1_000_000, accepted)
    }

    @inline(never)
    private func currentValidation(_ checkpoint: TripCheckpoint) -> Bool {
        checkpoint.isValid
    }

    /// Frozen pre-optimization implementation, retained only for the matched benchmark.
    @inline(never)
    private func legacyValidation(_ checkpoint: TripCheckpoint) -> Bool {
        guard checkpoint.version == 1, checkpoint.trip.isValid,
              let track = RouteTrack(checkpoint.trip.points),
              checkpoint.metres.isFinite, (0...track.length).contains(checkpoint.metres),
              checkpoint.confirmedAt.timeIntervalSince1970.isFinite,
              checkpoint.savedAt.timeIntervalSince1970.isFinite,
              checkpoint.confirmedAt <= checkpoint.savedAt else { return false }
        return checkpoint.stops.isValid(for: checkpoint.trip.stops, at: checkpoint.metres)
    }
}
