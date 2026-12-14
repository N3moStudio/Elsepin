import Foundation
import XCTest
@testable import SessionPresentation

final class DirectWiFiTests: XCTestCase {
    func testProvidersNeverSubstituteAnAddressForUnavailableDirectWiFi() {
        let local = "10.7.0.1"
        let wifi = "192.0.2.40"
        XCTAssertNil(DevelopmentProvider.directWiFi.targetAddress(localDevVPN: local, directWiFi: nil))
        XCTAssertEqual(DevelopmentProvider.directWiFi.targetAddress(localDevVPN: local, directWiFi: wifi), wifi)
        XCTAssertEqual(DevelopmentProvider.localDevVPN.targetAddress(localDevVPN: local, directWiFi: wifi), local)
        XCTAssertNil(DevelopmentProvider.builtIn.targetAddress(localDevVPN: local, directWiFi: wifi))
        XCTAssertEqual(DevelopmentProvider.builtIn.targetAddress(localDevVPN: local, directWiFi: wifi,
                                                              builtInReady: true), "10.77.43.1")
        XCTAssertEqual(DevelopmentProvider.wireGuard.targetAddress(localDevVPN: local, directWiFi: wifi),
                       DevelopmentProvider.deviceIP)
    }

    func testDirectProofIsLimitedToCheckedPairingProviderInterfaceAndAddress() {
        let revision = UUID()
        let proof = SetupConfiguration(pairingRevision: revision, tunnelAddress: "192.0.2.40",
                                       provider: .directWiFi, wifiInterface: "fixture-wifi")
        let now = Date()
        var check = SetupCheckLifecycle()
        let id = check.begin(configuration: proof)
        check.finish(id, issue: nil, now: now)
        XCTAssertTrue(check.isVerified(now: now, prerequisite: nil, configuration: proof))
        XCTAssertFalse(check.isVerified(now: now, prerequisite: .vpnConflict, configuration: proof))
        for candidate in [
            SetupConfiguration(pairingRevision: UUID(), tunnelAddress: proof.tunnelAddress,
                               provider: .directWiFi, wifiInterface: proof.wifiInterface),
            SetupConfiguration(pairingRevision: revision, tunnelAddress: "192.0.2.41",
                               provider: .directWiFi, wifiInterface: proof.wifiInterface),
            SetupConfiguration(pairingRevision: revision, tunnelAddress: proof.tunnelAddress,
                               provider: .directWiFi, wifiInterface: "another-interface"),
            SetupConfiguration(pairingRevision: revision, tunnelAddress: proof.tunnelAddress, provider: .localDevVPN),
            SetupConfiguration(pairingRevision: revision, tunnelAddress: proof.tunnelAddress, provider: .builtIn),
            SetupConfiguration(pairingRevision: revision, tunnelAddress: proof.tunnelAddress, provider: .wireGuard)
        ] {
            XCTAssertFalse(check.isVerified(now: now, prerequisite: nil, configuration: candidate))
        }
    }

    func testStopUsesLiveHandleWhenWiFiIsLostOrRenumberedWithoutRedialingOldIP() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data([0]).write(to: file)
        func context(_ address: String, _ provider: DevelopmentProvider = .directWiFi,
                     _ name: String = "fixture-wifi") throws -> DeveloperSessionContext {
            try XCTUnwrap(DeveloperSessionContext(endpoint: address, pairingPath: file.path, provider: provider,
                                                   wifiInterface: provider == .directWiFi ? name : nil))
        }
        let live = try context("192.0.2.40")
        for address in ["", "192.0.2.41"] {
            var cleared = 0
            let requested = try context(address)
            let result: Result<Void, Failure> = DeveloperSessionCommand.run(
                requested: requested, connected: live,
                discard: { XCTFail("Retain the live connection") },
                open: { XCTFail("Do not reopen"); return .failure(.unavailable) },
                perform: { cleared += 1; return .success(()) })
            XCTAssertNoThrow(try result.get())
            XCTAssertEqual(cleared, 1)
            XCTAssertFalse(requested.canReuse(nil))
        }
        XCTAssertFalse(try context(live.endpoint, .wireGuard).canReuse(live))
        XCTAssertFalse(try context(live.endpoint, .localDevVPN).canReuse(live))
        XCTAssertFalse(try context(live.endpoint, .directWiFi, "new-interface").canReuse(live))
        try Data([1, 2]).write(to: file, options: .atomic)
        XCTAssertFalse(try context(live.endpoint).canReuse(live))
    }

    private enum Failure: Error { case unavailable }
}
