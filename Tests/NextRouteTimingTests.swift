import XCTest
@testable import SessionPresentation

final class NextRouteTimingTests: XCTestCase {
    func testWaitAndSingleScheduledWindow() {
        XCTAssertEqual(NextRouteTiming.decision(now: 99, due: 100, connected: true, sameRoute: true, atOrigin: true), .wait)
        XCTAssertEqual(NextRouteTiming.decision(now: 100, due: 100, connected: true, sameRoute: true, atOrigin: true), .start)
        XCTAssertEqual(NextRouteTiming.decision(now: 131, due: 100, connected: true, sameRoute: true, atOrigin: true), .cancel)
    }
    func testChangedContextOrMissingEvidenceCancels() {
        XCTAssertEqual(NextRouteTiming.decision(now: 100, due: 100, connected: false, sameRoute: true, atOrigin: true), .cancel)
        XCTAssertEqual(NextRouteTiming.decision(now: 100, due: 100, connected: true, sameRoute: false, atOrigin: true), .cancel)
        XCTAssertEqual(NextRouteTiming.decision(now: 100, due: 100, connected: true, sameRoute: true, atOrigin: false), .cancel)
        XCTAssertEqual(NextRouteTiming.decision(now: .nan, due: 100, connected: true, sameRoute: true, atOrigin: true), .cancel)
    }

    func testFirstWriteKeepsBothTheDepartureAndOpeningDeadlines() {
        XCTAssertEqual(NextRouteTiming.firstWriteDeadline(due: 100, startingAt: 100), 112)
        XCTAssertEqual(NextRouteTiming.firstWriteDeadline(due: 100, startingAt: 129), 130)
    }

    func testDelayedFirstWriteCannotMoveOrClearTheHeldLocation() throws {
        let suite = "NextRouteTimingTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let gate = SessionLifetime(defaults: defaults)
        let held = gate.beginWrites()
        XCTAssertTrue(gate.admitWrite(held))
        XCTAssertTrue(gate.locationMayRemain())
        let now = ProcessInfo.processInfo.systemUptime
        // The decision was timely. An overdue worker, a slow opening, or
        // time on the writer queue can still invalidate its permission.
        for (due, start) in [(now - 40.264, now - 40.264), (now - 13, now - 13), (now - 31, now - 2)] {
            XCTAssertEqual(NextRouteTiming.decision(now: start, due: due, connected: true,
                                                   sameRoute: true, atOrigin: true), .start)
            let deadline = NextRouteTiming.firstWriteDeadline(due: due, startingAt: start)
            let queued = gate.beginWrites(deadline: deadline)
            XCTAssertFalse(gate.acceptsWrite(held))
            XCTAssertFalse(gate.acceptsWrite(queued))
            XCTAssertFalse(gate.admitWrite(queued))
            XCTAssertTrue(gate.previousLocationMayRemain)
        }
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear))
        XCTAssertTrue(gate.stopPending)
        gate.locationCleared()
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(gate.stopPending)
    }

    func testTimelyQueuedDepartureAllowsMovementUntilStop() throws {
        let suite = "NextRouteTimingTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let gate = SessionLifetime(defaults: defaults)
        let now = ProcessInfo.processInfo.systemUptime
        let token = gate.beginWrites(deadline: NextRouteTiming.firstWriteDeadline(due: now, startingAt: now))
        XCTAssertTrue(gate.admitWrite(token))
        let update = try XCTUnwrap(gate.beginHeartbeat(token, previous: Date(), seconds: 10))
        XCTAssertTrue(gate.admitWrite(update))
        XCTAssertTrue(gate.finishRefresh(update, acceptedAt: Date()))
        gate.releaseRefresh(update)
        XCTAssertTrue(gate.acceptsWrite(token))
        let clear = gate.requestStop()
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertTrue(gate.acceptsClear(clear))
    }
}
