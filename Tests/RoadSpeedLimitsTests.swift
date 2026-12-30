import Foundation
import XCTest
@testable import SessionPresentation

final class RoadSpeedLimitsTests: XCTestCase {
    func testRestoreReclassifiesAnExplicitSectionWhenALiveStopSplitsIt() throws {
        let profile = RoadSpeedProfile(date: 20260810, zones: [
            .init(start: 0, end: 40, metresPerSecond: SpeedConversion.metresPerSecond(mph: 25)),
            .init(start: 40, end: 100, metresPerSecond: SpeedConversion.metresPerSecond(mph: 55))
        ])
        let section = RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 100, mode: .drive, speedMPH: 40)
        func street(_ stops: [Double]) -> Bool {
            profile.variesWithinDrivingLeg(sections: [section], stops: stops, length: 100, fallbackMPH: 0)
        }
        XCTAssertTrue(street([]))
        XCTAssertFalse(street([40]))
        XCTAssertFalse(street([0, 20, 40, 40, 100]))
        XCTAssertTrue(street([39.99]))
        XCTAssertTrue(street([40.01]))
        XCTAssertTrue(street([20, 70]))
        let manual = RouteTravelSection(id: section.id, startMetres: 0, endMetres: 100, mode: .drive, speedMPH: 20)
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: [manual], stops: [], length: 100, fallbackMPH: 0))
    }

    func testRestoreStillFindsChangesInsideLaterDriveAndCustomStretches() throws {
        let profile = try XCTUnwrap(RoadSpeedProfile.unmapped.settingPartMPH(19, for:
            .init(start: 65, end: 85, metresPerSecond: nil), length: 100))
        let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 25, mode: .drive, speedMPH: 43),
                        RouteTravelSection(id: UUID(), startMetres: 25, endMetres: 50, mode: .walk, speedMPH: 3),
                        RouteTravelSection(id: UUID(), startMetres: 50, endMetres: 100, mode: .drive, speedMPH: 45)]
        XCTAssertTrue(profile.variesWithinDrivingLeg(sections: sections, stops: [10, 25, 50, 65], length: 100, fallbackMPH: 0))
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: sections, stops: [10, 25, 50, 65, 85], length: 100, fallbackMPH: 0))
        XCTAssertTrue(profile.variesWithinDrivingLeg(sections: sections, stops: [85], length: 100, fallbackMPH: 0))
    }

    func testRestoreNamesStreetChangesOnlyInsideDrivingLegs() throws {
        let profile = RoadSpeedProfile(date: 20260810, zones: [
            .init(start: 0, end: 40, metresPerSecond: SpeedConversion.metresPerSecond(mph: 25)),
            .init(start: 40, end: 100, metresPerSecond: SpeedConversion.metresPerSecond(mph: 35))
        ])
        let legs = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 40, mode: .drive, speedMPH: 42),
                    RouteTravelSection(id: UUID(), startMetres: 40, endMetres: 100, mode: .drive, speedMPH: 51)]
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: legs, stops: [40], length: 100, fallbackMPH: 42))
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: [], stops: [40], length: 100, fallbackMPH: 42))
        XCTAssertTrue(profile.variesWithinDrivingLeg(sections: [], stops: [60], length: 100, fallbackMPH: 42))
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: [], stops: [], length: 100, fallbackMPH: 20))
        var mixed = legs
        mixed[0].endMetres = 60
        mixed[1].startMetres = 60
        XCTAssertTrue(profile.variesWithinDrivingLeg(sections: mixed, stops: [60], length: 100, fallbackMPH: 42))
        mixed[0].mode = .walk
        XCTAssertFalse(profile.variesWithinDrivingLeg(sections: mixed, stops: [60], length: 100, fallbackMPH: 42))
    }

    func testRestoreRecognizesCustomGapInsideLegWithoutInventingStreetChanges() throws {
        let empty = RoadSpeedProfile.unmapped
        let plan = try XCTUnwrap(empty.settingPartMPH(19, for: .init(start: 20, end: 50, metresPerSecond: nil), length: 100))
        XCTAssertTrue(plan.variesWithinDrivingLeg(sections: [], stops: [], length: 100, fallbackMPH: 42))
        XCTAssertFalse(plan.variesWithinDrivingLeg(sections: [], stops: [20, 50], length: 100, fallbackMPH: 42))
        XCTAssertFalse(plan.variesWithinDrivingLeg(sections: [], stops: [], length: 100, fallbackMPH: 19))
    }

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

    func testShortGapSuggestionRequiresMatchingLimitsOnBothSidesAndNeverChangesCoverage() throws {
        let mph = 4023.0 / 360
        let known = RoadSpeedProfile(date: 20261224, zones: [
            .init(start: 10, end: 60, metresPerSecond: mph),
            .init(start: 160, end: 200, metresPerSecond: mph),
            .init(start: 300, end: 350, metresPerSecond: 12),
            .init(start: 650, end: 700, metresPerSecond: 12)
        ])
        let gaps = known.missingStretches(length: 800)
        let estimates = gaps.map { known.suggestedMPH(for: $0, length: 800) }
        XCTAssertEqual(estimates, [nil, 25, nil, nil, nil])
        XCTAssertNil(known.suggestedMPH(for: .init(start: 60, end: 110, metresPerSecond: nil), length: 800))
        XCTAssertNil(known.limit(at: 80))
        XCTAssertNil(known.stretchMPH(at: 80))
        XCTAssertEqual(known.cruise(at: 80, fallback: 22), 22)
        XCTAssertEqual(known.coveredMetres, 190)
    }

    func testTurnSplitsSurviveRecoveryAndNewRoadMatches() throws {
        let initial = RoadSpeedProfile.unmapped
        let first = RoadSpeedProfile.Span(start: 0, end: 100, metresPerSecond: nil)
        let second = RoadSpeedProfile.Span(start: 100, end: 250, metresPerSecond: nil)
        let before = try XCTUnwrap(initial.settingPartMPH(35, for: first, length: 250))
        let after = try XCTUnwrap(before.settingPartMPH(15, for: second, length: 250))
        XCTAssertTrue(after.isValid(length: 250))
        XCTAssertFalse(after.isValid(length: 251))
        XCTAssertEqual(after.stretchMPH(at: 100.nextDown), 35)
        XCTAssertEqual(after.stretchMPH(at: 100), 15)
        XCTAssertNil(after.stretchMPH(at: 250))
        XCTAssertNil(after.limit(at: 100))
        XCTAssertEqual(after.coveredMetres, 0)
        XCTAssertEqual(after.nextChange(after: 99), 100)
        XCTAssertEqual(after.target(from: 90, through: 110, cruise: 14) { _, speed in speed }, 15 * 0.44704, accuracy: 0.0001)
        let restored = try JSONDecoder().decode(RoadSpeedProfile.self, from: JSONEncoder().encode(after))
        XCTAssertEqual(restored, after)
        let mapped = RoadSpeedProfile(date: 20261224, zones: [.init(start: 80, end: 120, metresPerSecond: 10)])
            .preservingTargets(from: restored, length: 250)
        XCTAssertEqual(mapped.stretchMPH(at: 79), 35)
        XCTAssertNil(mapped.stretchMPH(at: 100))
        XCTAssertEqual(mapped.limit(at: 100), 10)
        XCTAssertEqual(mapped.stretchMPH(at: 120), 15)
        XCTAssertNil(mapped.settingPartMPH(20, for: first, length: 250))
        let reset = try XCTUnwrap(restored.settingPartMPH(nil, for: first, length: 250))
        XCTAssertNil(reset.stretchMPH(at: 99))
        XCTAssertEqual(reset.stretchMPH(at: 100), 15)
    }

    func testEarlierGapRecordCanResetJustOneSideOfATurn() throws {
        let original = RoadSpeedProfile(date: 20261224, zones: [.init(start: 100, end: 150, metresPerSecond: 10)])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        json["stretchSpeeds"] = ["0": ["end": 100, "mph": 44]]
        let old = try JSONDecoder().decode(RoadSpeedProfile.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(old.isValid(length: 150))
        let reset = try XCTUnwrap(old.settingPartMPH(nil, for: .init(start: 30, end: 70, metresPerSecond: nil), length: 150))
        XCTAssertEqual(reset.stretchMPH(at: 29), 44)
        XCTAssertNil(reset.stretchMPH(at: 30))
        XCTAssertEqual(reset.stretchMPH(at: 70), 44)
        XCTAssertEqual(reset.nextChange(after: 35), 70)
        XCTAssertTrue(reset.isValid(length: 150))
    }

    func testNoMapPerTurnTimingUsesCustomSpeedWithoutChangingMapCoverage() throws {
        let track = try road()
        let mid = track.length / 2
        let limits = try XCTUnwrap(RoadSpeedProfile.unmapped.settingPartMPH(10,
            for: .init(start: mid, end: track.length, metresPerSecond: nil), length: track.length))
        let timing = RouteTimingProfile(track: track, mode: .drive, speed: 20 * 0.44704, smooth: false,
                                        stops: [], sections: [], limits: limits)
        XCTAssertEqual(timing.seconds, mid / (20 * 0.44704) + mid / (10 * 0.44704), accuracy: 0.01)
        XCTAssertEqual(limits.summary(length: track.length), "No data")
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

    func testLimitSpanningThousandKilometreBoundaryIsCountedOnceInEitherDirection() throws {
        let map = try RoadLimitMap(data: binary([[0, 1000, 4000, 1000, 3600, 7200]]))
        let delta = 1_000_000.0 / 6_371_000 * 180 / Double.pi
        for reverse in [false, true] {
            let offset = reverse ? -delta : delta
            let track = try road(start: 0.002 - offset, end: 0.002 + offset)
            let result = try map.match(track, backend: .swift)
            XCTAssertEqual(result.zones.count, 1)
            XCTAssertEqual(result.coveredMetres, 440, accuracy: 10)
            XCTAssertEqual(result.limit(at: 1_000_000), reverse ? 20 : 10)
            XCTAssertNil(result.limit(at: 998_000))
            XCTAssertNil(result.limit(at: 1_002_000))
            XCTAssertTrue(result.isValid(length: track.length))
            if RoadLimitMap.hasRust {
                XCTAssertEqual(try map.match(track, backend: .rust).zones, result.zones)
            }
        }
    }

    func testWindowIncludesTurnsEvenWhenBothEndsFallOutsideTheMap() throws {
        let map = try RoadLimitMap(data: binary([[0, 1000, 4000, 1000, 3600, 7200]]))
        let track = try XCTUnwrap(RouteTrack([-0.03, 0.009, -0.03, -0.2].map {
            RoutePoint(latitude: 0.001, longitude: $0)
        }))
        let result = try map.match(track)
        XCTAssertEqual(result.zones.map(\.metresPerSecond), [10, 20])
        XCTAssertEqual(result.coveredMetres, 880, accuracy: 20)
        XCTAssertNil(result.limit(at: track.cumulative[1]))
    }

    func testExcessiveRouteLengthAndDenseCellStillFailExplicitly() throws {
        let record = [0, 1000, 4000, 1000, 3600, 7200]
        let map = try RoadLimitMap(data: binary([record]))
        do {
            _ = try map.match(road(end: 100))
            XCTFail("Unbounded sample count")
        } catch RoadLimitMap.Problem.tooLong {}
        let dense = try RoadLimitMap(data: binary(Array(repeating: record, count: 10_001)))
        do {
            _ = try dense.match(road())
            XCTFail("Unbounded tile scan")
        } catch RoadLimitMap.Problem.tooDense {}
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

    func testStretchTargetsAreBoundToWholeGapsAndNeverChangeCoverage() throws {
        let limits = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 20, end: 80, metresPerSecond: 10),
            .init(start: 80, end: 120, metresPerSecond: 12),
            .init(start: 200, end: 250, metresPerSecond: 8)
        ])
        let gaps = limits.missingStretches(length: 300)
        XCTAssertEqual(gaps.map(\.start), [0, 120, 250])
        XCTAssertEqual(gaps.map(\.end), [20, 200, 300])
        XCTAssertTrue(RoadSpeedProfile(date: 20261212, zones: []).missingStretches(length: 300).isEmpty)
        XCTAssertNil(limits.settingStretchMPH(60, for: limits.spans(length: 300)[1], length: 300))
        XCTAssertNil(limits.settingStretchMPH(60, for: gaps[2], length: 325))
        let bounds = TravelMode.drive.speedRangeMPH
        for value in [bounds.lowerBound, bounds.upperBound] {
            let edited = try XCTUnwrap(limits.settingStretchMPH(value, for: gaps[0], length: 300))
            XCTAssertEqual(edited.cruise(at: 0, fallback: 2), SpeedConversion.metresPerSecond(mph: value))
        }
        for invalid in [bounds.lowerBound.nextDown, bounds.upperBound.nextUp, .nan, .infinity] {
            XCTAssertNil(limits.settingStretchMPH(invalid, for: gaps[0], length: 300))
        }
        var plan = limits
        for (i, span) in gaps.enumerated() {
            plan = try XCTUnwrap(plan.settingStretchMPH(Double(i + 1) * 10, for: span, length: 300))
        }
        XCTAssertNotEqual(limits.id, plan.id)
        XCTAssertEqual(plan.spans(length: 300), limits.spans(length: 300))
        XCTAssertEqual(plan.summary(length: 300), "50% mapped")
        XCTAssertNil(limits.stretchMPH(at: 0))
        XCTAssertEqual(plan.stretchMPH(at: 0), 10)
        XCTAssertNil(plan.stretchMPH(at: 20))
        XCTAssertEqual(plan.stretchMPH(at: 120), 20)
        XCTAssertNil(plan.limit(at: 180))
        XCTAssertEqual(plan.limit(at: 200), 8)
        XCTAssertNil(plan.stretchMPH(at: 200))
        XCTAssertEqual(plan.stretchMPH(at: 299), 30)
        XCTAssertNil(plan.stretchMPH(at: 300))
        let reset = try XCTUnwrap(plan.settingStretchMPH(nil, for: gaps[1], length: 300))
        XCTAssertEqual(reset.cruise(at: 150, fallback: 17), 17)
        XCTAssertEqual(reset.stretchMPH(at: 250), 30)
        let recovered = try JSONDecoder().decode(RoadSpeedProfile.self, from: JSONEncoder().encode(reset))
        XCTAssertEqual(recovered, reset)
        XCTAssertTrue(recovered.isValid(length: 300))
        XCTAssertFalse(recovered.isValid(length: 310))
        plan.clearStretchSpeeds()
        XCTAssertTrue(gaps.allSatisfy { plan.stretchMPH(at: $0.start) == nil })
        XCTAssertEqual(plan.zones, limits.zones)
    }

    func testStretchSpeedAffectsTimingRehearsalAndPlaybackOnlyWhenDrivingWithLimits() throws {
        let track = try road(end: 0.02)
        let limits = RoadSpeedProfile(date: 20261212, zones: [
            .init(start: 0, end: 100, metresPerSecond: 25),
            .init(start: 1100, end: track.length, metresPerSecond: 25)
        ])
        let gap = try XCTUnwrap(limits.missingStretches(length: track.length).first)
        let mph = SpeedConversion.mph(metresPerSecond: 20)
        let fast = try XCTUnwrap(limits.settingStretchMPH(mph, for: gap, length: track.length))
        let cache = RouteTimingCache(), id = UUID()
        func estimate(_ profile: RoadSpeedProfile?, smooth: Bool = false) -> RouteTimingProfile {
            cache.profile(routeID: id, track: track, mode: .drive, speed: 10, smooth: smooth,
                          stops: [], sections: [], limits: profile)
        }
        let normal = estimate(limits)
        let faster = estimate(fast)
        XCTAssertEqual(normal.seconds - faster.seconds, 50, accuracy: 0.001)
        XCTAssertEqual(faster.previewPace(at: 400).speed, 20, accuracy: 0.001)
        XCTAssertEqual(faster.previewPace(at: 1300).speed, 10, accuracy: 0.001)
        XCTAssertEqual(estimate(nil).seconds, normal.seconds, accuracy: 0.001)
        XCTAssertLessThan(estimate(fast, smooth: true).seconds, estimate(limits, smooth: true).seconds)
        for timing in [nil, faster] {
            var preview = RouteRehearsal()
            preview.isPlaying = true
            preview.rate = 100
            preview.advance(seconds: 0.25, length: track.length, speed: 10, sections: [], stops: [],
                            mode: .drive, limits: fast, timing: timing)
            XCTAssertEqual(preview.metres, 400, accuracy: 0.01)
        }
        let motion = RouteMotion(track: track)
        func target(_ position: Double, mode: TravelMode = .drive, profile: RoadSpeedProfile? = fast,
                    pace: DriveTraffic.Pace? = nil) -> Double {
            motion.target(cruise: 10, position: position, stopAt: track.length, mode: mode,
                          speed: 20, limits: profile, pace: pace)
        }
        XCTAssertEqual(target(400), 20, accuracy: 0.001)
        XCTAssertLessThan(target(1080), 20) // Brake back to the default before the higher mapped cap.
        XCTAssertEqual(target(1100), 10)
        XCTAssertEqual(target(400, mode: .cycle), 10)
        XCTAssertEqual(target(400, profile: nil), 10)
        let pace = DriveTraffic.Pace(level: .normal, seed: 12)
        XCTAssertEqual(target(400, pace: pace), pace.speed(at: 400, cruise: 20, limit: nil), accuracy: 0.001)
        let slow = try XCTUnwrap(fast.settingStretchMPH(8, for: gap, length: track.length))
        XCTAssertLessThan(target(95, profile: slow), 10)
        XCTAssertEqual(target(400, profile: slow), 8 * 0.44704, accuracy: 0.001)
    }

    func testDraftShowsManualTargetEvenBeforeItHasSections() throws {
        let drive = RouteLegChoice(mode: .drive, speedMPH: 30)
        let walk = RouteLegChoice(mode: .walk, speedMPH: 3)
        let target = try XCTUnwrap(ManualDriveSpeed(mph: 31, sections: []))
        XCTAssertEqual(drive.displayedMPH(manualDrive: target), 31)
        XCTAssertEqual(walk.displayedMPH(manualDrive: target), 3)
        XCTAssertEqual(drive.displayedMPH(manualDrive: nil), 30)
        XCTAssertEqual(drive.speedMPH, 30)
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
        let choices = original.map { RouteLegChoice(mode: $0.mode, speedMPH: $0.speedMPH) }
        XCTAssertEqual(choices.map { $0.displayedMPH(manualDrive: manual) }, [52, 52, 3, 52])
        XCTAssertEqual(choices.map { $0.displayedMPH(manualDrive: nil) }, [25, 45, 3, 30])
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
