import XCTest
@testable import SessionPresentation

final class PairingAttemptStateTests: XCTestCase {
    func testLostConnectionCanRearmOnlyOnceBeforeCodeAndAfterCleanup() {
        let revision = UUID()
        var attempt = PairingAttemptState()
        XCTAssertFalse(attempt.queueRetryBeforeCode(connected: false, hasCode: false))
        XCTAssertFalse(attempt.queueRetryBeforeCode(connected: true, hasCode: true))
        XCTAssertTrue(attempt.queueRetryBeforeCode(connected: true, hasCode: false))
        XCTAssertFalse(attempt.acceptsCallbacks)
        XCTAssertFalse(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: revision))
        attempt.finish()
        XCTAssertTrue(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: revision))
        XCTAssertFalse(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: UUID()))
        var replacement = PairingAttemptState(allowsSRPRetry: false)
        XCTAssertFalse(replacement.queueRetryBeforeCode(connected: true, hasCode: false))
        var cancelled = PairingAttemptState()
        _ = cancelled.cancel()
        XCTAssertFalse(cancelled.queueRetryBeforeCode(connected: true, hasCode: false))
    }

    func testPINNotificationExpiresFiveMinutesAfterPosting() {
        let start = ContinuousClock().now
        let notification = PairingPINNotification(startedAt: start)
        XCTAssertTrue(PairingPINNotification.matches(notification.identifier))
        XCTAssertTrue(notification.canPresent(notification.identifier, at: start.advanced(by: .seconds(299))))
        XCTAssertFalse(notification.canPresent(notification.identifier, at: start.advanced(by: .seconds(300))))
        XCTAssertFalse(notification.canPresent(notification.identifier, at: start.advanced(by: .seconds(600))))
    }

    func testNewPINNotificationRejectsOldAndLegacyIdentifiers() {
        let start = ContinuousClock().now
        let old = PairingPINNotification(startedAt: start)
        let new = PairingPINNotification(startedAt: start.advanced(by: .seconds(1)))
        let oldDeadline = start.advanced(by: .seconds(300))
        XCTAssertTrue(PairingPINNotification.matches("locus.pairing.pin"))
        XCTAssertFalse(PairingPINNotification.matches("locus.pairing.pinpoint"))
        XCTAssertFalse(new.canPresent(old.identifier, at: oldDeadline))
        XCTAssertFalse(new.canPresent("locus.pairing.pin", at: oldDeadline))
        XCTAssertTrue(new.canPresent(new.identifier, at: oldDeadline))
    }

    func testCancelBeforeListenerArrivesWakesExactlyOnce() {
        var attempt = PairingAttemptState()
        XCTAssertNil(attempt.cancel())
        XCTAssertFalse(attempt.acceptsCallbacks)
        XCTAssertEqual(attempt.listening(on: 1234), 1234)
        XCTAssertNil(attempt.cancel())
        XCTAssertNil(attempt.listening(on: 1234))
    }

    func testCancelAfterListeningWakesNativeAccept() {
        var attempt = PairingAttemptState()
        XCTAssertNil(attempt.listening(on: 1234))
        XCTAssertTrue(attempt.acceptsCallbacks)
        XCTAssertEqual(attempt.cancel(), 1234)
        XCTAssertFalse(attempt.acceptsCallbacks)
    }

    func testFinishedWorkerNeverConnectsToStalePort() {
        var attempt = PairingAttemptState()
        _ = attempt.listening(on: 1234)
        attempt.finish()
        XCTAssertNil(attempt.cancel())
        XCTAssertFalse(attempt.cancelled)
        XCTAssertNil(attempt.listening(on: 5678))
        XCTAssertFalse(attempt.acceptsCallbacks)
    }

    func testCancelledResultCannotReplacePairingFile() {
        var attempt = PairingAttemptState()
        let revision = UUID()
        XCTAssertTrue(attempt.canInstall(startingRevision: revision, currentRevision: revision))
        _ = attempt.cancel()
        XCTAssertFalse(attempt.canInstall(startingRevision: revision, currentRevision: revision))
    }

    func testImportedOrRemovedPairingInvalidatesOlderNativeResult() {
        let attempt = PairingAttemptState(), original = UUID(), imported = UUID()
        XCTAssertFalse(attempt.canInstall(startingRevision: original, currentRevision: imported))
    }

    func testRetryIsIndependentOfOldCallbacksAndCompletion() {
        var old = PairingAttemptState(), retry = PairingAttemptState()
        let revision = UUID()
        _ = old.cancel()
        _ = retry.listening(on: 5678)
        XCTAssertEqual(old.listening(on: 1234), 1234)
        old.finish()
        XCTAssertTrue(retry.canInstall(startingRevision: revision, currentRevision: revision))
        XCTAssertEqual(retry.cancel(), 5678)
    }

    func testClassifiesNativeSRPAuthenticationErrorWithoutMatchingLogs() {
        XCTAssertTrue(PairingAttemptState.isSRPAuthenticationFailure(
            code: 103, subCode: 6, message: "Unknown pairing error"))
        XCTAssertTrue(PairingAttemptState.isSRPAuthenticationFailure(
            code: 0, subCode: 0, message: "RemotePairing(SrpAuthFailed)"))
        XCTAssertFalse(PairingAttemptState.isSRPAuthenticationFailure(
            code: 103, subCode: 5, message: "Pair verify failed"))
        XCTAssertFalse(PairingAttemptState.isSRPAuthenticationFailure(
            code: 1, subCode: 0, message: "SRP client proof verification failed (wrong PIN?)"))
    }

    func testRejectedPINQueuesOnlyOneFreshHandshakeAfterWorkerCleanup() {
        let revision = UUID()
        var attempt = PairingAttemptState()
        XCTAssertTrue(attempt.queueSRPRetry())
        XCTAssertFalse(attempt.queueSRPRetry())
        XCTAssertFalse(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: revision))
        XCTAssertFalse(attempt.canInstall(startingRevision: revision, currentRevision: revision))
        attempt.finish()
        XCTAssertTrue(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: revision))
        XCTAssertFalse(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: UUID()))

        var replacement = PairingAttemptState(allowsSRPRetry: false)
        XCTAssertFalse(replacement.queueSRPRetry())
    }

    func testCancellingWhileClosingPreventsTheFreshHandshake() {
        let revision = UUID()
        var attempt = PairingAttemptState()
        XCTAssertTrue(attempt.queueSRPRetry())
        _ = attempt.cancel()
        attempt.finish()
        XCTAssertFalse(attempt.canRestartAfterCleanup(startingRevision: revision, currentRevision: revision))
    }

    func testZeroPortCannotStartCancellationConnection() {
        var attempt = PairingAttemptState()
        _ = attempt.cancel()
        XCTAssertNil(attempt.listening(on: 0))
        XCTAssertEqual(attempt.listening(on: 1234), 1234)
    }
}
