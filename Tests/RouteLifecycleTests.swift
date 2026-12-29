import XCTest
@testable import SessionPresentation

final class RouteLifecycleTests: XCTestCase {
    private func make(metres: Double = 500, wait: Double = 60, travelled: Double = 100,
                      pending: Double? = nil, count: Int = 0) -> Result<RouteStop, LiveRouteStopInsertion.Failure> {
        LiveRouteStopInsertion.make(name: "  Coffee  ", metres: metres, waitSeconds: wait,
            length: 1000, travelled: travelled, pendingMetres: pending, existingCount: count)
    }
    func testLateForegroundWakeFinishesOnlyTheScheduledStopTick() {
        var progress = RouteStopProgress()
        let stop = RouteStop(name: "Wait", metres: 10, waitSeconds: 4)
        progress.arrive(stop)
        for remaining in [3.0, 2, 1, 0] {
            progress.settleWait(elapsed: 1.4, scheduled: 1, stayedForeground: true)
            XCTAssertEqual(progress.remainingSeconds, remaining)
        }
        XCTAssertTrue(progress.completed.contains(stop.id))
        XCTAssertNil(progress.currentID)
    }

    func testShortStopTailCannotRepeatOnBusyForegroundRunLoop() {
        var progress = RouteStopProgress()
        progress.arrive(RouteStop(name: "Wait", metres: 20, waitSeconds: 1))
        progress.settleWait(elapsed: 0.95, scheduled: 1, stayedForeground: true)
        let tail = progress.remainingSeconds
        XCTAssertEqual(tail, 0.05, accuracy: 0.0001)
        progress.settleWait(elapsed: 0.4, scheduled: tail, stayedForeground: true)
        XCTAssertNil(progress.currentID)
    }

    func testLateStopWaitDoesNotCreditSuspensionOrBackgroundOverrun() {
        var progress = RouteStopProgress()
        progress.arrive(RouteStop(name: "Wait", metres: 10, waitSeconds: 10))
        for elapsed in [300.0, .infinity, .nan, -1.0] {
            progress.settleWait(elapsed: elapsed, scheduled: 1, stayedForeground: true)
        }
        progress.settleWait(elapsed: 5.4, scheduled: 5, stayedForeground: false)
        progress.settleWait(elapsed: 1.4, scheduled: 1, stayedForeground: false)
        XCTAssertEqual(progress.remainingSeconds, 10)
        progress.settleWait(elapsed: 0.3, scheduled: 1, stayedForeground: true)
        XCTAssertEqual(progress.remainingSeconds, 9.7, accuracy: 0.001)
    }

    func testUpcomingWaitEditPreservesCurrentCountdownAndVisitedStops() throws {
        let stops = [10.0, 100, 550].map { RouteStop(name: "Stop", metres: $0, waitSeconds: 60) }
        var progress = RouteStopProgress()
        progress.arrive(stops[0])
        progress.finish()
        progress.arrive(stops[1])
        progress.tick(0.5)
        let changed = try LiveRouteStopInsertion.changingWait(in: stops, id: stops[2].id, seconds: 0,
            progress: progress, travelled: 100, pendingMetres: nil).get()
        XCTAssertEqual(changed.map(\.id), stops.map(\.id))
        XCTAssertEqual(changed.map(\.metres), stops.map(\.metres))
        XCTAssertEqual(changed.map(\.waitSeconds), [60, 60, 0])
        XCTAssertEqual(progress.remainingWait(in: changed), 59.5)
        XCTAssertTrue(progress.isValid(for: changed, at: 100))
        XCTAssertEqual(progress.currentID, stops[1].id)
        XCTAssertTrue(progress.completed.contains(stops[0].id))
    }

    func testPausedRouteNewStopEditedToPassThroughCompletesOnlyOnArrival() throws {
        let stop = try LiveRouteStopInsertion.make(name: "", metres: 550, waitSeconds: 60,
            length: 1000, travelled: 100, pendingMetres: nil, existingCount: 0).get()
        var progress = RouteStopProgress()
        XCTAssertEqual(stop.name, "Stop 1")
        XCTAssertEqual(progress.nextMovementBoundary(in: [stop]), stop)
        XCTAssertEqual(progress.remainingWait(in: [stop]), 60)

        let edited = try LiveRouteStopInsertion.changingWait(in: [stop], id: stop.id, seconds: 0,
            progress: progress, travelled: 100, pendingMetres: nil).get()
        var expected = stop
        expected.waitSeconds = 0
        XCTAssertEqual(edited, [expected])
        XCTAssertEqual(progress.remainingWait(in: edited), 0)
        XCTAssertNil(progress.nextMovementBoundary(in: edited))
        progress.passThroughStops(in: edited, through: 100)
        XCTAssertTrue(progress.completed.isEmpty)
        progress.passThroughStops(in: edited, through: 550)
        XCTAssertEqual(progress.completed, [stop.id])
        XCTAssertNil(progress.currentID)
    }

    func testUpcomingWaitRejectsStaleEditsAndInFlightCommands() {
        let stop = RouteStop(name: "Coffee", metres: 300, waitSeconds: 60)
        func edit(_ current: Double, _ pending: Double? = nil, seconds: Double = 30,
                  state: RouteStopProgress = RouteStopProgress()) -> Result<[RouteStop], LiveRouteStopInsertion.Failure> {
            LiveRouteStopInsertion.changingWait(in: [stop], id: stop.id, seconds: seconds,
                progress: state, travelled: current, pendingMetres: pending)
        }
        XCTAssertNoThrow(try edit(20, 299).get())
        XCTAssertEqual(edit(20, 299.5), .failure(.alreadyPassed))
        XCTAssertEqual(edit(300), .failure(.alreadyPassed))
        XCTAssertEqual(edit(20, seconds: .nan), .failure(.invalid))
        var state = RouteStopProgress()
        state.arrive(stop)
        XCTAssertEqual(edit(20, state: state), .failure(.alreadyPassed))
        state.finish()
        XCTAssertEqual(edit(20, state: state), .failure(.alreadyPassed))
        XCTAssertEqual(LiveRouteStopInsertion.changingWait(in: [], id: stop.id, seconds: 30,
            progress: state, travelled: 0, pendingMetres: nil), .failure(.invalid))
    }

    func testLiveStopMustStayAheadOfConfirmedAndInFlightPositions() throws {
        let valid = try make(metres: 301, pending: 300).get()
        XCTAssertEqual(valid.metres, 301)
        XCTAssertEqual(valid.name, "Coffee")
        XCTAssertEqual(failure(make(metres: 100)), .alreadyPassed)
        XCTAssertEqual(failure(make(metres: 200, pending: 300)), .alreadyPassed)
        XCTAssertEqual(failure(make(metres: 300.5, pending: 300)), .alreadyPassed)
    }
    func testLiveStopRejectsPointPassedDuringEditingInsteadOfRewinding() throws {
        XCTAssertNoThrow(try make(metres: 500, travelled: 100).get())
        XCTAssertEqual(failure(make(metres: 500, travelled: 501)), .alreadyPassed)
        XCTAssertEqual(failure(make(metres: 500, travelled: 490, pending: 510)), .alreadyPassed)
    }
    func testLiveStopValidatesLimitGeometryAndWaitWithoutClampingSilently() {
        XCTAssertEqual(failure(make(count: 20)), .limit)
        XCTAssertEqual(failure(make(metres: .nan)), .invalid)
        XCTAssertEqual(failure(make(metres: 1001)), .invalid)
        XCTAssertEqual(failure(make(wait: -1)), .invalid)
        XCTAssertEqual(failure(make(wait: 86_401)), .invalid)
        XCTAssertEqual(failure(make(pending: .infinity)), .invalid)
    }
    func testLiveStopAcceptsFullDayAndIntermediateSeconds() throws {
        for seconds in [1.0, 3599, 3601, 86_399, 86_400] {
            let stop = try make(wait: seconds).get()
            XCTAssertEqual(stop.waitSeconds, seconds)
            XCTAssertTrue(stop.isValid(length: 1000))
        }
        XCTAssertEqual(failure(make(wait: .infinity)), .invalid)
        XCTAssertEqual(failure(make(wait: .nan)), .invalid)
    }
    func testAddingFutureStopPreservesCurrentWaitAndCompletedStops() throws {
        let first = RouteStop(name: "First", metres: 10, waitSeconds: 0)
        let current = RouteStop(name: "Current", metres: 100, waitSeconds: 60)
        let last = RouteStop(name: "Last", metres: 900, waitSeconds: 30)
        var progress = RouteStopProgress()
        progress.arrive(first)
        progress.arrive(current)
        progress.tick(0.5)
        let before = progress
        let inserted = try make(metres: 500, travelled: 100).get()
        let stops = [first, current, inserted, last]
        XCTAssertEqual(progress, before)
        XCTAssertEqual(progress.currentID, current.id)
        XCTAssertEqual(progress.remainingSeconds, 59.5)
        XCTAssertEqual(progress.remainingWait(in: stops), 149.5)
        progress.finish()
        XCTAssertEqual(progress.next(in: stops)?.id, inserted.id)
        XCTAssertTrue(progress.completed.contains(first.id))
        XCTAssertTrue(progress.completed.contains(current.id))
    }
    func testLiveStopCanWaitAtDestinationAndPassThroughWithZeroWait() throws {
        let destination = try make(metres: 1000, wait: 0).get()
        var progress = RouteStopProgress()
        progress.arrive(destination)
        XCTAssertNil(progress.currentID)
        XCTAssertTrue(progress.completed.contains(destination.id))
    }
    func testJumpUndoWindowIsExactlyTenSeconds() {
        let id = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
        let undo = RouteJumpUndo(routeID: id, metres: 100, wasPaused: false,
            stops: RouteStopProgress(), playbackStops: [], expiresAt: now.addingTimeInterval(RouteJumpUndo.duration))
        XCTAssertEqual(RouteJumpUndo.duration, 10)
        XCTAssertTrue(undo.isValid(routeID: id, now: now.addingTimeInterval(9.99)))
        XCTAssertFalse(undo.isValid(routeID: id, now: now.addingTimeInterval(10)))
    }
    func testUndoBackwardJumpSkipsInsertedStopAndKeepsLaterWait() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let later = RouteStop(name: "Later", metres: 900, waitSeconds: 15)
        var progress = RouteStopProgress()
        let undo = RouteJumpUndo(routeID: UUID(), metres: 800, wasPaused: true, stops: progress,
            playbackStops: [later], expiresAt: now.addingTimeInterval(RouteJumpUndo.duration))
        progress.seek(to: 200, stops: [later])
        let added = try make(metres: 600, travelled: 200, count: 1).get()
        let stops = try LiveRouteStopInsertion.changingWait(in: [added, later], id: added.id, seconds: 30,
            progress: progress, travelled: 200, pendingMetres: nil).get()
        XCTAssertEqual(progress.next(in: stops)?.id, added.id)
        progress.restore(undo, in: stops)
        XCTAssertEqual(progress.completed, [added.id])
        XCTAssertEqual(progress.next(in: stops), later)
        XCTAssertEqual(progress.remainingWait(in: stops), 15)
        var trip = fixtureTrip()
        trip.stops = stops
        XCTAssertTrue(TripCheckpoint(trip: trip, metres: undo.metres, stops: progress,
                                     confirmedAt: now, savedAt: now, arrival: .stay).isValid)
    }

    func testUndoReconcilesRepeatedWaitEditsAndPreservesColocatedStops() throws {
        let first = RouteStop(name: "First", metres: 800, waitSeconds: 10)
        let current = RouteStop(name: "Current", metres: 800, waitSeconds: 60)
        var progress = RouteStopProgress()
        progress.arrive(first)
        progress.finish()
        progress.arrive(current)
        progress.tick(0.5)
        let undo = RouteJumpUndo(routeID: UUID(), metres: 800, wasPaused: true, stops: progress,
            playbackStops: [first, current], expiresAt: Date(timeIntervalSince1970: 1_800_000_010))
        progress.seek(to: 200, stops: undo.playbackStops)
        let added = try make(metres: 800, travelled: 200, count: 2).get()
        let pass = try LiveRouteStopInsertion.changingWait(in: [first, current, added], id: current.id, seconds: 0,
            progress: progress, travelled: 200, pendingMetres: nil).get()
        let revised = try LiveRouteStopInsertion.changingWait(in: pass, id: current.id, seconds: 30,
            progress: progress, travelled: 200, pendingMetres: nil).get()
        progress.restore(undo, in: revised)
        XCTAssertEqual(progress.currentID, current.id)
        XCTAssertEqual(progress.completed, [first.id])
        XCTAssertEqual(progress.remainingSeconds, 29.5)
        XCTAssertTrue(progress.isValid(for: revised, at: 800))
        progress.finish()
        XCTAssertEqual(progress.next(in: revised), added)

        progress.restore(undo, in: pass)
        XCTAssertNil(progress.currentID)
        XCTAssertEqual(progress.completed, [first.id, current.id])
        XCTAssertEqual(progress.next(in: pass), added)
    }

    func testUsualSpeedDefaultsMatchRequestedModes() {
        XCTAssertEqual(UsualSpeedRules.value(for: .walk, stored: [:]), 3)
        XCTAssertEqual(UsualSpeedRules.value(for: .run, stored: [:]), 6)
        XCTAssertEqual(UsualSpeedRules.value(for: .cycle, stored: [:]), 12)
        XCTAssertEqual(UsualSpeedRules.value(for: .eBike, stored: [:]), 15)
        XCTAssertEqual(UsualSpeedRules.value(for: .drive, stored: [:]), 25)
    }
    func testUsualSpeedNormalizesBadPreferencesAndLeavesValidChoicesIntact() {
        XCTAssertEqual(UsualSpeedRules.value(for: .walk, stored: ["walk": 100]), 6)
        XCTAssertEqual(UsualSpeedRules.value(for: .eBike, stored: ["eBike": -1]), 1)
        XCTAssertEqual(UsualSpeedRules.value(for: .drive, stored: ["drive": .nan]), 25)
        XCTAssertEqual(UsualSpeedRules.value(for: .run, stored: ["run": 8.4]), 8.4)
        XCTAssertEqual(UsualSpeedRules.value(for: .eBike, stored: ["eBike": 35]), 35)
    }
    private func failure(_ result: Result<RouteStop, LiveRouteStopInsertion.Failure>) -> LiveRouteStopInsertion.Failure? {
        if case .failure(let value) = result { return value }
        return nil
    }
}
