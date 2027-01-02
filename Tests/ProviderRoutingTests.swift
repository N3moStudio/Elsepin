import Foundation
import XCTest
@testable import SessionPresentation

final class ProviderRoutingTests: XCTestCase {
    func testCellularNeverReplacesWireGuardAndRelaunchRecoversBeforeReturning() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let methods = ProviderRouting(defaults: defaults, supportsBuiltIn: false, needsRecovery: false)
        XCTAssertEqual(methods.active, .localDevVPN)
        XCTAssertTrue(methods.select(.wireGuard))
        XCTAssertTrue(methods.verifyRegular(.wireGuard, revision: methods.revision))
        XCTAssertTrue(methods.select(.localDevVPN))
        let stale = methods.revision
        XCTAssertEqual(methods.regular, .wireGuard)
        methods.captureForRecovery()
        XCTAssertFalse(methods.verifyRegular(.localDevVPN, revision: stale))
        let restored = ProviderRouting(defaults: defaults, supportsBuiltIn: true, needsRecovery: true)
        XCTAssertEqual(restored.active, .localDevVPN)
        XCTAssertFalse(restored.select(.clashMi))
        restored.finishRecovery()
        XCTAssertEqual(restored.active, .wireGuard)
        XCTAssertEqual(ProviderRouting(defaults: defaults, supportsBuiltIn: true, needsRecovery: false).active, .wireGuard)
    }

    func testTentativeSwitchCannotCommitAfterCancellationOrDifferentAttempt() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let methods = ProviderRouting(defaults: defaults, supportsBuiltIn: true, needsRecovery: false)
        XCTAssertEqual(methods.active, .builtIn)
        XCTAssertFalse(methods.select(.directWiFi))
        XCTAssertTrue(methods.select(.localDevVPN))
        let old = methods.revision
        methods.cancelSelection(revision: old)
        XCTAssertEqual(methods.active, .builtIn)
        XCTAssertTrue(methods.select(.localDevVPN))
        XCTAssertFalse(methods.verifyRegular(.localDevVPN, revision: old))
        XCTAssertNil(defaults.string(forKey: DevelopmentProvider.selectionKey))
        XCTAssertTrue(methods.verifyRegular(.localDevVPN, revision: methods.revision))
        XCTAssertEqual(methods.regular, .localDevVPN)
    }
}
