import XCTest
@testable import SessionPresentation

final class RouteFlowPresentationTests: XCTestCase {
    func testCompactTurnKeepsQualifiersAndUnknownInstructions() {
        XCTAssertEqual(CompactTurn("Turn left onto University Drive").label, "Left on University Dr")
        XCTAssertEqual(CompactTurn("Turn right onto 4th Avenue").symbol, "arrow.turn.up.right")
        for step in ["Take exit 43B toward I-5 South", "Keep left at the fork", "Tournez à droite", "Sharp right"] {
            XCTAssertEqual(CompactTurn(step).label, step)
            XCTAssertNil(CompactTurn(step).symbol)
        }
    }

    func testFailedDirectionsKeepEndpointsAndOfferRetry() {
        let state = RoutePlanningReadiness.resolve(hasOrigin: true, hasDestination: true,
            hasRoute: false, isLoading: false, hasError: true)
        XCTAssertEqual(state, .failed)
        XCTAssertTrue(state.offersDirections)
        XCTAssertNotEqual(state.guidance(nextRoute: false, cyclingUnavailable: false),
                          "Choose a start and destination.")
    }

    func testRetryProgressCannotOfferAnotherRequest() {
        let state = RoutePlanningReadiness.resolve(hasOrigin: true, hasDestination: true,
            hasRoute: false, isLoading: true, hasError: true)
        XCTAssertEqual(state, .finding)
        XCTAssertFalse(state.offersDirections)
    }

    func testMissingEndpointDoesNotOfferAnImpossibleRetry() {
        for (origin, destination) in [(false, false), (true, false), (false, true)] {
            let state = RoutePlanningReadiness.resolve(hasOrigin: origin, hasDestination: destination,
                hasRoute: false, isLoading: false, hasError: true)
            XCTAssertEqual(state, .choosingPlaces)
            XCTAssertNil(state.guidance(nextRoute: false, cyclingUnavailable: false))
            XCTAssertFalse(state.offersDirections)
        }
    }

    func testExistingPreviewWinsOverAnUnrelatedEditorError() {
        let state = RoutePlanningReadiness.resolve(hasOrigin: true, hasDestination: true,
            hasRoute: true, isLoading: false, hasError: true)
        XCTAssertEqual(state, .ready)
        XCTAssertFalse(state.offersDirections)
        XCTAssertNil(state.guidance(nextRoute: false, cyclingUnavailable: false))
        XCTAssertEqual(state.guidance(nextRoute: true, cyclingUnavailable: false), "Returns to next-route setup.")
    }

    func testDraftWithoutDirectionsHasARecoveryAction() {
        let state = RoutePlanningReadiness.resolve(hasOrigin: true, hasDestination: true,
            hasRoute: false, isLoading: false, hasError: false)
        XCTAssertEqual(state, .needsDirections)
        XCTAssertTrue(state.offersDirections)
    }

    func testStartingRouteDoesNotClaimMovementBeforeConfirmation() {
        XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .connecting, state: .moving,
            restored: false, recovering: false), "Starting route…")
        XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .active, state: .moving,
            restored: false, recovering: false), JourneyState.moving.title)
    }

    func testUnconfirmedConnectionDoesNotClaimArrivalOrMovement() {
        for state in [JourneyState.moving, .arrived, .waiting] {
            for phase in [SessionPhase.reconnecting, .unverified, .disconnected, .idle] {
                XCTAssertNotEqual(RouteJourneyPresentation.subtitle(phase: phase, state: state,
                    restored: false, recovering: false), state.title)
            }
        }
    }

    func testConfirmedPauseAndArrivalRetainTheirMeaning() {
        for state in [JourneyState.pausing, .paused, .waiting, .arrived, .seeking, .interrupted] {
            XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .active, state: state,
                restored: false, recovering: false), state.title)
        }
    }

    func testStopAndRecoveryTakePrecedenceOverWorkerState() {
        XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .stopping, state: .moving,
            restored: true, recovering: true), SessionPhase.stopping.title)
        XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .unverified, state: .moving,
            restored: true, recovering: false), "Saved route position")
        XCTAssertEqual(RouteJourneyPresentation.subtitle(phase: .connecting, state: .moving,
            restored: false, recovering: true), "Reconnecting route…")
    }
}
