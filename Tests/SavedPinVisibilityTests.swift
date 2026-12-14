import XCTest
@testable import SessionPresentation

final class SavedPinVisibilityTests: XCTestCase {
    func testOneMileViewportIncludesBoundaryAndHidesBeyondIt() {
        let mile = SavedPinVisibility.metersPerMile
        XCTAssertTrue(SavedPinVisibility.isVisible(mapWidthMeters: mile, maximumMiles: SavedPinVisibility.defaultMiles))
        XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: mile + 1, maximumMiles: SavedPinVisibility.defaultMiles))
    }

    func testSliderThresholdUsesGroundMilesAndKeepsDistantOverviewsClear() {
        let width = 8 * SavedPinVisibility.metersPerMile
        XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: width, maximumMiles: 5))
        XCTAssertTrue(SavedPinVisibility.isVisible(mapWidthMeters: width, maximumMiles: 8))
        XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: width + 1, maximumMiles: 8))
        XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: 5_000_000, maximumMiles: 20))
    }

    func testPinsHiddenUntilMapSpanIsKnownAndValid() {
        let distances: [Double?] = [nil, .nan, .infinity, -.infinity, 0, -600]
        for distance in distances {
            XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: distance, maximumMiles: 5))
        }
    }

    func testMapSpanUsesLocalGroundScaleAndRejectsInvalidGeometry() {
        XCTAssertEqual(SavedPinVisibility.mapWidthMeters(sampleMeters: 320, samplePoints: 32, viewportPoints: 400), 4_000)
        XCTAssertEqual(SavedPinVisibility.mapWidthMeters(sampleMeters: 160, samplePoints: 32, viewportPoints: 400), 2_000)
        for invalid in [Double.nan, .infinity, -.infinity, 0, -1] {
            XCTAssertNil(SavedPinVisibility.mapWidthMeters(sampleMeters: invalid, samplePoints: 32, viewportPoints: 400))
            XCTAssertNil(SavedPinVisibility.mapWidthMeters(sampleMeters: 32, samplePoints: invalid, viewportPoints: 400))
            XCTAssertNil(SavedPinVisibility.mapWidthMeters(sampleMeters: 32, samplePoints: 32, viewportPoints: invalid))
        }
        XCTAssertNil(SavedPinVisibility.mapWidthMeters(sampleMeters: 32, samplePoints: 32, viewportPoints: 16))
        XCTAssertNil(SavedPinVisibility.mapWidthMeters(sampleMeters: .greatestFiniteMagnitude, samplePoints: 1, viewportPoints: 2))
    }

    func testWidthTracksScreenSizeInsteadOfBoundingRectangleHeight() {
        XCTAssertEqual(SavedPinVisibility.mapWidthMeters(sampleMeters: 32, samplePoints: 32, viewportPoints: 320), 320)
        XCTAssertEqual(SavedPinVisibility.mapWidthMeters(sampleMeters: 32, samplePoints: 32, viewportPoints: 640), 640)
        // A different sample length at the same ground scale gives the same width.
        XCTAssertEqual(SavedPinVisibility.mapWidthMeters(sampleMeters: 16, samplePoints: 16, viewportPoints: 320), 320)
    }

    func testLegendTracksActualGroundScaleAcrossZoomAndOrientation() throws {
        let mile = SavedPinVisibility.metersPerMile
        for (width, points) in [(mile * 22, 420.0), (mile, 420.0), (mile * 22, 820.0), (270.0, 420.0)] {
            for metric in [true, false] {
                let legend = try XCTUnwrap(MapDistanceLegend.measure(widthMeters: width, viewportPoints: points, metric: metric))
                let metersPerUnit = try XCTUnwrap(["mi": mile, "ft": 0.3048, "km": 1_000.0, "m": 1.0][legend.unit])
                XCTAssertEqual(legend.points * width / points, legend.value * metersPerUnit, accuracy: width / points / 2 + 0.001)
                XCTAssertLessThanOrEqual(legend.points, 110)
            }
        }
        let overview = try XCTUnwrap(MapDistanceLegend.measure(widthMeters: mile * 22, viewportPoints: 420, metric: false))
        XCTAssertEqual(overview.unit, "mi")
        XCTAssertEqual(overview.value, 5)
        XCTAssertNil(MapDistanceLegend.measure(widthMeters: nil, viewportPoints: 420, metric: false))
        XCTAssertNil(MapDistanceLegend.measure(widthMeters: .infinity, viewportPoints: 420, metric: true))
    }

    func testCutoffCrossingsBypassThrottleInBothDirections() {
        var cadence = SavedPinRefreshCadence()
        for (index, miles) in [0.99, 1.01, 0.99, 1.01, 1.0].enumerated() {
            let visible = SavedPinVisibility.isVisible(mapWidthMeters: miles * SavedPinVisibility.metersPerMile, maximumMiles: 1)
            XCTAssertTrue(cadence.shouldRefresh(visible: visible, now: Double(index) * 0.001))
        }
    }

    func testPanningScansAtMostTenTimesPerSecondButAlwaysSettles() {
        var cadence = SavedPinRefreshCadence()
        XCTAssertTrue(cadence.shouldRefresh(visible: true, now: 0))
        for step in 1..<10 {
            XCTAssertFalse(cadence.shouldRefresh(visible: true, now: Double(step) / 100))
        }
        XCTAssertTrue(cadence.shouldRefresh(visible: true, now: 0.1))
        XCTAssertTrue(cadence.shouldRefresh(visible: true, now: 0.101, force: true))
    }

    func testHiddenPinsDoNotContinuouslyRescanLibrary() {
        var cadence = SavedPinRefreshCadence()
        XCTAssertTrue(cadence.shouldRefresh(visible: false, now: 0))
        XCTAssertFalse(cadence.shouldRefresh(visible: false, now: 1))
        XCTAssertFalse(cadence.shouldRefresh(visible: false, now: 60))
        XCTAssertTrue(cadence.shouldRefresh(visible: false, now: 61, force: true))
    }

    func testPreferenceChangeDoesNotWaitForAnotherCameraGesture() {
        var cadence = SavedPinRefreshCadence()
        let width = 3 * SavedPinVisibility.metersPerMile
        XCTAssertTrue(cadence.shouldRefresh(visible: SavedPinVisibility.isVisible(mapWidthMeters: width, maximumMiles: 1), now: 0))
        XCTAssertTrue(cadence.shouldRefresh(visible: SavedPinVisibility.isVisible(mapWidthMeters: width, maximumMiles: 5), now: 0.01))
    }

    func testWorldScaleStaysHiddenInsteadOfWrappingToASmallWidth() {
        let width = SavedPinVisibility.mapWidthMeters(sampleMeters: 3_200_000, samplePoints: 32, viewportPoints: 400)
        XCTAssertEqual(width, 40_000_000)
        XCTAssertFalse(SavedPinVisibility.isVisible(mapWidthMeters: width, maximumMiles: 20))
    }

    func testPreferenceBoundsRecoverFromInvalidStoredValues() {
        XCTAssertEqual(SavedPinVisibility.boundedMiles(.nan), 1)
        XCTAssertEqual(SavedPinVisibility.boundedMiles(.infinity), 1)
        XCTAssertEqual(SavedPinVisibility.boundedMiles(-1), 0.5)
        XCTAssertEqual(SavedPinVisibility.boundedMiles(500), 20)
        XCTAssertEqual(SavedPinVisibility.boundedMiles(8.5), 8.5)
    }
}
