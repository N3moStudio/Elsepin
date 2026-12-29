import XCTest
@testable import SessionPresentation

final class DriveTrafficTests: XCTestCase {
    private let track = RouteTrack([RoutePoint(latitude: 0, longitude: 0),
                                    RoutePoint(latitude: 0, longitude: 0.18)])!

    private func plan(_ level: DriveTraffic.Level = .heavy, seed: UInt32 = 42,
                      source: RoutePathSource = .apple(.driving), mode: TravelMode = .drive,
                      speed: Double = 30, limits: RoadSpeedProfile? = nil,
                      stops: [RouteStop] = [], validAnchors: Bool = true) -> DriveTraffic {
        let steps = (1...60).map { i -> RouteInstruction in
            let m = Double(i * 300)
            let point = track.point(at: validAnchors ? m : 0)
            return RouteInstruction(id: i, text: "Turn", endDistance: m + 20, isTurnByTurn: true,
                                    maneuver: RouteManeuverAnchor(metres: m, point: point))
        }
        return DriveTraffic(level: level, seed: seed, track: track, source: source,
            instructions: steps, planned: stops, sections: [], limits: limits, fallback: mode, speedMPH: speed)
    }

    func testMakingRoomForPlannedStopsKeepsOtherDelayIDsAndTiming() throws {
        var traffic = plan()
        let delay = try XCTUnwrap(traffic.delays.first)
        let rest = Array(traffic.delays.dropFirst())
        let added = RouteStop(name: "Lunch", metres: delay.metres + 40, waitSeconds: 300)
        XCTAssertFalse(traffic.valid(length: track.length, planned: [added]))
        traffic.reserve([added])
        XCTAssertTrue(traffic.valid(length: track.length, planned: [added]))
        XCTAssertEqual(traffic.delays, rest)
        XCTAssertEqual(traffic.combined(with: [added]).first, added)
    }

    func testMixedLegsAndOtherModesCannotCarryTraffic() {
        let drive = RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 500, mode: .drive, speedMPH: 25)
        let walk = RouteTravelSection(id: UUID(), startMetres: 500, endMetres: 750, mode: .walk, speedMPH: 3)
        XCTAssertTrue(DriveTraffic.supports(mode: .drive, sections: []))
        XCTAssertTrue(DriveTraffic.supports(mode: .drive, sections: [drive]))
        XCTAssertFalse(DriveTraffic.supports(mode: .drive, sections: [drive, walk]))
        XCTAssertFalse(DriveTraffic.supports(mode: .walk, sections: []))
        XCTAssertFalse(DriveTraffic.supports(mode: .cycle, sections: [drive]))
    }

    func testUndoAfterInsertionDropsRemovedTrafficWaitAndItsID() throws {
        var traffic = plan()
        let delay = try XCTUnwrap(traffic.delays.first)
        let original = traffic.combined(with: [])
        let added = RouteStop(name: "Lunch", metres: delay.metres + 40, waitSeconds: 60)
        traffic.reserve([added])
        let edited = traffic.combined(with: [added])
        for completed in [false, true] {
            var progress = RouteStopProgress()
            progress.arrive(delay)
            if completed { progress.finish() }
            let undo = RouteJumpUndo(routeID: UUID(), metres: delay.metres, wasPaused: true, stops: progress,
                playbackStops: original, expiresAt: Date(timeIntervalSince1970: 1_800_000_010))
            progress.seek(to: 0, stops: original)
            progress.restore(undo, in: edited)
            XCTAssertNil(progress.currentID)
            XCTAssertTrue(progress.completed.isEmpty)
            XCTAssertEqual(progress.next(in: edited), added)
            XCTAssertTrue(progress.isValid(for: edited, at: delay.metres))
        }
    }

    func testPaceIsStableBoundedAndVariesByDistance() {
        let pace = plan().pace
        let values = (0..<20).map { pace.speed(at: Double($0 * 180), cruise: 40, limit: 12) }
        XCTAssertTrue(values.allSatisfy { $0 > 0 && $0 <= 12 })
        XCTAssertGreaterThan(Set(values).count, 15)
        XCTAssertEqual(values[0], pace.speed(at: 179, cruise: 40, limit: 12))
        XCTAssertEqual(values[1], pace.speed(at: 180, cruise: 40, limit: 12))
        XCTAssertNotEqual(values[0], plan(seed: 43).pace.speed(at: 0, cruise: 40, limit: 12))
        for level in DriveTraffic.Level.allCases {
            let pace = plan(level).pace
            XCTAssertLessThanOrEqual(pace.speed(at: 500, cruise: 8, limit: 32), 8)
            XCTAssertLessThanOrEqual(pace.speed(at: 500, cruise: 8, limit: nil), 8)
            XCTAssertGreaterThan(pace.speed(at: 500, cruise: 30, limit: 30) / 30,
                                 pace.speed(at: 500, cruise: 30, limit: 15) / 15)
        }
    }

    func testOnlyVerifiedSlowDriveApproachesGetSimulatedStops() {
        XCTAssertTrue(plan(source: .gpx).delays.isEmpty)
        XCTAssertTrue(plan(source: .drawn).delays.isEmpty)
        XCTAssertTrue(plan(mode: .walk).delays.isEmpty)
        XCTAssertTrue(plan(speed: 65).delays.isEmpty)
        XCTAssertTrue(plan(validAnchors: false).delays.isEmpty)
        let freeway = RoadSpeedProfile(date: 20261212, zones: [.init(start: 0, end: track.length, metresPerSecond: 29)])
        XCTAssertTrue(plan(limits: freeway).delays.isEmpty)
        let slow = plan()
        XCTAssertTrue(slow.valid(length: track.length, planned: []))
        XCTAssertEqual(Set(slow.delays.map(\.name)), ["Simulated red light", "Simulated traffic stop"])
        XCTAssertEqual(slow.delays.map(\.metres), plan().delays.map(\.metres))
        XCTAssertEqual(slow.delays.map(\.waitSeconds), plan().delays.map(\.waitSeconds))
        XCTAssertGreaterThan(slow.delays.count, plan(.normal).delays.count)
        XCTAssertGreaterThan(plan(.normal).delays.count, plan(.light).delays.count)
        let user = RouteStop(name: "Lunch", metres: slow.delays[0].metres, waitSeconds: 90)
        let withStop = plan(stops: [user])
        XCTAssertFalse(withStop.delays.contains { abs($0.metres - user.metres) < 90 })
        XCTAssertEqual(withStop.combined(with: [user]).filter { $0.id == user.id }, [user])
    }

    func testPreviewAndCacheRespectTrafficAndOffRestoresBaseline() {
        let cache = RouteTimingCache()
        let id = UUID()
        func timing(_ pace: DriveTraffic.Pace?) -> RouteTimingProfile {
            cache.profile(routeID: id, track: track, mode: .drive, speed: 15, smooth: false,
                          stops: [], sections: [], pace: pace)
        }
        let off = timing(nil)
        let light = timing(plan(.light).pace)
        let heavy = timing(plan().pace)
        XCTAssertLessThan(off.seconds, light.seconds)
        XCTAssertLessThan(light.seconds, heavy.seconds)
        XCTAssertEqual(timing(nil).seconds, off.seconds)
        XCTAssertEqual(off.seconds, track.length / 15, accuracy: 0.001)
        XCTAssertEqual(heavy.position(atMovingTime: heavy.seconds), track.length, accuracy: 0.01)
        let a = heavy.metres(before: 1_500, leadSeconds: 5)
        XCTAssertEqual(a, timing(plan().pace).metres(before: 1_500, leadSeconds: 5))
    }

    func testCheckpointRoundTripRetainsSameStopAndRemainingWait() throws {
        var trip = fixtureTrip()
        trip.points = track.points
        trip.mode = .drive
        trip.speedMPH = 30
        trip.stops = []
        trip.source = .apple(.driving)
        let traffic = plan()
        let wait = try XCTUnwrap(traffic.delays.first)
        var progress = RouteStopProgress()
        progress.arrive(wait)
        progress.tick(0.5)
        let now = Date()
        var cp = TripCheckpoint(trip: trip, metres: wait.metres, stops: progress, confirmedAt: now,
                                savedAt: now, arrival: .stay, traffic: traffic)
        XCTAssertTrue(cp.isValid)
        let copy = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(cp))
        XCTAssertEqual(copy, cp)
        XCTAssertEqual(copy.stops.remainingSeconds, wait.waitSeconds - 0.5)
        XCTAssertTrue(copy.trip.stops.isEmpty)
        cp.traffic = nil
        XCTAssertFalse(cp.isValid)
        cp.stops.discardDelays(traffic.delays)
        XCTAssertTrue(cp.isValid)
        XCTAssertNil(cp.stops.currentID)
    }

    func testSeekSkipAndDisableKeepUserWait() throws {
        let traffic = plan()
        let first = try XCTUnwrap(traffic.delays.first)
        let user = RouteStop(name: "Coffee", metres: first.metres + 1, waitSeconds: 45)
        let stops = traffic.combined(with: [user])
        var progress = RouteStopProgress()
        progress.seek(to: user.metres, stops: stops)
        progress.arrive(user)
        progress.tick(0.25)
        progress.discardDelays(traffic.delays)
        XCTAssertTrue(progress.isValid(for: [user], at: user.metres))
        XCTAssertEqual(progress.remainingSeconds, 44.75)
        var preview = RouteRehearsal()
        preview.seek(to: first.metres, length: track.length, stops: stops)
        XCTAssertEqual(preview.waitingID, first.id)
        preview.skipWait()
        XCTAssertTrue(preview.completedStops.contains(first.id))
        XCTAssertFalse(preview.completedStops.contains(user.id))
    }

    func testDisableTrafficDebitsOnePartialUserIntervalExactlyOnce() {
        let user = RouteStop(name: "Coffee", metres: 50, waitSeconds: 10)
        var progress = RouteStopProgress()
        progress.arrive(user)
        var interval: RouteStopProgress.WaitInterval? = (user.id, 100, 1, true)
        progress.settleInterval(&interval, now: 100.75, canCount: true, foreground: true, removing: plan().delays)
        XCTAssertNil(interval)
        XCTAssertEqual(progress.currentID, user.id)
        XCTAssertEqual(progress.remainingSeconds, 9.25)
        progress.settleInterval(&interval, now: 101, canCount: true, foreground: true)
        XCTAssertEqual(progress.remainingSeconds, 9.25)
    }

    func testDisableTrafficFinishesUserWaitAndDiscardsSimulatedWait() throws {
        let delays = plan().delays
        let user = RouteStop(name: "Coffee", metres: 50, waitSeconds: 1)
        let simulated = try XCTUnwrap(delays.first)
        for stop in [user, simulated] {
            var progress = RouteStopProgress()
            progress.arrive(stop)
            var interval: RouteStopProgress.WaitInterval? = (stop.id, 100, 1, true)
            progress.settleInterval(&interval, now: 101, canCount: true, foreground: true, removing: delays)
            XCTAssertNil(interval)
            XCTAssertNil(progress.currentID)
            XCTAssertEqual(progress.remainingSeconds, 0)
            XCTAssertEqual(progress.completed, stop.id == user.id ? [user.id] : [])
        }
    }

    func testDisableTrafficIgnoresInterruptedStaleOrSuspendedInterval() {
        let delays = plan().delays
        let user = RouteStop(name: "Coffee", metres: 50, waitSeconds: 10)
        var progress = RouteStopProgress()
        progress.arrive(user)
        for (id, canCount, foreground, elapsed) in [(user.id, false, true, 0.75),
                                                    (UUID(), true, true, 0.75),
                                                    (user.id, true, false, 1.5),
                                                    (user.id, true, true, 300.0)] {
            var interval: RouteStopProgress.WaitInterval? = (id, 100, 1, foreground)
            progress.settleInterval(&interval, now: 100 + elapsed, canCount: canCount,
                                    foreground: true, removing: delays)
            XCTAssertNil(interval)
            XCTAssertEqual(progress.currentID, user.id)
            XCTAssertEqual(progress.remainingSeconds, 10)
        }
    }

    func testLiveMotionBrakesAtWaitAndRespectsTurnAndWalkingSpeed() throws {
        let route = try XCTUnwrap(RouteTrack([.init(latitude: 0, longitude: 0),
            .init(latitude: 0, longitude: 0.01), .init(latitude: 0.01, longitude: 0.01)]))
        let motion = RouteMotion(track: route)
        let pace = plan(.normal).pace
        let corner = motion.target(cruise: 25, position: route.cumulative[1], stopAt: route.length,
                                   mode: .drive, pace: pace)
        XCTAssertLessThan(corner, 6)
        XCTAssertEqual(motion.target(cruise: 2, position: 50, stopAt: 200, mode: .walk, pace: pace), 2)
        let stop = try XCTUnwrap(plan().delays.first)
        let next = motion.target(cruise: 20, position: stop.metres - 2, stopAt: stop.metres, mode: .drive, pace: pace)
        XCTAssertLessThan(next, 4)
    }
}
