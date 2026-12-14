import Foundation
import XCTest
@testable import SessionPresentation

final class RoadSpeedLimitsTests: XCTestCase {
    private func binary(_ records: [[Int]]) -> Data {
        var data = Data("ELSPRD01".utf8)
        for value: UInt32 in [20261212, 1, 1_296_036_000, 0] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        for value in records.joined() {
            withUnsafeBytes(of: UInt16(truncatingIfNeeded: value).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    private func road(start: Double = 0.0001, end: Double = 0.0039, latitude: Double = 0.001) throws -> RouteTrack {
        try XCTUnwrap(RouteTrack([.init(latitude: latitude, longitude: start), .init(latitude: latitude, longitude: end)]))
    }

    func testCheckedIndexValidatesChangesAndNeverReusesSegmentValues() throws {
        let data = binary([[0, 1000, 4000, 1000, 3600, 3600]])
        let map = try RoadLimitMap(data: data)
        XCTAssertNil(map.checkedIndex(upTo: 23))
        let checked = try XCTUnwrap(map.checkedIndex(upTo: 24))
        let changed = binary([[0, 1000, 4000, 1000, 7200, 7200]])
        let current = try RoadLimitMap(data: changed, previouslyChecked: checked)
        XCTAssertEqual(try current.match(road()).limit(at: 100), 20)
        var bad = data
        bad[20] = 1
        XCTAssertThrowsError(try RoadLimitMap(data: bad, previouslyChecked: checked))
        XCTAssertThrowsError(try RoadLimitMap(data: data.dropLast(), previouslyChecked: checked))
    }

    func testDirectionUnitsAndCoverage() throws {
        let map = try RoadLimitMap(data: binary([[0, 1000, 4000, 1000, 4023, 6437]]))
        let eastbound = try road()
        let east = try map.match(eastbound)
        let west = try map.match(road(start: 0.0039, end: 0.0001))
        XCTAssertEqual(east.mapDate, "2026-12-12")
        XCTAssertEqual(east.zones.count, 1)
        XCTAssertEqual(try XCTUnwrap(east.limit(at: 0)) / 0.44704, 25, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(west.limit(at: 40)) / 0.44704, 40, accuracy: 0.01)
        XCTAssertNil(east.limit(at: eastbound.length + 0.001))
        XCTAssertEqual(east.coverageLabel(length: eastbound.length), "100%")
        XCTAssertEqual(east.coverageLabel(length: eastbound.length * 2.1), "47%")
    }

    func testMismatchedDirectionsWrongRoadsAndAmbiguityAreExcluded() throws {
        let main = [0, 1000, 4000, 1000, 5000, 0]
        let roadMap = try RoadLimitMap(data: binary([main]))
        XCTAssertTrue(try roadMap.match(road(start: 0.0039, end: 0.0001)).zones.isEmpty)
        XCTAssertTrue(try roadMap.match(road(latitude: 0.0011)).zones.isEmpty)
        XCTAssertTrue(try roadMap.match(road(latitude: -0.001)).zones.isEmpty)
        XCTAssertTrue(try roadMap.match(road(end: 0.0003)).zones.isEmpty)
        let crossing = try XCTUnwrap(RouteTrack([.init(latitude: 0.0001, longitude: 0.001),
                                                 .init(latitude: 0.002, longitude: 0.001)]))
        XCTAssertTrue(try roadMap.match(crossing).zones.isEmpty)
        for conflict in [0, 3500] {
            let map = try RoadLimitMap(data: binary([main, [0, 1020, 4000, 1020, conflict, 0]]))
            XCTAssertTrue(try map.match(road()).zones.isEmpty)
        }
        let same = try RoadLimitMap(data: binary([main, main]))
        XCTAssertEqual(try same.match(road()).zones.count, 1)
    }

    func testTruncationAndInvalidOffsetsAreRejected() throws {
        let data = binary([[0, 1000, 4000, 1000, 5250, 4500]])
        for length in 0..<data.count {
            XCTAssertThrowsError(try RoadLimitMap(data: data.prefix(length)))
        }
        for index in [0, 12, 16, 20] {
            var broken = data
            broken[index + 3] = 255
            XCTAssertThrowsError(try RoadLimitMap(data: broken))
        }
    }

    func testRecoveryRetainsMatchedLimitsAndRejectsInconsistentGeometry() throws {
        let trip = fixtureTrip()
        let now = Date()
        var checkpoint = TripCheckpoint(trip: trip, metres: 0, stops: .init(),
            confirmedAt: now, savedAt: now, arrival: .stay)
        let valid = RoadSpeedProfile.Zone(start: 0, end: 35, metresPerSecond: 10)
        checkpoint.roadLimits = RoadSpeedProfile(date: 20261212, zones: [valid])
        let recovered = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        XCTAssertTrue(recovered.isValid)
        XCTAssertEqual(recovered.roadLimits?.limit(at: 12), 10)
        for invalid in [valid, .init(start: 35, end: 1e8, metresPerSecond: 10),
                        .init(start: 35, end: 65, metresPerSecond: 0)] {
            checkpoint.roadLimits = RoadSpeedProfile(date: 20261212, zones: [valid, invalid])
            XCTAssertFalse(checkpoint.isValid)
        }
    }

    func testGapsAndUnmatchedEndsNeverInheritAPreviousSpeed() throws {
        let map = try RoadLimitMap(data: binary([[0, 1000, 1200, 1000, 3600, 3600],
                                                [2500, 1000, 3500, 1000, 7200, 7200]]))
        let track = try road()
        let limits = try map.match(track)
        XCTAssertEqual(limits.zones.count, 2)
        XCTAssertEqual(limits.limit(at: 0), 10)
        XCTAssertNil(limits.limit(at: 170))
        XCTAssertEqual(limits.limit(at: 300), 20)
        XCTAssertNil(limits.limit(at: 410))
        XCTAssertEqual(limits.nextChange(after: 170), limits.zones[1].start)
        XCTAssertEqual(limits.nextChange(after: 410), .infinity)
    }

    func testManualDriveUsesOneTargetAcrossSectionsAndKeepsThePlan() throws {
        let track = try road()
        let original: [RouteTravelSection] = [
            .init(id: UUID(), startMetres: 0, endMetres: 100, mode: .drive, speedMPH: 25),
            .init(id: UUID(), startMetres: 100, endMetres: 200, mode: .drive, speedMPH: 45),
            .init(id: UUID(), startMetres: 200, endMetres: 260, mode: .walk, speedMPH: 3),
            .init(id: UUID(), startMetres: 260, endMetres: track.length, mode: .drive, speedMPH: 30)
        ]
        let manual = try XCTUnwrap(ManualDriveSpeed(mph: 52, sections: original))
        XCTAssertEqual(manual.sections.map(\.speedMPH), [52, 52, 3, 52])
        XCTAssertEqual(manual.sections.map(\.id), original.map(\.id))
        XCTAssertEqual(original.map(\.speedMPH), [25, 45, 3, 30])
        XCTAssertEqual(RouteTravelSection.movementEnd(in: manual.sections, at: 0, length: track.length), 200)
        XCTAssertEqual(RouteTravelSection.movementEnd(in: original, at: 0, length: track.length), 100)
        XCTAssertEqual(manual.speed(fallback: 2, mode: .walk), 2)
        XCTAssertEqual(manual.speed(fallback: 5, mode: .drive), 52 * 0.44704, accuracy: 0.0001)
        XCTAssertEqual(ManualDriveSpeed(mph: 150, sections: [])?.mph, 90)
        XCTAssertNil(ManualDriveSpeed(mph: nil, sections: original))
        XCTAssertNil(ManualDriveSpeed(mph: .nan, sections: original))
        let profile = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 0, end: track.length, metresPerSecond: 5)
        ])
        let cache = RouteTimingCache(), id = UUID()
        for smooth in [true, false] {
            func duration(_ override: ManualDriveSpeed?) -> Double {
                cache.profile(routeID: id, track: track, mode: .drive, speed: 10,
                              smooth: smooth, stops: [], sections: override?.sections ?? original,
                              limits: override == nil ? profile : nil).seconds
            }
            let planned = duration(nil)
            XCTAssertLessThan(duration(manual), planned)
            XCTAssertEqual(duration(nil), planned, accuracy: 0.001)
        }
    }

    func testDriveRecoveryKeepsManualTargetAndOriginalLimitsSeparately() throws {
        let now = Date()
        var checkpoint = TripCheckpoint(trip: fixtureTrip(), metres: 0, stops: .init(),
            confirmedAt: now, savedAt: now, arrival: .stay)
        let old = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        XCTAssertNil(old.manualDriveMPH)
        checkpoint.manualDriveMPH = 40
        XCTAssertFalse(checkpoint.isValid)
        checkpoint.roadLimits = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 0, end: 35, metresPerSecond: 10)
        ])
        let decoded = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        XCTAssertTrue(decoded.isValid)
        XCTAssertEqual(decoded.manualDriveMPH, 40)
        XCTAssertEqual(decoded.roadLimits?.limit(at: 10), 10)
        for invalid in [-1.0, 91.0, .infinity, .nan] {
            checkpoint.manualDriveMPH = invalid
            XCTAssertFalse(checkpoint.isValid)
        }
    }

    func testDriveBrakesBeforeLowerZoneThenAcceleratesToTheChosenCeiling() throws {
        let track = try road(end: 0.025)
        let motion = RouteMotion(track: track)
        let cap = 25 * 0.44704
        let limits = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 700, end: 900, metresPerSecond: cap),
            .init(start: 900, end: 1800, metresPerSecond: 55 * 0.44704)
        ])
        let cruise = 90 * 0.44704
        var metres = 0.0, speed = cruise
        var braked = false, entered = false, accelerated = false
        for _ in 0..<500 where metres < 2100 {
            let target = motion.target(cruise: cruise, position: metres, stopAt: track.length,
                                       mode: .drive, speed: speed, limits: limits)
            let step = RouteMotion.step(speed: speed, target: target, remaining: track.length - metres,
                                        mode: .drive, smooth: true)
            XCTAssertLessThanOrEqual(speed - step.speed, 1.5 + 1e-8)
            XCTAssertLessThanOrEqual(step.speed - speed, 1.1 + 1e-8)
            speed = step.speed
            metres += step.metres
            XCTAssertLessThanOrEqual(speed, cruise)
            XCTAssertGreaterThan(speed, 0)
            if metres < 700 && speed < cruise { braked = true }
            if metres >= 700 && metres < 900 {
                XCTAssertEqual(speed, cap, accuracy: 0.001)
                entered = true
            }
            if metres >= 900 && metres < 1800 {
                XCTAssertLessThanOrEqual(speed, 55 * 0.44704 + 1e-8)
                if speed > cap { accelerated = true }
            }
        }
        XCTAssertTrue(braked && entered && accelerated)
        XCTAssertEqual(motion.target(cruise: 6, position: 750, stopAt: 1200, mode: .drive, limits: limits), 6)
        XCTAssertEqual(motion.target(cruise: 15, position: 750, stopAt: 1200, mode: .cycle, limits: limits), 15)
    }

    func testEstimatesJumpPreviewAndRehearsalUseMatchingProfile() throws {
        let track = try road()
        let limits = RoadSpeedProfile(date: 20261212, zones: [.init(start: 100, end: 300, metresPerSecond: 5)])
        let cache = RouteTimingCache()
        let id = UUID()
        for smooth in [false, true] {
            func estimate(_ profile: RoadSpeedProfile?) -> RouteTimingProfile {
                cache.profile(routeID: id, track: track, mode: .drive, speed: 20, smooth: smooth,
                              stops: [], sections: [], limits: profile)
            }
            let direct = estimate(nil)
            let capped = estimate(limits)
            XCTAssertGreaterThan(capped.seconds, direct.seconds + 15)
            XCTAssertEqual(estimate(nil).seconds, direct.seconds)
            if !smooth { XCTAssertEqual(capped.seconds, track.length / 20 + 30, accuracy: 0.01) }
            let from = try XCTUnwrap(capped.metres(before: 280, leadSeconds: 8))
            XCTAssertGreaterThanOrEqual(from, 240 - 0.01)
            XCTAssertLessThan(from, 250)
        }
        var preview = RouteRehearsal()
        preview.isPlaying = true
        preview.rate = 100
        preview.advance(seconds: 0.25, length: track.length, speed: 20, sections: [], stops: [], mode: .drive, limits: limits)
        XCTAssertEqual(preview.metres, 200, accuracy: 0.01)
    }
}
