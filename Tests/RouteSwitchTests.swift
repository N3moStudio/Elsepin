import XCTest
@testable import SessionPresentation

final class RouteSwitchTests: XCTestCase {
    private let current = RoutePoint(latitude: 0, longitude: 0)
    private let join = RoutePoint(latitude: 0, longitude: 1)
    private let end = RoutePoint(latitude: 0, longitude: 2)
    private let source = RouteSwitchReview.Source(workspace: UUID(), epoch: 3, worker: UUID(), route: UUID(),
        savedID: UUID(), pairing: UUID(), pauseRevision: 0, paused: false, waitRevision: 1, stop: nil)

    private var inspection: RouteSelectionSnapshot {
        let context = RouteReviewContext(workspace: source.workspace, generation: source.epoch, journeyID: source.route)
        return RouteSelectionSnapshot(context: context, revision: UUID(), original: nil)
    }

    private func draft(_ start: RoutePoint, _ end: RoutePoint) -> RouteSwitchReview.Draft {
        let trip = SavedTrip(name: "Loop", mode: .walk, speedMPH: 3, smoothMovement: false,
            originName: "Start", destinationName: "End", points: [start, end], source: .gpx,
            instructions: [], stops: [], calculatedAt: Date())
        return .init(trip: trip, savedID: nil, historyID: nil, origin: start, destination: end,
                     waypoints: [], choices: [:], manualDriveMPH: nil, limits: nil, traffic: nil)
    }

    func testReviewAndDismissHaveNoAuthorityAndStaleSheetCannotCancelNewerReview() {
        var gate = RouteSwitchAuthorization()
        let old = UUID(), new = UUID()
        gate.review(old)
        XCTAssertFalse(gate.pending)
        XCTAssertFalse(gate.dispatch(old, now: 1))
        gate.dismiss(old)
        XCTAssertFalse(gate.confirm(old, now: 1))
        gate.review(old)
        gate.review(new)
        gate.dismiss(old)
        XCTAssertFalse(gate.confirm(old, now: 2))
        XCTAssertTrue(gate.confirm(new, now: 2))
    }

    func testExclusiveDispatchAndOnlyMatchingAcknowledgementMayReplace() {
        var gate = RouteSwitchAuthorization()
        let id = UUID(), other = UUID()
        gate.review(id)
        XCTAssertTrue(gate.confirm(id, now: 1))
        gate.review(other)
        gate.dismiss(id)
        XCTAssertTrue(gate.pending)
        XCTAssertFalse(gate.confirm(id, now: 1))
        XCTAssertFalse(gate.confirm(other, now: 1))
        XCTAssertEqual(gate.acknowledge(id), .ignore)
        XCTAssertFalse(gate.dispatch(other, now: 2))
        XCTAssertTrue(gate.dispatch(id, now: 2))
        XCTAssertFalse(gate.dispatch(id, now: 2))
        XCTAssertEqual(gate.acknowledge(other), .ignore)
        XCTAssertEqual(gate.acknowledge(id), .replace)
        XCTAssertEqual(gate.acknowledge(id), .ignore)
        XCTAssertFalse(gate.pending)
    }

    func testInterruptedBeforeDispatchCancelsAndAfterDispatchOnlyHoldsAcceptedPoint() {
        var gate = RouteSwitchAuthorization()
        let id = UUID()
        gate.review(id)
        XCTAssertTrue(gate.confirm(id, now: 1))
        gate.interrupt()
        XCTAssertFalse(gate.dispatch(id, now: 2))
        gate.review(id)
        XCTAssertTrue(gate.confirm(id, now: 3))
        XCTAssertTrue(gate.dispatch(id, now: 4))
        gate.interrupt()
        gate.interrupt()
        XCTAssertTrue(gate.pending)
        XCTAssertEqual(gate.acknowledge(id), .hold)
        XCTAssertFalse(gate.pending)
        XCTAssertEqual(gate.acknowledge(id), .ignore)
    }

    func testStopAndRestartInvalidateLateRepliesAndNoWriteSurvivesItsWindow() {
        var gate = RouteSwitchAuthorization()
        let id = UUID()
        gate.review(id)
        XCTAssertTrue(gate.confirm(id, now: 1))
        XCTAssertFalse(gate.dispatch(id, now: 1 + SessionTiming.operationDeadline))
        XCTAssertFalse(gate.pending)
        gate.review(id)
        XCTAssertTrue(gate.confirm(id, now: 50))
        XCTAssertTrue(gate.dispatch(id, now: 50))
        gate = RouteSwitchAuthorization()
        XCTAssertEqual(gate.acknowledge(id), .ignore)
        XCTAssertFalse(gate.dispatch(id, now: 51))
        XCTAssertFalse(gate.confirm(id, now: 51))
    }

    func testMovementOnlyInvalidatesAnApproachThatNeedsReplanning() {
        let target = draft(join, end), approach = draft(current, join)
        let jump = RouteSwitchReview(source: source, selection: inspection, target: target, action: .jump)
        let moved = RoutePoint(latitude: 0.00005, longitude: 0)
        XCTAssertNil(jump.issue(current: source, point: moved, queued: false, deadline: nil))
        for automatic in [false, true] {
            let travel = RouteSwitchReview(source: source, selection: inspection, target: target, action: .travel(approach, automatically: automatic))
            XCTAssertNil(travel.issue(current: source, point: current, queued: false, deadline: nil))
            let near = RoutePoint(latitude: 0.00004, longitude: 0)
            XCTAssertNil(travel.issue(current: source, point: near, queued: false, deadline: nil))
            XCTAssertEqual(travel.issue(current: source, point: moved, queued: false, deadline: nil), .refresh)
            let broken = RouteSwitchReview(source: source, selection: inspection, target: target, action: .travel(draft(current, end), automatically: automatic))
            XCTAssertEqual(broken.issue(current: source, point: current, queued: false, deadline: nil), .invalid)
        }
    }

    func testStaleJourneyAndUnavailableSessionCannotAuthorize() {
        let review = RouteSwitchReview(source: source, selection: inspection, target: draft(join, end), action: .jump)
        let mutations: [(inout RouteSwitchReview.Source) -> Void] = [
            { $0.worker = UUID() }, { $0.epoch += 1 }, { $0.workspace = UUID() }, { $0.route = UUID() },
            { $0.savedID = nil }, { $0.pairing = UUID() }, { $0.pauseRevision += 2 }, { $0.paused = true },
            { $0.waitRevision += 1 }, { $0.stop = UUID() }
        ]
        for mutate in mutations {
            var changed = source
            mutate(&changed)
            XCTAssertEqual(review.issue(current: changed, point: current, queued: false, deadline: nil), .changed)
        }
        XCTAssertEqual(review.issue(current: nil, point: current, queued: false, deadline: nil), .unavailable)
        XCTAssertEqual(review.issue(current: source, point: nil, queued: false, deadline: nil), .unavailable)
        XCTAssertEqual(review.issue(current: source, point: current, queued: true, deadline: nil), .conflict)
        let now = Date()
        XCTAssertEqual(review.issue(current: source, point: current, queued: false, deadline: now, now: now), .unavailable)
    }

    func testSameDraftIDWithEditedPayloadOrDifferentDepartureIsNotTheReviewedAction() {
        let initial = draft(current, join)
        let mutations: [(inout RouteSwitchReview.Draft) -> Void] = [
            { $0.trip.name = "Renamed" }, { $0.trip.points[1] = self.end }, { $0.trip.speedMPH = 4 },
            { $0.trip.stops = [.init(name: "Stop", metres: 30, waitSeconds: 600)] },
            { $0.savedID = UUID() }, { $0.historyID = UUID() }, { $0.destination = self.end }
        ]
        for mutate in mutations {
            var changed = initial
            mutate(&changed)
            XCTAssertEqual(changed.trip.id, initial.trip.id)
            XCTAssertNotEqual(changed, initial)
        }
        let manual = RouteSwitchReview.Action.travel(initial, automatically: false)
        XCTAssertNotEqual(manual, .travel(initial, automatically: true))
        XCTAssertNotEqual(manual, .jump)
    }

    func testQueuedReviewCannotReuseTheOldRevisionAfterEditOrDismissal() throws {
        let context = inspection.context
        var preview: RouteInspection<String>? = .init(context: context, savedID: nil, draft: "A")
        let revision = try XCTUnwrap(preview?.switchRevision)
        let selection = RouteSelectionSnapshot(context: context, revision: revision, original: nil)
        let review = RouteSwitchReview(source: source, selection: selection, target: draft(join, end), action: .jump)
        let currentRevision = { preview?.switchRevision }
        func stillCurrent() -> Bool {
            review.selection.matches(now: context, revision: currentRevision(), current: nil)
        }
        var gate = RouteSwitchAuthorization()
        gate.review(review.id)
        XCTAssertTrue(stillCurrent())
        XCTAssertTrue(gate.confirm(review.id, now: 1))
        let ticket = try XCTUnwrap(preview?.beginEdit())
        XCTAssertFalse(stillCurrent())
        XCTAssertEqual(preview?.show("B", ticket: ticket, now: context, blocked: false), true)
        XCTAssertFalse(stillCurrent())
        preview = nil
        XCTAssertFalse(stillCurrent())
    }

    func testSameIDChangedDestinationOrNewInspectionRequiresFreshConfirmation() {
        let live = RouteReviewContext(workspace: source.workspace, generation: source.epoch, journeyID: source.route)
        let original = draft(join, end).trip
        let ticket = RouteSelectionSnapshot(context: live, revision: UUID(), original: original)
        XCTAssertTrue(ticket.matches(now: live, revision: ticket.revision, current: original))
        var moved = original
        moved.points[1] = current
        XCTAssertFalse(ticket.matches(now: live, revision: ticket.revision, current: moved))
        XCTAssertFalse(ticket.matches(now: live, revision: ticket.revision, current: nil))
        XCTAssertFalse(ticket.matches(now: live, revision: UUID(), current: original))
        let imported = RouteSelectionSnapshot(context: live, revision: UUID(), original: nil)
        XCTAssertTrue(imported.matches(now: live, revision: imported.revision, current: nil))
    }
}
