import XCTest
@testable import SessionPresentation

final class MapViewportSafetyTests: XCTestCase {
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
