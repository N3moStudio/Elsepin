import Foundation
import XCTest
@testable import SessionPresentation

final class CellularHandoffTests: XCTestCase {
    private let context = CellularHandoff.Context(
        pairing: UUID(), workspace: UUID(), generation: 7, address: "192.0.2.8"
    )

    func testOnlyShortcutNameAndEncodedCallbacksLeaveTheApp() throws {
        for (action, name) in [(CellularHandoff.Action.connect, "Elsepin Cellular"), (.restore, "Elsepin Restore")] {
            let request = CellularHandoff(action: action, context: context)
            let url = try XCTUnwrap(request.url)
            let root = "shift%3A%2F%2Fcellular%2F\(request.id.uuidString)%2F"
            XCTAssertEqual(action.name, name)
            XCTAssertEqual(url.absoluteString,
                "shortcuts://x-callback-url/run-shortcut?name=\(name.replacingOccurrences(of: " ", with: "%20"))"
                + "&x-success=\(root)success&x-cancel=\(root)cancel&x-error=\(root)error")
        }
    }

    func testCallbacksRoundTripAndIgnoreShortcutOutput() throws {
        let request = CellularHandoff(action: .connect, context: context, now: 10)
        let url = try XCTUnwrap(request.url)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let cases: [(String, CellularHandoff.Outcome)] = [
            ("success", .success), ("cancel", .cancelled), ("error", .failed)
        ]
        for (path, outcome) in cases {
            let callback = try XCTUnwrap(items.first { $0.name == "x-\(path)" }?.value)
            XCTAssertEqual(callback, "shift://cellular/\(request.id.uuidString)/\(path)")
            let result = try XCTUnwrap(URL(string: callback + "?result=success&errorMessage=ignored%23text"))
            XCTAssertEqual(request.outcome(for: result, now: 10), outcome)
            XCTAssertEqual(request.outcome(for: result, now: 100), .expired)
        }
    }

    func testOnlyTheExactCallbackForThisTapMatches() throws {
        let request = CellularHandoff(action: .restore, context: context, now: 10)
        let previous = CellularHandoff(action: .restore, context: context, now: 10)
        let id = request.id.uuidString
        let base = try XCTUnwrap(URL(string: "shift://cellular/\(id)/"))
        let relative = try XCTUnwrap(URL(string: "success", relativeTo: base))
        XCTAssertNil(request.outcome(for: relative, now: 11))
        for text in [
            "shift://cellular/\(previous.id.uuidString)/success", "shift://cellular/success?id=\(id)",
            "https://cellular/\(id)/success", "shift://widget/\(id)/success",
            "shift://other@cellular/\(id)/success", "shift://cellular:80/\(id)/success",
            "shift://cellular/\(id)/%73uccess", "shift://cellular/\(id)//success",
            "shift://cellular/\(id)/success/", "shift://cellular/\(id)/success?result=x#extra",
            "shift://cellular/\(id)/unknown?result=success"
        ] {
            let url = try XCTUnwrap(URL(string: text))
            XCTAssertNil(request.outcome(for: url, now: 11), text)
            XCTAssertNil(request.outcome(for: url, now: 100), text)
        }
    }

    func testExpiresAtNinetySecondsAndRejectsInvalidUptime() throws {
        let request = CellularHandoff(action: .connect, context: context, now: 10)
        let callback = try XCTUnwrap(URL(string: "shift://cellular/\(request.id.uuidString)/success"))
        XCTAssertEqual(request.outcome(for: callback, now: 99.999), .success)
        for now in [100, 101, 9, .nan, .infinity, -.infinity] as [TimeInterval] {
            XCTAssertEqual(request.outcome(for: callback, now: now), .expired)
        }
        for start in [-1, .nan, .infinity, -.infinity] as [TimeInterval] {
            XCTAssertTrue(CellularHandoff(action: .restore, context: context, now: start).expired(at: 0))
        }
    }
}
