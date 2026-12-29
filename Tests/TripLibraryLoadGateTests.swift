import XCTest
@testable import SessionPresentation

final class TripLibraryLoadGateTests: XCTestCase {
    func testSavedTripPreparationRejectsCancellationReplacementClearAndWorkspaceSwitch() throws {
        try withFile { file in
            let workspace = UUID(), trip = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            XCTAssertNil(gate.select(trip, currentWorkspace: workspace))
            let read = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertTrue(gate.finish(read, loaded: try TripFileRevision.at(file), currentWorkspace: workspace))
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

    private func storedRoute() -> SavedTrip {
        SavedTrip(name: "Orchard", mode: .walk, speedMPH: 3, smoothMovement: false,
            originName: "One", destinationName: "Two",
            points: [RoutePoint(latitude: 1, longitude: 1), RoutePoint(latitude: 1.001, longitude: 1.001)],
            source: .drawn, instructions: [], stops: [], calculatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            savedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testBoundedSnapshotReadsEveryChunkAndRejectsAReplacementDuringDecode() throws {
        try withFile { file in
            let original = Data(repeating: 0x35, count: 1_048_576) + Data([0x71, 0x72])
            let missing = try TripFileRevision.read(from: file, maximumBytes: original.count) { data, _ in
                XCTFail("Missing files must not enter the decoder")
                return data
            }
            XCTAssertNil(missing)
            try original.write(to: file)
            XCTAssertThrowsError(try TripFileRevision.read(from: file, maximumBytes: original.count - 1) { _, _ in
                XCTFail("The byte cap is checked before decoding")
            })
            let complete = try TripFileRevision.read(from: file, maximumBytes: original.count) { data, revision in
                XCTAssertTrue(revision.matches(file))
                return data
            }
            XCTAssertEqual(complete, original)
            let replacement = Data(repeating: 0x2a, count: original.count)
            XCTAssertThrowsError(try TripFileRevision.read(from: file, maximumBytes: original.count) { data, _ in
                XCTAssertEqual(data, original)
                try replacement.write(to: file, options: .atomic)
                return data
            }) { error in
                XCTAssertEqual(error as? TripLibraryLoadGate.AccessError, .fileChanged)
            }
            XCTAssertEqual(try Data(contentsOf: file), replacement)
        }
    }

    func testValidReplacementBeforeLoadCompletionDoesNotAuthorizeOldSnapshot() throws {
        try withFile { file in
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            try TripLibraryDocument(trips: [storedRoute()]).encoded().write(to: file)
            let old = try TripLibraryDocument.snapshot(from: file)
            let newer = try TripLibraryDocument().encoded()
            try newer.write(to: file, options: .atomic)
            XCTAssertTrue(gate.finish(request, loaded: old.revision, currentWorkspace: workspace))
            XCTAssertEqual(gate.phase, .failed)
            XCTAssertThrowsError(try gate.persist(XCTUnwrap(old.document), currentWorkspace: workspace))
            XCTAssertEqual(try Data(contentsOf: file), newer)
        }
    }

    func testChangedFileCannotLoseItsHistoryAndRetryDoesNotReplayEdit() throws {
        for inPlace in [false, true] {
            try withFile { file in
                let workspace = UUID()
                let time = Date(timeIntervalSince1970: 1_700_000_000)
                let trip = storedRoute()
                var prior = trip
                prior.name = "Before"
                let initial = TripLibraryDocument(trips: [trip], revisions: [TripRevision(replacedAt: time, reason: .name, trip: prior)])
                let original = try initial.encoded()
                try original.write(to: file)
                try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
                let snapshot = try TripLibraryDocument.snapshot(from: file)
                var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
                let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
                XCTAssertTrue(gate.finish(request, loaded: snapshot.revision, currentWorkspace: workspace))
                let selection = try XCTUnwrap(gate.select(trip.id, currentWorkspace: workspace))
                let invalidation = gate.invalidation

                var newer = initial
                newer.trips[0].name = "Pasture"
                prior.name = "Recent"
                newer.revisions = [TripRevision(replacedAt: time, reason: .name, trip: prior)]
                let other = try newer.encoded()
                XCTAssertEqual(original.count, other.count)
                if inPlace {
                    let handle = try FileHandle(forWritingTo: file)
                    try handle.write(contentsOf: other)
                    try handle.close()
                } else {
                    try other.write(to: file, options: .atomic)
                }
                try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
                var draft = trip
                draft.name = "Orchard path"
                let edit = try initial.updating(to: [draft], reason: .name, now: time)
                XCTAssertThrowsError(try gate.persist(edit, currentWorkspace: workspace)) {
                    XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .fileChanged)
                }
                XCTAssertFalse(gate.accepts(selection, currentWorkspace: workspace))
                XCTAssertNotEqual(gate.invalidation, invalidation)
                XCTAssertEqual(gate.phase, .failed)
                XCTAssertEqual(try Data(contentsOf: file), other)
                XCTAssertTrue(gate.retry(currentWorkspace: workspace))
                let reload = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
                let current = try TripLibraryDocument.snapshot(from: file)
                XCTAssertTrue(gate.finish(reload, loaded: current.revision, currentWorkspace: workspace))
                XCTAssertTrue(gate.isReady)
                XCTAssertEqual(try Data(contentsOf: file), other, "A reload cannot replay the rejected edit")
                let latest = try XCTUnwrap(current.document)
                var reviewed = latest.trips[0]
                reviewed.name = draft.name
                let explicit = try latest.updating(to: [reviewed], reason: .name, now: time)
                try gate.persist(explicit, currentWorkspace: workspace)
                XCTAssertEqual(try TripLibraryDocument.read(from: file)?.revisions.map(\.trip.name), ["Pasture", "Recent"])
                let restored = try explicit.restoring(explicit.revisions[0].id, tripID: trip.id, expected: reviewed, now: time)
                try gate.persist(restored, currentWorkspace: workspace)
                XCTAssertEqual(try TripLibraryDocument.read(from: file)?.trips.first?.name, "Pasture")
            }
        }
    }

    func testNewlyPresentDeletedAndCorruptDestinationsRequireReload() throws {
        for scenario in ["appeared", "deleted", "corrupt"] {
            try withFile { file in
                let workspace = UUID()
                let document = TripLibraryDocument(trips: [storedRoute()])
                if scenario != "appeared" { try document.encoded().write(to: file) }
                var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
                let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
                let initial = try TripLibraryDocument.snapshot(from: file)
                XCTAssertTrue(gate.finish(request, loaded: initial.revision, currentWorkspace: workspace))
                switch scenario {
                case "appeared": try document.encoded().write(to: file)
                case "deleted": try FileManager.default.removeItem(at: file)
                default: try Data("not json".utf8).write(to: file)
                }
                let altered = try? Data(contentsOf: file)
                XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)) {
                    XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .fileChanged)
                }
                XCTAssertEqual(try? Data(contentsOf: file), altered)
                XCTAssertThrowsError(try gate.persist(document, currentWorkspace: workspace))
                XCTAssertEqual(try? Data(contentsOf: file), altered)
                try gate.clear(currentWorkspace: workspace)
                try gate.persist(document, currentWorkspace: workspace)
                XCTAssertEqual(try TripLibraryDocument.read(from: file), document)
            }
        }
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
            XCTAssertTrue(gate.finish(request, loaded: try TripFileRevision.at(file), currentWorkspace: workspace))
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
            XCTAssertTrue(gate.finish(first, loaded: nil, currentWorkspace: workspace))
            XCTAssertEqual(gate.phase, .failed)
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: workspace)) {
                XCTAssertEqual($0 as? TripLibraryLoadGate.AccessError, .unreadable)
            }
            XCTAssertTrue(gate.retry(currentWorkspace: workspace))
            let retry = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertFalse(gate.finish(first, loaded: try TripFileRevision.at(file), currentWorkspace: workspace))
            XCTAssertThrowsError(try TripLibraryDocument.read(from: file))
            XCTAssertTrue(gate.finish(retry, loaded: nil, currentWorkspace: workspace))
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
            let snapshot = try TripLibraryDocument.snapshot(from: file)
            let loadedBeforeClear = try XCTUnwrap(snapshot.document)
            let originalInvalidation = gate.invalidation
            try gate.clear(currentWorkspace: workspace)
            XCTAssertNotEqual(gate.invalidation, originalInvalidation)
            XCTAssertTrue(gate.isReady)
            if gate.finish(request, loaded: snapshot.revision, currentWorkspace: workspace) {
                XCTFail("A cleared library accepted its old disk read")
                try gate.persist(loadedBeforeClear, currentWorkspace: workspace)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
    }

    func testClearRejectsUnexpectedDirectoryAndInaccessibleParent() throws {
        try withFile { file in
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let entry = file.appendingPathComponent("Unrelated")
            let bytes = Data("untouched".utf8)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            try bytes.write(to: entry)
            XCTAssertThrowsError(try gate.clear(currentWorkspace: workspace))
            XCTAssertEqual(gate.phase, .failed)
            XCTAssertEqual(try Data(contentsOf: entry), bytes)
            // A plain file in place of a parent can look like an absent path
            // through fileExists. Only a genuine absence is a successful clear.
            var nested = TripLibraryLoadGate(workspaceGeneration: workspace, file: entry.appendingPathComponent("Trips.json"))
            XCTAssertThrowsError(try nested.clear(currentWorkspace: workspace))
            XCTAssertEqual(nested.phase, .failed)
        }
    }

    func testClearUnreadableOriginalIsAnExplicitRecoveryPath() throws {
        try withFile { file in
            try Data("broken".utf8).write(to: file)
            let workspace = UUID()
            var gate = TripLibraryLoadGate(workspaceGeneration: workspace, file: file)
            let request = try XCTUnwrap(gate.begin(currentWorkspace: workspace))
            XCTAssertTrue(gate.finish(request, loaded: nil, currentWorkspace: workspace))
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
            XCTAssertFalse(gate.finish(request, loaded: try TripFileRevision.at(file), currentWorkspace: otherWorkspace))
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
            XCTAssertTrue(gate.finish(request, loaded: try TripFileRevision.at(file), currentWorkspace: workspace))
            XCTAssertThrowsError(try gate.persist(TripLibraryDocument(), currentWorkspace: UUID()))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }
}
