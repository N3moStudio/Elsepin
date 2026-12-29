import XCTest
@testable import SessionPresentation

final class RouteTimingTests: XCTestCase {
    private func track(_ points: [RoutePoint]) throws -> RouteTrack { try XCTUnwrap(RouteTrack(points)) }
    private func profile(_ route: RouteTrack, speed: Double = SpeedConversion.metresPerSecond(mph: 10),
                         smooth: Bool = false, stops: [RouteStop] = [], sections: [RouteTravelSection] = []) -> RouteTimingProfile {
        RouteTimingProfile(track: route, mode: .eBike, speed: speed, smooth: smooth, stops: stops, sections: sections)
    }

    func testTenMPHMeansSixMinutesPerMileAndUnitSwitchIsEquivalent() throws {
        let metres = 1_609.344 * (40.0 / 6)
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: metres / 6_371_000 * 180 / .pi)])
        XCTAssertEqual(profile(route).seconds, 40 * 60, accuracy: 0.001)
        let speed = SpeedConversion.metresPerSecond(mph: SpeedUnit.kilometersPerHour.mph(from: 16.09344))
        XCTAssertEqual(profile(route, speed: speed).seconds, 40 * 60, accuracy: 0.001)
        XCTAssertEqual(profile(route).remaining(from: route.length / 2), 20 * 60, accuracy: 0.001)
    }

    func testDriveThroughChangesTargetWithoutRestartingAtAZeroWaitStop() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.02)])
        let mid = route.length / 2
        for (incoming, outgoing) in [(35.0, 45.0), (45.0, 25.0)] {
            let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: mid, mode: .drive, speedMPH: incoming),
                            RouteTravelSection(id: UUID(), startMetres: mid, endMetres: route.length, mode: .drive, speedMPH: outgoing)]
            func drive(_ wait: Double, smooth: Bool = true) -> RouteTimingProfile {
                RouteTimingProfile(track: route, mode: .drive, speed: sections[0].metresPerSecond, smooth: smooth,
                    stops: [RouteStop(name: "Via", metres: mid, waitSeconds: wait)], sections: sections)
            }
            let rolling = drive(0)
            let stopped = drive(10)
            let slower = min(incoming, outgoing) * 0.44704
            XCTAssertGreaterThanOrEqual(rolling.previewPace(at: mid).speed, slower - 0.1)
            XCTAssertLessThan(rolling.previewPace(at: mid).speed, slower + 1.6)
            XCTAssertEqual(rolling.previewPace(at: mid + 400).speed, outgoing * 0.44704, accuracy: 0.001)
            XCTAssertEqual(stopped.previewPace(at: mid).speed, 0)
            XCTAssertLessThan(rolling.seconds, stopped.seconds - 2)
            XCTAssertFalse(rolling.approximatedTail)
            let steady = drive(0, smooth: false)
            XCTAssertEqual(steady.seconds, mid / (incoming * 0.44704) + mid / (outgoing * 0.44704), accuracy: 0.001)
            XCTAssertEqual(steady.remaining(from: mid), mid / (outgoing * 0.44704), accuracy: 0.001)
            let turn = mid + 5
            let start = try XCTUnwrap(rolling.metres(before: turn, leadSeconds: 6))
            // Replaying from rest must cross B without a second acceleration from rest.
            XCTAssertLessThan(start, mid - 30)
            XCTAssertGreaterThan(start, mid - 50)
        }
    }

    func testDriveThroughResolvesCustomGapAndMapAgainstTheIncomingPlan() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.02)])
        let motion = RouteMotion(track: route)
        let edge = 1200.0
        let custom = 55 * 0.44704
        for (before, after, mapped, expected) in [(25.0, 80.0, 70.0, 55.0), (80, 25, 70, 25), (80, 70, 30, 30)] {
            let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: edge, mode: .drive, speedMPH: before),
                            RouteTravelSection(id: UUID(), startMetres: edge, endMetres: route.length, mode: .drive, speedMPH: after)]
            let profile = RoadSpeedProfile(date: 20261212, zones: [
                .init(start: edge, end: route.length, metresPerSecond: mapped * 0.44704)
            ])
            let limits = try XCTUnwrap(profile.settingPartMPH(55, for: .init(start: 500, end: edge, metresPerSecond: nil),
                                                            length: route.length))
            let target = motion.target(cruise: sections[0].metresPerSecond, position: edge - 1, stopAt: route.length,
                                       mode: .drive, speed: custom, limits: limits, sections: sections)
            XCTAssertEqual(target, expected * 0.44704, accuracy: 0.0001)
            XCTAssertEqual(RouteTravelSection.modeEnd(in: sections, at: 0, length: route.length), route.length)
            XCTAssertEqual(RouteTravelSection.movementEnd(in: sections, at: 0, length: route.length), edge)
        }
    }

    func testLateResetBrakesGraduallyWhenTheNewTargetIsTooClose() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.02)])
        let edge = 1200.0, walk = 1900.0
        let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: edge, mode: .drive, speedMPH: 45),
                        RouteTravelSection(id: UUID(), startMetres: edge, endMetres: walk, mode: .drive, speedMPH: 25),
                        RouteTravelSection(id: UUID(), startMetres: walk, endMetres: route.length, mode: .walk, speedMPH: 3)]
        let motion = RouteMotion(track: route)
        let stopAt = RouteTravelSection.modeEnd(in: sections, at: 0, length: route.length)
        XCTAssertEqual(stopAt, walk)
        var speed = 90 * 0.44704, position = edge - 18.97
        let target = 25 * 0.44704
        for tick in 0..<21 {
            let current = try XCTUnwrap(RouteTravelSection.current(in: sections, at: position))
            let desired = motion.target(cruise: current.metresPerSecond, position: position,
                                        stopAt: stopAt, mode: .drive, speed: speed, seconds: 0.5, sections: sections)
            XCTAssertEqual(desired, target, accuracy: 0.0001)
            let step = RouteMotion.step(speed: speed, target: desired, remaining: stopAt - position,
                                        mode: .drive, smooth: true, seconds: 0.5)
            XCTAssertEqual(step.speed, max(target, speed - 3 * 0.5), accuracy: 0.0001)
            position += step.metres
            speed = step.speed
            if tick == 0 { XCTAssertGreaterThan(position, edge) }
        }
        XCTAssertEqual(speed, target, accuracy: 0.0001)
        let planned = RouteTimingProfile(track: route, mode: .drive, speed: sections[0].metresPerSecond, smooth: true,
                                         stops: [], sections: sections)
        XCTAssertEqual(planned.previewPace(at: walk).speed, 0, accuracy: 0.01)
    }

    func testLeadTimeAcrossSpeedBoundaryAndNearStart() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        let boundary = route.length / 2
        let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: boundary, mode: .walk, speedMPH: 3),
                        RouteTravelSection(id: UUID(), startMetres: boundary, endMetres: route.length, mode: .drive, speedMPH: 90)]
        let estimate = profile(route, sections: sections)
        XCTAssertEqual(estimate.remaining(from: boundary), boundary / 40.2336, accuracy: 0.001)
        XCTAssertEqual(RouteTravelSection.remainingSeconds(sections, from: boundary), boundary / 40.2336, accuracy: 0.001)
        let turn = boundary + sections[1].metresPerSecond * 2
        let target = try XCTUnwrap(estimate.metres(before: turn, leadSeconds: 6))
        XCTAssertEqual(target, boundary - sections[0].metresPerSecond * 4, accuracy: 0.001)
        XCTAssertEqual(estimate.metres(before: 0.1, leadSeconds: 4), 0)
        XCTAssertNil(estimate.metres(before: 0, leadSeconds: 4))
        XCTAssertNil(estimate.metres(before: .infinity, leadSeconds: 4))
        XCTAssertNil(estimate.metres(before: route.length + 1, leadSeconds: 4))
        XCTAssertNil(estimate.metres(before: turn, leadSeconds: 1))
        XCTAssertNil(estimate.metres(before: turn, leadSeconds: 9))
    }

    func testSmoothEstimateAccountsForCornersAndMatchesPlayback() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01), .init(latitude: 0.01, longitude: 0.01)])
        let estimate = profile(route, smooth: true)
        XCTAssertGreaterThan(estimate.seconds, profile(route).seconds)
        let motion = RouteMotion(track: route), cruise = SpeedConversion.metresPerSecond(mph: 10)
        var position = 0.0, velocity = 0.0, elapsed = 0.0
        while position < route.length - 0.001, elapsed < 2_000 {
            let target = motion.target(cruise: cruise, position: position, stopAt: route.length, mode: .eBike, speed: velocity)
            let step = RouteMotion.step(speed: velocity, target: target, remaining: route.length - position, mode: .eBike, smooth: true)
            position += step.metres; velocity = step.speed; elapsed += 0.5
        }
        XCTAssertEqual(position, route.length, accuracy: 0.001)
        XCTAssertEqual(estimate.seconds, elapsed, accuracy: 2)
        XCTAssertFalse(estimate.approximatedTail)
    }

    func testSmoothManeuverJumpStartsAtRestOnAFastStraightSection() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.10)])
        let turn = route.length / 2
        let profile = RouteTimingProfile(track: route, mode: .drive, speed: 30, smooth: true, stops: [], sections: [])
        let start = try XCTUnwrap(profile.metres(before: turn, leadSeconds: 4))
        var distance = 0.0, velocity = 0.0
        for _ in 0..<8 {
            let step = RouteMotion.step(speed: velocity, target: 30, remaining: route.length, mode: .drive, smooth: true)
            distance += step.metres
            velocity = step.speed
        }
        XCTAssertEqual(turn - start, distance, accuracy: 0.01)
        XCTAssertEqual(profile.metres(before: 1, leadSeconds: 4), 0)
    }

    func testStopWaitsRemainSeparateFromMovingTime() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        let stop = RouteStop(name: "Stop", metres: route.length / 2, waitSeconds: 45)
        let moving = profile(route, stops: [stop])
        XCTAssertEqual(moving.seconds, profile(route).seconds, accuracy: 0.001)
        XCTAssertGreaterThan(profile(route, smooth: true, stops: [stop]).seconds, profile(route, smooth: true).seconds)
        var progress = RouteStopProgress(); progress.arrive(stop); progress.tick(0.5)
        XCTAssertEqual(moving.remaining(from: stop.metres) + progress.remainingWait(in: [stop]), moving.seconds / 2 + 44.5, accuracy: 0.001)
        progress.seek(to: stop.metres + 1, stops: [stop])
        XCTAssertEqual(progress.remainingWait(in: [stop]), 0)
    }

    func testPassThroughKeepsCruiseAndTimedStopAddsBraking() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        var waypoint = RouteStop(name: "Midpoint", metres: route.length / 2, waitSeconds: 0)
        let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: waypoint.metres, mode: .eBike, speedMPH: 10),
                        RouteTravelSection(id: UUID(), startMetres: waypoint.metres, endMetres: route.length, mode: .eBike, speedMPH: 10)]
        for wait in [0.0, 20.0] {
            let progress = RouteStopProgress()
            waypoint.waitSeconds = wait
            let stops = [waypoint]
            let moving = profile(route, smooth: true, stops: stops).seconds
            XCTAssertEqual(profile(route, smooth: true, stops: stops, sections: sections).seconds, moving)
            let uninterrupted = profile(route, smooth: true).seconds
            if wait == 0 { XCTAssertEqual(moving, uninterrupted) }
            else { XCTAssertGreaterThan(moving, uninterrupted) }
            XCTAssertEqual(progress.remainingWait(in: [waypoint]), wait)
        }
    }

    func testEstimateUsesTrackEndForSectionRounding() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        for adjustment in [-0.04, 0.04] {
            let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: route.length + adjustment,
                                              mode: .eBike, speedMPH: 10)]
            let estimate = profile(route, sections: sections)
            XCTAssertEqual(estimate.samples.last?.metres, route.length)
            XCTAssertEqual(estimate.seconds, profile(route).seconds)
        }
    }

    func testDifferentSectionSpeedsSurviveSeeks() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        let sections = [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: route.length / 2, mode: .walk, speedMPH: 3),
                        RouteTravelSection(id: UUID(), startMetres: route.length / 2, endMetres: route.length, mode: .eBike, speedMPH: 10)]
        let estimate = profile(route, sections: sections)
        XCTAssertEqual(estimate.seconds, RouteTravelSection.remainingSeconds(sections, from: 0), accuracy: 0.001)
        XCTAssertEqual(estimate.remaining(from: route.length * 0.75), RouteTravelSection.remainingSeconds(sections, from: route.length * 0.75), accuracy: 0.001)
        XCTAssertEqual(estimate.remaining(from: route.length), 0)
        XCTAssertEqual(estimate.remaining(from: .nan), estimate.seconds)
    }

    func testLongStraightRouteDoesNotRequirePerHalfSecondWork() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 10)])
        let estimate = profile(route, smooth: true)
        XCTAssertLessThan(estimate.samples.count, 100)
        XCTAssertFalse(estimate.approximatedTail)
        XCTAssertGreaterThan(estimate.seconds, profile(route).seconds)
        XCTAssertLessThan(estimate.seconds - profile(route).seconds, 10)
    }

    func testUnsmoothedTimingWrapsBearingsAndKeepsOnlySharpDateLineCorners() throws {
        // The first three segments are collinear across the date line. The two
        // short right angles that follow require separate, paced writes.
        let route = try track([
            .init(latitude: 0, longitude: 179.99997), .init(latitude: 0, longitude: 179.99999),
            .init(latitude: 0, longitude: -179.99999), .init(latitude: 0, longitude: -179.99997),
            .init(latitude: 0.00001, longitude: -179.99997), .init(latitude: 0.00001, longitude: -179.99998)
        ])
        func timing(_ route: RouteTrack) -> RouteTimingProfile {
            RouteTimingProfile(track: route, mode: .drive, speed: 32, smooth: false, stops: [], sections: [])
        }
        let result = timing(route)
        XCTAssertEqual(result.samples.map(\.metres), [0, route.cumulative[3], route.cumulative[4], route.length])
        XCTAssertEqual(result.samples.map(\.seconds), [0, 0.5, 0.75, 1])

        // A small turn through north (349° to 11°) must not add a write.
        let shallow = try track([
            .init(latitude: 0, longitude: -179.999999), .init(latitude: 0.00001, longitude: 179.999999),
            .init(latitude: 0.00002, longitude: -179.999999)
        ])
        XCTAssertLessThan(shallow.turnAngle(atVertex: 1), RouteTrack.sharpTurnDegrees)
        XCTAssertEqual(timing(shallow).samples.map(\.metres), [0, shallow.length])
        XCTAssertEqual(timing(shallow).seconds, 0.25)
    }

    func testUnsmoothedCornerCacheTracksSpeedEditsBoundariesAndRouteIdentity() throws {
        let stairs = try track((0...256).map { i in
            RoutePoint(latitude: Double(i / 2) * 0.00002, longitude: Double((i + 1) / 2) * 0.00002)
        })
        let cache = RouteTimingCache(), id = UUID()
        func checked(_ speed: Double, stops: [RouteStop] = [], limits: RoadSpeedProfile? = nil) -> RouteTimingProfile {
            let edited = cache.profile(routeID: id, track: stairs, mode: .drive, speed: speed, smooth: false,
                                       stops: stops, sections: [], limits: limits)
            let fresh = RouteTimingProfile(track: stairs, mode: .drive, speed: speed, smooth: false,
                                           stops: stops, sections: [], limits: limits)
            XCTAssertEqual(edited.samples.map(\.metres), fresh.samples.map(\.metres))
            XCTAssertEqual(edited.samples.map(\.seconds), fresh.samples.map(\.seconds))
            return edited
        }
        XCTAssertEqual(stairs.sharpCornerDistances, Array(stairs.cumulative.dropFirst().dropLast()))
        let fast = checked(35)
        XCTAssertEqual(fast.samples.map(\.metres), stairs.cumulative)
        XCTAssertEqual(fast.seconds, 64.25)
        for speed in [2.0, 6, 12, 32, 5, 21, 3, 35] { _ = checked(speed) }
        XCTAssertEqual(checked(2).seconds, stairs.length / 2, accuracy: 0.000001)

        let edge = stairs.cumulative[64]
        let stop = RouteStop(name: "Pause", metres: stairs.cumulative[128], waitSeconds: 30)
        let limits = RoadSpeedProfile(date: 20261212, zones: [.init(start: 0, end: edge, metresPerSecond: 4)])
        let capped = checked(35, stops: [stop], limits: limits)
        XCTAssertGreaterThan(capped.seconds, fast.seconds)
        for boundary in [edge, stop.metres] {
            XCTAssertEqual(capped.samples.filter { $0.metres == boundary }.count, 1)
        }

        // Same speed and options on both routes. Only the route identity changes.
        XCTAssertEqual(checked(35).seconds, fast.seconds)
        let straight = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        XCTAssertTrue(straight.sharpCornerDistances.isEmpty)
        let next = cache.profile(routeID: UUID(), track: straight, mode: .drive, speed: 35,
                                 smooth: false, stops: [], sections: [])
        XCTAssertEqual(next.samples.map(\.metres), [0, straight.length])
        XCTAssertEqual(next.seconds, straight.length / 35)
        XCTAssertEqual(checked(35).samples.map(\.metres), stairs.cumulative)
    }

    func testCachedTurnsFollowTheRouteAndRespectNewStopsAndTraffic() throws {
        let corner = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01),
                                .init(latitude: 0.01, longitude: 0.01)])
        let cache = RouteTimingCache(), id = UUID(), nextID = UUID()
        XCTAssertNil(cache.preparedMotion(for: id))
        let original = cache.profile(routeID: id, track: corner, mode: .drive, speed: 10,
                                     smooth: true, stops: [], sections: [])
        XCTAssertFalse(try XCTUnwrap(cache.preparedMotion(for: id)).turns.isEmpty)
        XCTAssertNil(cache.preparedMotion(for: nextID))

        let stops = [RouteStop(name: "Break", metres: corner.length / 3, waitSeconds: 12)]
        let pace = DriveTraffic.Pace(level: .light, seed: 42)
        let edited = cache.profile(routeID: id, track: corner, mode: .drive, speed: 15,
                                   smooth: true, stops: stops, sections: [], pace: pace)
        let fresh = RouteTimingProfile(track: corner, mode: .drive, speed: 15, smooth: true,
                                       stops: stops, sections: [], pace: pace)
        XCTAssertNotEqual(original.seconds, edited.seconds)
        XCTAssertEqual(edited.samples.map(\.metres), fresh.samples.map(\.metres))
        XCTAssertEqual(edited.samples.map(\.seconds), fresh.samples.map(\.seconds))

        let straight = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.02)])
        _ = cache.profile(routeID: nextID, track: straight, mode: .drive, speed: 15,
                          smooth: true, stops: stops, sections: [], pace: pace)
        XCTAssertNil(cache.preparedMotion(for: id))
        XCTAssertTrue(try XCTUnwrap(cache.preparedMotion(for: nextID)).turns.isEmpty)
        _ = cache.profile(routeID: nextID, track: straight, mode: .drive, speed: 15,
                          smooth: false, stops: [], sections: [])
        XCTAssertNil(cache.preparedMotion(for: nextID))
    }

    func testCacheInvalidatesAfterSpeedAndSmoothChanges() throws {
        let route = try track([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01)])
        let cache = RouteTimingCache(), id = UUID()
        func cached(_ speed: Double, _ smooth: Bool) -> RouteTimingProfile {
            cache.profile(routeID: id, track: route, mode: .eBike, speed: speed, smooth: smooth, stops: [], sections: [])
        }
        XCTAssertEqual(cached(10, false).seconds * 2, cached(5, false).seconds, accuracy: 0.001)
        XCTAssertGreaterThan(cached(5, true).seconds, cached(5, false).seconds)
    }
}
