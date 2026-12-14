import XCTest
@testable import SessionPresentation

final class RouteMarkerTests: XCTestCase {
    private func screen(_ x: Double, _ y: Double) -> RouteScreenPoint { RouteScreenPoint(x: x, y: y) }

    func testCourseFacesTravelAcrossDateLineAndTurnsAtWaypoint() throws {
        let track = try XCTUnwrap(RouteTrack([
            RoutePoint(latitude: 1, longitude: 179.99),
            RoutePoint(latitude: 1, longitude: -179.99),
            RoutePoint(latitude: 0, longitude: -179.99)
        ]))
        XCTAssertEqual(track.course(at: 0), 90, accuracy: 0.001)
        XCTAssertEqual(track.course(at: track.cumulative[1]), 180, accuracy: 0.001)
        XCTAssertEqual(track.course(at: track.length), 180, accuracy: 0.001)
    }

    func testContinuousDragVisitsPointsBetweenVerticesOnDenseCurves() throws {
        let points = (0...80).map { screen(Double($0) * 4, sin(Double($0) / 8) * 40) }
        let segments = (1..<points.count).map { index in
            RouteScreenSegment(start: points[index - 1], end: points[index],
                startMetres: Double(index - 1) * 10, endMetres: Double(index) * 10)
        }
        var previous = 0.0
        for index in segments.indices {
            for fraction in [0.15, 0.5, 0.85] {
                let segment = segments[index]
                let query = screen(segment.start.x + (segment.end.x - segment.start.x) * fraction,
                                   segment.start.y + (segment.end.y - segment.start.y) * fraction)
                let result = try XCTUnwrap(RouteScreenSnap.closest(to: query, segments: segments, preferredDistance: previous))
                XCTAssertEqual(result.metres, segment.startMetres + fraction * 10, accuracy: 0.000001)
                XCTAssertLessThan(result.distance, 0.000001)
                previous = result.metres
            }
        }
    }

    func testDragPassesCornerInBothDirectionsWithoutSticking() throws {
        let segments = [
            RouteScreenSegment(start: screen(0, 100), end: screen(100, 100), startMetres: 0, endMetres: 1000),
            RouteScreenSegment(start: screen(100, 100), end: screen(100, 0), startMetres: 1000, endMetres: 2000)
        ]
        let after = try XCTUnwrap(RouteScreenSnap.closest(to: screen(100, 98), segments: segments, preferredDistance: 990))
        XCTAssertEqual(after.metres, 1020, accuracy: 0.000001)
        XCTAssertEqual(after.point, screen(100, 98))
        let before = try XCTUnwrap(RouteScreenSnap.closest(to: screen(98, 100), segments: segments, preferredDistance: after.metres))
        XCTAssertEqual(before.metres, 980, accuracy: 0.000001)
        XCTAssertEqual(before.point, screen(98, 100))
    }

    func testRotatedScreenProjectionUsesSameCursorAsVisibleAndAcceptedPoint() throws {
        let track = try XCTUnwrap(RouteTrack([
            RoutePoint(latitude: 60, longitude: 12), RoutePoint(latitude: 60.02, longitude: 12.02)
        ]))
        let first = track.points[0], last = track.points[1]
        // A flat map's Mercator coordinates undergo scale, rotation and translation.
        func project(_ point: RoutePoint) -> RouteScreenPoint {
            let x = (point.longitude - first.longitude) * .pi / 180 * 100_000
            let y = (point.mercatorY - first.mercatorY) * 100_000
            return screen(200 + x * 0.6 - y * 0.8, 300 + x * 0.8 + y * 0.6)
        }
        let start = project(first), end = project(last)
        let query = screen(start.x + (end.x - start.x) * 0.63, start.y + (end.y - start.y) * 0.63)
        let snap = try XCTUnwrap(RouteScreenSnap.closest(to: query, segments: [
            RouteScreenSegment(start: start, end: end, startMetres: 0, endMetres: track.length)
        ], preferredDistance: 0))
        let accepted = RouteSeek(routeID: UUID(), metres: snap.metres, expiresAt: .distantFuture)
        let annotation = project(track.point(at: accepted.metres))
        XCTAssertEqual(snap.metres, track.length * 0.63, accuracy: 0.000001)
        XCTAssertEqual(annotation.x, snap.point.x, accuracy: 0.000001)
        XCTAssertEqual(annotation.y, snap.point.y, accuracy: 0.000001)
    }

    func testCrossingKeepsPreferredTraversalOnlyForSubpixelTies() throws {
        let repeated = [
            RouteScreenSegment(start: screen(0, 0), end: screen(100, 0), startMetres: 0, endMetres: 100),
            RouteScreenSegment(start: screen(100, 0), end: screen(0, 0), startMetres: 100, endMetres: 200)
        ]
        let outbound = try XCTUnwrap(RouteScreenSnap.closest(to: screen(25, 0), segments: repeated, preferredDistance: 0))
        let inbound = try XCTUnwrap(RouteScreenSnap.closest(to: screen(25, 0), segments: repeated, preferredDistance: 200))
        XCTAssertEqual(outbound.metres, 25)
        XCTAssertEqual(inbound.metres, 175)
    }

    func testScreenSnappingRejectsMalformedAndCollapsedSegments() {
        let segments = [
            RouteScreenSegment(start: screen(0, 0), end: screen(0, 0), startMetres: 0, endMetres: 100),
            RouteScreenSegment(start: screen(0, 0), end: screen(.nan, 2), startMetres: 0, endMetres: 100),
            RouteScreenSegment(start: screen(0, 0), end: screen(10, 2), startMetres: 100, endMetres: 0)
        ]
        XCTAssertNil(RouteScreenSnap.closest(to: screen(1, 1), segments: segments, preferredDistance: 0))
        XCTAssertNil(RouteScreenSnap.closest(to: screen(.infinity, 1), segments: [], preferredDistance: 0))
    }

    func testIndexFindsCornersAfterDuplicatePointsAreRemoved() throws {
        let a = RoutePoint(latitude: 0, longitude: 0)
        let b = RoutePoint(latitude: 0, longitude: 0.01)
        let c = RoutePoint(latitude: 0.01, longitude: 0.01)
        let track = try XCTUnwrap(RouteTrack([a, a, b, b, c]))
        let index = RouteSnapIndex(track: track)
        for query in [RoutePoint(latitude: 0.00002, longitude: 0.01), RoutePoint(latitude: 0, longitude: 0.00998)] {
            let expected = try XCTUnwrap(track.nearest(to: query))
            let actual = try XCTUnwrap(index.nearest(to: query))
            XCTAssertEqual(actual.metres, expected.metres, accuracy: 0.000001)
            XCTAssertTrue(index.candidateSegments(near: query, preferredDistance: track.length).contains(actual.segmentIndex))
        }
    }

    func testSwiftIndexCandidateEndsKeepBothNeighborhoodsInTrackOrder() throws {
        let points = (0...8).map { RoutePoint(latitude: 0, longitude: Double($0) * 0.001) }
        let track = try XCTUnwrap(RouteTrack([points[0]] + points + [points[8]]))
        let index = RouteSnapIndex(track: track, preferRust: false)
        let nearStart = RoutePoint(latitude: 0, longitude: 0.0015)
        let nearEnd = RoutePoint(latitude: 0, longitude: 0.00775)

        XCTAssertEqual(index.candidateSegments(near: nearStart, preferredDistance: track.cumulative[7]),
                       [1, 2, 3, 6, 7, 8])
        XCTAssertEqual(index.candidateSegments(near: nearStart, preferredDistance: track.cumulative[3]),
                       [1, 2, 3, 4])
        XCTAssertEqual(index.candidateSegments(near: nearEnd, preferredDistance: -1), [1, 2, 7, 8])
        XCTAssertEqual(index.candidateSegments(near: points[0], preferredDistance: -1), [1, 2])
        XCTAssertEqual(index.candidateSegments(near: nearEnd, preferredDistance: track.length + 1), [7, 8])
    }

    func testSwiftIndexRejectsMalformedQueriesAndKeepsInclusiveWindows() throws {
        let start = RoutePoint(latitude: 0, longitude: 0)
        let end = RoutePoint(latitude: 0, longitude: 0.01)
        let track = try XCTUnwrap(RouteTrack([start, end]))
        let index = RouteSnapIndex(track: track, preferRust: false)
        let invalidPoint = RoutePoint(latitude: 0, longitude: 181)

        XCTAssertNil(index.nearest(to: invalidPoint))
        XCTAssertNil(index.nearest(to: start, preferredDistance: .nan))
        XCTAssertNil(index.nearest(to: start, preferredDistance: .infinity))
        XCTAssertNil(index.nearest(to: start, within: (-Double.infinity)...0))
        XCTAssertNil(index.nearest(to: start, within: 0...Double.infinity))
        XCTAssertEqual(index.candidateSegments(near: invalidPoint, preferredDistance: 0), [])
        XCTAssertEqual(index.candidateSegments(near: start, preferredDistance: .nan), [])

        XCTAssertNil(index.nearest(to: start, within: (track.length + 1)...(track.length + 2)))
        let result = try XCTUnwrap(index.nearest(to: start, within: track.length...track.length))
        XCTAssertEqual(result.metres, track.length, accuracy: 0.00001)
        XCTAssertEqual(result.segmentIndex, 1)
    }

    func testIndexPreservesPreferredTraversalOnAnOverlappingReturnPath() throws {
        let track = try XCTUnwrap(RouteTrack([
            RoutePoint(latitude: 0, longitude: 0), RoutePoint(latitude: 0, longitude: 0.01), RoutePoint(latitude: 0, longitude: 0)
        ]))
        let index = RouteSnapIndex(track: track)
        let query = RoutePoint(latitude: 0, longitude: 0.0025)
        let early = try XCTUnwrap(index.nearest(to: query, preferredDistance: 0))
        let late = try XCTUnwrap(index.nearest(to: query, preferredDistance: track.length))
        XCTAssertEqual(early.metres, track.length / 8, accuracy: 0.000001)
        XCTAssertEqual(late.metres, track.length * 7 / 8, accuracy: 0.000001)
    }

    func testIndexHandlesBothSidesOfDateLineAndShortWrappedSegments() throws {
        let track = try XCTUnwrap(RouteTrack([
            RoutePoint(latitude: 1, longitude: 179.99), RoutePoint(latitude: 1, longitude: -179.99),
            RoutePoint(latitude: 1.01, longitude: -179.99)
        ]))
        let index = RouteSnapIndex(track: track)
        for query in [RoutePoint(latitude: 1.00001, longitude: 179.995), RoutePoint(latitude: 1.00001, longitude: -179.995),
                      RoutePoint(latitude: 1.005, longitude: -179.99001)] {
            let expected = try XCTUnwrap(track.nearest(to: query))
            let actual = try XCTUnwrap(index.nearest(to: query))
            XCTAssertEqual(actual.metres, expected.metres, accuracy: 0.00001)
        }
    }

    func testIndexedLongRouteMatchesExhaustiveNearestSearch() throws {
        let points = (0..<5000).map { index in
            RoutePoint(latitude: 37 + sin(Double(index) / 20) * 0.002, longitude: -122 + Double(index) * 0.00001)
        }
        let track = try XCTUnwrap(RouteTrack(points))
        let index = RouteSnapIndex(track: track)
        for sample in [5, 350, 1800, 3700, 4980] {
            let query = points[sample].interpolated(to: points[sample + 1], fraction: 0.4)
            let actual = try XCTUnwrap(index.nearest(to: query))
            let expected = try XCTUnwrap(track.nearest(to: query))
            XCTAssertEqual(actual.metres, expected.metres, accuracy: 0.00001)
            let candidates = index.candidateSegments(near: query, preferredDistance: 0)
            XCTAssertTrue(candidates.contains(actual.segmentIndex))
            XCTAssertLessThanOrEqual(candidates.count, 6)
        }
    }

    func testCachedInterpolationAndStrictVertexBounds() throws {
        let track = try XCTUnwrap(RouteTrack([
            RoutePoint(latitude: 81, longitude: 179), RoutePoint(latitude: 83, longitude: -179),
            RoutePoint(latitude: 82, longitude: -175)
        ]))
        for end in 1..<track.points.count {
            let start = track.cumulative[end - 1], length = track.cumulative[end] - start
            XCTAssertEqual(track.firstVertex(after: start), end)
            XCTAssertEqual(track.point(at: start), track.points[end - 1])
            for fraction in [0.01, 0.25, 0.9] {
                let actual = track.point(at: start + length * fraction)
                let expected = track.points[end - 1].interpolated(to: track.points[end], fraction: fraction)
                XCTAssertEqual(actual.latitude, expected.latitude, accuracy: 1e-11)
                XCTAssertEqual(actual.longitude, expected.longitude, accuracy: 1e-11)
            }
        }
        XCTAssertEqual(track.firstVertex(after: -1), 0)
        XCTAssertEqual(track.firstVertex(after: track.length), track.points.endIndex)
        XCTAssertEqual(track.firstVertex(after: .nan), track.points.endIndex)
        XCTAssertEqual(track.firstVertex(after: .infinity), track.points.endIndex)
    }

    func testSpatialSplitsPreserveRepeatedTraversalWithinDistanceWindow() throws {
        let outward = (0...40).map { i in
            RoutePoint(latitude: 32 + sin(Double(i) / 5) * 0.001, longitude: -110 + Double(i) * 0.0001)
        }
        let track = try XCTUnwrap(RouteTrack(outward + outward.dropLast().reversed()))
        let index = RouteSnapIndex(track: track)
        for end in [3, 17, 32] {
            let query = outward[end - 1].interpolated(to: outward[end], fraction: 0.3)
            let early = track.cumulative[end - 1] + (track.cumulative[end] - track.cumulative[end - 1]) * 0.3
            let late = track.length - early
            let unrestricted = try XCTUnwrap(index.nearest(to: query, preferredDistance: late))
            let restricted = try XCTUnwrap(index.nearest(to: query, preferredDistance: late, within: 0...(track.length / 2)))
            XCTAssertEqual(unrestricted.metres, late, accuracy: 0.00001)
            XCTAssertEqual(restricted.metres, early, accuracy: 0.00001)
            XCTAssertEqual(restricted.segmentIndex, end)
        }
        XCTAssertNil(index.nearest(to: RoutePoint(latitude: .nan, longitude: 0)))
        XCTAssertNil(index.nearest(to: outward[0], within: (track.length + 1)...(track.length + 2)))
    }

    func testExactCrossingTiePrefersEarlierPassAndEarlierSegmentAtSharedVertex() throws {
        let center = RoutePoint(latitude: 0, longitude: 0)
        let east = RoutePoint(latitude: 0, longitude: 0.002)
        let north = RoutePoint(latitude: 0.002, longitude: 0)
        let west = RoutePoint(latitude: 0, longitude: -0.002)
        let south = RoutePoint(latitude: -0.002, longitude: 0)
        let track = try XCTUnwrap(RouteTrack([center, east, north, west, center, south, west, north, east, center]))
        let index = RouteSnapIndex(track: track)
        let secondPass = track.cumulative[4]
        let equal = try XCTUnwrap(index.nearest(to: center, preferredDistance: secondPass / 2))
        XCTAssertEqual(equal.metres, 0)
        XCTAssertEqual(equal.segmentIndex, 1)
        let later = try XCTUnwrap(index.nearest(to: center, preferredDistance: secondPass))
        XCTAssertEqual(later.metres, secondPass)
        XCTAssertEqual(later.segmentIndex, 4)
        let boundary = try XCTUnwrap(index.nearest(to: center, within: secondPass...secondPass))
        XCTAssertEqual(boundary.metres, secondPass)
        XCTAssertEqual(boundary.segmentIndex, 4)
        let fallback = try XCTUnwrap(index.exhaustiveNearest(to: center, within: secondPass...secondPass))
        XCTAssertEqual(fallback.metres, secondPass)
        XCTAssertEqual(fallback.segmentIndex, 4)
    }

    func testScatteredIndexKeepsOriginalSegmentIdentityAndClipsDistanceWindow() throws {
        var seed: UInt64 = 107
        func nextFraction() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Double(seed >> 32) / Double(UInt32.max)
        }
        let points = (0..<1025).map { _ in
            RoutePoint(latitude: 37 + nextFraction() * 0.05, longitude: -122 + nextFraction() * 0.08)
        }
        let track = try XCTUnwrap(RouteTrack(points))
        let index = RouteSnapIndex(track: track)
        for end in [1, 17, 103, 511, 900, 1024] {
            let start = track.cumulative[end - 1]
            let length = track.cumulative[end] - start
            let query = points[end - 1].interpolated(to: points[end], fraction: 0.65)
            let actual = try XCTUnwrap(index.nearest(to: query))
            let exhaustive = try XCTUnwrap(track.nearest(to: query))
            XCTAssertEqual(actual.metres, start + length * 0.65, accuracy: 0.00001)
            XCTAssertEqual(actual.metres, exhaustive.metres, accuracy: 0.00001)
            XCTAssertEqual(actual.segmentIndex, end)
            let window = (start + length * 0.2)...(start + length * 0.4)
            let clipped = try XCTUnwrap(index.nearest(to: query, within: window))
            XCTAssertEqual(clipped.metres, window.upperBound, accuracy: 0.00001)
            XCTAssertEqual(clipped.segmentIndex, end)
        }
    }

    func testMultiLeafIndexFindsBothWorldCopiesAcrossRepeatedDateLineCrossings() throws {
        let points = (0..<257).map { i in
            RoutePoint(latitude: 1 + Double(i) * 0.001, longitude: i.isMultiple(of: 2) ? 179.99 : -179.99)
        }
        let track = try XCTUnwrap(RouteTrack(points))
        let index = RouteSnapIndex(track: track)
        for end in [1, 17, 93, 181, 256] {
            for fraction in [0.25, 0.75] {
                let query = points[end - 1].interpolated(to: points[end], fraction: fraction)
                let actual = try XCTUnwrap(index.nearest(to: query))
                let start = track.cumulative[end - 1]
                let expected = start + (track.cumulative[end] - start) * fraction
                XCTAssertEqual(actual.metres, expected, accuracy: 0.00001)
                XCTAssertEqual(actual.segmentIndex, end)
                let fallback = try XCTUnwrap(index.exhaustiveNearest(to: query))
                XCTAssertEqual(fallback.metres, expected, accuracy: 0.00001)
                XCTAssertEqual(fallback.segmentIndex, end)
            }
        }
    }
}
