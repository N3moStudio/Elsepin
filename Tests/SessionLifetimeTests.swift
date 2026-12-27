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
}

private final class ObservedSessionDefaults: UserDefaults, @unchecked Sendable {
    var beforeMutation: ((String, Bool?) -> Void)?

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
