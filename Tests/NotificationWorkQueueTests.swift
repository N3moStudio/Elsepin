import Foundation
import XCTest
@testable import SessionPresentation

final class NotificationWorkQueueTests: XCTestCase {
    private actor History {
        var events: [String] = []
        func record(_ event: String) { events.append(event) }
    }

    @MainActor func testSlowLaunchCleanupLeavesMainActorFreeAndPrecedesNewSchedules() async {
        let queue = NotificationWorkQueue()
        let history = History()
        let started = expectation(description: "Cleanup reached the notification service")
        let release = DispatchSemaphore(value: 0)
        queue.enqueue {
            await NotificationWorkQueue.remove {
                XCTAssertFalse(Thread.isMainThread)
                started.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
            }
            await history.record("cleanup")
        }
        await fulfillment(of: [started], timeout: 2)
        let stale = queue.enqueue(replacing: "deadline") { XCTFail("Superseded deadline submitted") }
        queue.enqueue(replacing: "warning") { await history.record("warning") }
        let newest = queue.enqueue(replacing: "deadline") { await history.record("new deadline") }
        XCTAssertTrue(stale.isCancelled)
        let beforeRelease = await history.events
        XCTAssertTrue(beforeRelease.isEmpty)
        release.signal()
        await newest.value
        let events = await history.events
        XCTAssertEqual(events, ["cleanup", "warning", "new deadline"])
    }

    @MainActor func testStopWaitsForPendingAddAndClearsBeforeRestart() async {
        let queue = NotificationWorkQueue()
        let history = History()
        let started = expectation(description: "First reminder submitted")
        let release = DispatchSemaphore(value: 0)
        let old = queue.enqueue(replacing: "safety") {
            await NotificationWorkQueue.remove {
                started.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
            }
            await history.record("old reminder accepted")
            guard !Task.isCancelled else { return }
            XCTFail("Remaining reminders should be cancelled")
        }
        await fulfillment(of: [started], timeout: 2)
        queue.cancel("safety")
        XCTAssertTrue(old.isCancelled)
        queue.enqueue { await history.record("clear") }
        let restart = queue.enqueue(replacing: "safety") { await history.record("restart") }
        release.signal()
        await restart.value
        let events = await history.events
        XCTAssertEqual(events, ["old reminder accepted", "clear", "restart"])
    }

    func testTimeSpentInCleanupDoesNotExtendAbsoluteDeadlines() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let safety = SessionSafety(start: start, reminderMinutes: 30, autoStopMinutes: 60)
        let ready = start.addingTimeInterval(135)
        XCTAssertEqual(NotificationWorkQueue.interval(until: safety.next, now: ready), 1665)
        XCTAssertEqual(NotificationWorkQueue.interval(until: try XCTUnwrap(safety.deadline), now: ready), 3465)
        let freshness = start.addingTimeInterval(180)
        XCTAssertEqual(NotificationWorkQueue.interval(until: freshness, now: ready), 45)
        XCTAssertEqual(NotificationWorkQueue.interval(until: freshness, now: start.addingTimeInterval(181)), 1)
    }
}
