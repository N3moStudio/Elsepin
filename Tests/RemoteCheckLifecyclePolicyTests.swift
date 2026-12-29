import XCTest
@testable import SessionPresentation

final class RemoteCheckLifecyclePolicyTests: XCTestCase {
    private final class Client {
        let link = "saved-helper"
    }

    func testDelayedSameLinkSuccessAndFailureCannotFinishTheReplacementCheck() throws {
        for oldResult in ["ready", "failure"] {
            var test = HelperConnectionTest<Client>()
            var message = "connecting"
            func complete(_ client: Client, _ result: String) {
                defer { test.finish(client) }
                guard test.owns(client) else { return }
                message = result
            }
            let first = try XCTUnwrap(test.begin(Client()))
            let delayed = { complete(first, oldResult) }
            XCTAssertTrue(test.cancel() === first)
            XCTAssertFalse(test.running)
            let second = try XCTUnwrap(test.begin(Client()))
            XCTAssertEqual(first.link, second.link)
            delayed()
            XCTAssertEqual(message, "connecting")
            XCTAssertTrue(test.running)
            XCTAssertTrue(test.owns(second))
            XCTAssertNil(test.begin(Client()))
            complete(second, "signed in")
            XCTAssertEqual(message, "signed in")
            XCTAssertFalse(test.running)
            XCTAssertNil(test.cancel())
        }
    }

    func testResetKeepsReplacementCheckCancellableAfterLateCleanup() throws {
        var test = HelperConnectionTest<Client>()
        let first = try XCTUnwrap(test.begin(Client()))
        XCTAssertTrue(test.cancel() === first)
        XCTAssertFalse(test.owns(first))
        let second = try XCTUnwrap(test.begin(Client()))
        test.finish(first)
        XCTAssertTrue(test.cancel() === second)
        XCTAssertFalse(test.owns(second))
        XCTAssertFalse(test.running)
    }

    func testIdleLifecycleDoesNotNeedTeardown() {
        XCTAssertFalse(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: false,
            hasResponse: false, hasNetwork: false, checking: false))
        // Repeated refreshLifecycle calls from confirmed location writes remain idle.
        XCTAssertFalse(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: false,
            hasResponse: false, hasNetwork: false, checking: false))
    }

    func testEveryActiveStateRequiresTeardown() {
        XCTAssertTrue(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: true, hasTask: false,
            hasResponse: false, hasNetwork: false, checking: false))
        XCTAssertTrue(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: true,
            hasResponse: false, hasNetwork: false, checking: false))
        XCTAssertTrue(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: false,
            hasResponse: true, hasNetwork: false, checking: false))
        XCTAssertTrue(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: false,
            hasResponse: false, hasNetwork: true, checking: false))
        XCTAssertTrue(RemoteCheckLifecyclePolicy.needsTeardown(monitoring: false, hasTask: false,
            hasResponse: false, hasNetwork: false, checking: true))
    }
}
