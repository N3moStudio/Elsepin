import Foundation

/// Keep one original file across any number of unverified replacements.
/// All calls are serialized by PairingStore. No backup URLs leave the store.
struct PairingRecovery {
    let live: URL
    var previous: URL { live.deletingLastPathComponent().appendingPathComponent(".previous-pairing.plist") }
    private var manager: FileManager { .default }
    var hasCopy: Bool { manager.fileExists(atPath: previous.path) }

    private func bytes(_ url: URL) throws -> Data {
        let attributes = try manager.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? UInt64, size <= UInt64(PairingFileImport.maximumBytes)
        else { throw PairingFileImport.Failure.invalid }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: PairingFileImport.maximumBytes + 1) ?? Data()
    }

    func replace(with data: Data, preserveCurrent: Bool, validate: (URL) throws -> Void) throws {
        try PairingFileImport.install(data, at: live) { staged in
            try validate(staged)
            // A failed copy must abort the replacement before touching the live file.
            if preserveCurrent {
                if hasCopy {
                    // Do not risk the live pairing if a prior copy is unreadable.
                    _ = try bytes(previous)
                    try validate(previous)
                } else {
                    try PairingFileImport.install(bytes(live), at: previous, validate: validate)
                }
            }
        }
    }

    func restore(validate: (URL) throws -> Void) throws {
        try PairingFileImport.install(bytes(previous), at: live, validate: validate)
    }

    private func removeFile(_ url: URL) throws {
        // Never recursively delete an unexpected directory at a file path.
        guard unlink(url.path) == 0 || errno == ENOENT else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func discardCopy() throws { try removeFile(previous) }

    func removeAll() throws {
        try discardCopy()
        try removeFile(live)
    }
}
