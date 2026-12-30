import Foundation
import XCTest
@testable import SessionPresentation

final class RouteAccuracyTests: XCTestCase {
    private func xy(_ x: Double, _ y: Double = 0) -> RoutePoint {
        let unit = 180 / Double.pi / 6_371_000
        return RoutePoint(latitude: y * unit, longitude: x * unit)
    }

    func testMedianReadingStaysStableButDoesNotHideSlowProgress() throws {
        var rng: UInt64 = 27122026
        var samples = RouteSpeedSamples()
        var oldError = 0.0, newError = 0.0
        var times: [Double] = []
        let step = 25 * 0.44704 * 0.5
        for i in 0..<10_007 {
            rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let lag = 0.05 + 0.30 * Double(rng >> 11) / 9_007_199_254_740_992
            let time = Double(i) * 0.5 + lag
            samples.accept(metres: Double(i) * step, at: time)
            times.append(time)
            guard i >= 7 else { continue }
            let previous = 5 * step / (time - times[i-5])
            let current = try XCTUnwrap(samples.reading(at: time, state: .moving, connected: true))
            oldError += abs(SpeedConversion.mph(metresPerSecond: previous) - 25)
            newError += abs(SpeedConversion.mph(metresPerSecond: current) - 25)
        }
        XCTAssertLessThan(newError, oldError * 0.75)
        samples.reset()
        for i in 0...10 { samples.accept(metres: Double(i) * step, at: Double(i)) }
        XCTAssertEqual(SpeedConversion.mph(metresPerSecond: try XCTUnwrap(samples.metresPerSecond)), 12.5, accuracy: 1e-6)
    }

    func testReadingRequiresAConfirmedContinuousWindow() {
        var samples = RouteSpeedSamples()
        for i in 0...4 { samples.accept(metres: Double(i) * 5, at: Double(i) * 0.5) }
        XCTAssertEqual(samples.reading(at: 2.1, state: .moving, connected: true), 10)
        XCTAssertNil(samples.reading(at: 3.5, state: .moving, connected: true))
        XCTAssertNil(samples.reading(at: 2, state: .paused, connected: false))
        for state: JourneyState in [.paused, .waiting, .arrived] {
            XCTAssertEqual(samples.reading(at: 2, state: state, connected: true), 0)
        }
        for state: JourneyState in [.stopping, .pausing, .interrupted, .seeking] {
            XCTAssertNil(samples.reading(at: 2, state: state, connected: true))
        }
        for (position, time) in [(1.0,2.5), (25,2), (.infinity,3), (25,Double.nan), (25,4)] {
            var copy = samples
            copy.accept(metres: position, at: time)
            XCTAssertNil(copy.metresPerSecond)
        }
        samples.reset()
        XCTAssertNil(samples.expiresAt)
    }

    func testOnlyAnAcceptedSharpVertexTriggersCornerFraming() throws {
        let track = try XCTUnwrap(RouteTrack([xy(0), xy(12.2), xy(12.2, 16.7), xy(60, 16.7), xy(90, 17.0)]))
        let turn = track.cumulative[2]
        let accepted = track.nextWrite(from: track.cumulative[1], toward: turn + 37.2)
        XCTAssertEqual(accepted, turn)
        XCTAssertTrue(track.isSharpTurn(at: accepted))
        XCTAssertTrue(track.isSharpTurn(at: track.cumulative[1]))
        for distance in [0, turn.nextDown, turn.nextUp, track.cumulative[3],
                         track.length, .infinity, -.infinity, .nan] {
            XCTAssertFalse(track.isSharpTurn(at: distance))
        }
    }

    func testSharpTurnSpeedIsIndependentOfSampleGrid() throws {
        for shift in 0...9 {
            let corner = 2500.0 + Double(shift)
            let track = try XCTUnwrap(RouteTrack([xy(0),xy(corner),xy(corner,2500)]))
            let motion = RouteMotion(track: track)
            let atTurn = motion.target(cruise: 90 * 0.44704, position: corner, stopAt: track.length, mode: .drive)
            XCTAssertEqual(SpeedConversion.mph(metresPerSecond: atTurn), 9.405, accuracy: 0.01)
            let write = track.nextWrite(from: corner - 0.4, toward: corner + 0.8)
            XCTAssertEqual(write, corner, accuracy: 0.0001)
        }
    }

    func testDenseApproachDoesNotMaskTheTurnVertex() throws {
        for gap in [0.15, 0.5, 1.0, 1.9] {
            let track = try XCTUnwrap(RouteTrack([xy(0), xy(300 - gap), xy(300), xy(300, 350)]))
            let motion = RouteMotion(track: track)
            XCTAssertEqual(motion.turns.count, 1)
            let turn = try XCTUnwrap(motion.turns.first)
            XCTAssertEqual(turn.metres, 300, accuracy: 0.001)
            XCTAssertEqual(turn.angle, .pi / 2, accuracy: 0.001)
        }
    }

    func testWideHighwayCurvesDoNotBehaveLikeIntersections() throws {
        func slowest(radius: Double, divisions: Int) throws -> Double {
            let points = (0...divisions).map { i -> RoutePoint in
                let angle = Double(i) * .pi / (2 * Double(divisions))
                return xy(2500 + radius * sin(angle), radius * (1 - cos(angle)))
            }
            let track = try XCTUnwrap(RouteTrack([xy(0)] + points + [xy(2500 + radius,2500 + radius)]))
            let motion = RouteMotion(track: track)
            return track.cumulative.dropFirst().dropLast().map {
                motion.target(cruise: 90 * 0.44704, position: $0, stopAt: track.length, mode: .drive)
            }.min()!
        }
        for count in [18,360] {
            XCTAssertEqual(try slowest(radius: 800, divisions: count), 90 * 0.44704, accuracy: 0.01)
            XCTAssertEqual(try slowest(radius: 300, divisions: count), sqrt(750), accuracy: 0.4)
            XCTAssertLessThan(try slowest(radius: 30, divisions: count), 10)
        }
    }

    func testUnevenlySampledArcPreservesItsRadiusAndDriveSpeed() throws {
        let cruise = SpeedConversion.metresPerSecond(mph: 90)
        for radius in [300.0, 800.0] {
            // Alternating four- and sixteen-degree edges on the same circle.
            let degrees = [0.0, 4, 20, 24, 40, 44, 60, 64, 80, 84, 100]
            let points = degrees.map { value -> RoutePoint in
                let angle = value * .pi / 180
                return xy(radius * sin(angle), radius * (1 - cos(angle)))
            }
            let track = try XCTUnwrap(RouteTrack(points))
            let motion = RouteMotion(track: track)
            XCTAssertEqual(motion.turns.count, points.count - 2)
            for turn in motion.turns {
                XCTAssertEqual(turn.radius, radius, accuracy: 0.01)
            }
            let target = motion.target(cruise: cruise, position: track.cumulative[2],
                                       stopAt: track.length, mode: .drive, speed: cruise)
            XCTAssertEqual(target, min(cruise, sqrt(2.5 * radius)), accuracy: 0.01)
        }
    }

    private func stairs(count: Int, stride: Double) -> [RoutePoint] {
        var points: [RoutePoint] = []
        for index in 0...count {
            let x = Double((index + 1) / 2) * stride
            let y = Double(index / 2) * stride
            points.append(xy(x, y))
        }
        return points
    }

    func testClockGetsBackTimeAtCornersWithoutExtraWritesOrOvershoot() throws {
        let points = stairs(count: 20, stride: 50)
        let track = try XCTUnwrap(RouteTrack(points))
        for lag in [0.0,0.05,0.2,0.6] {
            let cruise = 30 * 0.44704
            var clock = MovementPlaybackClock(now: 0)
            var position = 0.0, now = 0.0, last = 0.0, endpoints = [Double]()
            while position < track.length - 0.001, endpoints.count < 200 {
                let step = clock.routeStep(now: now, track: track, from: position, cruise: cruise, smooth: false)
                let dispatch = now + step.delay
                XCTAssertGreaterThanOrEqual(dispatch - last, 0.25 - 1e-6)
                let intended = position + cruise * clock.advance(now: dispatch)
                let proposed = intended >= step.limit - 1e-6 ? step.limit : intended
                let end = track.nextWrite(from: position, toward: proposed)
                XCTAssertGreaterThan(end, position)
                XCTAssertLessThanOrEqual(end - position, cruise * 0.5 + 1e-6)
                XCTAssertLessThanOrEqual(track.turnSpan(from: position, to: end).chordError, 1)
                endpoints.append(end)
                position = end
                last = dispatch
                now = dispatch + lag
                clock.confirm(now: now)
            }
            XCTAssertEqual(endpoints.count,160)
            for corner in track.cumulative.dropFirst() {
                XCTAssertTrue(endpoints.contains(where: { abs($0 - corner) < 1e-6 }))
            }
            let expected = lag > 0.5 ? 112.4 : track.length / cruise + lag
            XCTAssertEqual(now, expected, accuracy: 0.001)
        }
    }

    func testClockPreservesSmoothingDwellAndSlowWriteLimits() throws {
        let track = try XCTUnwrap(RouteTrack([xy(0), xy(2), xy(2,100)]))
        var clock = MovementPlaybackClock(now: 0)
        func plan(_ now: Double, _ smooth: Bool = false) -> Double {
            clock.routeStep(now: now, track: track, from: 0, cruise: 10, smooth: smooth).delay
        }
        XCTAssertEqual(plan(0), 0.5)
        clock.confirm(now: 0.05)
        XCTAssertEqual(plan(0.05), 0.2, accuracy: 1e-6)
        XCTAssertEqual(plan(0.05, true), 0.45, accuracy: 1e-6)
        clock.reset(now: 6)
        XCTAssertEqual(plan(6), 0.5)
        clock.confirm(now: 6.6)
        XCTAssertEqual(plan(6.6), clock.delay(now: 6.6))
    }

    func testWaypointIsOnlyPassedAfterAnAcceptedWriteAndDoesNotHideNextStop() {
        let via = RouteStop(name: "Midpoint", metres: 950, waitSeconds: 0)
        let cafe = RouteStop(name: "Cafe", metres: 1000, waitSeconds: 25)
        let stops = [via, cafe]
        var progress = RouteStopProgress()
        XCTAssertEqual(progress.nextMovementBoundary(in: stops), cafe)
        progress.passThroughStops(in: stops, through: 949)
        XCTAssertTrue(progress.completed.isEmpty)
        progress.passThroughStops(in: stops, through: 951)
        XCTAssertEqual(progress.completed, [via.id])
        XCTAssertNil(progress.currentID)
        XCTAssertEqual(progress.remainingWait(in: stops), 25)
        progress.seek(to: 930, stops: stops)
        XCTAssertTrue(progress.completed.isEmpty)
        XCTAssertEqual(progress.nextMovementBoundary(in: stops), cafe)
    }

    func testSmoothApproachRespectsBrakingForEveryModeThroughFinalTick() throws {
        let motion = RouteMotion(track: try XCTUnwrap(RouteTrack([xy(0), xy(1200)])))
        let stop = 1000.0
        for mode in TravelMode.allCases {
            let cruise = SpeedConversion.metresPerSecond(mph: mode.speedRangeMPH.upperBound)
            for intervals in [[0.5], [0.5, 0.65, 0.52, 1.2, 0.5, 0.55]] {
                var speed = cruise, position = 0.0
                for tick in 0..<1000 {
                    if position >= stop { break }
                    let dt = intervals[tick % intervals.count]
                    let target = motion.target(cruise: cruise, position: position, stopAt: stop,
                                               mode: mode, speed: speed, seconds: dt)
                    let step = RouteMotion.step(speed: speed, target: target, remaining: stop - position,
                                                mode: mode, smooth: true, seconds: dt)
                    XCTAssertGreaterThan(step.metres, 0, mode.rawValue)
                    XCTAssertLessThanOrEqual(speed - step.speed, RouteMotion.braking(for: mode) * dt + 1e-7, mode.rawValue)
                    speed = step.speed
                    position += step.metres
                }
                XCTAssertEqual(position, stop, accuracy: 1e-6, mode.rawValue)
                XCTAssertEqual(speed, 0, accuracy: 1e-6, mode.rawValue)
            }
        }
    }

    func testSmoothBrakingAndUninterruptedCruise() throws {
        let track = try XCTUnwrap(RouteTrack([xy(0), xy(4000)]))
        let motion = RouteMotion(track: track)
        for mustStop in [true, false] {
            let cruise = 90 * 0.44704, boundary = mustStop ? 1000.0 : 4000
            var v = cruise, position = 0.0
            for _ in 0..<140 where position < 1000 {
                let desired = motion.target(cruise: cruise, position: position, stopAt: boundary, mode: .drive, speed: v)
                let step = RouteMotion.step(speed: v, target: desired, remaining: boundary - position, mode: .drive, smooth: true)
                XCTAssertGreaterThan(step.metres, 0)
                XCTAssertLessThanOrEqual(v - step.speed, 1.5 + 1e-6)
                v = step.speed
                position += step.metres
            }
            if mustStop {
                XCTAssertEqual(position, 1000, accuracy: 1e-6)
                XCTAssertEqual(v,0)
                let restart = RouteMotion.step(speed: v, target: cruise, remaining: 3000, mode: .drive, smooth: true)
                XCTAssertEqual(restart.speed,1.1, accuracy: 1e-6)
            } else {
                XCTAssertEqual(v,cruise)
                XCTAssertGreaterThan(position,1000)
            }
        }
    }

    func testConnectionStatusTakesPriorityOverStopName() {
        let stop = RouteStop(name: "Crossing", metres: 100, waitSeconds: 10)
        let changes = RouteJourneyPresentation.subtitle(phase: .active, state: .waiting,
            restored: false, recovering: false, stop: stop, remaining: 8.5)
        XCTAssertTrue(changes.contains("Crossing"))
        XCTAssertFalse(RouteJourneyPresentation.subtitle(phase: .reconnecting, state: .waiting,
            restored: false, recovering: false, stop: stop, remaining: 8.5).contains("Crossing"))
    }

    func testDenseRightAnglesStillRespectTheDispatchFloor() throws {
        let points = stairs(count: 100, stride: 1)
        let track = try XCTUnwrap(RouteTrack(points))
        let timing = RouteTimingProfile(track: track, mode: .drive, speed: 90 * 0.44704,
                                        smooth: false, stops: [], sections: [])
        XCTAssertEqual(timing.seconds, 25.25, accuracy: 0.001)
        XCTAssertEqual(timing.remaining(from: track.cumulative[50]), 12.5, accuracy: 0.001)
    }

    func testLongRouteStillDetectsIsolatedTurn() throws {
        var points = (0...20_000).map { xy(Double($0) * 3) }
        points.append(xy(60_000, 1000))
        points.append(xy(60_000, 2000))
        let track = try XCTUnwrap(RouteTrack(points))
        let motion = RouteMotion(track: track)
        let target = motion.target(cruise: 40, position: 60_000, stopAt: track.length, mode: .drive)
        XCTAssertLessThan(target, 5)
    }
}
