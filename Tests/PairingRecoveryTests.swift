import Foundation
import XCTest
@testable import SessionPresentation

final class PairingRecoveryTests: XCTestCase {
    private func sample(_ number: Int) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["sample": number], format: .binary, options: 0)
    }

    private func fixture() throws -> PairingRecovery {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let storage = PairingRecovery(live: root.appendingPathComponent("sample.plist"))
        try storage.replace(with: sample(1), preserveCurrent: false) { _ in }
        XCTAssertFalse(storage.hasCopy)
        return storage
    }

    func testRepeatedReplacementsKeepOriginalAcrossRelaunchAndExplicitRestore() throws {
        let f = try fixture()
        for n in [2, 3] {
            try f.replace(with: sample(n), preserveCurrent: true) { _ in }
            XCTAssertEqual(try Data(contentsOf: f.live), try sample(n))
            XCTAssertEqual(try Data(contentsOf: f.previous), try sample(1))
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: f.previous.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        #if canImport(Darwin)
        XCTAssertEqual(try f.previous.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        #endif
        let reopened = PairingRecovery(live: f.live)
        try reopened.restore { _ in }
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(1))
        XCTAssertTrue(reopened.hasCopy)
        try reopened.discardCopy()
        XCTAssertFalse(reopened.hasCopy)
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(1))
    }

    func testRejectingEitherCandidateOrBackupKeepsOriginal() throws {
        let f = try fixture()
        for rejected in [1, 2] {
            let invalid = try sample(rejected)
            XCTAssertThrowsError(try f.replace(with: sample(2), preserveCurrent: true) { url in
                if try Data(contentsOf: url) == invalid { throw PairingFileImport.Failure.invalid }
            })
            XCTAssertEqual(try Data(contentsOf: f.live), try sample(1))
            XCTAssertFalse(f.hasCopy)
        }
    }

    func testUnexpectedDirectoryAtRecoveryPathProtectsBothLocations() throws {
        let f = try fixture()
        try FileManager.default.createDirectory(at: f.previous, withIntermediateDirectories: false)
        let unrelated = f.previous.appendingPathComponent("unrelated")
        try sample(3).write(to: unrelated)
        XCTAssertThrowsError(try f.replace(with: sample(2), preserveCurrent: true) { _ in })
        XCTAssertThrowsError(try f.removeAll())
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(1))
        XCTAssertEqual(try Data(contentsOf: unrelated), try sample(3))
    }

    func testCorruptRegularCopyIsRebuiltFromLiveBeforeCommittingReplacement() throws {
        let f = try fixture()
        let invalid = try sample(9)
        let validate: (URL) throws -> Void = { url in
            if try Data(contentsOf: url) == invalid { throw PairingFileImport.Failure.invalid }
        }
        try f.replace(with: sample(2), preserveCurrent: true, validate: validate)
        try invalid.write(to: f.previous)
        XCTAssertFalse(f.canRestore(validate: validate))
        XCTAssertThrowsError(try f.replace(with: invalid, preserveCurrent: true, validate: validate))
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(2))
        XCTAssertEqual(try Data(contentsOf: f.previous), invalid)
        try f.replace(with: sample(3), preserveCurrent: true, validate: validate)
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(3))
        XCTAssertEqual(try Data(contentsOf: f.previous), try sample(2))
        XCTAssertTrue(f.canRestore(validate: validate))
        try f.restore(validate: validate)
        XCTAssertFalse(f.canRestore(validate: validate))
        XCTAssertTrue(f.hasCopy)
        try f.replace(with: sample(4), preserveCurrent: true, validate: validate)
        XCTAssertTrue(f.canRestore(validate: validate))
        XCTAssertEqual(try Data(contentsOf: f.previous), try sample(2))
    }

    func testBadRestoreLeavesLivePairingAndResetRemovesBoth() throws {
        let f = try fixture()
        try f.replace(with: sample(2), preserveCurrent: true) { _ in }
        XCTAssertThrowsError(try f.restore { _ in throw PairingFileImport.Failure.invalid })
        XCTAssertEqual(try Data(contentsOf: f.live), try sample(2))
        try f.removeAll()
        try f.removeAll()
        XCTAssertFalse(f.hasCopy)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.live.path))
    }
}
