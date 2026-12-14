import XCTest
@testable import SessionPresentation

final class RouteManeuverTests: XCTestCase {
    func testTurnApproachesStayBetweenAdjacentTurns() throws {
        XCTAssertEqual(TurnApproach.allCases.map { $0.seconds }, [2, 4, 8])
        let points = try TurnApproach.allCases.map {
            try XCTUnwrap($0.target(candidate: 65, after: 100, turn: 110))
        }
        XCTAssertEqual(points, [107, 104, 101])
        XCTAssertEqual(TurnApproach.auto.target(candidate: 93, after: 10, turn: 100), 93)
        XCTAssertNil(TurnApproach.auto.target(candidate: 10, after: 15, turn: 15))
        XCTAssertNil(TurnApproach.auto.target(candidate: .nan, after: 0, turn: 15))
    }

    func testWriteEndpointsPreserveSharpCornersAtDriveMaximum() throws {
        let route = try XCTUnwrap(RouteTrack([RoutePoint(latitude: 0, longitude: 0),
            RoutePoint(latitude: 0, longitude: 0.0001), RoutePoint(latitude: 0.0001, longitude: 0.0001),
            RoutePoint(latitude: 0.0001, longitude: 0.0002)]))
        var cursor = 0.0
        while cursor < route.length {
            let target = route.nextWrite(from: cursor, toward: min(route.length, cursor + 90 * 0.44704 * 0.5))
            XCTAssertGreaterThan(target, cursor)
            guard target > cursor else { return }
            XCTAssertLessThanOrEqual(route.turnSpan(from: cursor, to: target).chordError, 1)
            cursor = target
        }
    }

    private let a = RoutePoint(latitude: 0, longitude: 0)
    private let b = RoutePoint(latitude: 0, longitude: 0.001)
    private let c = RoutePoint(latitude: 0.001, longitude: 0.001)

    func testOrderedStepGeometryIncludesSilentStepsAndSecondVisitToIntersection() throws {
        let track = try XCTUnwrap(RouteTrack([a, b, c, b, a]))
        var geometry = RouteStepGeometry(track: track)
        XCTAssertNil(geometry.consume([], reportedDistance: 0))
        let first = try XCTUnwrap(geometry.consume([a, b], reportedDistance: 111))
        let loop = try XCTUnwrap(geometry.consume([b, c, b], reportedDistance: 222))
        let returning = try XCTUnwrap(geometry.consume([b, a], reportedDistance: 111))
        XCTAssertEqual(first.lowerBound, 0)
        XCTAssertEqual(first.upperBound, loop.lowerBound)
        XCTAssertEqual(returning.lowerBound, track.cumulative[3])
        XCTAssertEqual(returning.upperBound, track.length)
        XCTAssertEqual(geometry.consume([a], reportedDistance: 0), track.length...track.length)
    }

    func testSampledVerticesAndGeometryDiscontinuity() throws {
        let track = try XCTUnwrap(RouteTrack([a, a.interpolated(to: b, fraction: 0.5), b, c]))
        var geometry = RouteStepGeometry(track: track)
        XCTAssertEqual(geometry.consume([a, b], reportedDistance: 112)?.upperBound, track.cumulative[2])
        XCTAssertNil(geometry.consume([c, b], reportedDistance: 111))
        XCTAssertNil(geometry.consume([b, c], reportedDistance: 111))
        var missing = RouteStepGeometry(track: track)
        XCTAssertNil(missing.consume([], reportedDistance: 111))
        XCTAssertNil(missing.consume([a, b], reportedDistance: 111))
    }

    func testRoundTripRebaseAndUnverifiedSteps() throws {
        let track = try XCTUnwrap(RouteTrack([a, b, c]))
        let metres = track.cumulative[1]
        let anchor = RouteManeuverAnchor(metres: metres, point: b)
        let step = RouteInstruction(id: 3, text: "Turn left", endDistance: track.length, isTurnByTurn: true, maneuver: anchor)
        let saved = try JSONDecoder().decode(RouteInstruction.self, from: JSONEncoder().encode(step))
        XCTAssertEqual(saved.jumpAnchor(on: track, source: .apple(.walking), previousEnd: metres), anchor)
        XCTAssertNil(saved.jumpAnchor(on: track, source: .gpx, previousEnd: 0))
        XCTAssertNil(saved.jumpAnchor(on: track, source: .apple(.walking), previousEnd: metres + 2))
        XCTAssertFalse(RouteManeuverAnchor(metres: metres, point: a).matches(track, endingAt: track.length))
        let legacy = try JSONDecoder().decode(RouteInstruction.self, from: Data(#"{"id":2,"text":"Old turn","endDistance":10,"isTurnByTurn":true}"#.utf8))
        XCTAssertNil(legacy.jumpAnchor(on: track, source: .apple(.walking), previousEnd: 0))
        let repeatSteps = RouteInstruction.forRepeat(original: [step], source: .apple(.walking),
            connector: ([step], .apple(.walking)), initialGap: 5, offset: 300, totalDistance: 600)
        XCTAssertEqual(repeatSteps.first?.maneuver?.metres, metres + 5)
        XCTAssertEqual(repeatSteps.last?.maneuver?.metres, metres + 300)
        XCTAssertEqual(repeatSteps.last?.maneuver?.point, b)
    }

    func testManeuverJumpDispatchKeepsTheReviewedDirection() throws {
        let id = UUID(), now = Date()
        let target = RouteSeek(routeID: id, metres: 98, expiresAt: now.addingTimeInterval(30))
        let forward = try XCTUnwrap(AcceptedRouteSeek(target, routeID: id, now: now, direction: .forward))
        XCTAssertTrue(forward.canDispatch(from: 96))
        XCTAssertFalse(forward.canDispatch(from: 98))
        XCTAssertFalse(forward.canDispatch(from: 100))
        XCTAssertFalse(forward.belongs(to: UUID()))
        let backward = try XCTUnwrap(AcceptedRouteSeek(target, routeID: id, now: now, direction: .backward))
        XCTAssertTrue(backward.canDispatch(from: 100))
        XCTAssertFalse(backward.canDispatch(from: 98))
        XCTAssertFalse(backward.canDispatch(from: 96))
        XCTAssertEqual(RouteSeekDirection(target: 98, reviewedFrom: 96), .forward)
        XCTAssertEqual(RouteSeekDirection(target: 98, reviewedFrom: 100), .backward)
        XCTAssertNil(RouteSeekDirection(target: 98, reviewedFrom: 98))
        XCTAssertNil(RouteSeekDirection(target: 98, reviewedFrom: .nan))
        let manual = try XCTUnwrap(AcceptedRouteSeek(target, routeID: id, now: now))
        XCTAssertTrue(manual.canDispatch(from: 100))
    }

    func testOriginAndMissingAnchorsAreDistinctFromAUsableEarlyTurn() throws {
        let firstTurn = RoutePoint(latitude: 0, longitude: 0.00002)
        let track = try XCTUnwrap(RouteTrack([a, firstTurn, c]))
        let corner = track.cumulative[1], source = RoutePathSource.apple(.walking)
        let origin = RouteInstruction(id: 0, text: "Head east", endDistance: 0, isTurnByTurn: true,
                                      maneuver: .init(metres: 0, point: a))
        let missing = RouteInstruction(id: 1, text: "Continue", endDistance: corner, isTurnByTurn: true)
        let verified = RouteInstruction(id: 2, text: "Turn left", endDistance: track.length, isTurnByTurn: true,
                                        maneuver: .init(metres: corner, point: firstTurn))
        XCTAssertEqual(origin.jumpAvailability(on: track, source: source, previousEnd: 0), .unavailable(.routeStart))
        XCTAssertEqual(missing.jumpAvailability(on: track, source: source, previousEnd: 0), .unavailable(.missingAnchor))
        XCTAssertEqual(verified.jumpAvailability(on: track, source: source, previousEnd: corner),
                       .available(try XCTUnwrap(verified.maneuver)))
        let profile = RouteTimingProfile(track: track, mode: .walk, speed: 1.4, smooth: false, stops: [], sections: [])
        let target = try XCTUnwrap(profile.metres(before: corner, leadSeconds: 4))
        XCTAssertEqual(target, 0)
        XCTAssertNil(RouteSeekDirection(target: target, reviewedFrom: 0))
        XCTAssertEqual(RouteSeekDirection(target: target, reviewedFrom: corner), .backward)
    }

    func testAcknowledgedSeekRejectsDifferentRouteOrCommandGeneration() {
        let routeID = UUID()
        let completion = RouteSeekCompletion(attemptID: UUID(), routeID: routeID, generation: 4, metres: 0)
        XCTAssertTrue(completion.isCurrent(routeID: routeID, generation: 4))
        XCTAssertFalse(completion.isCurrent(routeID: routeID, generation: 5))
        XCTAssertFalse(completion.isCurrent(routeID: UUID(), generation: 4))
        XCTAssertFalse(completion.isCurrent(routeID: nil, generation: 4))
    }

    func testTightTurnMeasurementDistinguishesTrackFromWriteChord() throws {
        let points = [a, .init(latitude: 0, longitude: 0.00011),
                      .init(latitude: 0.00015, longitude: 0.00011),
                      .init(latitude: 0.00015, longitude: 0.018)]
        let track = try XCTUnwrap(RouteTrack(points))
        XCTAssertLessThan(track.cumulative[2] - track.cumulative[1], 40)
        for mph in [25.0, 85, 185, 200] {
            let step = mph * 0.44704 * MovementPlaybackClock.routeInterval
            let first = track.turnSpan(from: 0, to: step)
            XCTAssertFalse(first.truncated)
            if mph == 25 { XCTAssertEqual(first.turns, 0) }
            if mph == 85 { XCTAssertEqual(first.turns, 1) }
            if mph >= 185 {
                XCTAssertEqual(first.turns, 2)
                XCTAssertGreaterThan(first.chordError, 4)
            }
            XCTAssertEqual(track.turnSpan(from: 120, to: 120 + step).chordError, 0, accuracy: 0.001)
        }
    }

    func testHighSpeedMarkerFramesFollowBothCornersBetweenTheSameAcknowledgements() throws {
        let track = try XCTUnwrap(RouteTrack([
            .init(latitude: 40.77, longitude: -73.981),
            .init(latitude: 40.77, longitude: -73.980855),
            .init(latitude: 40.77015, longitude: -73.980855),
            .init(latitude: 40.77015, longitude: -73.955),
        ]))
        for mph in [185.0, 200] {
            let speed = mph * 0.44704, interval = MovementPlaybackClock.routeInterval
            let to = speed * interval
            let transition = try XCTUnwrap(RouteMarkerTravel.rapidTurn(on: track, from: 0, to: to,
                speed: speed, acknowledgementInterval: interval))
            let fromPoint = track.point(at: 0), toPoint = track.point(at: to)
            let frameTimes = Array(stride(from: 0, to: transition.duration, by: RouteMarkerTravel.frameInterval))
                + [transition.duration]
            let chord = frameTimes.map { fromPoint.interpolated(to: toPoint, fraction: $0 / transition.duration) }
            let candidate = frameTimes.map { transition.point(on: track, elapsed: $0) }
            XCTAssertEqual(candidate.first, fromPoint)
            XCTAssertEqual(candidate.last, toPoint)
            func trackError(_ samples: [RoutePoint]) -> Double {
                samples.map { point in track.nearest(to: point).map { point.distance(to: $0.point) } ?? .infinity }
                    .max() ?? .infinity
            }
            XCTAssertGreaterThan(trackError(chord), 4, "\(mph) mph chord")
            XCTAssertLessThan(trackError(candidate), 0.001, "\(mph) mph marker")
            let progress = candidate.compactMap { track.nearest(to: $0)?.metres }
            XCTAssertEqual(progress.count, candidate.count)
            XCTAssertTrue(zip(progress, progress.dropFirst()).allSatisfy { $0.0 <= $0.1 })
            XCTAssertTrue(progress.contains { track.cumulative[1] < $0 && $0 < track.cumulative[2] })
            XCTAssertLessThanOrEqual(transition.duration, 0.36)
        }
    }

    func testMarkerTraverseRejectsStraightSlowRewoundAndStalledIntervals() throws {
        let track = try XCTUnwrap(RouteTrack([a, .init(latitude: 0, longitude: 0.00011),
            .init(latitude: 0.00015, longitude: 0.00011), .init(latitude: 0.00015, longitude: 0.018)]))
        func eligible(from: Double, to: Double, mph: Double = 200, interval: Double = 0.5) -> Bool {
            RouteMarkerTravel.rapidTurn(on: track, from: from, to: to, speed: mph * 0.44704,
                                        acknowledgementInterval: interval) != nil
        }
        XCTAssertTrue(eligible(from: 0, to: 44))
        XCTAssertFalse(eligible(from: 100, to: 144))
        XCTAssertFalse(eligible(from: 0, to: 44, mph: 85))
        XCTAssertFalse(eligible(from: 44, to: 0))
        XCTAssertFalse(eligible(from: 0, to: 44, interval: 1.1))
        XCTAssertFalse(eligible(from: 0, to: 80))
    }

    func testConfirmedRewindRearmsWaitsAndRestoresEarlierInstructionAndSection() throws {
        let track = try XCTUnwrap(RouteTrack([a, b, c]))
        let corner = track.cumulative[1]
        let first = RouteStop(name: "Before the turn", metres: corner - 12, waitSeconds: 30)
        let second = RouteStop(name: "Shop", metres: corner + 8, waitSeconds: 20)
        let stops = [first, second]
        let sections = [
            RouteTravelSection(id: UUID(), startMetres: 0, endMetres: corner, mode: .walk, speedMPH: 3),
            RouteTravelSection(id: UUID(), startMetres: corner, endMetres: track.length, mode: .drive, speedMPH: 85)
        ]
        let steps = [
            RouteInstruction(id: 0, text: "Approach", endDistance: corner),
            RouteInstruction(id: 1, text: "Turn left", endDistance: track.length,
                             isTurnByTurn: true, maneuver: .init(metres: corner, point: b))
        ]
        let timing = RouteTimingProfile(track: track, mode: .walk, speed: sections[0].metresPerSecond,
                                       smooth: false, stops: stops, sections: sections)
        let approach = try XCTUnwrap(timing.metres(before: corner, leadSeconds: 4))
        XCTAssertEqual(corner - approach, 4 * 3 * 0.44704, accuracy: 0.001)
        var journey = JourneyProgress(totalMetres: track.length)
        journey.confirmPosition(second.metres)
        var progress = RouteStopProgress()
        progress.seek(to: second.metres, stops: stops)
        XCTAssertEqual(progress.nextMovementBoundary(in: stops)?.id, second.id)
        progress.arrive(second)
        progress.tick(2, maximumElapsed: 2)
        XCTAssertEqual(progress.remainingSeconds, 18)

        journey.confirmPosition(approach)
        progress.seek(to: approach, stops: stops)
        XCTAssertEqual(journey.instructionIndex(in: steps), 0)
        XCTAssertEqual(RouteTravelSection.current(in: sections, at: journey.travelledMetres)?.mode, .walk)
        XCTAssertEqual(progress.completed, [first.id])
        XCTAssertNil(progress.currentID)
        XCTAssertEqual(progress.nextMovementBoundary(in: stops)?.id, second.id)
        progress.arrive(second)
        XCTAssertEqual(progress.remainingSeconds, 20)

        progress.seek(to: first.metres, stops: stops)
        progress.arrive(first)
        XCTAssertEqual(progress.remainingSeconds, 30)
    }
}
