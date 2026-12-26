import XCTest
@testable import SessionPresentation

final class MapLocationSymbolTests: XCTestCase {
    func testHeldMarkerRemainsHeldWhileMapOptionsBlockCustomization() {
        let marker = SimulatedLocationMarker(isSpoofing: true, hasJourney: false, joystickActive: false)
        XCTAssertEqual(marker, .held)
        XCTAssertTrue(marker.allowsCustomization(mapIsInteractive: true))
        XCTAssertFalse(marker.allowsCustomization(mapIsInteractive: false))
    }

    func testFailedClearLeavesNoninteractiveLastKnownMarker() {
        let marker = SimulatedLocationMarker(isSpoofing: false, hasJourney: false, joystickActive: false)
        XCTAssertEqual(marker, .lastKnown)
        XCTAssertFalse(marker.allowsCustomization(mapIsInteractive: true))
    }

    func testDisconnectedMarkerReplacesOnlyTheDuplicateRetainedPin() {
        let point = RoutePoint(latitude: 40.768, longitude: -73.981)
        let other = RoutePoint(latitude: 40.779, longitude: -73.970)
        let last = SimulatedLocationMarker.lastKnown
        XCTAssertTrue(last.replacesRetainedPin(point, simulated: point, isPreview: false))
        XCTAssertFalse(last.replacesRetainedPin(other, simulated: point, isPreview: false))
        XCTAssertFalse(last.replacesRetainedPin(point, simulated: point, isPreview: true))
        XCTAssertFalse(last.replacesRetainedPin(point, simulated: nil, isPreview: false))
        XCTAssertFalse(SimulatedLocationMarker.moving.replacesRetainedPin(point, simulated: point, isPreview: false))
    }

    func testJoystickOnlyReplacesCoincidentRetainedPinUntilItMovesAway() {
        let here = RoutePoint(latitude: 40.77, longitude: -73.98)
        let away = RoutePoint(latitude: 40.77002, longitude: -73.98)
        let moving = SimulatedLocationMarker.moving
        XCTAssertTrue(moving.replacesRetainedPin(here, simulated: here, isPreview: false, joystickActive: true))
        XCTAssertFalse(moving.replacesRetainedPin(here, simulated: away, isPreview: false, joystickActive: true))
        XCTAssertFalse(moving.replacesRetainedPin(here, simulated: here, isPreview: true, joystickActive: true))
        XCTAssertFalse(moving.replacesRetainedPin(here, simulated: nil, isPreview: false, joystickActive: true))
        XCTAssertFalse(moving.replacesRetainedPin(here, simulated: here, isPreview: false, joystickActive: false))
    }

    func testRouteAndJoystickUseMovingMarkerOnlyWithActiveSimulation() {
        for isSpoofing in [true, false] {
            let expected: SimulatedLocationMarker = isSpoofing ? .moving : .lastKnown
            let route = SimulatedLocationMarker(isSpoofing: isSpoofing, hasJourney: true, joystickActive: false)
            let joystick = SimulatedLocationMarker(isSpoofing: isSpoofing, hasJourney: false, joystickActive: true)
            XCTAssertEqual(route, expected)
            XCTAssertEqual(joystick, expected)
            XCTAssertFalse(route.allowsCustomization(mapIsInteractive: true))
            XCTAssertFalse(joystick.allowsCustomization(mapIsInteractive: true))
        }
    }

    func testAutomaticSymbolFollowsModeAndExplicitChoiceDoesNot() {
        XCTAssertEqual(MapLocationSymbol.automatic.icon(travelMode: .walk), TravelMode.walk.icon)
        XCTAssertEqual(MapLocationSymbol.automatic.icon(travelMode: .drive), TravelMode.drive.icon)
        for mode in TravelMode.allCases {
            XCTAssertEqual(MapLocationSymbol.star.icon(travelMode: mode), "star.fill")
        }
    }

    func testStoredSymbolUsesItsDefaultsSuiteAndResetsWithSettings() throws {
        let personalName = UUID().uuidString
        let demoName = UUID().uuidString
        let personal = try XCTUnwrap(UserDefaults(suiteName: personalName))
        let demo = try XCTUnwrap(UserDefaults(suiteName: demoName))
        defer {
            personal.removePersistentDomain(forName: personalName)
            demo.removePersistentDomain(forName: demoName)
        }

        XCTAssertEqual(MapLocationSymbol.stored(.held, in: personal), .automatic)
        personal.set(MapLocationSymbol.person.rawValue, forKey: MapLocationSymbol.Usage.held.rawValue)
        demo.set("invalid", forKey: MapLocationSymbol.Usage.held.rawValue)
        XCTAssertEqual(MapLocationSymbol.stored(.held, in: personal), .person)
        XCTAssertEqual(MapLocationSymbol.stored(.held, in: demo), .automatic)

        personal.set(MapLocationSymbol.suv.rawValue, forKey: MapLocationSymbol.Usage.moving.rawValue)
        XCTAssertEqual(MapLocationSymbol.stored(.moving, in: personal), .suv)
        XCTAssertEqual(MapLocationSymbol.stored(.held, in: personal), .person)
        XCTAssertEqual(MapLocationSymbol.stored(.moving, in: demo), .automatic)

        AppResetRules.clearPreferences(in: personal, scope: .settings)
        XCTAssertEqual(MapLocationSymbol.stored(.moving, in: personal), .automatic)
        XCTAssertNil(personal.object(forKey: MapLocationSymbol.Usage.held.rawValue))
        XCTAssertEqual(MapLocationSymbol.stored(.held, in: personal), .automatic)
    }
}
