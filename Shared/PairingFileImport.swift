import Foundation

enum PairingFileImport {
    static let maximumBytes = 1024 * 1024

    static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try excludeFromBackup(directory)
    }

    static func excludeFromBackup(_ url: URL) throws {
        #if canImport(Darwin)
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { return }
        var item = url
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try item.setResourceValues(flags)
        #endif
    }

    /// Only for an asCopy picker callback. Clipboard and Open In URLs may be originals.
    static func withPickerCopy(_ url: URL, in temporaryDirectory: URL, read: (URL) throws -> Void) rethrows {
        let root = temporaryDirectory.resolvingSymlinksInPath().path
        func identity() -> (UInt64, UInt64)? {
            guard url.isFileURL, url.resolvingSymlinksInPath().path.hasPrefix(root + "/"),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let device = attributes[.systemNumber] as? NSNumber,
                  let inode = attributes[.systemFileNumber] as? NSNumber else { return nil }
            return (device.uint64Value, inode.uint64Value)
        }

        let picked = identity()
        defer {
            // The synchronous reader has closed, including on rejected input. Never
            // follow a link or remove a replacement or directory at the old path.
            if let picked, let current = identity(), picked == current {
                _ = unlink(url.path)
            }
        }
        try read(url)
    }

    enum StagingSource: String, CaseIterable {
        case imported = ".pairing-"
        case onDevice = ".on-device-"

        func stagedURL(in directory: URL) -> URL {
            directory.appendingPathComponent(rawValue + UUID().uuidString + ".plist")
        }

        func owns(_ filename: String) -> Bool {
            let suffix = ".plist"
            guard filename.hasPrefix(rawValue), filename.hasSuffix(suffix) else { return false }
            let id = filename.dropFirst(rawValue.count).dropLast(suffix.count)
            return UUID(uuidString: String(id)) != nil
        }
    }

    /// Call only while no native worker can be writing a staged pairing.
    static func removeAbandonedStagingFiles(in directory: URL) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return }
        let contents = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        for item in contents where StagingSource.allCases.contains(where: { $0.owns(item.lastPathComponent) }) {
            guard try item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try manager.removeItem(at: item)
        }
    }

    enum Failure: LocalizedError {
        case invalid, tooLarge
        var errorDescription: String? {
            switch self {
            case .invalid: return "This isn't a valid RPPairing file. Your existing pairing has not changed."
            case .tooLarge: return "Pairing files must be smaller than 1 MB. Your existing pairing has not changed."
            }
        }
    }

    /// A vendor decoder must accept the staged file before the live file changes.
    static func install(_ data: Data, at destination: URL, validate: (URL) throws -> Void) throws {
        guard data.count <= maximumBytes else { throw Failure.tooLarge }
        guard !data.isEmpty,
              let contents = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              contents is [String: Any] else {
            throw Failure.invalid
        }
        let manager = FileManager.default
        let directory = destination.deletingLastPathComponent()
        try prepareDirectory(directory)
        let staged = StagingSource.imported.stagedURL(in: directory)
        defer { try? manager.removeItem(at: staged) }
        #if os(iOS)
        try data.write(to: staged, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: staged, options: .atomic)
        #endif
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staged.path)
        try excludeFromBackup(staged)
        try validate(staged)
        if manager.fileExists(atPath: destination.path) {
            #if os(Linux)
            // swift-corelibs replaceItemAt can remove both files on Linux.
            // Staging and destination share a directory, so rename is atomic.
            guard rename(staged.path, destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            #else
            _ = try manager.replaceItemAt(destination, withItemAt: staged, options: .usingNewMetadataOnly)
            #endif
        } else {
            try manager.moveItem(at: staged, to: destination)
        }
        // Refresh metadata after replacement without reporting a failed import
        // once the validated file is already live.
        try? excludeFromBackup(destination)
    }
}
