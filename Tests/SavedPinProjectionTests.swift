import XCTest
@testable import SessionPresentation

final class SavedPinProjectionTests: XCTestCase {
    func testMapPowerFollowsPhoneUntilOverridden() {
        for phone in [false, true] {
            XCTAssertEqual(DisplayEnergyPolicy.MapPower.followPhone.enabled(systemLowPower: phone), phone)
            XCTAssertFalse(DisplayEnergyPolicy.MapPower.off.enabled(systemLowPower: phone))
            XCTAssertTrue(DisplayEnergyPolicy.MapPower.on.enabled(systemLowPower: phone))
        }
        XCTAssertEqual(DisplayEnergyPolicy.MapPower(rawValue: 0), .followPhone)
    }

    func testLiveProjectionOnlySkipsUnusedMapSamples() {
        for enabled in [false, true] {
            for hasPins in [false, true] {
                XCTAssertTrue(DisplayEnergyPolicy.needsLiveProjection(
                    joystickActive: true, pinsEnabled: enabled, hasPins: hasPins))
                XCTAssertEqual(DisplayEnergyPolicy.needsLiveProjection(
                    joystickActive: false, pinsEnabled: enabled, hasPins: hasPins), enabled && hasPins)
            }
        }
    }

    func testRepeatedPansProjectOnlyAfterLibraryChanges() {
        typealias Pin = RoutePoint
        var viewport = SavedPinProjectionCache<Pin, Double>()
        var source = (0..<1000).map { Pin(latitude: 33 + Double($0) / 10_000, longitude: -117) }
        var projections = 0
        for i in 0..<120 {
            let window = (33.0 + Double(i) * 0.0004)...(33.025 + Double(i) * 0.0004)
            let result = viewport.visible(source, projecting: { projections += 1; return $0.latitude },
                                          contains: { window.contains($0) })
            XCTAssertEqual(result, source.filter { window.contains($0.latitude) })
        }
        XCTAssertEqual(projections, 1000)
        source[0] = Pin(latitude: 32, longitude: -117)
        XCTAssertEqual(viewport.visible(source, projecting: { projections += 1; return $0.latitude }, contains: { $0 == 32 }), [source[0]])
        XCTAssertEqual(projections, 2000)
        XCTAssertTrue(viewport.visible([], projecting: { $0.latitude }, contains: { _ in true }).isEmpty)
        XCTAssertEqual(viewport.visible(source, projecting: { $0.latitude }, contains: { _ in true }), source)
    }

    func testPruningPreservesClosePinsIncludingDateLine() {
        for lat in [-85.0, -13, 0, 37, 85] {
            let origin = RoutePoint(latitude: lat, longitude: 179.999999)
            for i in -90...90 {
                let pin = RoutePoint(latitude: lat + Double(i) / 1_000_000, longitude: -179.999999)
                for distance in [1.0, 5.0] where origin.distance(to: pin) <= distance {
                    XCTAssertTrue(origin.couldBeWithin(distance, of: pin))
                }
            }
            XCTAssertFalse(origin.couldBeWithin(5, of: RoutePoint(latitude: lat + 0.00006, longitude: 180)))
        }
    }
}
