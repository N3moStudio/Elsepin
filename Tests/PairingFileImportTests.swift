import XCTest
@testable import SessionPresentation

final class PairingFileImportTests: XCTestCase {
    private func destination() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("pairing.plist")
    }
    private func plist(_ value: String) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["fixture": value], format: .xml, options: 0)
    }
    func testRejectedCandidateNeverReplacesExistingPairingAndIsRemoved() throws {
        let url = try destination(), old = try plist("old"), candidate = try plist("candidate")
        try old.write(to: url)
        XCTAssertThrowsError(try PairingFileImport.install(candidate, at: url) { staged in
            XCTAssertEqual(try Data(contentsOf: staged), candidate)
            XCTAssertEqual(try Data(contentsOf: url), old)
            throw PairingFileImport.Failure.invalid
        })
        XCTAssertEqual(try Data(contentsOf: url), old)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["pairing.plist"])
    }
    func testValidatedCandidateInstallsAndReplaces() throws {
        let url = try destination()
        for content in ["first", "second"] {
            let data = try plist(content)
            try PairingFileImport.install(data, at: url) { XCTAssertEqual(try Data(contentsOf: $0), data) }
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
    }

    func testPickerCopyRemovedAfterReaderClosesOnAcceptanceAndRejection() throws {
        let original = try destination()
        let temporary = original.deletingLastPathComponent().appendingPathComponent("tmp")
        let copy = temporary.appendingPathComponent("picked.plist")
        let manager = FileManager.default
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false)
        let data = try plist("source")
        try data.write(to: original)
        for rejected in [false, true] {
            try manager.copyItem(at: original, to: copy)
            var closed = false
            do {
                try PairingFileImport.withPickerCopy(copy, in: temporary) { url in
                    let reader = try FileHandle(forReadingFrom: url)
                    defer {
                        XCTAssertTrue(manager.fileExists(atPath: copy.path))
                        XCTAssertNoThrow(try reader.close())
                        closed = true
                    }
                    XCTAssertEqual(try reader.readToEnd(), data)
                    if rejected { throw PairingFileImport.Failure.invalid }
                }
                XCTAssertFalse(rejected)
            } catch PairingFileImport.Failure.invalid {
                XCTAssertTrue(rejected)
            }
            XCTAssertTrue(closed)
            XCTAssertFalse(manager.fileExists(atPath: copy.path))
            XCTAssertEqual(try Data(contentsOf: original), data)
        }
    }

    func testPickerKeepsOriginalsLinksDirectoriesAndReplacements() throws {
        let root = try destination().deletingLastPathComponent()
        let temporary = root.appendingPathComponent("tmp")
        let sibling = root.appendingPathComponent("tmp-other")
        let original = sibling.appendingPathComponent("original.plist")
        let link = temporary.appendingPathComponent("link.plist")
        let escape = temporary.appendingPathComponent("escape")
        let folder = temporary.appendingPathComponent("folder")
        let copy = temporary.appendingPathComponent("copy.plist")
        let data = try plist("source")
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try manager.createDirectory(at: sibling, withIntermediateDirectories: false)
        try data.write(to: original)
        try data.write(to: copy)
        try manager.createSymbolicLink(at: link, withDestinationURL: copy)
        try manager.createSymbolicLink(at: escape, withDestinationURL: sibling)
        for url in [original, link, folder, escape.appendingPathComponent(original.lastPathComponent)] {
            PairingFileImport.withPickerCopy(url, in: temporary) { XCTAssertEqual($0, url) }
            XCTAssertTrue(manager.fileExists(atPath: url.path))
        }
        let replacement = try plist("replacement")
        try PairingFileImport.withPickerCopy(copy, in: temporary) {
            try replacement.write(to: $0, options: .atomic)
        }
        XCTAssertEqual(try Data(contentsOf: copy), replacement)
        XCTAssertEqual(try Data(contentsOf: original), data)
    }

    #if canImport(Darwin)
    func testExistingPairingDirectoryStagesAndReplacementAreExcludedFromBackup() throws {
        func excluded(_ url: URL) throws -> Bool? {
            try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        let live = try destination()
        let directory = live.deletingLastPathComponent()
        let legacy = try plist("legacy")
        try legacy.write(to: live)
        try PairingFileImport.prepareDirectory(directory)
        try PairingFileImport.excludeFromBackup(live)
        XCTAssertEqual(try excluded(directory), true)
        XCTAssertEqual(try excluded(live), true)
        XCTAssertEqual(try Data(contentsOf: live), legacy)
        let replacement = try plist("replacement")
        try PairingFileImport.install(replacement, at: live) { stage in
            XCTAssertEqual(try excluded(stage), true)
            XCTAssertEqual(try Data(contentsOf: live), legacy)
        }
        XCTAssertEqual(try excluded(live), true)
        XCTAssertEqual(try Data(contentsOf: live), replacement)
    }
    #endif

    func testMalformedArrayAndOversizeInputCannotReachVendorDecoder() throws {
        let url = try destination(), old = try plist("old")
        try old.write(to: url)
        let array = try PropertyListSerialization.data(fromPropertyList: ["not a pairing"], format: .xml, options: 0)
        for data in [Data(), Data("<?xml <plist broken".utf8), array, Data(repeating: 0, count: PairingFileImport.maximumBytes + 1)] {
            XCTAssertThrowsError(try PairingFileImport.install(data, at: url) { _ in XCTFail("Invalid input reached vendor decoder") })
            XCTAssertEqual(try Data(contentsOf: url), old)
        }
    }

    func testSweepRemovesOnlyAbandonedPairingStages() throws {
        let livePairing = try destination()
        let directory = livePairing.deletingLastPathComponent()
        let importedStage = PairingFileImport.StagingSource.imported.stagedURL(in: directory)
        let onDeviceStage = PairingFileImport.StagingSource.onDevice.stagedURL(in: directory)
        let unrelatedFile = directory.appendingPathComponent(".pairing-note.plist")
        let unrelatedDirectory = PairingFileImport.StagingSource.imported.stagedURL(in: directory)
        let data = try plist("pairing")
        for file in [livePairing, importedStage, onDeviceStage, unrelatedFile] {
            try data.write(to: file)
        }
        try FileManager.default.createDirectory(at: unrelatedDirectory, withIntermediateDirectories: false)

        try PairingFileImport.removeAbandonedStagingFiles(in: directory)
        try PairingFileImport.removeAbandonedStagingFiles(in: directory)

        XCTAssertEqual(try Data(contentsOf: livePairing), data)
        XCTAssertEqual(try Data(contentsOf: unrelatedFile), data)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelatedDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: importedStage.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: onDeviceStage.path))
    }
}
