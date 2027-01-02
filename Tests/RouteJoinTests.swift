import Foundation
import XCTest
@testable import SessionPresentation

final class RouteJoinTests: XCTestCase {
    private let id = UUID()
    private let line = RouteTrack([RoutePoint(latitude: 0, longitude: 0),
                                   RoutePoint(latitude: 0, longitude: 0.05)])!

    private func marker(_ metres: Double, on track: RouteTrack? = nil) throws -> RouteJoinPoint {
        try XCTUnwrap(RouteJoinPoint(routeID: id, track: track ?? line, metres: metres))
    }

    func testNoSilentChoiceOfCrossingLapOrUturnWhileRefining() throws {
        let cross = try XCTUnwrap(RouteTrack([RoutePoint(latitude: -0.01, longitude: -0.01),
                                              RoutePoint(latitude: 0.01, longitude: 0.01),
                                              RoutePoint(latitude: 0.01, longitude: -0.01),
                                              RoutePoint(latitude: -0.01, longitude: 0.01)]))
        let matcher = RouteJoinMatcher(routeID: id, track: cross)
        XCTAssertNil(matcher.point(near: RoutePoint(latitude: 0, longitude: 0), tolerance: 15))
        let first = try XCTUnwrap(matcher.point(near: cross.point(at: cross.cumulative[1] / 2 - 10), tolerance: 15))
        let other = cross.point(at: cross.cumulative[2] + cross.cumulative[1] / 2 + 10)
        XCTAssertNotNil(matcher.point(near: other, tolerance: 15))
        XCTAssertNil(matcher.point(near: other, tolerance: 15, refining: first))
        let later = try XCTUnwrap(matcher.adjusting(first, by: 20))
        XCTAssertEqual(later.metres, first.metres + 20)
        XCTAssertEqual(matcher.adjusting(later, by: -20), first)
        let outAndBack = try XCTUnwrap(RouteTrack(line.points + [line.points[0]]))
        let repeated = RouteJoinMatcher(routeID: id, track: outAndBack)
        XCTAssertNil(repeated.point(near: line.point(at: 312), tolerance: 8))
        XCTAssertNil(repeated.point(near: line.point(at: line.length - 1), tolerance: 8))
        XCTAssertNil(repeated.adjusting(try marker(300), by: -300))
    }

    func testBoundsMissStaleTargetAndDateline() throws {
        let track = try XCTUnwrap(RouteTrack([RoutePoint(latitude: 52, longitude: 179.95),
                                              RoutePoint(latitude: 52, longitude: -179.95)]))
        let policy = RouteJoinPolicy(minimumSkipped: 20, minimumRemaining: 100, ambiguity: 1)
        let matcher = RouteJoinMatcher(routeID: id, track: track, policy: policy)
        let point = try XCTUnwrap(matcher.point(near: track.point(at: 1_500), tolerance: 15))
        XCTAssertEqual(point.metres, 1_500, accuracy: 0.01)
        XCTAssertNil(matcher.point(near: line.points[0], tolerance: 12))
        XCTAssertNil(matcher.point(near: point.point, tolerance: .nan))
        XCTAssertFalse(policy.permits(19.99, length: track.length))
        XCTAssertTrue(policy.permits(track.length - 100, length: track.length))
        XCTAssertFalse(policy.permits(track.length - 99.99, length: track.length))
        XCTAssertNil(RouteJoinSlice(at: point, routeID: UUID(), track: track, source: .gpx,
                                   stops: [], instructions: [], sections: [], spans: []))
        XCTAssertNil(RouteJoinSlice(at: point, routeID: id, track: line, source: .gpx,
                                   stops: [], instructions: [], sections: [], spans: []))
    }

    func testRebasedPartialSegmentKeepsTrueGeometryAndSuppliedStep() throws {
        let track = try XCTUnwrap(RouteTrack([RoutePoint(latitude: 64, longitude: 0),
                                              RoutePoint(latitude: 71, longitude: 9),
                                              RoutePoint(latitude: 71, longitude: 12)]))
        let point = try marker(track.cumulative[1] / 4, on: track)
        let step = RouteInstruction(id: 8, text: RouteInstruction.suppliedPathText,
                                    endDistance: track.length, isTurnByTurn: false)
        let stops = [RouteStop(name: "Hill", metres: track.cumulative[1] / 2, waitSeconds: 90),
                     RouteStop(name: "Summit", metres: track.length - 10, waitSeconds: 0)]
        let slice = try XCTUnwrap(RouteJoinSlice(at: point, routeID: id, track: track, source: .gpx,
            stops: stops, instructions: [step], sections: [], spans: []))
        XCTAssertEqual(slice.track.points, [point.point] + track.points.dropFirst())
        XCTAssertEqual(slice.instructions.first?.endDistance, slice.track.length)
        XCTAssertEqual(slice.instructions.first?.isTurnByTurn, false)
        XCTAssertEqual(slice.stops.map(\.id), stops.map(\.id))
        for (before, after) in zip(stops, slice.stops) {
            XCTAssertLessThan(track.point(at: before.metres).distance(to: slice.track.point(at: after.metres)), 0.001)
        }
    }

    func testKeepOutgoingLegsAndValidTurnsOnly() throws {
        let sections = [
            RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 250, mode: .walk, speedMPH: 3),
            RouteTravelSection(id: UUID(), startMetres: 250, endMetres: 600, mode: .drive, speedMPH: 28),
            RouteTravelSection(id: UUID(), startMetres: 600, endMetres: line.length, mode: .drive, speedMPH: 46)
        ]
        let paths = [RoutePathSpan(startMetres: 0, endMetres: 250, source: .apple(.walking)),
                     RoutePathSpan(startMetres: 250, endMetres: line.length, source: .apple(.driving))]
        let steps = [(0.0, 250.0), (250.0, 600.0), (600.0, line.length)].enumerated().map { i, span in
            RouteInstruction(id: i, text: "Road \(i)", endDistance: span.1, isTurnByTurn: true,
                maneuver: .init(metres: span.0, point: line.point(at: span.0)))
        }
        func joined(_ metres: Double) throws -> RouteJoinSlice {
            try XCTUnwrap(RouteJoinSlice(at: try marker(metres), routeID: id, track: line, source: .mixedModes,
                stops: [], instructions: steps, sections: sections, spans: paths))
        }
        let slice = try joined(250)
        XCTAssertEqual(slice.source, .apple(.driving))
        XCTAssertEqual(slice.sections.map(\.id), Array(sections.dropFirst()).map(\.id))
        XCTAssertEqual(slice.sections.map(\.speedMPH), [28, 46])
        XCTAssertEqual(slice.spans.first?.startMetres, 0)
        XCTAssertEqual(slice.instructions.map(\.text), ["Road 1", "Road 2"])
        XCTAssertEqual(slice.instructions[0].maneuver?.metres, 0)
        let mid = try joined(450)
        XCTAssertNil(mid.instructions[0].maneuver)
        XCTAssertEqual(mid.instructions[0].text, "Road 1")
        let turn = try XCTUnwrap(mid.instructions[1].jumpAnchor(on: mid.track, source: mid.source,
                                                              previousEnd: mid.instructions[0].endDistance))
        XCTAssertEqual(turn.metres, 150, accuracy: 0.001)
        XCTAssertEqual(turn.point, line.point(at: 600))
    }

    func testBoundaryRetainsStopAndZeroWaitEvenAtOverlappingPositions() throws {
        let stops = [RouteStop(name: "Skipped", metres: 99.98, waitSeconds: 90),
                     RouteStop(name: "A", metres: 100, waitSeconds: 12),
                     RouteStop(name: "B", metres: 100, waitSeconds: 0),
                     RouteStop(name: "C", metres: 100, waitSeconds: 60)]
        let slice = try XCTUnwrap(RouteJoinSlice(at: try marker(100), routeID: id, track: line, source: .drawn,
            stops: stops, instructions: [], sections: [], spans: []))
        XCTAssertEqual(slice.stops.map(\.name), ["A", "B", "C"])
        XCTAssertEqual(slice.stops.map(\.metres), [0, 0, 0])
        XCTAssertEqual(slice.stops.map(\.waitSeconds), [12, 0, 60])
        XCTAssertEqual(stops[0].waitSeconds, 90)
    }

    func testETAIncludesOnlyOutstandingEarlierWaitAndApproach() throws {
        let a = RouteStop(name: "A", metres: 100, waitSeconds: 20)
        let b = RouteStop(name: "B", metres: 100, waitSeconds: 10)
        let c = RouteStop(name: "C", metres: 300, waitSeconds: 600)
        let stops = [a, b, c]
        let timing = RouteTimingProfile(track: line, mode: .walk, speed: 2, smooth: false, stops: stops, sections: [])
        var progress = RouteStopProgress()
        progress.arrive(a)
        progress.tick(15, maximumElapsed: 15)
        let current = try XCTUnwrap(RouteJoinStops(stops: stops, length: line.length, from: 100, progress: progress))
        XCTAssertEqual(current.visit(a.id, approachSeconds: 0, timing: timing), .upcoming(arrivalSeconds: 0, waitSeconds: 5))
        XCTAssertEqual(current.visit(b.id, approachSeconds: 0, timing: timing), .upcoming(arrivalSeconds: 5, waitSeconds: 10))
        XCTAssertEqual(current.visit(c.id, approachSeconds: 30, timing: timing), .upcoming(arrivalSeconds: 145, waitSeconds: 600))
        XCTAssertEqual(current.visit(c.id, approachSeconds: nil, timing: timing), .upcoming(arrivalSeconds: nil, waitSeconds: 600))
        let slice = try XCTUnwrap(RouteJoinSlice(at: try marker(100), routeID: id, track: line, source: .gpx,
            stops: stops, instructions: [], sections: [], spans: [], progress: progress))
        XCTAssertEqual(slice.stops.map(\.waitSeconds), [5, 10, 600])
        XCTAssertNil(RouteJoinStops(stops: stops, length: line.length, from: 200, progress: progress))
        progress.finish()
        let done = try XCTUnwrap(RouteJoinStops(stops: stops, length: line.length, from: 100, progress: progress))
        XCTAssertEqual(done.visit(a.id, approachSeconds: 0, timing: timing), .skipped)
        XCTAssertEqual(done.visit(c.id, approachSeconds: 0, timing: timing), .upcoming(arrivalSeconds: 110, waitSeconds: 600))
    }

    func testRebaseMappedAndCustomSpeedIntervalsWithoutStretchingShortFragment() throws {
        let mapped = RoadSpeedProfile(date: 20251203, zones: [
            .init(start: 50, end: 450, metresPerSecond: 18), .init(start: 800, end: 920, metresPerSecond: 12)])
        let edited = try XCTUnwrap(mapped.settingPartMPH(24, for: .init(start: 500, end: 770, metresPerSecond: nil),
                                                         length: line.length))
        func joined(_ metres: Double) throws -> RouteJoinSlice? {
            RouteJoinSlice(at: try marker(metres), routeID: id, track: line, source: .apple(.driving),
                           stops: [], instructions: [], sections: [], spans: [], limits: edited)
        }
        let slice = try XCTUnwrap(joined(300))
        XCTAssertEqual(slice.limits?.limit(at: 0), 18)
        XCTAssertEqual(slice.limits?.stretchMPH(at: 201), 24)
        XCTAssertEqual(slice.limits?.limit(at: 505), 12)
        XCTAssertTrue(slice.limits?.isValid(length: slice.track.length) == true)
        XCTAssertEqual(try joined(530)?.limits?.stretchMPH(at: 0), 24)
        XCTAssertNotNil(try joined(425))
        XCTAssertNil(try joined(440))
        XCTAssertNil(try XCTUnwrap(joined(1000)).limits)
    }

    func testCustomTargetAfterLastMappedZoneSurvivesAsAnUnmappedSpeed() throws {
        let mapped = RoadSpeedProfile(date: 20251203, zones: [.init(start: 0, end: 150, metresPerSecond: 12)])
        let edited = try XCTUnwrap(mapped.settingPartMPH(35, for: .init(start: 155, end: 480, metresPerSecond: nil),
                                                         length: line.length))
        let slice = try XCTUnwrap(RouteJoinSlice(at: try marker(300), routeID: id, track: line,
            source: .apple(.driving), stops: [], instructions: [], sections: [], spans: [], limits: edited))
        let profile = try XCTUnwrap(slice.limits)
        XCTAssertTrue(profile.zones.isEmpty)
        XCTAssertEqual(profile.stretchMPH(at: 0), 35)
        XCTAssertNil(profile.stretchMPH(at: 181))
        XCTAssertTrue(profile.isValid(length: slice.track.length))
    }

    func testTrafficPreservesSeedBandsDelayIDsAndCheckpointRoundTrip() throws {
        let steps = (1...15).map { i -> RouteInstruction in
            let m = Double(i * 300)
            return RouteInstruction(id: i, text: "Turn", endDistance: m + 20, isTurnByTurn: true,
                maneuver: RouteManeuverAnchor(metres: m, point: line.point(at: m)))
        }
        let traffic = DriveTraffic(level: .heavy, seed: 42, track: line, source: .apple(.driving),
            instructions: steps, planned: [], sections: [], limits: nil, fallback: .drive, speedMPH: 30)
        let first = try XCTUnwrap(traffic.delays.first)
        let start = first.metres - 15
        let slice = try XCTUnwrap(RouteJoinSlice(at: try marker(start), routeID: id, track: line,
            source: .apple(.driving), stops: [], instructions: steps, sections: [], spans: [], traffic: traffic))
        let result = try XCTUnwrap(slice.traffic)
        XCTAssertTrue(slice.stops.isEmpty)
        XCTAssertEqual(result.delays.map(\.id), traffic.delays.map(\.id))
        XCTAssertEqual(try XCTUnwrap(result.delays.first).metres, 15, accuracy: 0.0001)
        XCTAssertTrue(result.valid(length: slice.track.length, planned: []))
        for m in stride(from: 1.0, through: 2_000, by: 17) {
            XCTAssertEqual(result.pace.speed(at: m, cruise: 10, limit: nil),
                           traffic.pace.speed(at: start + m, cruise: 10, limit: nil))
            XCTAssertEqual(result.pace.nextChange(after: m), traffic.pace.nextChange(after: start + m) - start, accuracy: 0.0001)
        }
        XCTAssertEqual(try JSONDecoder().decode(DriveTraffic.self, from: JSONEncoder().encode(result)), result)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(traffic), as: UTF8.self).contains("\"join\""))
        var waiting = RouteStopProgress()
        waiting.arrive(first)
        waiting.tick(first.waitSeconds - 1.5, maximumElapsed: first.waitSeconds)
        let partial = try XCTUnwrap(RouteJoinSlice(at: try marker(first.metres), routeID: id, track: line,
            source: .apple(.driving), stops: [], instructions: steps, sections: [], spans: [],
            traffic: traffic, progress: waiting))
        XCTAssertEqual(partial.traffic?.delays.first?.waitSeconds, 1.5)
        XCTAssertEqual(partial.traffic?.delays.first?.metres, 0)
        let now = Date()
        let trip = SavedTrip(name: "Drive", mode: .drive, speedMPH: 30, smoothMovement: true,
                             originName: "Join here", destinationName: "B", points: partial.track.points,
                             source: partial.source, instructions: partial.instructions, stops: partial.stops,
                             calculatedAt: now)
        let checkpoint = TripCheckpoint(trip: trip, metres: 0, stops: RouteStopProgress(), confirmedAt: now,
                                        savedAt: now, arrival: .stay, traffic: partial.traffic)
        let loaded = try JSONDecoder().decode(TripCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        XCTAssertTrue(loaded.isValid)
        XCTAssertEqual(loaded.traffic, partial.traffic)
    }

    func testJoinOwnsGesturesAndACameraGestureCannotCommitAnEdit() throws {
        var input = TravelMapInput()
        let matcher = RouteJoinMatcher(routeID: id, track: line)
        input.enter(.join)
        XCTAssertTrue(input.ownsMap)
        input.begin()
        XCTAssertNil(input.end(tapMetres: 100))
        input.begin()
        input.hold()
        input.refine(line.point(at: 100), on: matcher, tolerance: 5)
        input.refine(line.point(at: 120), on: matcher, tolerance: 5)
        let selected = try XCTUnwrap(input.candidate)
        XCTAssertEqual(selected.metres, 120, accuracy: 0.01)
        XCTAssertEqual(input.end(), .setJoin(selected))
        XCTAssertNil(input.end())
        input.enter(.stops)
        let stop = UUID()
        input.begin(on: stop)
        XCTAssertEqual(input.end(), .select(stop))
        input.begin()
        input.cameraGesture()
        XCTAssertNil(input.end(tapMetres: 80))
        input.begin(on: stop)
        input.hold()
        input.refine(line.point(at: 100), on: matcher, tolerance: 5)
        input.begin() // pinch, even if the first touch was already dragging
        XCTAssertNil(input.end(tapMetres: 100))
        input.begin()
        XCTAssertEqual(input.end(tapMetres: 80), .add(80))
        input.begin(on: stop)
        input.hold()
        input.refine(line.point(at: 120), on: matcher, tolerance: 5)
        XCTAssertEqual(input.end(), .move(stop, selected.metres))
        input.leave()
        XCTAssertFalse(input.ownsMap)
        input.begin()
        XCTAssertNil(input.end(tapMetres: 100))
    }
}
