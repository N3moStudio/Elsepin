import XCTest
@testable import SessionPresentation

final class PlaybackAuditTests: XCTestCase {
    private func write(_ east: Double, _ north: Double, _ time: Double, lag: Double = 0.05) -> PlaybackAudit.Write {
        let degrees = 180 / Double.pi / 6_371_000
        let point = RoutePoint(latitude: north * degrees, longitude: east * degrees)
        return PlaybackAudit.Write(point: point, sent: time, accepted: time + lag)
    }

    func testSlowerLastConfirmationChangesOnlyAcceptedPaceAndCadence() throws {
        let writes = (0...11).map { i in
            let time = Double(i) / 2
            return write(25 * 0.44704 * time, 0, time, lag: i == 11 ? 0.55 : 0.05)
        }
        let audit = try XCTUnwrap(PlaybackAudit(writes))
        XCTAssertEqual(audit.sentMPH, 25, accuracy: 0.00001)
        XCTAssertEqual(audit.acceptedMPH, 25 * 5.5 / 6, accuracy: 0.00001)
        XCTAssertEqual(audit.acceptedWritesPerSecond, 11.0 / 6, accuracy: 0.00001)
        XCTAssertEqual(audit.medianWriteIntervalMilliseconds, 500, accuracy: 0.00001)
        XCTAssertEqual(audit.medianAdapterLatencyMilliseconds, 50, accuracy: 0.00001)
    }

    func testAlternatingAdapterDelaysCanRaiseConfirmedSpeedAboveTarget() throws {
        let writes = (0...11).map { i in
            let time = Double(i) / 4
            return write(0, -85 * 0.44704 * time, time, lag: i.isMultiple(of: 2) ? 0.145 : 0.020)
        }
        let audit = try XCTUnwrap(PlaybackAudit(writes))
        XCTAssertEqual(audit.sentMPH, 85, accuracy: 0.00001)
        XCTAssertEqual(audit.acceptedMPH, 85 * 2.75 / 2.625, accuracy: 0.00001)
        XCTAssertEqual(audit.acceptedWritesPerSecond, 11 / 2.625, accuracy: 0.00001)
        XCTAssertEqual(audit.medianWriteIntervalMilliseconds, 250, accuracy: 0.00001)
        XCTAssertEqual(audit.medianAdapterLatencyMilliseconds, 82.5, accuracy: 0.00001)
    }

    func testCornerAndReturnUseAllVisitedSegments() throws {
        let corner = [write(0, 0, 0), write(10, 0, 1), write(10, 10, 2)]
        let outAndBack = corner + [write(10, 0, 3), write(0, 0, 4)]
        for trace in [corner, outAndBack] {
            let audit = try XCTUnwrap(PlaybackAudit(trace))
            XCTAssertEqual(audit.sentMPH, 10 / 0.44704, accuracy: 0.00001)
            XCTAssertEqual(audit.acceptedMPH, 10 / 0.44704, accuracy: 0.00001)
        }
    }

    func testStationaryTraceHasZeroSpeed() throws {
        let audit = try XCTUnwrap(PlaybackAudit([write(0, 0, 0), write(0, 0, 1)]))
        XCTAssertEqual(audit.acceptedMPH, 0)
        XCTAssertEqual(audit.sentMPH, 0)
    }

    func testRejectsIncompleteInvalidOrOverlappingWrites() {
        let initial = write(0, 0, 0)
        XCTAssertNil(PlaybackAudit([]))
        XCTAssertNil(PlaybackAudit([initial]))
        for bad in [write(1, 0, 0.01), write(1, 0, -1), write(1, 0, 1, lag: -0.1),
                    write(1, 0, 1, lag: 0), write(1, 0, 1, lag: .infinity),
                    write(1, 0, .infinity), write(1, .nan, 1)] {
            XCTAssertNil(PlaybackAudit([initial, bad]))
        }
    }
}
