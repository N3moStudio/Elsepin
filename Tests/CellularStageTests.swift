import Foundation
import XCTest
@testable import SessionPresentation

final class CellularStageTests: XCTestCase {
    func testLocalDevVPNCanAppearBeforeIOSSelectsTheRoute() {
        let peer = "10.7.0.1"
        let candidates = ["10.7.1.1", "192.0.2.30"]
        XCTAssertTrue(LocalVPNRoute.localInterface(peer: peer, vpnAddresses: candidates) { _ in nil })
        XCTAssertTrue(LocalVPNRoute.localInterface(peer: peer, vpnAddresses: candidates) { _ in "10.7.1.1" })
        XCTAssertFalse(LocalVPNRoute.localInterface(peer: peer, vpnAddresses: candidates) { _ in "192.0.2.30" })
        XCTAssertFalse(LocalVPNRoute.localInterface(peer: peer, vpnAddresses: candidates) { _ in "10.7.1.2" })
        XCTAssertFalse(LocalVPNRoute.localInterface(peer: peer, vpnAddresses: ["10.7.bad"]) { _ in nil })
        XCTAssertFalse(LocalVPNRoute.localInterface(peer: "192.0.2.3", vpnAddresses: ["10.7.1.1"]) { _ in nil })
    }

    func testOnlyStageAndBoundReturnLinksReachShortcut() throws {
        let context = CellularHandoff.Context(pairing: UUID(), workspace: UUID(), generation: 8, address: "192.0.2.1")
        for stage in [CellularStage.prepare, .data, .restore] {
            let request = CellularHandoff(action: stage.action, context: context, now: 0)
            let url = try XCTUnwrap(stage.url(for: request))
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(items.map(\.name), ["name", "input", "text", "x-success", "x-cancel", "x-error"])
            XCTAssertEqual(items[0].value, "Elsepin Cellular Connect")
            XCTAssertEqual(items[1].value, "text")
            XCTAssertEqual(items[2].value, stage.rawValue)
            XCTAssertFalse(url.absoluteString.contains(context.address))
            XCTAssertFalse(url.absoluteString.contains(context.pairing.uuidString))
            let success = try XCTUnwrap(URL(string: XCTUnwrap(items[3].value)))
            XCTAssertEqual(request.outcome(for: success, now: 12), .success)
            let next = CellularHandoff(action: stage.action, context: context, now: 10)
            XCTAssertNil(next.outcome(for: success, now: 12))
            XCTAssertEqual(request.outcome(for: success, now: 90), .expired)
        }
    }

    func testConnectOnlyRestoresDataWithoutMovingOrDroppingTunnel() {
        XCTAssertEqual(CellularStage.prepare.afterCheck(verified: true, issue: nil), .restoreData)
        XCTAssertEqual(CellularStage.data.afterCheck(verified: true, issue: nil), .verified)
    }

    func testStagesRequireIndependentVerificationAndExactPin() {
        let pin = UUID()
        XCTAssertTrue(CellularStage.allowsPin(confirmed: pin, preview: pin, currentCheck: true))
        XCTAssertFalse(CellularStage.allowsPin(confirmed: pin, preview: UUID(), currentCheck: true))
        XCTAssertFalse(CellularStage.allowsPin(confirmed: pin, preview: nil, currentCheck: true))
        XCTAssertFalse(CellularStage.allowsPin(confirmed: pin, preview: pin, currentCheck: false))
        for issue: SetupIssue in [.cancelled, .pairingRequired, .pairingRejected, .pendingClear, .configurationChanged] {
            XCTAssertEqual(CellularStage.prepare.afterCheck(verified: false, issue: issue), .restoreData)
            XCTAssertEqual(CellularStage.data.afterCheck(verified: true, issue: issue), .failed)
        }
        XCTAssertEqual(CellularStage.restore.afterCheck(verified: true, issue: nil), .failed)
    }

    func testSleepingServiceGetsOneDataRestoreAndRecheck() {
        XCTAssertEqual(CellularStage.prepare.afterCheck(verified: false, issue: .developerHandshakeFailed), .restoreData)
        XCTAssertEqual(CellularStage.data.afterCheck(verified: false, issue: .developerHandshakeFailed), .failed)
        XCTAssertEqual(CellularStage.prepare.afterCheck(verified: false, issue: .pairingRejected), .restoreData)
    }
}
