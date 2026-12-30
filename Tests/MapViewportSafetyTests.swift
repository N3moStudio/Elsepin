import XCTest
@testable import SessionPresentation

final class MapViewportSafetyTests: XCTestCase {
    func testPreparedNorthAndSouthRoutesKeepBothPinsBetweenToolsAndTray() throws {
        // Pro Max, standard text. The straight drive used to put the lower
        // endpoint at y = 777, underneath the prepared card at y = 715.
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let bounds = CGRect(x: 50_000, y: 80_000, width: 0, height: 88_000)
        let original = CGSize(width: 400, height: bounds.height * 1.6)
        let originalBottom = size.height / 2 + bounds.height / original.height * size.height / 2
        XCTAssertGreaterThan(originalBottom, visible.maxY)
        let fit = try XCTUnwrap(MapViewportSafety.preparedRouteRect(
            bounds: bounds, overviewSize: original, size: size, visibleRect: visible))
        XCTAssertEqual(fit.width / fit.height, size.width / size.height, accuracy: 1e-9)
        XCTAssertEqual(fit.midX, bounds.midX, accuracy: 1e-6)
        // Either end can be the flag or the start marker. Both need room
        // for the glyph above its coordinate and its title below.
        let north = (bounds.minY - fit.minY) / fit.height * size.height
        let south = (bounds.maxY - fit.minY) / fit.height * size.height
        XCTAssertGreaterThan(north - 40, visible.minY)
        XCTAssertLessThan(south + 40, visible.maxY)
        XCTAssertGreaterThan(south - north, visible.height * 0.8)
        let tallerTray = CGRect(x: 0, y: 162, width: 440, height: 485)
        let revised = try XCTUnwrap(MapViewportSafety.preparedRouteRect(
            bounds: bounds, overviewSize: original, size: size, visibleRect: tallerTray))
        XCTAssertLessThan((bounds.maxY - revised.minY) / revised.height * size.height + 40, tallerTray.maxY)
    }

    func testPreparedHorizontalRoutePreservesClearFitAndHandlesOffsetViewport() throws {
        let size = CGSize(width: 440, height: 956)
        let bounds = CGRect(x: 10_000, y: 30_000, width: 88_000, height: 0)
        let original = CGSize(width: bounds.width * 1.4, height: 400)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        XCTAssertNil(MapViewportSafety.preparedRouteRect(
            bounds: bounds, overviewSize: original, size: size, visibleRect: visible))
        let offset = CGRect(x: 80, y: 120, width: 320, height: 300)
        let fit = try XCTUnwrap(MapViewportSafety.preparedRouteRect(
            bounds: bounds, overviewSize: original, size: size, visibleRect: offset))
        let west = (bounds.minX - fit.minX) / fit.width * size.width
        let east = (bounds.maxX - fit.minX) / fit.width * size.width
        XCTAssertGreaterThan(west - 40, offset.minX)
        XCTAssertLessThan(east + 40, offset.maxX)
        XCTAssertEqual((bounds.midY - fit.minY) / fit.height * size.height, offset.midY, accuracy: 1e-6)
    }

    func testPreparedFitIgnoresMissingLayoutAndKeepsShortRoutePadding() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let bounds = CGRect(x: 99, y: 321, width: 10, height: 20)
        let original = CGSize(width: 410, height: 420)
        for viewport in [visible, .zero, .null] {
            XCTAssertNil(MapViewportSafety.preparedRouteRect(
                bounds: bounds, overviewSize: original, size: size, visibleRect: viewport))
        }
        XCTAssertNil(MapViewportSafety.preparedRouteRect(
            bounds: bounds, overviewSize: original, size: .zero, visibleRect: visible))
    }

    func testLocalProjectionUsesMeasuredScaleRotationAndDateLineWrap() throws {
        let size = CGSize(width: 200, height: 400)
        let north = try XCTUnwrap(FlatMapViewportProjection(left: CGPoint(x: 990, y: 400),
            right: CGPoint(x: 10, y: 400), sampleWidth: 10, size: size, worldWidth: 1000))
        XCTAssertEqual(north.screenPoint(for: CGPoint(x: 0, y: 400)), CGPoint(x: 100, y: 200))
        XCTAssertEqual(north.screenPoint(for: CGPoint(x: 4, y: 406)), CGPoint(x: 102, y: 203))
        let rotated = try XCTUnwrap(FlatMapViewportProjection(left: CGPoint(x: 100, y: 390),
            right: CGPoint(x: 100, y: 410), sampleWidth: 10, size: size, worldWidth: 1000))
        XCTAssertEqual(rotated.screenPoint(for: CGPoint(x: 94, y: 404)), CGPoint(x: 102, y: 203))
        XCTAssertNil(rotated.screenPoint(for: CGPoint(x: 100, y: 900)))
        XCTAssertNil(rotated.screenPoint(for: CGPoint(x: CGFloat.nan, y: 400)))
        XCTAssertNil(FlatMapViewportProjection(left: .zero, right: .zero,
            sampleWidth: 10, size: size, worldWidth: 1000))
    }

    func testWorldAndStreetZoomSamplesRemainValid() {
        for distance in [10.0, 1_000, 40_000_000] {
            XCTAssertTrue(MapViewportSafety.validCamera(latitude: 33.7, longitude: -117.8,
                distance: distance, pitch: 0, heading: 359.9))
        }
    }
    func testInvalidTransientCameraSamplesCannotReachNativeCameraConstruction() {
        for invalid in [Double.nan, .infinity, -.infinity] {
            XCTAssertFalse(MapViewportSafety.validCamera(latitude: invalid, longitude: 0, distance: 100, pitch: 0, heading: 0))
            XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: invalid, distance: 100, pitch: 0, heading: 0))
            XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: 0, distance: invalid, pitch: 0, heading: 0))
            XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: 0, distance: 100, pitch: invalid, heading: 0))
            XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: 0, distance: 100, pitch: 0, heading: invalid))
        }
        XCTAssertFalse(MapViewportSafety.validCamera(latitude: 91, longitude: 0, distance: 100, pitch: 0, heading: 0))
        XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: 181, distance: 100, pitch: 0, heading: 0))
        XCTAssertFalse(MapViewportSafety.validCamera(latitude: 0, longitude: 0, distance: 0, pitch: 0, heading: 0))
    }
    func testRouteFollowAfterTheSecondBendReplaysAccepted45And90MPHPositions() {
        // Milliseconds and rounded metres from the build 169 300 m Follow
        // traces. The final stretch heads east at about six points/metre.
        let drive45 = [(4520, 28), (5011, 41), (5741, 53), (6394, 69), (7522, 89),
                       (8233, 106), (8989, 118), (9958, 140), (10893, 157)]
        let drive90 = [(2132, 28), (2827, 51), (3316, 76), (4010, 99), (4443, 121), (5104, 143),
                       (5675, 171), (6531, 200), (7286, 236), (7963, 258), (8785, 296),
                       (9601, 324), (10075, 348), (10822, 373), (11221, 394), (11993, 420)]
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        func replay(_ steps: [(Int, Int)], zoom: Double, early: Bool) -> (outside: [Int], centers: [Int]) {
            var (time, center) = steps[0]
            var outside = [Int](), centers = [Int]()
            for (now, metres) in steps.dropFirst() {
                // Measure the arrival before updating the camera. Assume a
                // requested camera move settles by the next acknowledgement.
                let marker = CGPoint(x: 220 + Double(metres - center) * 6 * 300 / zoom, y: 478)
                if !visible.contains(marker) { outside.append(metres) }
                let elapsed = Double(now - time) / 1000
                if MapViewportSafety.shouldFollowRoute(following: true, positionedByUser: false,
                    elapsed: elapsed, interval: 1, size: size, visibleRect: visible, project: { early ? marker : nil }) {
                    (time, center) = (now, metres)
                    centers.append(metres)
                }
            }
            return (outside, centers)
        }
        for steps in [drive45, drive90] {
            XCTAssertFalse(replay(steps, zoom: 300, early: false).outside.isEmpty)
            let close = replay(steps, zoom: 300, early: true)
            // A single delayed acknowledgement can span more than half
            // the viewport. The camera can only act on a confirmed point.
            let singleStepOvershoots = zip(steps, steps.dropFirst()).compactMap { a, b in
                (b.1 - a.1) * 6 >= 220 ? b.1 : nil
            }
            XCTAssertEqual(close.outside, singleStepOvershoots)
            XCTAssertTrue(close.outside.allSatisfy { close.centers.contains($0) })
            for zoom in [1050.0, 5000.0] {
                XCTAssertEqual(replay(steps, zoom: zoom, early: true).centers,
                               replay(steps, zoom: zoom, early: false).centers)
            }
        }
    }

    func testRouteFollowPreservesPansAndPowerLimitsAndSkipsUnneededProjections() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        var projections = 0
        func follows(_ time: Double, follow: Bool = true, pan: Bool = false, interval: Double = 1,
                     marker: CGPoint? = CGPoint(x: 366, y: 478)) -> Bool {
            MapViewportSafety.shouldFollowRoute(following: follow, positionedByUser: pan,
                elapsed: time, interval: interval, size: size, visibleRect: visible) {
                projections += 1
                return marker
            }
        }
        XCTAssertFalse(follows(3, follow: false))
        XCTAssertFalse(follows(3, pan: true))
        XCTAssertFalse(follows(0.29))
        XCTAssertTrue(follows(1))
        for interval in [2.0, 3.0] {
            XCTAssertFalse(follows(interval - 0.01, interval: interval))
            XCTAssertTrue(follows(interval, interval: interval))
        }
        XCTAssertEqual(projections, 0)
        XCTAssertFalse(follows(0.5, marker: nil))
        XCTAssertFalse(follows(0.5, marker: CGPoint(x: CGFloat.nan, y: 0)))
        XCTAssertFalse(follows(0.5, marker: CGPoint(x: 228, y: 472)))
        XCTAssertTrue(follows(0.5))
        XCTAssertTrue(follows(0.5, marker: CGPoint(x: 55, y: 478)))
        XCTAssertTrue(follows(0.5, marker: CGPoint(x: 220, y: 350)))
        XCTAssertTrue(follows(0.5, marker: CGPoint(x: 220, y: 580)))
    }

    func testCloseRouteFollowDoesNotAccumulateInterruptedPans() {
        // Build 174, 300 m north-up. After the bends, 1 m projects to about
        // 6 pt. Model the observed failure: successive animations never
        // settle, so only a direct recenter can advance the camera.
        let drive45 = [(4723, 43), (5627, 58), (6268, 74), (7439, 95), (8164, 112),
                       (9042, 125), (9615, 141), (10406, 155), (11056, 170), (11822, 183)]
        let drive90 = [(3588, 65), (3997, 86), (4894, 117), (5390, 142), (6182, 169),
                       (6677, 194), (7876, 237), (8561, 270), (9325, 296), (10096, 332),
                       (10758, 353), (11168, 375), (12029, 404)]
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        for steps in [drive45, drive90] {
            var (time, center) = steps[0]
            for ((_, previous), (now, metres)) in zip(steps, steps.dropFirst()) {
                let marker = CGPoint(x: 220 + Double(metres - center) * 6, y: 478)
                let action = MapViewportSafety.routeFollow(following: true, positionedByUser: false,
                    elapsed: Double(now - time) / 1000, interval: 1, size: size, visibleRect: visible) { marker }
                // Only an individual step wider than half the screen can
                // miss on arrival. It must get an immediate correction.
                if marker.x >= size.width {
                    XCTAssertEqual(center, previous)
                    XCTAssertGreaterThanOrEqual(CGFloat(metres - previous) * 6, size.width / 2)
                    XCTAssertEqual(action, .recenter)
                }
                if action != .hold { time = now }
                if action == .recenter { center = metres }
                XCTAssertLessThanOrEqual(CGFloat(metres - center) * 6, (size.width / 2 - 24) / 2)
            }
        }
    }

    func testRouteFollowUsesOneProjectionAndKeepsNormalPans() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        var projections = 0
        func action(_ elapsed: Double, x: CGFloat = 404, follow: Bool = true,
                    pan: Bool = false, interval: Double = 1) -> MapViewportSafety.RouteFollow {
            MapViewportSafety.routeFollow(following: follow, positionedByUser: pan,
                elapsed: elapsed, interval: interval, size: size, visibleRect: visible) {
                projections += 1
                return CGPoint(x: x, y: 478)
            }
        }
        XCTAssertEqual(action(1.5, follow: false), .hold)
        XCTAssertEqual(action(1.5, pan: true), .hold)
        XCTAssertEqual(action(0.29), .hold)
        for interval in [2.0, 3.0] {
            XCTAssertEqual(action(interval - 0.01, interval: interval), .hold)
            XCTAssertEqual(action(interval, interval: interval), .animate)
        }
        XCTAssertEqual(projections, 0)
        XCTAssertEqual(action(0.5, x: 238), .hold)
        XCTAssertEqual(action(1.1, x: 238), .animate)
        XCTAssertEqual(action(0.5), .recenter)
        XCTAssertEqual(action(1.1), .recenter)
        // The same displacement can require different responses at
        // different rates. A large stale offset always needs correction.
        XCTAssertEqual(action(0.5, x: 304), .recenter)
        XCTAssertEqual(action(0.9, x: 304), .animate)
        XCTAssertEqual(action(1.4, x: 304), .animate)
        XCTAssertEqual(action(12, x: 404), .recenter)
        XCTAssertEqual(projections, 8)
    }

    func testFollowCorrectsTheAcceptedCornerBeforeTheOldPanSettles() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        // The first pan was still moving when the 28.9 m northbound
        // receipt arrived. It ended on the previous vertex, 16.7 m behind.
        let incoming = CGPoint(x: 220, y: 425)
        let previous = CGPoint(x: 220, y: 524)
        XCTAssertEqual(MapViewportSafety.routeFollow(following: true, positionedByUser: false,
            elapsed: 0.60, interval: 1, size: size, visibleRect: visible, project: { incoming }), .hold)
        XCTAssertTrue(MapViewportSafety.centerOnRouteReceipt(elapsed: 0.60, size: size,
            visibleRect: visible, project: { incoming }, previousAtTurn: { previous }))
        XCTAssertFalse(MapViewportSafety.centerOnRouteReceipt(elapsed: 0.60, size: size,
            visibleRect: visible, project: { incoming }, previousAtTurn: { nil }))
        // A comparable bend at wide zoom needs no immediate change.
        XCTAssertFalse(MapViewportSafety.centerOnRouteReceipt(elapsed: 0.60, size: size,
            visibleRect: visible, project: { CGPoint(x: 220, y: 475) },
            previousAtTurn: { CGPoint(x: 220, y: 481) }))
        // One accepted 37.2 m step east cannot carry the old northbound error.
        XCTAssertGreaterThan(hypot(37.2, 16.7), 39)
        XCTAssertTrue(MapViewportSafety.centerOnRouteReceipt(elapsed: 0.50, size: size,
            visibleRect: visible, project: { CGPoint(x: 440, y: 478) }, previousAtTurn: { nil }))
    }

    func testFollowBadgeKeepsTheLastVisibleReceiptUntilTheNewOneFits() throws {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let start = RoutePoint(latitude: 40, longitude: -73)
        let end = RoutePoint(latitude: 40, longitude: -72.9996)
        for step in [200.5, 223, 269, 349, 470, -223, -349] as [CGFloat] {
            // Replay both recordings. The same coordinate moves across the
            // screen when MapKit catches up. No offset is carried over.
            let waiting = try XCTUnwrap(MapViewportSafety.followBadge(target: end, previous: start,
                size: size, visibleRect: visible) { point in
                CGPoint(x: point == start ? 220 : 220 + step, y: 478)
            })
            XCTAssertEqual(waiting.point, start)
            XCTAssertEqual(waiting.screen, CGPoint(x: 220, y: 478))
            let settled = try XCTUnwrap(MapViewportSafety.followBadge(target: end, previous: waiting.point,
                size: size, visibleRect: visible) { point in
                XCTAssertEqual(point, end)
                return CGPoint(x: 220, y: 478)
            })
            XCTAssertEqual(settled.point, end)
            XCTAssertEqual(settled.screen, CGPoint(x: 220, y: 478))
        }
    }

    func testFollowBadgeCanAdvanceThroughOverlappingConfirmedPositionsWithoutRewinding() throws {
        let a = RoutePoint(latitude: 40, longitude: -73)
        let b = RoutePoint(latitude: 40, longitude: -72.9996)
        let c = RoutePoint(latitude: 40, longitude: -72.9992)
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        for delta in [349, -349] as [CGFloat] {
            var projected = [RoutePoint]()
            func sample(_ old: RoutePoint, center: CGFloat) throws -> MapViewportSafety.BadgePlacement {
                projected.removeAll()
                return try XCTUnwrap(MapViewportSafety.followBadge(target: c, previous: old, intermediate: b,
                    size: size, visibleRect: visible) { point in
                    projected.append(point)
                    let index: CGFloat = point == a ? 0 : (point == b ? 1 : 2)
                    return CGPoint(x: 220 + (index - center) * delta, y: 478)
                })
            }
            XCTAssertEqual(try sample(a, center: 0).point, a)
            XCTAssertEqual(projected, [c, b, a])
            let middle = try sample(a, center: 1)
            XCTAssertEqual(middle.point, b)
            XCTAssertEqual(middle.screen.x, 220)
            XCTAssertEqual(projected, [c, b])
            XCTAssertEqual(try sample(b, center: 2).point, c)
            XCTAssertEqual(projected, [c])
            XCTAssertEqual(try sample(c, center: 1).point, c)
            XCTAssertEqual(projected, [c])
        }
    }

    func testImmediateCameraAndBadgeKeepOneCenterWhenOldAndNewProjectionsAlternate() throws {
        let a = RoutePoint(latitude: 40, longitude: -73)
        let b = RoutePoint(latitude: 40, longitude: -72.9996)
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let center = CGPoint(x: 220, y: 478)
        // Right rim in the 170 m recording, then the opposite ordering.
        for x: CGFloat in [450.4, 220, 450.4, 220, -37, 220] {
            let placement = try XCTUnwrap(MapViewportSafety.followBadge(target: b, previous: b,
                snappedCenter: b, size: size, visibleRect: visible) { point in
                    XCTAssertEqual(point, b)
                    return CGPoint(x: x, y: 478)
                })
            XCTAssertEqual(placement.point, b)
            XCTAssertEqual(placement.screen, center)
        }
        let next = CGPoint(x: 253, y: 478)
        XCTAssertEqual(MapViewportSafety.followBadge(target: b, previous: a,
            snappedCenter: a, size: size, visibleRect: visible) { _ in next }?.screen, next)
        XCTAssertNil(MapViewportSafety.followBadge(target: b, previous: b,
            snappedCenter: b, size: size, visibleRect: visible) { _ in nil })
    }

    func testOnlyAMeasuredMatchingSnapCanBridgeALostMapConversion() throws {
        let point = RoutePoint(latitude: 40, longitude: -73)
        let previous = RoutePoint(latitude: 40, longitude: -73.0002)
        let invalid = RoutePoint(latitude: 200, longitude: -73)
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        func sample(_ snap: RoutePoint?, camera: RoutePoint?, target: RoutePoint,
                    rect: CGRect) -> MapViewportSafety.BadgePlacement? {
            MapViewportSafety.followBadge(target: target, previous: target, snappedCenter: snap,
                cameraCenter: camera, size: size, visibleRect: rect) { _ in nil }
        }
        let bridged = try XCTUnwrap(sample(point, camera: point, target: point, rect: visible))
        XCTAssertEqual(bridged.point, point)
        XCTAssertEqual(bridged.screen, CGPoint(x: 220, y: 478))
        XCTAssertNil(sample(nil, camera: point, target: point, rect: visible))
        XCTAssertNil(sample(point, camera: previous, target: point, rect: visible))
        XCTAssertNil(sample(previous, camera: point, target: point, rect: visible))
        XCTAssertNil(sample(point, camera: nil, target: point, rect: visible))
        XCTAssertNil(sample(invalid, camera: invalid, target: invalid, rect: visible))
        XCTAssertNil(sample(point, camera: point, target: point, rect: .zero))
    }

    func testCameraRoundingDoesNotRemoveAnAlreadyCenteredCar() throws {
        let point = RoutePoint(latitude: 40.77, longitude: -73.98)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        func held(_ camera: RoutePoint, snap: RoutePoint? = nil) -> MapViewportSafety.BadgePlacement? {
            MapViewportSafety.followBadge(target: point, previous: point, snappedCenter: snap ?? point,
                cameraCenter: camera, size: CGSize(width: 440, height: 956), visibleRect: visible) { _ in nil }
        }
        let near = RoutePoint(latitude: point.latitude.nextUp, longitude: point.longitude.nextDown)
        XCTAssertEqual(try XCTUnwrap(held(near)).screen, CGPoint(x: 220, y: 478))
        let centimetre = RoutePoint(latitude: point.latitude + 1e-7, longitude: point.longitude)
        XCTAssertEqual(try XCTUnwrap(held(centimetre)).point, point)
        XCTAssertNil(held(near, snap: near), "Only the same receipt can authorize a snap")
        XCTAssertNil(held(RoutePoint(latitude: point.latitude + 2e-7, longitude: point.longitude)))
        XCTAssertNil(held(RoutePoint(latitude: .nan, longitude: point.longitude)))
    }

    func testFollowBadgeReprojectsThePreviousPointAndNeverInventsAScreenPosition() throws {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let start = RoutePoint(latitude: 40, longitude: -73)
        let end = RoutePoint(latitude: 40.0002, longitude: -73)
        func result(_ old: CGPoint?, _ next: CGPoint?) -> MapViewportSafety.BadgePlacement? {
            MapViewportSafety.followBadge(target: end, previous: start, size: size, visibleRect: visible) {
                $0 == start ? old : next
            }
        }
        let previous = CGPoint(x: 152, y: 423)
        for point in [nil, CGPoint(x: CGFloat.nan, y: 150), CGPoint(x: 148, y: 181), CGPoint(x: 307, y: 700)] {
            let retained = try XCTUnwrap(result(previous, point))
            XCTAssertEqual(retained.point, start)
            XCTAssertEqual(retained.screen, previous)
        }
        let next = CGPoint(x: 356, y: 438)
        XCTAssertEqual(result(previous, next)?.point, end)
        XCTAssertEqual(result(previous, next)?.screen, next)
        let outside = CGPoint(x: 540, y: 444)
        XCTAssertEqual(result(CGPoint(x: -44, y: 460), outside)?.screen, outside)
        XCTAssertEqual(result(nil, outside)?.point, end)
        XCTAssertNil(result(nil, nil))
    }

    func testLateProgressAfterReceiptSkipsOnlyTheMatchingSettledPan() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        func decision(x: CGFloat, matching: Bool = true, elapsed: Double = 1.359) -> MapViewportSafety.RouteFollow {
            var projections = 0
            let action = MapViewportSafety.routeFollow(following: true, positionedByUser: false,
                elapsed: elapsed, interval: 1, size: size, visibleRect: visible,
                alreadyTargeted: { matching }, project: { projections += 1; return CGPoint(x: x, y: 478) })
            XCTAssertEqual(projections, 1)
            return action
        }
        XCTAssertEqual(decision(x: 220), .hold)
        XCTAssertEqual(decision(x: 220, matching: false), .animate)
        XCTAssertEqual(decision(x: 222), .animate)
        // Two consecutive accepted steps on the recorded 170 m view.
        XCTAssertEqual(decision(x: 569, elapsed: 0.469), .recenter)
        XCTAssertEqual(decision(x: 489, elapsed: 0.582), .recenter)
        XCTAssertEqual(decision(x: -129), .recenter)
    }

    func testCloseCornerArrivingInsideTheCameraGuardIsRechecked() throws {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        let first = CGPoint(x: 220, y: 524)
        let corner = CGPoint(x: 220, y: 425)
        let elapsed = (3212.0 - 3096.0) / 1000
        var calls = 0
        func old() -> CGPoint? { calls += 1; return first }
        func decision(_ t: Double, _ point: CGPoint) -> MapViewportSafety.RouteFollow {
            MapViewportSafety.routeFollow(following: true, positionedByUser: false,
                elapsed: t, interval: 1, size: size, visibleRect: visible, previousAtTurn: old,
                project: { point })
        }
        func delay(_ interval: Double = 1, manual: Bool = false, follow: Bool = true) -> TimeInterval? {
            MapViewportSafety.routeRecheckDelay(following: follow, positionedByUser: manual,
                elapsed: elapsed, interval: interval, size: size, visibleRect: visible,
                previousAtTurn: old, project: { corner })
        }
        XCTAssertEqual(decision(elapsed, corner), .hold)
        XCTAssertNil(delay(2))
        XCTAssertNil(delay(3))
        XCTAssertNil(delay(manual: true))
        XCTAssertNil(delay(follow: false))
        XCTAssertEqual(calls, 0)
        let remaining = try XCTUnwrap(delay())
        XCTAssertEqual(remaining, 0.184, accuracy: 0.00001)
        XCTAssertEqual(decision(elapsed + remaining, corner), .recenter)
        XCTAssertEqual(decision(0.601, corner), .recenter)
        XCTAssertEqual(decision(0.601, CGPoint(x: 220, y: 478)), .hold)
    }

    func testRouteReceiptProtectsBothEdgesWithoutExtraWorkForInvalidSamples() {
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        var projections = 0
        func needsCenter(_ elapsed: Double, _ x: CGFloat, _ y: CGFloat,
                         rect: CGRect? = nil) -> Bool {
            MapViewportSafety.centerOnRouteReceipt(elapsed: elapsed, size: size, visibleRect: rect ?? visible,
                project: { projections += 1; return CGPoint(x: x, y: y) },
                previousAtTurn: { XCTFail("No extra conversion required"); return nil })
        }
        for elapsed in [-1, 0.299, .infinity, .nan] {
            XCTAssertFalse(needsCenter(elapsed, 442, 478))
        }
        XCTAssertFalse(needsCenter(1, 442, 478, rect: .null))
        XCTAssertEqual(projections, 0)
        XCTAssertFalse(needsCenter(1, .nan, 478))
        XCTAssertFalse(needsCenter(1, 220, 478))
        for x: CGFloat in [-3, 18, 420, 431, 443.5] {
            XCTAssertTrue(needsCenter(0.30, x, 478))
        }
        XCTAssertTrue(needsCenter(0.31, 220, 689))
        XCTAssertTrue(needsCenter(0.31, 220, 167))
        XCTAssertEqual(projections, 9)
    }

    func testCloseFollowRechecksTheHeldPositionBeforeTheNextReceipt() throws {
        // Close, north-up 90 mph. Two camera samples were only 258 ms
        // apart. Waiting for 181 m left the camera 52 m behind the car.
        let size = CGSize(width: 440, height: 956)
        let visible = CGRect(x: 0, y: 162, width: 440, height: 553)
        func action(_ elapsed: Double, x: CGFloat) -> MapViewportSafety.RouteFollow {
            MapViewportSafety.routeFollow(following: true, positionedByUser: false,
                elapsed: elapsed, interval: 1, size: size, visibleRect: visible) { CGPoint(x: x, y: 478) }
        }
        XCTAssertEqual(action(0.258, x: 339), .hold)
        let delay = try XCTUnwrap(MapViewportSafety.routeRecheckDelay(following: true, positionedByUser: false,
            elapsed: 0.258, interval: 1, size: size, visibleRect: visible) { CGPoint(x: 339, y: 478) })
        XCTAssertEqual(delay, 0.042, accuracy: 0.00001)
        XCTAssertEqual(action(0.258 + delay, x: 339), .recenter)
        XCTAssertEqual(action(0.258 + delay, x: 220), .hold, "The pan may already have caught up")
        XCTAssertEqual(action(3.034, x: 339), .recenter, "A long gap must still leave room for another equal move")
        XCTAssertEqual(action(3.034, x: 240), .animate)
        let width = size.width
        XCTAssertGreaterThan(339 + 33 * 5.9, width)
        XCTAssertLessThan(220 + 33 * 5.9, width)
    }

    func testRouteRecheckSkipsPansOrdinaryMotionAndConstrainedCameras() {
        var projections = 0
        func delay(_ elapsed: Double, follow: Bool = true, pan: Bool = false,
                   interval: Double = 1, x: CGFloat = 339) -> TimeInterval? {
            MapViewportSafety.routeRecheckDelay(following: follow, positionedByUser: pan,
                elapsed: elapsed, interval: interval, size: CGSize(width: 440, height: 956),
                visibleRect: CGRect(x: 0, y: 162, width: 440, height: 553)) {
                projections += 1
                return CGPoint(x: x, y: 478)
            }
        }
        for elapsed in [-1, 0.30, 0.5, 1, .nan, .infinity] { XCTAssertNil(delay(elapsed)) }
        XCTAssertNil(delay(0.2, follow: false))
        XCTAssertNil(delay(0.2, pan: true))
        XCTAssertNil(delay(0.2, interval: 2))
        XCTAssertNil(delay(0.2, interval: 3))
        XCTAssertEqual(projections, 0)
        XCTAssertNil(delay(0.2, x: 234))
        XCTAssertNil(delay(0.2, x: .nan))
        XCTAssertNotNil(delay(0.2, x: 64))
        XCTAssertEqual(projections, 3)
    }

    func testJoystickAnticipatesAnEdgeFromConfirmedScreenMotion() {
        let size = CGSize(width: 400, height: 800)
        let visible = CGRect(x: 0, y: 140, width: 400, height: 460)
        func target(_ point: CGPoint, from previous: CGPoint?, labelWidth: CGFloat = 80) -> CGPoint? {
            MapViewportSafety.joystickFollowCenter(marker: point, previous: previous,
                size: size, visibleRect: visible, labelWidth: labelWidth)
        }
        let point = CGPoint(x: 290, y: 470)
        XCTAssertNil(target(point, from: CGPoint(x: 288, y: 468)))
        XCTAssertNotNil(target(point, from: CGPoint(x: 160, y: 300)))
        XCTAssertNil(target(point, from: CGPoint(x: 330, y: 490)))
        XCTAssertNotNil(target(CGPoint(x: 200, y: 145), from: nil))
        XCTAssertNil(target(CGPoint(x: CGFloat.infinity, y: 0), from: nil))
        XCTAssertNil(MapViewportSafety.joystickFollowCenter(marker: point, previous: nil, size: size,
            visibleRect: .zero, labelWidth: 80))
    }

    func testJoystickKeepsWideLabelsInsideAnOffsetVisibleRegion() throws {
        let size = CGSize(width: 400, height: 800)
        let visible = CGRect(x: 95, y: 175, width: 280, height: 400)
        let marker = CGPoint(x: 162, y: 375)
        XCTAssertNil(MapViewportSafety.joystickFollowCenter(marker: marker, previous: nil,
            size: size, visibleRect: visible, labelWidth: 48))
        let wideCenter = try XCTUnwrap(MapViewportSafety.joystickFollowCenter(marker: marker, previous: nil,
            size: size, visibleRect: visible, labelWidth: 180))
        let translatedMarker = CGPoint(x: marker.x + size.width / 2 - wideCenter.x,
                                       y: marker.y + size.height / 2 - wideCenter.y)
        XCTAssertGreaterThan(translatedMarker.x - 90, visible.minX)
        XCTAssertLessThan(translatedMarker.x + 90, visible.maxX)
        XCTAssertTrue(visible.contains(translatedMarker))
    }

}
