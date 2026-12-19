import XCTest
@testable import SessionPresentation

final class SetupReadinessTests: XCTestCase {
    func testStandardSetupKeepsLegacyDirectWiFiReachableOnlyWhenSelected() {
        XCTAssertTrue(DevelopmentProvider.showsDirectWiFi(selected: DevelopmentProvider.directWiFi.rawValue))
        for selection in [DevelopmentProvider.localDevVPN.rawValue, DevelopmentProvider.wireGuard.rawValue,
                          DevelopmentProvider.builtIn.rawValue, ""] {
            XCTAssertFalse(DevelopmentProvider.showsDirectWiFi(selected: selection))
        }
    }

    func testChannelFailureDoesNotInvalidateSavedPairing() {
        for message in [nil, "InternalError(TLS tunnel: timeout)", "connect: refused",
                        "unknown PairingRejected", "PairVerifyFailedLater"] {
            XCTAssertEqual(SetupIssue.providerFailure(message), .developerHandshakeFailed)
            XCTAssertEqual(SetupIssue.providerFailure(message).step, .connection)
        }
        for message in ["RemotePairingError(PairVerifyFailed)", "PairingRejected", "PairVerifyFailed(details)"] {
            XCTAssertEqual(SetupIssue.providerFailure(message), .pairingRejected)
        }
    }

    func testLocalVPNWithoutHelperShortcutCanBeSelectedAndVerified() {
        for canLaunch in [false, true] {
            XCTAssertEqual(LocalVPNSetup.resolve(selected: false, verified: true, detected: true,
                canLaunch: canLaunch, paired: true), .select)
            XCTAssertEqual(LocalVPNSetup.resolve(selected: true, verified: false, detected: true,
                canLaunch: canLaunch, paired: true), .detected)
            XCTAssertEqual(LocalVPNSetup.resolve(selected: true, verified: true, detected: false,
                canLaunch: canLaunch, paired: true), .verified)
        }
        XCTAssertEqual(LocalVPNSetup.resolve(selected: true, verified: false, detected: false,
            canLaunch: false, paired: true), .check)
        XCTAssertEqual(LocalVPNSetup.resolve(selected: true, verified: false, detected: false,
            canLaunch: false, paired: false), .instructions)
        XCTAssertEqual(LocalVPNSetup.resolve(selected: true, verified: false, detected: false,
            canLaunch: true, paired: false), .launch)
    }

    func testFreshUnpairedInstallCanPreviewBeforeStartingSetup() {
        XCTAssertFalse(SetupReadiness.resumesChecklist(inProgress: false, savedStep: nil,
                                                       hasPairing: false, sessionInUse: false))
    }

    func testEveryExistingSetupSignalBypassesTheWelcome() {
        XCTAssertTrue(SetupReadiness.resumesChecklist(inProgress: true, savedStep: nil, hasPairing: false, sessionInUse: false))
        XCTAssertTrue(SetupReadiness.resumesChecklist(inProgress: false, savedStep: nil, hasPairing: true, sessionInUse: false))
        XCTAssertTrue(SetupReadiness.resumesChecklist(inProgress: false, savedStep: nil, hasPairing: false, sessionInUse: true))
        for stage in SetupStage.allCases {
            XCTAssertTrue(SetupReadiness.resumesChecklist(inProgress: false, savedStep: stage.rawValue,
                                                          hasPairing: false, sessionInUse: false))
        }
    }

    func testVPNAndPairingNeverReplaceInitialWiFiRequirement() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: false, tunnelDetected: true,
            hasPairing: true, hasSession: false), .wifiRequired)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: nil, tunnelDetected: true,
            hasPairing: true, hasSession: false), .checkingWiFi)
    }

    func testPrerequisitesIdentifyTheFirstMissingStep() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: false,
            hasPairing: false, hasSession: false), .pairingRequired)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: false, hasSession: false), .pairingRequired)
        XCTAssertNil(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: true, hasSession: false))
    }

    func testMissingInterfaceHintDoesNotBlockDeveloperCheck() {
        XCTAssertNil(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: false, hasPairing: true, hasSession: false))
    }

    func testExistingOrUnfinishedSessionBlocksSetupProbe() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: true, hasSession: true), .activeSession)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: nil, tunnelDetected: false,
            hasPairing: false, hasSession: true), .activeSession)
    }

    func testOnlyTheCurrentCheckCanFinish() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var check = SetupCheckLifecycle()
        let previous = check.begin()
        let current = check.begin()
        check.finish(previous, issue: nil, now: now)
        XCTAssertEqual(check.state, .checking)
        check.finish(current, issue: .pairingRejected, now: now)
        XCTAssertEqual(check.state, .failed(.pairingRejected))
    }

    func testCancelledAndTimedOutChecksIgnoreLateSuccess() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for issue in [SetupIssue.cancelled, .timedOut, .wifiRequired, .vpnRequired] {
            var check = SetupCheckLifecycle()
            let id = check.begin()
            check.invalidate(issue)
            check.finish(id, issue: nil, now: now)
            XCTAssertEqual(check.state, .failed(issue))
            XCTAssertFalse(check.isVerified(now: now, prerequisite: nil))
        }
    }

    func testWiFiReconnectionClearsOnlyTheWiFiFailure() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var check = SetupCheckLifecycle()
        let attempt = check.begin()
        check.invalidate(.wifiRequired)
        check.wifiDidReconnect()
        XCTAssertEqual(check.state, .idle)
        check.finish(attempt, issue: nil, now: now)
        XCTAssertFalse(check.isVerified(now: now, prerequisite: nil))

        check.invalidate(.tunnelUnavailable)
        check.wifiDidReconnect()
        XCTAssertEqual(check.state, .failed(.tunnelUnavailable))
    }

    func testSuccessExpiresAndNeedsPrerequisitesToRemainPresent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var check = SetupCheckLifecycle()
        let id = check.begin()
        check.finish(id, issue: nil, now: now)
        XCTAssertTrue(check.isVerified(now: now.addingTimeInterval(59), prerequisite: nil))
        XCTAssertFalse(check.isVerified(now: now.addingTimeInterval(60), prerequisite: nil))
        XCTAssertFalse(check.isVerified(now: now.addingTimeInterval(-1), prerequisite: nil))
        for issue in [SetupIssue.wifiRequired, .vpnRequired, .pairingRequired, .activeSession] {
            XCTAssertFalse(check.isVerified(now: now, prerequisite: issue))
        }
    }

    func testFailureHelpReturnsToTheRelevantSetupStep() {
        XCTAssertEqual(SetupIssue.wifiRequired.step, .wifi)
        XCTAssertEqual(SetupIssue.tunnelUnavailable.step, .vpn)
        XCTAssertEqual(SetupIssue.invalidAddress.step, .vpn)
        XCTAssertEqual(SetupIssue.pairingRejected.step, .pairing)
        XCTAssertEqual(SetupIssue.serviceUnavailable.step, .connection)
        XCTAssertEqual(SetupIssue.timedOut.step, .connection)
    }

    func testSuccessBelongsToTheExactPairingRevisionAndTunnelAddress() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let revision = UUID()
        let checked = SetupConfiguration(pairingRevision: revision, tunnelAddress: "10.7.0.1")
        var check = SetupCheckLifecycle()
        let id = check.begin(configuration: checked)
        check.finish(id, issue: nil, now: now)
        XCTAssertTrue(check.isVerified(now: now, prerequisite: nil, configuration: checked))
        XCTAssertFalse(check.isVerified(now: now, prerequisite: nil,
            configuration: SetupConfiguration(pairingRevision: UUID(), tunnelAddress: checked.tunnelAddress)))
        XCTAssertFalse(check.isVerified(now: now, prerequisite: nil,
            configuration: SetupConfiguration(pairingRevision: revision, tunnelAddress: "10.7.0.2")))
        check.invalidate(.configurationChanged)
        check.finish(id, issue: nil, now: now)
        XCTAssertEqual(check.state, .failed(.configurationChanged))
    }
}

extension SetupReadinessTests {
    func testWireGuardRequiresLocalAddressAndSeparateVerification() {
        let content = DevelopmentProvider.profile(clientKey: "dummy-client", peerKey: "dummy-public")
        XCTAssertTrue(content.contains("Address = 10.77.42.2/32\n"))
        XCTAssertTrue(content.contains("Endpoint = 127.0.0.1:52183"))
        XCTAssertTrue(content.contains("AllowedIPs = 10.77.42.1/32\n"))
        XCTAssertFalse(content.contains("0.0.0.0/0"))
        XCTAssertFalse(content.contains("DNS"))
        var check = SetupCheckLifecycle()
        let local = SetupConfiguration(pairingRevision: UUID(), tunnelAddress: "10.7.0.1")
        var wg = local
        wg.provider = .wireGuard
        let id = check.begin(configuration: local)
        XCTAssertNotEqual(check.configuration, wg)
        XCTAssertEqual(check.attemptID, id)
        let now = Date()
        check.finish(id, issue: nil, now: now)
        XCTAssertTrue(check.isVerified(now: now, prerequisite: nil, configuration: local))
        XCTAssertFalse(check.isVerified(now: now, prerequisite: nil, configuration: wg))
    }
}
