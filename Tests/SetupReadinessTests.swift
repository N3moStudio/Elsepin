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

    func testDirectWiFiStillRequiresWiFiWithAVPNAndSavedPairing() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: false, tunnelDetected: true,
            hasPairing: true, hasSession: false, provider: .directWiFi), .wifiRequired)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: nil, tunnelDetected: true,
            hasPairing: true, hasSession: false, provider: .directWiFi), .checkingWiFi)
    }

    func testPrerequisitesIdentifyTheFirstMissingStep() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: false,
            hasPairing: false, hasSession: false, provider: .localDevVPN), .pairingRequired)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: false, hasSession: false, provider: .localDevVPN), .pairingRequired)
        XCTAssertNil(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: true, hasSession: false, provider: .localDevVPN))
    }

    func testMissingInterfaceHintDoesNotBlockDeveloperCheck() {
        XCTAssertNil(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: false, hasPairing: true, hasSession: false, provider: .localDevVPN))
    }

    func testExistingOrUnfinishedSessionBlocksSetupProbe() {
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: true, tunnelDetected: true,
            hasPairing: true, hasSession: true, provider: .localDevVPN), .activeSession)
        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: nil, tunnelDetected: false,
            hasPairing: false, hasSession: true, provider: .localDevVPN), .activeSession)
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
        check.networkBecameAvailable()
        XCTAssertEqual(check.state, .idle)
        check.finish(attempt, issue: nil, now: now)
        XCTAssertFalse(check.isVerified(now: now, prerequisite: nil))

        check.invalidate(.tunnelUnavailable)
        check.networkBecameAvailable()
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
        for issue in [SetupIssue.wifiRequired, .vpnRequired, .pairingRequired, .activeSession, .pendingClear] {
            XCTAssertFalse(check.isVerified(now: now, prerequisite: issue))
        }
    }

    func testLocalConnectionRecoveryPointsAtThePeerAndPreservesPairing() {
        let help = [SetupIssue.invalidAddress.detail, SetupIssue.invalidAddress.setupAction,
                    SetupIssue.tunnelUnavailable.detail]
        for text in help {
            XCTAssertTrue(text.contains("Device IP"))
            XCTAssertTrue(text.contains("Advanced"))
            XCTAssertFalse(text.contains("Tunnel IP"))
        }
        for issue in [SetupIssue.serviceUnavailable, .timedOut, .tunnelUnavailable, .developerHandshakeFailed] {
            XCTAssertFalse(issue.setupAction.contains("pair again"))
            XCTAssertFalse(issue.detail.contains("pair again"))
        }
    }

    func testFailureHelpReturnsToTheRelevantSetupStep() {
        XCTAssertEqual(SetupIssue.wifiRequired.step, .wifi)
        XCTAssertEqual(SetupIssue.tunnelUnavailable.step, .vpn)
        XCTAssertEqual(SetupIssue.invalidAddress.step, .vpn)
        XCTAssertEqual(SetupIssue.pairingRejected.step, .pairing)
        XCTAssertEqual(SetupIssue.serviceUnavailable.step, .connection)
        XCTAssertEqual(SetupIssue.timedOut.step, .connection)
        XCTAssertEqual(SetupIssue.pendingClear.step, .connection)
        XCTAssertTrue(SetupIssue.pendingClear.detail.contains("Retry clear"))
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

extension SetupReadinessTests {
    func testSavedPairingCanTryOnlyADetectedExternalVPNWithoutWiFi() {
        for provider in [DevelopmentProvider.wireGuard, .localDevVPN, .clashMi, .directWiFi, .builtIn] {
            for wifi: Bool? in [false, nil] {
                for detected in [false, true] {
                    for paired in [false, true] {
                        let issue = SetupReadiness.prerequisite(wifiAvailable: wifi, tunnelDetected: detected,
                            hasPairing: paired, hasSession: false, provider: provider)
                        let mayProbe = [.wireGuard, .localDevVPN, .clashMi].contains(provider) && detected && paired
                        XCTAssertEqual(issue, mayProbe ? nil : (wifi == nil ? .checkingWiFi : .wifiRequired))
                        XCTAssertEqual(SetupReadiness.prerequisite(wifiAvailable: wifi, tunnelDetected: detected,
                            hasPairing: paired, hasSession: true, provider: provider), .activeSession)
                    }
                }
            }
        }
    }

    func testWrongWireGuardRouteDoesNotPassFromAddressAlone() {
        let local = DevelopmentProvider.clientIP
        XCTAssertFalse(LocalVPNRoute.wireGuardActive(addresses: []) { _ in local })
        XCTAssertFalse(LocalVPNRoute.wireGuardActive(addresses: [local]) { _ in "192.0.2.10" })
        XCTAssertTrue(LocalVPNRoute.wireGuardActive(addresses: [local]) { _ in nil })
        XCTAssertTrue(LocalVPNRoute.wireGuardActive(addresses: ["192.0.2.10", local]) {
            XCTAssertEqual($0, DevelopmentProvider.deviceIP)
            return local
        })
    }

    func testSetupRetriesOnlyTransientProblemsWithSameConfiguration() {
        for issue in [SetupIssue.wireGuardRoute, .wireGuardNoReply, .clashRoute, .tunnelUnavailable] {
            let provider: DevelopmentProvider = issue == .clashRoute ? .clashMi : .wireGuard
            XCTAssertTrue(ConnectionDoctor.shouldRetrySetup(issue, provider: provider))
            XCTAssertTrue(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: nil))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 1, sameConfiguration: true, prerequisite: nil))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: false, prerequisite: nil))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: .activeSession))
        }
        for issue in [SetupIssue.wireGuardProfile, .wireGuardHelper, .pairingRejected, .pairingRequired, .cancelled, .timedOut] {
            XCTAssertFalse(ConnectionDoctor.shouldRetrySetup(issue, provider: .wireGuard))
            XCTAssertFalse(ConnectionDoctor.shouldRetry(issue, retries: 0, sameConfiguration: true, prerequisite: nil))
        }
        XCTAssertFalse(ConnectionDoctor.shouldRetrySetup(.wireGuardRoute, provider: .clashMi))
        XCTAssertFalse(ConnectionDoctor.shouldRetrySetup(.clashRoute, provider: .localDevVPN))
    }

    func testClashProfileIsStaticDirectAndSeparateFromAdvancedAddresses() {
        XCTAssertEqual(DevelopmentProvider.clashMi.targetAddress(localDevVPN: "192.0.2.55", directWiFi: nil), "10.7.0.1")
        XCTAssertEqual(DevelopmentProvider.clashProfile.split(separator: "\n").map(String.init), [
            "mode: rule", "proxies: []", "rules:", "  - MATCH,DIRECT", "tun:", "  enable: true",
            "  stack: gvisor", "  auto-route: true", "  loopback-address:", "    - 10.7.0.1"
        ])
        XCTAssertFalse(DevelopmentProvider.clashProfile.contains("://"))
        XCTAssertNotEqual(DevelopmentProvider.clashMi.rawValue, DevelopmentProvider.localDevVPN.rawValue)
        XCTAssertNotEqual(DevelopmentProvider.loopbackIP, DevelopmentProvider.deviceIP)
        let revision = UUID()
        var check = SetupCheckLifecycle()
        let local = SetupConfiguration(pairingRevision: revision, tunnelAddress: "10.7.0.1", provider: .localDevVPN)
        let clash = SetupConfiguration(pairingRevision: revision, tunnelAddress: "10.7.0.1", provider: .clashMi)
        let id = check.begin(configuration: local)
        check.finish(id, issue: nil, now: Date())
        XCTAssertFalse(check.isVerified(now: Date(), prerequisite: nil, configuration: clash))
    }

    func testVPNFailuresDoNotTellTheUserToReplacePairing() {
        for issue in [SetupIssue.wireGuardProfile, .wireGuardRoute, .wireGuardHelper, .wireGuardNoReply, .clashRoute] {
            XCTAssertEqual(issue.step, .vpn)
            XCTAssertFalse(issue.setupAction.contains("pair again"))
            XCTAssertFalse(issue.detail.contains("pair again"))
            XCTAssertFalse(issue.title.isEmpty)
        }
    }
}

extension SetupReadinessTests {
    func testLocalVPNArtifactUsesOnlyOfficialSuccessfulPushAndUnexpiredIPA() throws {
        let runs = Data(#"""
        {"workflow_runs":[
          {"id":1,"event":"pull_request","head_branch":"main","conclusion":"success"},
          {"id":2,"event":"push","head_branch":"other","conclusion":"success"},
          {"id":3,"event":"push","head_branch":"main","conclusion":"failure"},
          {"id":4,"event":"push","head_branch":"main","conclusion":"success"}
        ]}
        """#.utf8)
        let id = try XCTUnwrap(LocalDevVPNDownload.runID(runs))
        XCTAssertEqual(id, 4)
        let artifacts = Data(#"""
        {"artifacts":[
          {"id":5,"name":"LocalDevVPN-IPA.ipa","expired":true},
          {"id":6,"name":"other.ipa","expired":false},
          {"id":7,"name":"LocalDevVPN-IPA.ipa","expired":false,"url":"https://example.org/file"}
        ]}
        """#.utf8)
        XCTAssertEqual(try LocalDevVPNDownload.downloadURL(runID: id, artifacts: artifacts)?.absoluteString,
                       "https://github.com/jkcoxson/LocalDevVPN/actions/runs/4/artifacts/7")
        XCTAssertNil(try LocalDevVPNDownload.downloadURL(runID: id, artifacts: Data(#"{"artifacts":[]}"#.utf8)))
        XCTAssertThrowsError(try LocalDevVPNDownload.runID(Data()))
    }
}
