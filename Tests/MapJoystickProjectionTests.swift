import XCTest
@testable import SessionPresentation

final class MapJoystickProjectionTests: XCTestCase {
    func testDownFollowsAllFourMapOrientations() {
        for (heading, east, north) in [(0.0, 0.0, -1.0), (90, -1, 0), (180, 0, 1), (270, 1, 0)] {
            let vector = MapJoystickProjection.vector(right: 0, down: 1, heading: heading)
            XCTAssertEqual(vector.east, east, accuracy: 0.000001)
            XCTAssertEqual(vector.north, north, accuracy: 0.000001)
        }
    }

    func testRightAndDiagonalsStayAlignedWithTheScreen() {
        for heading in stride(from: -360.0, through: 720.0, by: 15) {
            for (right, down) in [(1.0, 0.0), (-0.4, 0.7), (0.3, -0.2), (0, 0)] {
                let vector = MapJoystickProjection.vector(right: right, down: down, heading: heading)
                // Project the geographic movement back onto the visible map.
                let angle = heading * .pi / 180
                let screenRight = vector.east * cos(angle) - vector.north * sin(angle)
                let screenDown = -vector.east * sin(angle) - vector.north * cos(angle)
                XCTAssertEqual(screenRight, right, accuracy: 0.000001)
                XCTAssertEqual(screenDown, down, accuracy: 0.000001)
                XCTAssertEqual(hypot(vector.east, vector.north), hypot(right, down), accuracy: 0.000001)
            }
        }
    }

    func testRotatingWhileHoldingStickUsesTheNewHeading() {
        let before = MapJoystickProjection.vector(right: 0, down: -0.5, heading: 0)
        let after = MapJoystickProjection.vector(right: 0, down: -0.5, heading: 90)
        XCTAssertEqual(before.north, 0.5, accuracy: 0.000001)
        XCTAssertEqual(after.east, 0.5, accuracy: 0.000001)
        XCTAssertEqual(after.north, 0, accuracy: 0.000001)
    }

    func testInvalidInputCannotProduceMovement() {
        for (right, down, heading) in [(Double.nan, 1.0, 0.0), (1, .infinity, 0), (1, 1, .nan)] {
            let vector = MapJoystickProjection.vector(right: right, down: down, heading: heading)
            XCTAssertEqual(vector.east, 0)
            XCTAssertEqual(vector.north, 0)
        }
    }

    func testJoystickCrossesDateLineInEitherDirectionAtWalkingSpeed() throws {
        let metres = 3.0 * 0.44704 * 0.25
        for sign in [-1.0, 1.0] {
            let start = RoutePoint(latitude: 0, longitude: sign * 179.999999)
            let end = try XCTUnwrap(MapJoystickProjection.offset(from: start, eastMeters: sign * metres, northMeters: 0))
            XCTAssertLessThan(end.longitude * sign, 0)
            XCTAssertEqual(end.latitude, 0, accuracy: 1e-12)
            XCTAssertEqual(RoutePoint.longitudeDelta(end.longitude - start.longitude),
                           sign * metres / 6_378_137 * 180 / .pi, accuracy: 1e-12)
        }
    }

    func testJoystickDistanceAndDirectionSurvivePolarCrossings() throws {
        for sign in [-1.0, 1.0] {
            let near = RoutePoint(latitude: sign * 89.999999, longitude: 30)
            let crossed = try XCTUnwrap(MapJoystickProjection.offset(from: near, eastMeters: 0, northMeters: sign))
            XCTAssertEqual(crossed.longitude, -150, accuracy: 1e-8)
            XCTAssertLessThan(abs(crossed.latitude), 90)
            for latitude in [0, sign * 47, near.latitude, sign * 90] {
                let start = RoutePoint(latitude: latitude, longitude: -179.999999)
                for heading in stride(from: 0.0, to: 360, by: 15) {
                    let vector = MapJoystickProjection.vector(right: 3, down: -4, heading: heading)
                    let end = try XCTUnwrap(MapJoystickProjection.offset(from: start,
                        eastMeters: vector.east, northMeters: vector.north))
                    XCTAssertTrue(end.isValid)
                    // RoutePoint uses the mean radius. Steering uses the equatorial radius.
                    XCTAssertEqual(start.distance(to: end), 5 * 6_371_000 / 6_378_137, accuracy: 1e-6)
                }
            }
        }
    }

    func testJoystickOffsetPreservesRestAndRejectsInvalidInput() {
        let point = RoutePoint(latitude: 90, longitude: -180)
        XCTAssertEqual(MapJoystickProjection.offset(from: point, eastMeters: 0, northMeters: 0), point)
        XCTAssertNil(MapJoystickProjection.offset(from: point, eastMeters: .nan, northMeters: 1))
        XCTAssertNil(MapJoystickProjection.offset(from: point, eastMeters: 1, northMeters: .infinity))
        XCTAssertNil(MapJoystickProjection.offset(from: RoutePoint(latitude: 91, longitude: 1),
                                                  eastMeters: 1, northMeters: 0))
    }
}
