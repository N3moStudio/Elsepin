import Foundation
import XCTest
@testable import SessionPresentation

final class RouteReviewContextTests: XCTestCase {
    func testActiveTripCanOnlyPreviewAndIdleCanOnlyEdit() {
        let workspace = UUID()
        let active = RouteReviewContext(workspace: workspace, generation: 12, journeyID: UUID())
        let idle = RouteReviewContext(workspace: workspace, generation: 12, journeyID: nil)
        XCTAssertEqual(active.destination(now: active, blocked: false), .preview)
        XCTAssertEqual(idle.destination(now: idle, blocked: false), .planner)
        XCTAssertNil(active.destination(now: idle, blocked: false))
        XCTAssertNil(idle.destination(now: active, blocked: false))
        XCTAssertNil(active.destination(now: active, blocked: true))
    }

    func testDelayedSelectionCannotCrossAStopRestartOrWorkspaceChange() {
        let workspace = UUID(), id = UUID()
        let original = RouteReviewContext(workspace: workspace, generation: 4, journeyID: id)
        for later in [
            RouteReviewContext(workspace: workspace, generation: 5, journeyID: id),
            RouteReviewContext(workspace: workspace, generation: 4, journeyID: UUID()),
            RouteReviewContext(workspace: UUID(), generation: 4, journeyID: id)
        ] {
            XCTAssertNil(original.destination(now: later, blocked: false))
        }
    }

    func testBothEditorsReturnToPreviewAndNeverReuseAChoice() throws {
        let live = RouteReviewContext(workspace: UUID(), generation: 3, journeyID: UUID())
        let id = UUID()
        var state = RouteInspection(context: live, savedID: id, draft: "A")
        let direct = try XCTUnwrap(state.beginEdit())
        XCTAssertNil(state.beginEdit())
        let initial = state.revision
        XCTAssertTrue(state.show("B", ticket: direct, now: live, blocked: false))
        XCTAssertNotEqual(initial, state.revision)
        state.openChoices()
        state.choose(.jump)
        let second = try XCTUnwrap(state.beginEdit())
        state.dismissChoices()
        XCTAssertEqual(state.pane, .editing(second))
        XCTAssertEqual(state.draft, "B")
        XCTAssertFalse(state.show("late", ticket: direct, now: live, blocked: false))
        XCTAssertTrue(state.show("C", ticket: second, now: live, blocked: false))
        XCTAssertEqual(state.pane, .preview)
        state.openChoices()
        XCTAssertEqual(state.pane, .choices(.travel))
        state.dismissChoices()
        XCTAssertEqual(state.draft, "C")
        XCTAssertEqual(state.savedID, id)
    }

    func testCancelledImportedEditOrEndedTripCannotApply() throws {
        let live = RouteReviewContext(workspace: UUID(), generation: 3, journeyID: UUID())
        var state = RouteInspection(context: live, savedID: nil, draft: 1)
        let ticket = try XCTUnwrap(state.beginEdit())
        let ended = RouteReviewContext(workspace: live.workspace, generation: 4, journeyID: nil)
        XCTAssertFalse(state.show(2, ticket: ticket, now: ended, blocked: false))
        XCTAssertFalse(state.show(2, ticket: ticket, now: live, blocked: true))
        state.cancelEdit()
        XCTAssertFalse(state.show(2, ticket: ticket, now: live, blocked: false))
        XCTAssertEqual(state.draft, 1)
        XCTAssertNil(state.savedID)
    }
}
