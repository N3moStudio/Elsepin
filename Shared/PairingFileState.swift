import Foundation

/// A file revision is local bookkeeping, never proof of an authenticated connection.
struct PairingFileState {
    enum Status { case missing, unreadable, readable }
    private struct Snapshot: Equatable {
        let status: Status
        var inode: UInt64?
        var size: UInt64?
        var modified: Date?
    }

    private var snapshot = Snapshot(status: .missing)
    private(set) var revision = UUID()
    var status: Status { snapshot.status }

    mutating func refresh(at url: URL, changed: Bool = false, validate: (URL) throws -> Void) {
        let next = Self.inspect(url, validate: validate)
        if changed || next != snapshot { revision = UUID() }
        snapshot = next
    }

    private static func inspect(_ url: URL, validate: (URL) throws -> Void) -> Snapshot {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let count = attributes[.size] as? UInt64, count > 0,
                  count <= UInt64(PairingFileImport.maximumBytes) else {
                return Snapshot(status: .unreadable)
            }
            try validate(url)
            return Snapshot(status: .readable, inode: attributes[.systemFileNumber] as? UInt64,
                            size: count, modified: attributes[.modificationDate] as? Date)
        } catch CocoaError.fileReadNoSuchFile {
            return Snapshot(status: .missing)
        } catch {
            return Snapshot(status: .unreadable)
        }
    }
}
