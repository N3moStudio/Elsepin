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
}
