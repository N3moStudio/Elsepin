import Foundation
import XCTest
@testable import SessionPresentation

final class SessionLifetimeTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        suite = "SessionLifetimeTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testOnlyActiveUpdatesBorrowThePreviousReceipt() {
        for phase in [SessionPhase.idle, .connecting, .reconnecting, .stopping, .disconnected, .unverified] {
            XCTAssertNil(SessionLifetime.ActiveUpdate(phase: phase, refreshHeldPoint: false))
            XCTAssertNil(SessionLifetime.ActiveUpdate(phase: phase, refreshHeldPoint: true))
        }
        XCTAssertEqual(SessionLifetime.ActiveUpdate(phase: .active, refreshHeldPoint: false), .movement)
        XCTAssertEqual(SessionLifetime.ActiveUpdate(phase: .active, refreshHeldPoint: true), .held)
    }

    func testMovingReceiptCannotReviveOrInvalidateAReplacement() throws {
        for replaceBeforeReply in [true, false] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let start = Date()
            let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: start, seconds: 3, now: start))
            XCTAssertTrue(gate.admitWrite(id))
            if !replaceBeforeReply { XCTAssertTrue(gate.finishRefresh(id, acceptedAt: start)) }
            let replacement = gate.beginWrites()
            if replaceBeforeReply { XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start)) }
            XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: start, lifetime: 10, now: start))
            gate.releaseRefresh(id)
            XCTAssertTrue(gate.admitWrite(replacement))
            XCTAssertFalse(gate.admitWrite(token))
        }
    }

    func testHeartbeatNeverStartsOnExpiredEvidenceOrAfterAnotherOwnerTakesOver() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let start = Date()
        XCTAssertNil(gate.beginHeartbeat(token, previous: nil, seconds: 10, now: start))
        XCTAssertNil(gate.beginHeartbeat(token, previous: start.addingTimeInterval(-17), seconds: 10, now: start))
        XCTAssertTrue(gate.admitWrite(token), "A direct explicit write retains its existing gate")
        let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: start.addingTimeInterval(-10), seconds: 10, now: start))
        XCTAssertFalse(gate.acceptsWrite(token))
        XCTAssertNil(gate.pauseWrites(token, confirmed: start, next: start, seconds: 10))
        let replacement = gate.beginWrites()
        XCTAssertFalse(gate.admitWrite(id))
        XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: start, lifetime: 17))
        XCTAssertTrue(gate.admitWrite(replacement))
        let clear = gate.requestStop()
        XCTAssertNil(gate.beginHeartbeat(replacement, previous: start, seconds: 10))
        XCTAssertTrue(gate.acceptsClear(clear))
    }

    func testHeartbeatAdmissionAndNativeReplyObserveBothDeadlines() throws {
        for seconds in [3, 10, 15] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let start = Date()
            let previous = start.addingTimeInterval(-Double(seconds))
            let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: seconds, now: start))
            let state = try XCTUnwrap(gate.pausedRefresh(id))
            XCTAssertTrue(state.fresh(at: start.addingTimeInterval(6.999)))
            XCTAssertFalse(state.fresh(at: start.addingTimeInterval(7)))
            XCTAssertTrue(gate.admitWrite(id))
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(7)))
            XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: Double(seconds + 7),
                                               now: start.addingTimeInterval(8)))
            XCTAssertFalse(gate.admitWrite(token))
        }
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let late = Date().addingTimeInterval(-12.01)
        let queued = try XCTUnwrap(gate.beginHeartbeat(token, previous: late, seconds: 15, now: late))
        XCTAssertFalse(gate.admitWrite(queued), "Expired while queued for the native writer")
        let next = gate.beginWrites()
        let start = Date()
        let id = try XCTUnwrap(gate.beginHeartbeat(next, previous: start, seconds: 15, now: start))
        XCTAssertTrue(gate.admitWrite(id))
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(12)))
        XCTAssertNil(gate.heartbeatOrRevoke(next, id: id, previous: start, lifetime: 22, now: start.addingTimeInterval(13)))
        XCTAssertFalse(gate.acceptsWrite(next))
    }

    func testTimelyHeartbeatBridgesDelayedCallbackOnlyUntilActualStampExpires() throws {
        for seconds in [3, 10, 15] {
            let lifetime = Double(seconds + 7)
            for monitorFirst in [false, true] {
                let gate = SessionLifetime(defaults: defaults)
                let token = gate.beginWrites()
                let start = Date()
                let previous = start.addingTimeInterval(-Double(seconds))
                let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: seconds, now: start))
                let stamp = start.addingTimeInterval(0.06)
                XCTAssertTrue(gate.admitWrite(id))
                XCTAssertTrue(gate.finishRefresh(id, acceptedAt: stamp))
                XCTAssertFalse(gate.startRefresh(id, now: start.addingTimeInterval(20)), "One-shot only")
                let callback = start.addingTimeInterval(8)
                if monitorFirst {
                    XCTAssertEqual(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: lifetime, now: callback), stamp)
                    XCTAssertFalse(gate.acceptsWrite(token), "Evidence does not release the write slot")
                }
                XCTAssertEqual(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: lifetime, now: callback), stamp)
                gate.releaseRefresh(id)
                XCTAssertFalse(gate.admitWrite(id))
                XCTAssertTrue(gate.admitWrite(token))
            }
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let start = Date()
            let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: start, seconds: seconds, now: start))
            XCTAssertTrue(gate.admitWrite(id))
            XCTAssertTrue(gate.finishRefresh(id, acceptedAt: start))
            XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: start, lifetime: lifetime,
                                               now: start.addingTimeInterval(lifetime)))
            XCTAssertFalse(gate.acceptsWrite(token))
        }
    }

    func testMissingWrongOrWithdrawnHeartbeatCannotKeepSessionAlive() throws {
        for reason in ["missing", "wrongID", "stop", "expiry", "noAdmission", "termination"] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let start = Date()
            let previous = start.addingTimeInterval(-10)
            let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: 10, now: start))
            if reason != "noAdmission" { XCTAssertTrue(gate.admitWrite(id)) }
            if reason != "missing" {
                XCTAssertEqual(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(1)), reason != "noAdmission")
            }
            if reason == "stop" { gate.requestStop() }
            if reason == "termination" { XCTAssertTrue(gate.beginTermination()) }
            if reason == "expiry" { gate.updateAutoStop(Date.distantPast, for: token) }
            XCTAssertNil(gate.heartbeatOrRevoke(token, id: reason == "wrongID" ? UUID() : id,
                                               previous: previous, lifetime: 17,
                                               now: start.addingTimeInterval(8)), reason)
            XCTAssertFalse(gate.acceptsWrite(token), reason)
            XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(1)), reason)
        }
    }

    func testQueuedHeartbeatCannotOutliveShortenedCadenceOrBorrowPausedEvidence() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let previous = Date().addingTimeInterval(-11)
        let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: 10))
        gate.limitHeartbeat(to: 3)
        gate.limitHeartbeat(to: 15)
        XCTAssertFalse(gate.admitWrite(id), "The shorter evidence window closed before admission")
        XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: 22))
        XCTAssertFalse(gate.acceptsWrite(token))

        let resumed = gate.beginWrites()
        let paused = try XCTUnwrap(gate.pauseWrites(resumed, confirmed: previous, next: Date(), seconds: 10))
        gate.limitHeartbeat(to: 3)
        XCTAssertTrue(gate.startRefresh(paused))
        XCTAssertTrue(gate.admitWrite(paused))
        XCTAssertTrue(gate.finishRefresh(paused, acceptedAt: Date()))
        XCTAssertNil(gate.heartbeatOrRevoke(resumed, id: paused, previous: previous, lifetime: 17))
    }

    func testIdleJoystickOnMapHandsBackToSteeringAndReleasesOnlyItsOwnWriter() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let confirmed = Date().addingTimeInterval(-10)
        let due = confirmed.addingTimeInterval(10)
        let idle = try XCTUnwrap(gate.pauseWrites(token, confirmed: confirmed, next: due,
                                                  seconds: 10, owner: .idleJoystick))
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertFalse(gate.startRefresh(idle, now: confirmed.addingTimeInterval(3)))
        // A drag before the first due date can take the slot immediately.
        gate.closeRefresh(idle)
        gate.releaseRefresh(idle)
        XCTAssertTrue(gate.admitWrite(token))
        let released = try XCTUnwrap(gate.pauseWrites(token, confirmed: confirmed, next: due,
                                                      seconds: 10, owner: .idleJoystick))
        gate.closeRefresh(idle)
        gate.releaseRefresh(idle)
        XCTAssertFalse(gate.startRefresh(idle, now: due))
        XCTAssertTrue(gate.startRefresh(released, now: due))
        XCTAssertTrue(gate.admitWrite(released))
        let accepted = due.addingTimeInterval(0.02)
        XCTAssertTrue(gate.finishRefresh(released, acceptedAt: accepted))
        let afterMenu = confirmed.addingTimeInterval(18.49)
        let state = try XCTUnwrap(gate.pausedRefresh(released))
        XCTAssertTrue(state.fresh(at: afterMenu))
        XCTAssertEqual(state.confirmed, accepted)
        XCTAssertFalse(gate.admitWrite(token))
        gate.closeRefresh(released)
        gate.releaseRefresh(released)
        XCTAssertTrue(gate.admitWrite(token))
    }

    func testIdleJoystickRefreshBridgesBusySettingsOnlyWithARealReceipt() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let previous = Date().addingTimeInterval(-10)
        let due = previous.addingTimeInterval(10)
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: previous, next: due,
                                                seconds: 10, owner: .idleJoystick))
        let returned = previous.addingTimeInterval(19.513)
        XCTAssertFalse(try XCTUnwrap(gate.pausedRefresh(id)).fresh(at: returned))
        XCTAssertFalse(gate.startRefresh(id, now: due.addingTimeInterval(-0.01)))
        XCTAssertTrue(gate.startRefresh(id, now: due))
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertTrue(gate.admitWrite(id))
        let receipt = due.addingTimeInterval(0.06)
        XCTAssertTrue(gate.finishRefresh(id, acceptedAt: receipt))
        let finished = try XCTUnwrap(gate.pausedRefresh(id))
        XCTAssertEqual(finished.confirmed, receipt)
        XCTAssertTrue(finished.fresh(at: returned))
        XCTAssertFalse(finished.fresh(at: receipt.addingTimeInterval(17)))
        XCTAssertFalse(gate.startRefresh(id, now: returned))
        XCTAssertTrue(gate.startRefresh(id, now: due.addingTimeInterval(10)))
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: nil))
        XCTAssertTrue(try XCTUnwrap(gate.pausedRefresh(id)).failed)
        XCTAssertFalse(gate.admitWrite(token))
    }

    func testIdleJoystickCadenceTightensBeforeWakeAdmissionAndReply() throws {
        try checkShorterCadence(.idleJoystick)
    }

    func testTimedStopCadenceTightensBeforeWakeAdmissionAndReply() throws {
        try checkShorterCadence(.timedStop)
    }

    func testArrivalCadenceTightensBeforeWakeAdmissionAndReply() throws {
        try checkShorterCadence(.arrivedRoute)
    }

    private func checkShorterCadence(_ owner: SessionLifetime.PausedRefresh.Owner) throws {
        for stage in 0...2 {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let now = Date()
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: now.addingTimeInterval(-11),
                                                    next: now, seconds: 10, owner: owner))
            if stage >= 1 { XCTAssertTrue(gate.startRefresh(id)) }
            if stage >= 2 { XCTAssertTrue(gate.admitWrite(id)) }
            gate.limitHeartbeat(to: 3)
            gate.limitHeartbeat(to: 15)
            XCTAssertEqual(try XCTUnwrap(gate.pausedRefresh(id)).lifetime, 10)
            if stage == 0 { XCTAssertFalse(gate.startRefresh(id)) }
            if stage == 1 { XCTAssertFalse(gate.admitWrite(id)) }
            if stage == 2 { XCTAssertFalse(gate.finishRefresh(id, acceptedAt: Date())) }
            XCTAssertFalse(gate.acceptsWrite(token))
        }
    }

    func testTimedStopRefreshRequiresAReceiptAndDoesNotConsumeAStall() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let now = Date()
        let initial = now.addingTimeInterval(-10)
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: initial, next: now,
                                                seconds: 10, owner: .timedStop))
        let later = now.addingTimeInterval(10)
        XCTAssertFalse(try XCTUnwrap(gate.pausedRefresh(id)).fresh(at: later))
        XCTAssertTrue(gate.startRefresh(id, now: now))
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertTrue(gate.admitWrite(id))
        XCTAssertTrue(gate.finishRefresh(id, acceptedAt: now.addingTimeInterval(0.05)))
        let receipt = try XCTUnwrap(gate.pausedRefresh(id))
        XCTAssertTrue(receipt.fresh(at: later))
        XCTAssertEqual(receipt.next, later)
        XCTAssertFalse(gate.startRefresh(id, now: later.addingTimeInterval(-0.01)))

        var stop = RouteStopProgress()
        let museum = RouteStop(name: "Museum", metres: 42, waitSeconds: 45)
        stop.arrive(museum)
        var tick: RouteStopProgress.WaitInterval? = (museum.id, 0, 1, true)
        stop.settleInterval(&tick, now: 20, canCount: true, foreground: true)
        XCTAssertEqual(stop.currentID, museum.id)
        XCTAssertEqual(stop.remainingSeconds, 45)
        XCTAssertTrue(gate.startRefresh(id, now: later))
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: nil))
        XCTAssertTrue(try XCTUnwrap(gate.pausedRefresh(id)).failed)
        XCTAssertFalse(gate.acceptsWrite(token))
    }

    @MainActor
    func testTimedStopPauseAndSkipKeepTheSameWriterAcrossADelayedWake() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let due = Date()
        let previous = due.addingTimeInterval(-10)
        let wake = previous.addingTimeInterval(17.18)
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: previous, next: due,
                                                seconds: 10, owner: .timedStop))
        let monitor = SessionMonitorSchedule()
        monitor.pausedRefreshID = id

        monitor.stopWaitChanged(paused: true, in: gate)
        XCTAssertFalse(try XCTUnwrap(gate.pausedRefresh(id)).fresh(at: wake))
        XCTAssertTrue(gate.startRefresh(id, now: due))
        XCTAssertTrue(gate.admitWrite(id))
        // Skip wait while a confirmation is in flight. Only Resume may move.
        monitor.stopWaitChanged(paused: true, in: gate)
        XCTAssertTrue(gate.finishRefresh(id, acceptedAt: due))
        let writer = try XCTUnwrap(gate.pausedRefresh(id))
        XCTAssertTrue(writer.fresh(at: wake))
        XCTAssertFalse(writer.fresh(at: due.addingTimeInterval(17)))
        XCTAssertFalse(writer.closing)
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertTrue(gate.startRefresh(id, now: writer.next))

        monitor.stopWaitChanged(paused: false, in: gate)
        XCTAssertTrue(try XCTUnwrap(gate.pausedRefresh(id)).closing)
        XCTAssertFalse(gate.admitWrite(id))
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: nil, invalidated: true))
        XCTAssertFalse(try XCTUnwrap(gate.pausedRefresh(id)).failed)
        monitor.releasePausedRefresh(id, in: gate)
        XCTAssertNil(monitor.pausedRefreshID)
        XCTAssertTrue(gate.admitWrite(token))
    }

    @MainActor
    func testStopWaitChangeCannotCloseTheArrivalWriter() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let monitor = SessionMonitorSchedule()
        let now = Date()
        let stop = try XCTUnwrap(gate.pauseWrites(token, confirmed: now, next: now,
                                                  seconds: 10, owner: .timedStop))
        monitor.pausedRefreshID = stop
        monitor.stopWaitChanged(paused: false, in: gate)
        XCTAssertFalse(gate.startRefresh(stop))
        monitor.releasePausedRefresh(stop, in: gate)
        XCTAssertTrue(gate.admitWrite(token))
        let arrival = try XCTUnwrap(gate.pauseWrites(token, confirmed: now, next: now,
                                                     seconds: 10, owner: .arrivedRoute))
        monitor.pausedRefreshID = arrival
        monitor.stopWaitChanged(paused: false, in: gate)
        monitor.releasePausedRefresh(stop, in: gate)
        XCTAssertEqual(monitor.pausedRefreshID, arrival)
        XCTAssertFalse(gate.startRefresh(stop))
        XCTAssertTrue(gate.startRefresh(arrival))
        XCTAssertTrue(gate.admitWrite(arrival))
        XCTAssertTrue(gate.finishRefresh(arrival, acceptedAt: Date()))
    }

    @MainActor
    func testTimedStopJoinsTheWriteBeforeMovementAndCannotReviveAfterStop() throws {
        for stop in [false, true] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(),
                                                    seconds: 10, owner: .timedStop))
            let monitor = SessionMonitorSchedule()
            monitor.pausedRefreshID = id
            XCTAssertTrue(gate.startRefresh(id))
            XCTAssertTrue(gate.admitWrite(id))
            gate.closeRefresh(id)
            monitor.releasePausedRefresh(id, in: gate)
            XCTAssertEqual(monitor.pausedRefreshID, id)
            XCTAssertFalse(gate.admitWrite(token))
            let clear = stop ? gate.requestStop() : nil
            XCTAssertEqual(gate.finishRefresh(id, acceptedAt: Date()), !stop)
            monitor.releasePausedRefresh(id, in: gate)
            XCTAssertNil(monitor.pausedRefreshID)
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertEqual(gate.admitWrite(token), !stop)
            if let clear { XCTAssertTrue(gate.acceptsClear(clear)) }
        }
    }

    @MainActor
    func testIdleJoystickReturnsWriterToSteeringOnlyAfterPendingReply() async throws {
        for admitted in [false, true] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let schedule = SessionMonitorSchedule()
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(),
                                                    seconds: 10, owner: .idleJoystick))
            schedule.pausedRefreshID = id
            XCTAssertTrue(gate.startRefresh(id))
            if admitted { XCTAssertTrue(gate.admitWrite(id)) }
            gate.closeRefresh(id)
            schedule.releasePausedRefresh(id, in: gate)
            XCTAssertEqual(schedule.pausedRefreshID, id)
            XCTAssertFalse(gate.acceptsWrite(token))
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertEqual(gate.finishRefresh(id, acceptedAt: admitted ? Date() : nil,
                                              invalidated: !admitted), admitted)
            XCTAssertFalse(try XCTUnwrap(gate.pausedRefresh(id)).failed)
            schedule.releasePausedRefresh(id, in: gate)
            XCTAssertNil(schedule.pausedRefreshID)
            XCTAssertFalse(gate.acceptsWrite(id))
            XCTAssertTrue(gate.admitWrite(token))
        }
    }

    func testStopOrReplacementRevokesIdleJoystickWithoutRearming() throws {
        try checkIdleRevocation(.idleJoystick)
    }

    func testArrivalCannotRenewAfterStopOrSessionReplacement() throws {
        try checkIdleRevocation(.arrivedRoute)
    }

    private func checkIdleRevocation(_ owner: SessionLifetime.PausedRefresh.Owner) throws {
        for stop in [false, true] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(),
                                                    seconds: 10, owner: owner))
            XCTAssertTrue(gate.startRefresh(id))
            XCTAssertTrue(gate.admitWrite(id))
            let next = stop ? gate.requestStop() : gate.beginWrites()
            XCTAssertFalse(gate.finishRefresh(id, acceptedAt: Date()))
            XCTAssertNil(gate.pausedRefresh(id))
            XCTAssertFalse(gate.acceptsWrite(token))
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertTrue(stop ? gate.acceptsClear(next) : gate.acceptsWrite(next))
        }
    }

    @MainActor
    func testArrivalReleasesTheWriterForJumpOnlyAfterItsLastReceipt() throws {
        for admitted in [false, true] {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let now = Date()
            let previous = now.addingTimeInterval(-10)
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: previous,
                                                    next: now, seconds: 10, owner: .arrivedRoute))
            let schedule = SessionMonitorSchedule()
            schedule.pausedRefreshID = id
            XCTAssertFalse(gate.startRefresh(id, now: now.addingTimeInterval(-0.01)))
            XCTAssertTrue(gate.startRefresh(id, now: now))
            if admitted { XCTAssertTrue(gate.admitWrite(id)) }
            gate.closeRefresh(id)
            schedule.releasePausedRefresh(id, in: gate)
            XCTAssertEqual(schedule.pausedRefreshID, id)
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertFalse(gate.admitWrite(token))
            let receipt = now.addingTimeInterval(0.1)
            XCTAssertEqual(gate.finishRefresh(id, acceptedAt: admitted ? receipt : nil, invalidated: !admitted), admitted)
            let closing = try XCTUnwrap(gate.pausedRefresh(id))
            XCTAssertFalse(closing.failed)
            XCTAssertEqual(closing.confirmed, admitted ? receipt : previous)
            XCTAssertEqual(closing.fresh(at: now.addingTimeInterval(9)), admitted)
            schedule.releasePausedRefresh(id, in: gate)
            XCTAssertNil(schedule.pausedRefreshID)
            XCTAssertFalse(gate.startRefresh(id))
            XCTAssertTrue(gate.admitWrite(token))
        }
    }

    func testHeartbeatShorterCadenceBeforeAcceptanceRejectsLateReply() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let start = Date()
        let previous = start.addingTimeInterval(-10)
        let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: 10, now: start))
        XCTAssertTrue(gate.admitWrite(id))
        gate.limitHeartbeat(to: 3)
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(0.06)))
        XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: 10,
                                           now: start.addingTimeInterval(0.1)))
        XCTAssertFalse(gate.acceptsWrite(token))
    }

    func testHeartbeatShorterCadenceAfterAcceptanceNeverRejudgesPreviousEvidence() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let start = Date()
        let previous = start.addingTimeInterval(-10)
        let id = try XCTUnwrap(gate.beginHeartbeat(token, previous: previous, seconds: 10, now: start))
        XCTAssertTrue(gate.admitWrite(id))
        let accepted = start.addingTimeInterval(0.06)
        XCTAssertTrue(gate.finishRefresh(id, acceptedAt: accepted))
        gate.limitHeartbeat(to: 3)
        XCTAssertEqual(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: 10,
                                             now: start.addingTimeInterval(0.1)), accepted)
        XCTAssertEqual(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: 10,
                                             now: accepted.addingTimeInterval(9.999)), accepted)
        XCTAssertNil(gate.heartbeatOrRevoke(token, id: id, previous: previous, lifetime: 10,
                                           now: accepted.addingTimeInterval(10)))
        XCTAssertFalse(gate.acceptsWrite(token))
    }

    func testMainThreadDelayDoesNotRenewConnectionEvidence() {
        let now = Date()
        let confirmation = SessionLifetime.confirmationDate(at: 100, now: now, uptime: 118)
        XCTAssertEqual(confirmation, now.addingTimeInterval(-18))
        XCTAssertFalse(SessionTiming.isFresh(confirmation, now: now, lifetime: SessionTiming.evidenceLifetime(checkSeconds: 10)))
    }

    func testPausedRefreshOwnsOneWriterAndRenewsOnlyWithRealAcknowledgements() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        XCTAssertTrue(gate.admitWrite(token))
        let now = Date()
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: now, next: now, seconds: 10))
        XCTAssertNil(gate.pauseWrites(token, confirmed: now, next: now, seconds: 10))
        XCTAssertFalse(gate.admitWrite(token))
        XCTAssertFalse(gate.admitWrite(id))
        XCTAssertTrue(gate.startRefresh(id))
        XCTAssertFalse(gate.startRefresh(id))
        XCTAssertTrue(gate.acceptsWrite(id))
        XCTAssertTrue(gate.admitWrite(id))
        XCTAssertFalse(gate.admitWrite(id))
        let accepted = Date()
        XCTAssertTrue(gate.finishRefresh(id, acceptedAt: accepted))
        let state = try XCTUnwrap(gate.pausedRefresh(id))
        XCTAssertEqual(state.confirmed, accepted)
        XCTAssertEqual(state.attempts, 1)
        XCTAssertGreaterThanOrEqual(state.next.timeIntervalSince(now), 10)
        XCTAssertFalse(gate.startRefresh(id, now: state.next.addingTimeInterval(-0.01)))
        XCTAssertTrue(gate.startRefresh(id, now: state.next))
        XCTAssertEqual(gate.pausedRefresh(id)?.attempts, 2)
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: state.next), "No native admission")
        XCTAssertEqual(gate.pausedRefresh(id)?.confirmed, accepted)
        XCTAssertEqual(gate.pausedRefresh(id)?.failed, true)
    }

    func testPauseEndsBeforeQueuedRefreshAndCannotReviveOnResumeOrSeek() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(), seconds: 10))
        XCTAssertTrue(gate.startRefresh(id))
        gate.closeRefresh(id)
        XCTAssertFalse(gate.admitWrite(id))
        gate.releaseRefresh(id)
        XCTAssertFalse(gate.admitWrite(token), "Join outstanding work first")
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: nil, invalidated: true))
        XCTAssertEqual(gate.pausedRefresh(id)?.failed, false)
        gate.releaseRefresh(id)
        XCTAssertTrue(gate.admitWrite(token))
        XCTAssertFalse(gate.admitWrite(id))
    }

    @MainActor
    func testPausedMonitorCannotTakeAnOutstandingWriteOrResumeAfterStop() async throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let schedule = SessionMonitorSchedule()
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(), seconds: 10))
        schedule.pausedRefreshID = id
        XCTAssertTrue(gate.startRefresh(id))
        XCTAssertTrue(gate.admitWrite(id))
        gate.closeRefresh(id)
        schedule.releasePausedRefresh(id, in: gate)
        XCTAssertEqual(schedule.pausedRefreshID, id)
        XCTAssertFalse(gate.acceptsWrite(token))

        let sleeping = expectation(description: "Monitor waits during a paused write")
        let monitor = Task { @MainActor in
            sleeping.fulfill()
            try await schedule.wait(for: 10)
        }
        await fulfillment(of: [sleeping], timeout: 2)
        let clear = gate.requestStop()
        schedule.pausedRefreshID = nil
        monitor.cancel()
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: Date()))
        schedule.releasePausedRefresh(id, in: gate)
        do {
            try await monitor.value
            XCTFail("A cancelled monitor cannot dispatch a refresh")
        } catch is CancellationError {}
        XCTAssertFalse(gate.acceptsWrite(token))
        XCTAssertTrue(gate.acceptsClear(clear))

        let replacement = gate.beginWrites()
        let next = try XCTUnwrap(gate.pauseWrites(replacement, confirmed: Date(), next: Date(), seconds: 10))
        schedule.pausedRefreshID = next
        schedule.releasePausedRefresh(id, in: gate)
        XCTAssertEqual(schedule.pausedRefreshID, next)
        XCTAssertFalse(gate.acceptsWrite(replacement))
    }

    func testPausedRefreshRejectsExpiredEvidenceAndLateOrFailedReplies() throws {
        let gate = SessionLifetime(defaults: defaults)
        let token = gate.beginWrites()
        let now = Date()
        XCTAssertNil(gate.pauseWrites(token, confirmed: now.addingTimeInterval(-17), next: now, seconds: 10))
        let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: now, next: now, seconds: 10))
        XCTAssertFalse(gate.startRefresh(id, now: now.addingTimeInterval(17)))
        XCTAssertTrue(gate.startRefresh(id))
        XCTAssertTrue(gate.admitWrite(id))
        let start = try XCTUnwrap(gate.pausedRefresh(id)?.started)
        XCTAssertFalse(gate.finishRefresh(id, acceptedAt: start.addingTimeInterval(SessionTiming.operationDeadline)))
        XCTAssertEqual(gate.pausedRefresh(id)?.failed, true)
        XCTAssertFalse(gate.startRefresh(id))
        gate.releaseRefresh(id)
        let replacement = try XCTUnwrap(gate.pauseWrites(token, confirmed: now, next: now, seconds: 10))
        XCTAssertTrue(gate.startRefresh(replacement))
        XCTAssertTrue(gate.admitWrite(replacement))
        gate.closeRefresh(replacement)
        XCTAssertFalse(gate.finishRefresh(replacement, acceptedAt: nil))
        XCTAssertEqual(gate.pausedRefresh(replacement)?.failed, true, "An admitted failure cannot become cancellation")
    }

    func testPausedWriterCannotOutliveStopReplacementTerminationOrAutoStop() throws {
        for end in 0..<5 {
            let gate = SessionLifetime(defaults: defaults)
            let token = gate.beginWrites()
            let id = try XCTUnwrap(gate.pauseWrites(token, confirmed: Date(), next: Date(), seconds: 10))
            XCTAssertTrue(gate.startRefresh(id))
            switch end {
            case 0: gate.requestStop()
            case 1: _ = gate.beginWrites()
            case 2: _ = gate.beginTermination()
            case 3: gate.updateAutoStop(.distantPast, for: token)
            default: gate.revokeWrites(token)
            }
            XCTAssertFalse(gate.acceptsWrite(id))
            XCTAssertFalse(gate.admitWrite(id))
            XCTAssertFalse(gate.finishRefresh(id, acceptedAt: Date()))
        }
    }

    func testSessionSafetyDefaultsAndLegacyIntervals() {
        XCTAssertEqual(SessionSafety.autoStopOptions, [0, 60, 120, 180, 240, 300])
        XCTAssertEqual(SessionSafety.checkInOptions, [30, 60, 120, 180, 240, 300])
        XCTAssertEqual(SessionSafety.checkInMinutes(0), 60)
        XCTAssertEqual(SessionSafety.checkInMinutes(15), 30)
        XCTAssertEqual(SessionSafety.checkInMinutes(-1), 60)
        XCTAssertEqual(SessionSafety.limitMinutes(31), 0)
        let s = SessionSafety(start: Date(), reminderMinutes: 0, autoStopMinutes: 0)
        XCTAssertNil(s.deadline)
        XCTAssertEqual(s.next, s.start.addingTimeInterval(3600))
    }

    func testLegacyTimeLimitNeverArmsANewSessionOrChangesLoadedDeadline() throws {
        defaults.set(300, forKey: "locus.autoStopMinutes")
        let existing = SessionSafety(start: Date(), reminderMinutes: 30, autoStopMinutes: 60)
        existing.persist(in: defaults)
        XCTAssertEqual(SessionSafety.nextLimit(in: defaults), 0)
        XCTAssertNil(defaults.object(forKey: "locus.autoStopMinutes"))
        XCTAssertEqual(SessionSafety.restore(from: defaults), existing)
    }

    func testNextLimitRemainsSeparateFromRunningScheduleAndWorkspace() throws {
        let otherID = UUID().uuidString
        let other = try XCTUnwrap(UserDefaults(suiteName: otherID))
        defer { other.removePersistentDomain(forName: otherID) }
        SessionSafety.setNextLimit(120, in: defaults)
        XCTAssertNil(SessionSafety.restore(from: defaults))
        XCTAssertEqual(SessionSafety.nextLimit(in: other), 0)
        let start = Date(timeIntervalSince1970: 29220) // 08:07 UTC
        let schedule = SessionSafety(start: start, reminderMinutes: 60,
                                     autoStopMinutes: SessionSafety.nextLimit(in: defaults))
        schedule.persist(in: defaults)
        SessionSafety.setNextLimit(0, in: defaults)
        let openAgain = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(SessionSafety.nextLimit(in: openAgain), 0)
        XCTAssertEqual(SessionSafety.restore(from: openAgain)?.deadline, start.addingTimeInterval(7200))
        SessionSafety.setNextLimit(61, in: defaults)
        XCTAssertEqual(SessionSafety.nextLimit(in: defaults), 0)
        SessionSafety.setNextLimit(60, in: defaults)
        AppResetRules.clearPreferences(in: defaults, scope: .settings)
        XCTAssertEqual(SessionSafety.nextLimit(in: defaults), 0)
    }

    func testRelaunchDuringAcceptedDeadlineClearCanRetryBeforeEvidenceCleanup() {
        let original = SessionLifetime(defaults: defaults)
        XCTAssertTrue(original.admitWrite(original.beginWrites()))
        let token = original.requestStop()
        XCTAssertTrue(original.acceptsClear(token))
        let reopened = SessionLifetime(defaults: defaults)
        XCTAssertTrue(reopened.stopPending)
        XCTAssertTrue(reopened.previousLocationMayRemain)
        XCTAssertFalse(reopened.acceptsClear(token))
        let retry = reopened.requestStop()
        XCTAssertTrue(reopened.locationCleared(for: retry))
        XCTAssertFalse(SessionLifetime(defaults: defaults).previousLocationMayRemain)
    }

    func testMissedCheckInsCoalesceWithoutPostponingAutoStop() throws {
        let start = Date(timeIntervalSince1970: 1000)
        var s = SessionSafety(start: start, reminderMinutes: 30, autoStopMinutes: 180)
        XCTAssertEqual(s.pendingCheckIns(at: start).count, 5)
        XCTAssertFalse(s.shouldStop(at: start.addingTimeInterval(3700), reminderMinutes: 30, autoStopMinutes: 180))
        XCTAssertTrue(s.due)
        XCTAssertEqual(s.next, start.addingTimeInterval(5400))
        s.persist(in: defaults)
        var restored = try XCTUnwrap(SessionSafety.restore(from: defaults))
        XCTAssertEqual(restored, s)
        restored.acknowledge()
        XCTAssertFalse(restored.due)
        XCTAssertEqual(restored.deadline, start.addingTimeInterval(10800))
        XCTAssertFalse(restored.shouldStop(at: restored.next, reminderMinutes: 30, autoStopMinutes: 180))
        XCTAssertTrue(restored.due)
        XCTAssertTrue(restored.shouldStop(at: start.addingTimeInterval(10800), reminderMinutes: 60, autoStopMinutes: 0))
    }

    func testShorteningLimitUsesOriginalStartAndOnlyCheckInChangesResetItsCadence() {
        let start = Date()
        var s = SessionSafety(start: start, reminderMinutes: 60, autoStopMinutes: 0)
        XCTAssertFalse(s.shouldStop(at: start.addingTimeInterval(600), reminderMinutes: 60, autoStopMinutes: 300))
        XCTAssertEqual(s.next, start.addingTimeInterval(3600))
        XCTAssertFalse(s.shouldStop(at: start.addingTimeInterval(1200), reminderMinutes: 120, autoStopMinutes: 300))
        XCTAssertEqual(s.next, start.addingTimeInterval(8400))
        XCTAssertTrue(s.shouldStop(at: start.addingTimeInterval(4000), reminderMinutes: 120, autoStopMinutes: 60))
    }

    func testAutoStopRevokesEveryWriteIncludingAfterFirstAdmission() {
        let lifetime = SessionLifetime(defaults: defaults)
        let token = lifetime.beginWrites(autoStop: .distantFuture)
        XCTAssertTrue(lifetime.admitWrite(token))
        lifetime.updateAutoStop(.distantPast, for: token)
        XCTAssertFalse(lifetime.acceptsWrite(token))
        XCTAssertFalse(lifetime.admitWrite(token))
        let token2 = lifetime.beginWrites(autoStop: .distantPast)
        lifetime.updateAutoStop(nil, for: token)
        XCTAssertFalse(lifetime.admitWrite(token2))
        let clear = lifetime.requestStop()
        XCTAssertTrue(lifetime.acceptsClear(clear))
    }

    func testReadsLegacyUnfinishedMarkerWithoutTreatingItAsAnActiveProcess() {
        defaults.set(true, forKey: "locus.unfinishedSession")
        let lifetime = SessionLifetime(defaults: defaults)
        XCTAssertTrue(lifetime.previousLocationMayRemain)
        XCTAssertTrue(lifetime.acceptsCommands)
    }

    func testTerminationClosesCommandGateOnceWithoutClaimingClearSucceeded() {
        let lifetime = SessionLifetime(defaults: defaults)
        lifetime.locationMayRemain()
        XCTAssertTrue(lifetime.beginTermination())
        XCTAssertFalse(lifetime.beginTermination())
        XCTAssertFalse(lifetime.acceptsCommands)
        XCTAssertTrue(lifetime.previousLocationMayRemain)
    }

    func testOnlyExplicitStopRevokesWritesAndClearRemovesEvidence() {
        let lifetime = SessionLifetime(defaults: defaults)
        let original = lifetime.beginWrites()
        lifetime.locationMayRemain()
        lifetime.requestStop()
        XCTAssertFalse(lifetime.acceptsWrite(original))
        XCTAssertTrue(SessionLifetime(defaults: defaults).stopPending)
        XCTAssertTrue(lifetime.previousLocationMayRemain)
        lifetime.locationCleared()
        XCTAssertFalse(lifetime.previousLocationMayRemain)
        XCTAssertFalse(lifetime.stopPending)
        XCTAssertFalse(lifetime.acceptsWrite(original))
        let replacement = lifetime.beginWrites()
        XCTAssertTrue(lifetime.acceptsWrite(replacement))
        XCTAssertFalse(lifetime.acceptsWrite(original))
    }

    func testExpiredFirstWriteCannotEnterSerializedWriter() {
        let lifetime = SessionLifetime(defaults: defaults)
        let expired = lifetime.beginWrites(deadline: ProcessInfo.processInfo.systemUptime - 1)
        XCTAssertFalse(lifetime.acceptsWrite(expired))
        XCTAssertFalse(lifetime.admitWrite(expired))

        let current = lifetime.beginWrites(deadline: ProcessInfo.processInfo.systemUptime + 60)
        lifetime.revokeWrites(expired)
        XCTAssertFalse(lifetime.admitWrite(expired))
        XCTAssertTrue(lifetime.admitWrite(current))
        XCTAssertTrue(lifetime.acceptsWrite(current))
        lifetime.revokeWrites(current)
        XCTAssertFalse(lifetime.admitWrite(current))
    }

    func testStopRevokesOutstandingWriteAndOnlyNewestClearCanEnterQueue() {
        let lifetime = SessionLifetime(defaults: defaults)
        let write = lifetime.beginWrites()
        XCTAssertTrue(lifetime.admitWrite(write))
        XCTAssertTrue(lifetime.locationMayRemain())

        let firstStop = lifetime.requestStop()
        XCTAssertFalse(lifetime.acceptsWrite(write))
        XCTAssertFalse(lifetime.admitWrite(write))
        XCTAssertTrue(lifetime.acceptsClear(firstStop))

        let retry = lifetime.requestStop()
        XCTAssertFalse(lifetime.acceptsClear(firstStop))
        XCTAssertTrue(lifetime.acceptsClear(retry))

        let fresh = lifetime.beginWrites()
        XCTAssertFalse(lifetime.acceptsClear(retry))
        XCTAssertFalse(lifetime.admitWrite(write))
        XCTAssertTrue(lifetime.admitWrite(fresh))
        XCTAssertTrue(lifetime.previousLocationMayRemain)
    }

    func testRelaunchedStoppedSessionRetainsEvidenceWithoutAuthorizingOldTokens() {
        let original = SessionLifetime(defaults: defaults)
        let write = original.beginWrites()
        XCTAssertTrue(original.locationMayRemain())
        let clear = original.requestStop()

        let relaunched = SessionLifetime(defaults: defaults)
        XCTAssertTrue(relaunched.stopPending)
        XCTAssertTrue(relaunched.previousLocationMayRemain)
        XCTAssertFalse(relaunched.admitWrite(write))
        XCTAssertFalse(relaunched.acceptsClear(clear))

        let retry = relaunched.requestStop()
        XCTAssertTrue(relaunched.acceptsClear(retry))
        relaunched.locationCleared()
        let afterClear = SessionLifetime(defaults: defaults)
        XCTAssertFalse(afterClear.stopPending)
        XCTAssertFalse(afterClear.previousLocationMayRemain)
    }

    func testTerminationPreservesLastAcceptedPointWithoutAuthorizingClear() {
        let lifetime = SessionLifetime(defaults: defaults)
        let token = lifetime.beginWrites()
        let accepted = LastAcceptedLocation(point: RoutePoint(latitude: 34, longitude: -118), acceptedAt: Date())
        accepted.save(in: defaults)
        lifetime.locationMayRemain()
        XCTAssertTrue(lifetime.beginTermination())
        XCTAssertFalse(lifetime.acceptsWrite(token))
        XCTAssertTrue(lifetime.previousLocationMayRemain)
        XCTAssertFalse(lifetime.stopPending)
        XCTAssertEqual(LastAcceptedLocation.load(from: defaults)?.point, accepted.point)
    }

    func testAbruptExitWithNoCallbackRetainsUnknownLocationOnNextLaunch() {
        let oldProcess = SessionLifetime(defaults: defaults)
        oldProcess.locationMayRemain()
        let newProcess = SessionLifetime(defaults: defaults)
        XCTAssertTrue(newProcess.previousLocationMayRemain)
        XCTAssertTrue(newProcess.acceptsCommands)
    }

    func testCleanExitDoesNotInventUnfinishedSession() {
        let lifetime = SessionLifetime(defaults: defaults)
        _ = lifetime.beginTermination()
        XCTAssertFalse(lifetime.previousLocationMayRemain)
        XCTAssertFalse(SessionLifetime(defaults: defaults).previousLocationMayRemain)
    }

    func testReadingEvidenceDoesNotCloseCommandGate() {
        let lifetime = SessionLifetime(defaults: defaults)
        lifetime.locationMayRemain()
        // Reading launch evidence is not a termination signal.
        for _ in 0..<10 { XCTAssertTrue(lifetime.previousLocationMayRemain) }
        XCTAssertTrue(lifetime.acceptsCommands)
        lifetime.locationCleared()
        XCTAssertFalse(SessionLifetime(defaults: defaults).previousLocationMayRemain)
    }

    func testNativeWriteMarkerSurvivesUnflushedDefaultsAndIsRemovedOnlyByClear() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let marker = folder.appendingPathComponent("location-may-remain")
        let lifetime = SessionLifetime(defaults: defaults, markerURL: marker)
        XCTAssertTrue(lifetime.locationMayRemain())
        defaults.removeObject(forKey: "locus.unfinishedSession") // simulate lost asynchronous preference write
        let restarted = SessionLifetime(defaults: defaults, markerURL: marker)
        XCTAssertTrue(restarted.previousLocationMayRemain)
        restarted.locationCleared()
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testNativeWriteMustNotProceedWhenRecoveryStateCannotBeSaved() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        let lifetime = SessionLifetime(defaults: defaults, markerURL: path.appendingPathComponent("impossible"))
        XCTAssertFalse(lifetime.locationMayRemain())
        XCTAssertTrue(lifetime.previousLocationMayRemain)
    }

    func testDefaultsObserversCanReadTheCommandGateDuringEvidenceWrites() {
        let defaults = ObservedSessionDefaults(suiteName: suite)!
        let lifetime = SessionLifetime(defaults: defaults)
        let gateRead = DispatchSemaphore(value: 0)
        var mutations: [String] = []
        defaults.beforeMutation = { key, _ in
            mutations.append(key)
            DispatchQueue.global().async {
                _ = lifetime.stopPending
                gateRead.signal()
            }
            XCTAssertEqual(gateRead.wait(timeout: .now() + 2), .success)
        }

        XCTAssertTrue(lifetime.locationMayRemain())
        lifetime.requestStop()
        _ = lifetime.beginWrites()
        lifetime.locationCleared()

        XCTAssertEqual(mutations, [
            "locus.unfinishedSession", "elsepin.explicitStopPending",
            "elsepin.explicitStopPending", "locus.unfinishedSession"
        ])
    }

    func testDelayedDefaultsWriteCannotRestoreEvidenceAfterClear() {
        let defaults = ObservedSessionDefaults(suiteName: suite)!
        let lifetime = SessionLifetime(defaults: defaults)
        let publishing = DispatchSemaphore(value: 0)
        let finish = DispatchSemaphore(value: 0)
        defaults.beforeMutation = { key, value in
            guard key == "locus.unfinishedSession", value == true else { return }
            publishing.signal()
            XCTAssertEqual(finish.wait(timeout: .now() + 2), .success)
        }

        let written = expectation(description: "route worker rewrites any stale preference")
        DispatchQueue.global().async {
            XCTAssertTrue(lifetime.locationMayRemain())
            written.fulfill()
        }
        XCTAssertEqual(publishing.wait(timeout: .now() + 2), .success)
        lifetime.locationCleared()
        finish.signal()
        wait(for: [written], timeout: 2)

        XCTAssertFalse(lifetime.previousLocationMayRemain)
        XCTAssertFalse(SessionLifetime(defaults: defaults).previousLocationMayRemain)
    }

    func testCommandQueuedBeforeShutdownCannotStartAfterGateCloses() {
        let lifetime = SessionLifetime(defaults: defaults)
        let queue = DispatchQueue(label: "session-lifetime-test")
        let finished = expectation(description: "queued command drained")
        queue.suspend()
        queue.async {
            XCTAssertFalse(lifetime.acceptsCommands, "A queued write must check the gate at execution time")
            finished.fulfill()
        }
        XCTAssertTrue(lifetime.beginTermination())
        queue.resume()
        wait(for: [finished], timeout: 2)
    }

    // MARK: - STOP-01 / RECOVER-01 closure regressions

    private func makeMarkerURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SessionLifetimeTests-\(UUID().uuidString)/location-may-remain")
    }

    func testNormalStopClearRemovesDurableEvidence() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites(deadline: ProcessInfo.processInfo.systemUptime + 60)
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear))
        XCTAssertTrue(gate.locationCleared(for: clear))
        XCTAssertFalse(gate.acceptsClear(clear))
        XCTAssertFalse(gate.locationCleared(for: clear), "Completion must be single-use")
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(gate.stopPending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testOpeningTimeoutAfterAdmissionKeepsDurableEvidenceAndStopAvailable() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites(deadline: ProcessInfo.processInfo.systemUptime + 60)
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path),
                      "Admission must persist the marker before the native set")
        XCTAssertTrue(gate.previousLocationMayRemain)

        // The opening deadline revokes later writes while the admitted set
        // completes late. Its evidence and Stop's clear stay available.
        gate.revokeWrites(write)
        XCTAssertFalse(gate.acceptsWrite(write))
        XCTAssertTrue(gate.previousLocationMayRemain)
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear))
        XCTAssertTrue(gate.stopPending)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))

        XCTAssertTrue(gate.locationCleared(for: clear))
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(gate.stopPending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testOpeningTimeoutWhileAdmissionPublishesEvidence() {
        let observed = ObservedSessionDefaults(suiteName: suite)!
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: observed, markerURL: marker)
        let write = gate.beginWrites()
        let publishing = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        observed.beforeMutation = { key, value in
            guard key == "locus.unfinishedSession", value == true else { return }
            publishing.signal()
            XCTAssertEqual(resume.wait(timeout: .now() + 3), .success)
        }
        let finished = expectation(description: "first write returns after opening timeout")
        DispatchQueue.global().async {
            XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
            finished.fulfill()
        }
        XCTAssertEqual(publishing.wait(timeout: .now() + 3), .success)
        gate.revokeWrites(write)
        XCTAssertTrue(gate.previousLocationMayRemain)
        XCTAssertTrue(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
        XCTAssertFalse(gate.acceptsWrite(write))
        resume.signal()
        wait(for: [finished], timeout: 3)
        let clear = gate.requestStop()
        XCTAssertTrue(gate.locationCleared(for: clear))
    }

    func testOpeningTimeoutBeforeAdmissionLeavesNoEvidenceOrClearAction() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites(deadline: ProcessInfo.processInfo.systemUptime + 60)
        gate.revokeWrites(write)
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .rejected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(gate.stopPending)

        let expired = gate.beginWrites(deadline: ProcessInfo.processInfo.systemUptime - 1)
        XCTAssertEqual(gate.admitWriteForNativeSet(expired), .rejected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(gate.previousLocationMayRemain)
    }

    func testEvidenceStorageFailureRefusesAdmissionAndClearsOnPreWriteFailure() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let marker = file.appendingPathComponent("location-may-remain")
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .evidenceStorage)
        XCTAssertFalse(gate.admitWrite(write))
        XCTAssertTrue(gate.previousLocationMayRemain, "Uncertainty stays until the failure path clears it")
        XCTAssertTrue(gate.locationCleared())
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testQueuedClearRetainsEvidenceUntilCompletion() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear))
        let pending = SessionLifetime(defaults: defaults, markerURL: marker)
        XCTAssertTrue(pending.stopPending)
        XCTAssertTrue(pending.previousLocationMayRemain)
        XCTAssertTrue(gate.locationCleared(for: clear))
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testQueuedClearStaysAuthorizedUntilRetryThenOnlyNewestTokenWins() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        let first = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(first))

        let retry = gate.requestStop()
        XCTAssertFalse(gate.acceptsClear(first), "A stale completion is rejected after Retry")
        XCTAssertFalse(gate.locationCleared(for: first))
        XCTAssertTrue(gate.acceptsClear(retry))
        XCTAssertTrue(gate.stopPending)
        XCTAssertTrue(gate.previousLocationMayRemain)

        XCTAssertTrue(gate.locationCleared(for: retry))
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(gate.stopPending)
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testRepeatedStopLeavesOnlyNewestClearAuthorized() {
        let gate = SessionLifetime(defaults: defaults)
        let write = gate.beginWrites()
        XCTAssertTrue(gate.admitWrite(write))
        let first = gate.requestStop()
        let second = gate.requestStop()
        XCTAssertFalse(gate.acceptsClear(first))
        XCTAssertTrue(gate.acceptsClear(second))
        XCTAssertTrue(gate.stopPending)
        XCTAssertTrue(gate.previousLocationMayRemain)
    }

    func testStaleClearCompletionCannotClearANewerSession() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let firstWrite = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(firstWrite), .admitted)
        let staleClear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(staleClear))

        let newerWrite = gate.beginWrites()
        XCTAssertFalse(gate.acceptsClear(staleClear))
        XCTAssertEqual(gate.admitWriteForNativeSet(newerWrite), .admitted)
        XCTAssertFalse(gate.locationCleared(for: staleClear))
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertTrue(gate.previousLocationMayRemain,
                      "A stale clear completion cannot remove the newer session's evidence")
        XCTAssertFalse(gate.acceptsWrite(firstWrite))

        let newestClear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(newestClear))
        XCTAssertTrue(gate.locationCleared(for: newestClear))
        XCTAssertFalse(gate.previousLocationMayRemain)
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testFailedMarkerCleanupKeepsPendingClearAndRetryRemovesAllEvidence() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker,
                                   removeMarker: { _ in throw MarkerRemovalError() })
        let write = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear))
        XCTAssertFalse(gate.locationCleared(for: clear), "A marker cleanup failure must not report success")
        XCTAssertTrue(gate.stopPending)
        XCTAssertTrue(gate.previousLocationMayRemain)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))

        let relaunched = SessionLifetime(defaults: defaults, markerURL: marker)
        XCTAssertTrue(relaunched.stopPending)
        XCTAssertTrue(relaunched.previousLocationMayRemain)
        XCTAssertFalse(relaunched.reconcileStopEvidence())
        XCTAssertFalse(relaunched.acceptsClear(clear), "Old clear tokens never survive relaunch")
        let retry = relaunched.requestStop()
        XCTAssertTrue(relaunched.acceptsClear(retry))
        XCTAssertTrue(relaunched.locationCleared(for: retry))
        XCTAssertFalse(relaunched.stopPending)
        XCTAssertFalse(relaunched.previousLocationMayRemain)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testFailedClearRetainsStopIntentAcrossRelaunchUntilRetry() {
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        let gate = SessionLifetime(defaults: defaults, markerURL: marker)
        let write = gate.beginWrites()
        XCTAssertEqual(gate.admitWriteForNativeSet(write), .admitted)
        let clear = gate.requestStop()
        // The native clear fails, so no accepted-clear cleanup runs.
        XCTAssertTrue(gate.acceptsClear(clear))
        XCTAssertTrue(gate.stopPending)
        XCTAssertTrue(gate.previousLocationMayRemain)

        let relaunched = SessionLifetime(defaults: defaults, markerURL: marker)
        XCTAssertTrue(relaunched.stopPending)
        XCTAssertTrue(relaunched.previousLocationMayRemain)
        XCTAssertFalse(relaunched.acceptsClear(clear))
        XCTAssertFalse(relaunched.acceptsWrite(write))
        let retry = relaunched.requestStop()
        XCTAssertTrue(relaunched.acceptsClear(retry))
        XCTAssertTrue(relaunched.locationCleared(for: retry))
        XCTAssertFalse(relaunched.stopPending)
        XCTAssertFalse(relaunched.previousLocationMayRemain)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertFalse(SessionLifetime(defaults: defaults, markerURL: marker).previousLocationMayRemain)
    }

    func testStaleStopFlagWithoutEvidenceIsReconciledOnRelaunch() {
        let first = SessionLifetime(defaults: defaults)
        first.requestStop()
        XCTAssertTrue(first.stopPending)
        XCTAssertFalse(first.previousLocationMayRemain)

        let relaunched = SessionLifetime(defaults: defaults)
        XCTAssertTrue(relaunched.stopPending)
        XCTAssertFalse(relaunched.previousLocationMayRemain)
        XCTAssertTrue(relaunched.reconcileStopEvidence())
        XCTAssertFalse(relaunched.stopPending)
        XCTAssertFalse(SessionLifetime(defaults: defaults).stopPending)
        XCTAssertFalse(relaunched.reconcileStopEvidence())
    }

    func testReconcileKeepsStopPendingWhenAnyEvidenceRemains() {
        defaults.set(true, forKey: "elsepin.explicitStopPending")
        defaults.set(true, forKey: "locus.unfinishedSession")
        let unfinished = SessionLifetime(defaults: defaults)
        XCTAssertFalse(unfinished.reconcileStopEvidence())
        XCTAssertTrue(unfinished.stopPending)
        XCTAssertTrue(unfinished.previousLocationMayRemain)

        let suite = "SessionLifetimeTests.marker.\(UUID().uuidString)"
        let markerDefaults = UserDefaults(suiteName: suite)!
        defer { markerDefaults.removePersistentDomain(forName: suite) }
        let marker = makeMarkerURL()
        defer { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
        try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: marker.path, contents: Data([1])))
        markerDefaults.set(true, forKey: "elsepin.explicitStopPending")
        let markerOnly = SessionLifetime(defaults: markerDefaults, markerURL: marker)
        XCTAssertFalse(markerOnly.reconcileStopEvidence())
        XCTAssertTrue(markerOnly.stopPending)
        XCTAssertTrue(markerOnly.previousLocationMayRemain)
    }

    func testClearAuthorizationEndsOnlyOnRetryNewSessionOrTermination() {
        let gate = SessionLifetime(defaults: defaults)
        let write = gate.beginWrites()
        XCTAssertTrue(gate.admitWrite(write))
        let clear = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(clear), "The wait deadline alone does not revoke the clear")
        let retry = gate.requestStop()
        XCTAssertFalse(gate.acceptsClear(clear))
        XCTAssertTrue(gate.acceptsClear(retry))
        _ = gate.beginWrites()
        XCTAssertFalse(gate.acceptsClear(retry))
        let third = gate.requestStop()
        XCTAssertTrue(gate.acceptsClear(third))
        XCTAssertTrue(gate.beginTermination())
        XCTAssertFalse(gate.acceptsClear(third))
        XCTAssertFalse(gate.locationCleared(for: third))
        XCTAssertTrue(gate.stopPending)
    }

    func testClearSynchronizesRemovedEvidenceBeforeReturning() {
        let observed = ObservedSessionDefaults(suiteName: suite)!
        let lifetime = SessionLifetime(defaults: observed)
        lifetime.locationMayRemain()
        lifetime.requestStop()
        let before = observed.synchronizeCount
        XCTAssertTrue(lifetime.locationCleared())
        XCTAssertEqual(observed.synchronizeCount, before + 1)
    }
}

private struct MarkerRemovalError: Error {}

private final class ObservedSessionDefaults: UserDefaults, @unchecked Sendable {
    var beforeMutation: ((String, Bool?) -> Void)?
    var synchronizeCount = 0

    override func synchronize() -> Bool {
        synchronizeCount += 1
        return super.synchronize()
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        beforeMutation?(defaultName, value)
        super.set(value, forKey: defaultName)
    }

    override func removeObject(forKey defaultName: String) {
        beforeMutation?(defaultName, nil)
        super.removeObject(forKey: defaultName)
    }
}

extension SessionLifetimeTests {
    func testPostClearFixRequiresFreshSourceEvidence() {
        let clear = Date(timeIntervalSince1970: 500)
        func fix(_ offset: Double, age: Double = 0, simulated: Bool? = false,
                 accessory: Bool? = false, accuracy: Double = 12) -> PostClearFix {
            PostClearFix.classify(after: clear, timestamp: clear.addingTimeInterval(offset),
                now: clear.addingTimeInterval(offset + age), accuracy: accuracy,
                simulated: simulated, accessory: accessory)
        }
        XCTAssertEqual(fix(-2), .unknown)
        XCTAssertEqual(fix(0), .unknown)
        XCTAssertEqual(fix(2, age: -1), .unknown)
        XCTAssertEqual(fix(2, age: 16), .unknown)
        XCTAssertEqual(fix(2, accuracy: -1), .unknown)
        XCTAssertEqual(fix(2, accuracy: .nan), .unknown)
        XCTAssertEqual(fix(2, simulated: nil), .unknown)
        XCTAssertEqual(fix(2, accessory: nil), .unknown)
        XCTAssertEqual(fix(2, accessory: true), .unknown)
        XCTAssertEqual(fix(2, simulated: true), .simulated)
        XCTAssertEqual(fix(2), .device)
    }
}
