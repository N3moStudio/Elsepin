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
