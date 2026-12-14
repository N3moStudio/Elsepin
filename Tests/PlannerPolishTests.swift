import Foundation
import XCTest
@testable import SessionPresentation

final class PlannerPolishTests: XCTestCase {
    private func drive() throws -> RouteTrack {
        try XCTUnwrap(RouteTrack([
            .init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.005),
            .init(latitude: 0.005, longitude: 0.005)
        ]))
    }

    func testReorderPreservesLatestWaitAndIncomingLegIdentity() throws {
        let first = TripWaypoint(name: "Oak", point: .init(latitude: 3, longitude: 2), waitSeconds: 12)
        var second = TripWaypoint(name: "Elm", point: .init(latitude: 4, longitude: 1), waitSeconds: 20)
        let request = [second.id, first.id]
        second.waitSeconds = 45
        let reordered = try XCTUnwrap(RouteStopOrder.applying(request, to: [first, second]))
        XCTAssertEqual(reordered, [second, first])
        let choices = [first.id: RouteLegChoice(mode: .walk, speedMPH: 3),
                       second.id: RouteLegChoice(mode: .drive, speedMPH: 25)]
        XCTAssertEqual(reordered.compactMap { choices[$0.id]?.speedMPH }, [25, 3])
        XCTAssertNil(RouteStopOrder.applying(request, to: reordered))
        XCTAssertNil(RouteStopOrder.applying([first.id, first.id], to: [first, second]))
        XCTAssertNil(RouteStopOrder.applying([first.id, UUID()], to: [first, second]))
        XCTAssertNil(RouteStopOrder.applying(request, to: [second]))
        let many = (0...8).map { TripWaypoint(name: "Stop \($0)", point: first.point) }
        XCTAssertNil(RouteStopOrder.applying(many.reversed().map(\.id), to: many))
    }

    func testPracticeUsesCachedSpeedCurveForBendsAndGaps() throws {
        let track = try drive()
        let limits = RoadSpeedProfile(date: 20260810, zones: [.init(start: 730, end: 960, metresPerSecond: 7)])
        let timing = RouteTimingProfile(track: track, mode: .drive, speed: 19, smooth: true,
                                        stops: [], sections: [], limits: limits)
        XCTAssertEqual(timing.previewPace(at: 0).state, .accelerating)
        XCTAssertEqual(timing.previewPace(at: track.length).state, .finished)
        XCTAssertLessThan(timing.previewPace(at: track.cumulative[1]).speed, 8)
        XCTAssertTrue((470...545).contains { timing.previewPace(at: Double($0)).state == .braking })
        XCTAssertEqual(timing.previewPace(at: 200).speed, 19, accuracy: 0.01)
        XCTAssertEqual(timing.previewPace(at: 880).speed, 7, accuracy: 0.01)
        for fraction in stride(from: 0.0, through: 1, by: 0.01) {
            let metres = fraction * track.length
            let elapsed = timing.seconds - timing.remaining(from: metres)
            XCTAssertEqual(timing.position(atMovingTime: elapsed), metres, accuracy: 0.0001)
        }
        var preview = RouteRehearsal()
        preview.rate = 10
        preview.isPlaying = true
        for second in 1...Int(timing.seconds) {
            preview.advance(seconds: 0.1, length: track.length, speed: 19, sections: [],
                            stops: [], mode: .drive, limits: limits, timing: timing)
            XCTAssertEqual(preview.metres, timing.position(atMovingTime: Double(second)), accuracy: 0.001)
        }
    }

    func testPracticeSplitsDwellOnceAndResumesFromSeek() throws {
        let track = try drive()
        let stop = RouteStop(name: "Gate", metres: 200, waitSeconds: 8)
        let timing = RouteTimingProfile(track: track, mode: .drive, speed: 20, smooth: false,
                                        stops: [stop], sections: [], limits: nil)
        var preview = RouteRehearsal()
        preview.rate = 100
        preview.isPlaying = true
        func advance(_ duration: Double) {
            preview.advance(seconds: duration, length: track.length, speed: 20,
                            sections: [], stops: [stop], mode: .drive, timing: timing)
        }
        advance(0.13)
        XCTAssertEqual(preview.metres, 200, accuracy: 0.001)
        XCTAssertEqual(preview.waitingSeconds, 5, accuracy: 0.001)
        advance(0.07)
        XCTAssertEqual(preview.metres, 240, accuracy: 0.001)
        preview.seek(to: 200, length: track.length, stops: [stop])
        advance(0.1)
        XCTAssertFalse(preview.isPlaying)
        XCTAssertEqual(preview.waitingSeconds, 8)
        preview.skipWait()
        preview.isPlaying = true
        advance(0.1)
        XCTAssertEqual(preview.metres, 400, accuracy: 0.001)
        advance(0.25)
        advance(0.25)
        XCTAssertFalse(preview.isPlaying)
        XCTAssertEqual(preview.metres, track.length, accuracy: 0.001)
    }
}
