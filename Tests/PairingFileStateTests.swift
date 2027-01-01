import Foundation
import XCTest
@testable import SessionPresentation

final class PairingFileStateTests: XCTestCase {
    func testRefreshDoesNotInvalidateVerificationButAReplacementDoes() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var state = PairingFileState()
        state.refresh(at: url) { _ in XCTFail("Missing file") }
        XCTAssertEqual(state.status, .missing)
        try Data([1]).write(to: url)
        state.refresh(at: url, changed: true) { _ in }
        XCTAssertEqual(state.status, .readable)
        let installed = state.revision
        state.refresh(at: url) { _ in }
        XCTAssertEqual(state.revision, installed)
        try Data([2]).write(to: url, options: .atomic)
        state.refresh(at: url) { _ in }
        XCTAssertNotEqual(state.revision, installed)
        let changed = state.revision
        state.refresh(at: url) { _ in throw PairingFileImport.Failure.invalid }
        XCTAssertEqual(state.status, .unreadable)
        XCTAssertNotEqual(state.revision, changed)
        XCTAssertEqual(try Data(contentsOf: url), Data([2]))
        try FileManager.default.removeItem(at: url)
        state.refresh(at: url, changed: true) { _ in XCTFail() }
        XCTAssertEqual(state.status, .missing)
    }

    func testInvalidShapesNeverReachDecoder() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var state = PairingFileState()
        for count in [0, PairingFileImport.maximumBytes + 1] {
            try Data(repeating: 1, count: count).write(to: url)
            state.refresh(at: url) { _ in XCTFail() }
            XCTAssertEqual(state.status, .unreadable)
        }
    }
}
