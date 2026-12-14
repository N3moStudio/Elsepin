import XCTest
@testable import SessionPresentation

final class TripLibraryLoadGateTests: XCTestCase {
    func testSavedTripPreparationRejectsCancellationReplacementClearAndWorkspaceSwitch() throws {
        try withFile { file in
            let workspace = UUID(), trip = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            XCTAssertNil(gate.select(trip, currentWorkspace: workspace))
            let read = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertTrue(gate.finish(read, succeeded: true, currentWorkspace: workspace))
            let first = try XCTUnwrap(gate.select(trip, currentWorkspace: workspace))
            XCTAssertTrue(gate.accepts(first, currentWorkspace: workspace))
            XCTAssertFalse(gate.accepts(first, currentWorkspace: UUID()))
            let replacement = try XCTUnwrap(gate.select(trip, currentWorkspace: workspace))
            XCTAssertFalse(gate.accepts(first, currentWorkspace: workspace))
            XCTAssertTrue(gate.accepts(replacement, currentWorkspace: workspace))
            gate.cancelSelection()
            XCTAssertFalse(gate.accepts(replacement, currentWorkspace: workspace))
            let pending = try XCTUnwrap(gate.select(UUID(), currentWorkspace: workspace))
            try gate.clear(currentWorkspace: workspace)
            XCTAssertFalse(gate.accepts(pending, currentWorkspace: workspace))
            XCTAssertNil(gate.select(trip, currentWorkspace: UUID()))
        }
    }

    private func withFile(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("trip-load-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appendingPathComponent("Trips.json"))
    }

    func testInitialLoadCannotOverwriteExistingBytesOrStartTwice() throws {
        try withFile { file in
            let original = Data("previous saved library".utf8)
            try original.write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)) {
                XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .loading)
            }
            XCTAssertNotNil(gate.begin(currentWorkspace: workspace))
            XCTAssertNil(gate.begin(currentWorkspace: workspace))
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testMissingFileBecomesReadyAndCanBeSaved() throws {
        try withFile { file in
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertNil(try TripLibraryDocument.read(from: file))
            XCTAssertTrue(gate.finish(request, succeeded: true, currentWorkspace: workspace))
            XCTAssertTrue(gate.isReady)
            try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)
            XCTAssertEqual(try TripLibraryDocument.read(from: file), TripLibraryDocument())
        }
    }

    func testCorruptLoadAndFailedRetryPreserveOriginalBytes() throws {
        try withFile { file in
            let original = Data("{not valid JSON".utf8)
            try original.write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let first = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertThrowsError(try TripLibraryDocument.read(from: file))
            XCTAssertTrue(gate.finish(first, succeeded: false, currentWorkspace: workspace))
            XCTAssertEqual(gate.phase, .failed)
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)) {
                XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .unreadable)
            }
            XCTAssertTrue(gate.retry(currentWorkspace: workspace))
            let retry = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertFalse(gate.finish(first, succeeded: true, currentWorkspace: workspace))
            XCTAssertThrowsError(try TripLibraryDocument.read(from: file))
            XCTAssertTrue(gate.finish(retry, succeeded: false, currentWorkspace: workspace))
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testClearDuringLoadRejectsLateCompletionWithoutResurrectingFile() throws {
        try withFile { file in
            try TripLibraryDocument().encoded().write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            let loadedBeforeClear = try XCTUnwrap(TripLibraryDocument.read(from: file))
            let originalInvalidation = gate.invalidation
            try gate.clear(currentWorkspace: workspace)
            XCTAssertNotEqual(gate.invalidation, originalInvalidation)
            XCTAssertTrue(gate.isReady)
            if gate.finish(request, succeeded: true, currentWorkspace: workspace) {
                XCTFail("A cleared library accepted its old disk read")
                try gate.persist(loadedBeforeClear, currentWorkspace: workspace)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
    }

    func testClearUnreadableOriginalIsAnExplicitRecoveryPath() throws {
        try withFile { file in
            try Data("broken".utf8).write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertTrue(gate.finish(request, succeeded: false, currentWorkspace: workspace))
            try gate.clear(currentWorkspace: workspace)
            XCTAssertTrue(gate.isReady)
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)
            XCTAssertNotNil(try TripLibraryDocument.read(from: file))
        }
    }

    func testWorkspaceSwitchRejectsCompletionWriteAndClear() throws {
        try withFile { file in
            let original = try TripLibraryDocument().encoded()
            try original.write(to: file)
            let originalWorkspace = UUID()
            let otherWorkspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: originalWorkspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: originalWorkspace))
            XCTAssertFalse(gate.finish(request, succeeded: true, currentWorkspace: otherWorkspace))
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: otherWorkspace)) {
                XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .workspaceChanged)
            }
            XCTAssertThrowsError(try gate.clear(currentWorkspace: otherWorkspace))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testReadySnapshotLosesWritePermissionAfterWorkspaceSwitch() throws {
        try withFile { file in
            let original = try TripLibraryDocument().encoded()
            try original.write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertTrue(gate.finish(request, succeeded: true, currentWorkspace: workspace))
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: UUID()))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }
}
