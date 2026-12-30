import Foundation
import XCTest
@testable import SessionPresentation

final class ConnectionDoctorTests: XCTestCase {
    func testOnlyOneRetryForTransientProblemsWithUnchangedSetup() {
        for issue in [SetupIssue.tunnelUnavailable, .serviceUnavailable, .directWiFiUnavailable] {
            XCTAssertTrue(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: nil))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 1, sameConfiguration: true, prerequisite: nil))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: false, prerequisite: nil))
            for prerequisite in [SetupIssue.wifiRequired, .activeSession, .pendingClear, .pairingRequired, .vpnConflict] {
                XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: prerequisite))
            }
        }
        for issue: SetupIssue? in [nil, .verificationExpired, .invalidAddress, .configurationChanged,
                                    .timedOut, .cancelled, .previousCheckRunning, .pairingRejected, .developerHandshakeFailed] {
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: nil))
        }
    }

    private func session(_ phase: SessionPhase = .idle, active: Bool = false,
                         busy: Bool = false, interrupted: Bool = false, stopping: Bool = false,
                         pending: Bool = false, accepted: Bool = false, fix: PostClearFix = .unknown) -> ConnectionDoctor.Session {
        ConnectionDoctor.session(phase: phase, hasSession: active, busy: busy, interrupted: interrupted,
                                 stopping: stopping, needsClear: pending, acceptedClear: accepted, postClear: fix)
    }

    func testRelaunchDoesNotRestoreAnActiveStatusOrRunAServiceCheck() {
        XCTAssertTrue(session().canProbe)
        XCTAssertEqual(session(.active, active: true), .active)
        XCTAssertEqual(session(.active, active: true, interrupted: true), .interrupted)
        XCTAssertEqual(session(.unverified, interrupted: true), .interrupted)
        XCTAssertEqual(session(.disconnected, active: true), .lost)
        XCTAssertEqual(session(.connecting, active: true), .busy)
        for state in [ConnectionDoctor.Session.interrupted, .active, .busy, .lost, .clearing, .needsClear] {
            XCTAssertFalse(state.canProbe)
        }
    }

    func testAResponseAndAFreshReadingAreDifferentStates() {
        XCTAssertEqual(session(stopping: true, pending: true), .clearing)
        XCTAssertEqual(session(pending: true), .needsClear)
        XCTAssertEqual(session(accepted: true), .acceptedClear)
        XCTAssertEqual(session(accepted: true, fix: .device), .verifiedClear)
        XCTAssertEqual(session(accepted: true, fix: .simulated), .needsClear)
        XCTAssertEqual(session(pending: true, accepted: true, fix: .device), .needsClear)
        XCTAssertEqual(session(fix: .device), .readyToCheck)
        XCTAssertEqual(session(interrupted: true, accepted: true, fix: .device), .interrupted)
        XCTAssertEqual(session(stopping: true, accepted: true, fix: .device), .clearing)
        XCTAssertEqual(session(active: true, interrupted: true, pending: true), .needsClear)
    }

    func testLaunchRecoveryCannotStartOrResumeMovement() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Elsepin/Engine/SpoofSession.swift"), encoding: .utf8)
        let body = try XCTUnwrap(source.components(separatedBy: "func updateAutomaticRecovery(").dropFirst().first)
            .components(separatedBy: "private func stopRecoveryMonitor(")[0]
        XCTAssertTrue(body.contains("takeAttempt"))
        XCTAssertTrue(body.contains("ConnectionDoctor.recoveryHint"))
        for command in ["resumeSavedTrip(", "retry(pairing:", "teleport(", "startRoutePlayback(", "beginSession("] {
            XCTAssertFalse(body.contains(command))
        }
        for provider in [DevelopmentProvider.localDevVPN, .wireGuard, .directWiFi, .builtIn] {
            XCTAssertTrue(ConnectionDoctor.recoveryHint(provider: provider, available: false).contains(provider.rawValue))
        }
    }
}
