import Foundation
import XCTest
@testable import SessionPresentation

final class LockScreenWidgetTests: XCTestCase {
    private let route = WidgetLibraryItem(id: UUID(), title: "Riverside Walk", kind: "trip")
    private let pin = WidgetLibraryItem(id: UUID(), title: "Oak Terrace", kind: "place")
    private let now = Date(timeIntervalSinceReferenceDate: 123_456)

    func testSessionAndBothRouteActionsRequireManualConfirmation() throws {
        let library = WidgetLibrary(items: [], availableItems: [route, pin])
        let session = LockShortcut(library: nil, destinationID: nil, useStartPin: false, showName: true)
        XCTAssertEqual(session.target, .session)
        XCTAssertNil(session.name)
        XCTAssertEqual(session.url?.absoluteString, "shift://session")
        for start in [false, true] {
            let link = LockShortcut(library: library, destinationID: WidgetPinDestination(route)?.id,
                                    useStartPin: start, showName: false)
            XCTAssertEqual(link.target, start ? .routeStart : .route)
            XCTAssertEqual(ElsepinShortcut(url: try XCTUnwrap(link.url)),
                           ElsepinShortcut(kind: start ? .tripStart : .trip, id: route.id))
            let place = LockShortcut(library: library, destinationID: WidgetPinDestination(pin)?.id,
                                     useStartPin: start, showName: false)
            XCTAssertEqual(place.target, .place)
            XCTAssertEqual(ElsepinShortcut(url: try XCTUnwrap(place.url)), ElsepinShortcut(kind: .place, id: pin.id))
        }
    }

    func testNamesRequireBothPermissionsAndRemainHiddenDuringRedaction() throws {
        let id = try XCTUnwrap(WidgetPinDestination(route)?.id)
        var library = WidgetLibrary(items: [route])
        let old = try JSONDecoder().decode(WidgetLibrary.self, from: JSONEncoder().encode(library))
        XCTAssertNil(LockShortcut(library: old, destinationID: id, useStartPin: false, showName: true).name)
        for allow in [false, true] {
            library.lockScreenNamesAllowed = allow
            for show in [false, true] {
                let link = LockShortcut(library: library, destinationID: id, useStartPin: false, showName: show)
                XCTAssertEqual(link.visibleName(redacted: false, dimmed: false), show && allow ? route.title : nil)
                XCTAssertNil(link.visibleName(redacted: true, dimmed: false))
                XCTAssertNil(link.visibleName(redacted: false, dimmed: true))
                XCTAssertFalse(link.url?.absoluteString.contains("Riverside") == true)
            }
        }
    }

    func testMissingOrMalformedDestinationNeverReusesAnotherShortcut() throws {
        let library = WidgetLibrary(items: [pin], lockScreenNamesAllowed: true)
        for id in [try XCTUnwrap(WidgetPinDestination(route)?.id), "place:", "trip:\(pin.id)", "place:\(pin.id)/extra"] {
            let broken = LockShortcut(library: library, destinationID: id, useStartPin: true, showName: true)
            XCTAssertEqual(broken.target, .missing)
            XCTAssertNil(broken.name)
            XCTAssertNil(broken.url)
        }
    }

    func testRefreshOnlyTheWidgetFamiliesWhoseContentsChanged() {
        let library = WidgetLibrary(items: [pin, route], availableItems: [pin, route])
        XCTAssertEqual(library.affectedWidgetKinds(since: nil).count, 5)
        XCTAssertEqual(library.affectedWidgetKinds(since: library), [])
        var edit = library
        edit.layoutName = "grid"
        XCTAssertEqual(edit.affectedWidgetKinds(since: library), ["LocusLibrary"])
        edit = library
        edit.primaryID = route.id
        XCTAssertEqual(edit.affectedWidgetKinds(since: library), ["LocusFavorite"])
        edit = library
        edit.lockScreenNamesAllowed = true
        XCTAssertEqual(edit.affectedWidgetKinds(since: library), [LockShortcut.kind])
        edit = library
        edit.themeName = "apricot"
        XCTAssertEqual(edit.affectedWidgetKinds(since: library), ["LocusFavorite", "LocusLibrary", "ShiftLocation"])
        edit = library
        edit.availableItems?.append(.init(id: UUID(), title: "West Gate", kind: "place"))
        XCTAssertEqual(edit.affectedWidgetKinds(since: library), ["ShiftLocation", LockShortcut.kind])
    }

    private func state(_ phase: JourneyState = .moving, progress: Double = 0.42, eta: TimeInterval = 60) -> SessionSnapshot {
        SessionSnapshot(phase: .active, startedAt: now, lastConfirmedAt: now, lowPower: false,
                        journey: .init(state: phase, progress: progress, remainingMetres: 100,
                                       estimatedArrival: now.addingTimeInterval(eta)))
    }

    private func progress(_ snapshot: SessionSnapshot, island: Bool = false, stale: Bool = false) -> ActivityRouteProgress? {
        ActivityRouteProgress(state: snapshot, onIsland: island, at: now, systemIsStale: stale)
    }

    func testLiveProgressExpiresAndRespectsIndependentSurfaceControls() {
        var snapshot = state()
        XCTAssertEqual(progress(snapshot)?.percent, 42)
        XCTAssertEqual(progress(snapshot)?.arrival, now.addingTimeInterval(60))
        XCTAssertNil(progress(snapshot, stale: true))
        snapshot.lockScreenShowsProgress = false
        XCTAssertNil(progress(snapshot))
        XCTAssertEqual(progress(snapshot, island: true)?.percent, 42)
        snapshot.islandShowsProgress = false
        snapshot.lockScreenShowsProgress = true
        XCTAssertNil(progress(snapshot, island: true))
        XCTAssertEqual(progress(snapshot)?.percent, 42)
        snapshot.lastConfirmedAt = now.addingTimeInterval(-60)
        XCTAssertNil(progress(snapshot))
        snapshot = state()
        snapshot.phase = .reconnecting
        XCTAssertNil(progress(snapshot))
        snapshot = state()
        snapshot.pairing = PairingActivity(stage: .waiting, now: now)
        XCTAssertNil(progress(snapshot))
    }

    func testNoStaleETAOrPrematureArrival() {
        XCTAssertNil(progress(state(.paused))?.arrival)
        XCTAssertNil(progress(state(.waiting))?.arrival)
        XCTAssertNil(progress(state(eta: -1))?.arrival)
        XCTAssertEqual(progress(state(progress: 0.9999))?.percent, 99)
        XCTAssertEqual(progress(state(.arrived, progress: 1))?.percent, 100)
        for malformed in [Double.nan, .infinity, -0.1, 1.1] {
            XCTAssertNil(progress(state(progress: malformed)))
        }
    }
}
