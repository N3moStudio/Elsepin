import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The snapshot is tied to the inode we read, not whichever file happens
/// to occupy the same path when a background read eventually returns.
enum TripFileRevision: Equatable, Sendable {
    struct Stamp: Equatable, Sendable {
        let device, inode: UInt64
        let size: Int64
        let mode: mode_t
        let modified, modifiedNS: Int
    }

    case missing
    case file(Stamp, changed: Int, changedNS: Int)

    private init(_ info: stat) throws {
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { throw CocoaError(.fileReadCorruptFile) }
        #if canImport(Darwin)
        let modified = info.st_mtimespec, changed = info.st_ctimespec
        #else
        let modified = info.st_mtim, changed = info.st_ctim
        #endif
        let stamp = Stamp(device: UInt64(truncatingIfNeeded: info.st_dev), inode: UInt64(info.st_ino),
                          size: Int64(info.st_size), mode: info.st_mode,
                          modified: modified.tv_sec, modifiedNS: modified.tv_nsec)
        self = .file(stamp, changed: changed.tv_sec, changedNS: changed.tv_nsec)
    }

    static func at(_ file: URL) throws -> Self {
        var value = stat()
        guard lstat(file.path, &value) == 0 else {
            if errno == ENOENT { return .missing }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return try Self(value)
    }

    static func of(_ handle: FileHandle) throws -> Self {
        var value = stat()
        guard fstat(handle.fileDescriptor, &value) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return try Self(value)
    }

    /// Read up to the size bound even when a read returns a partial chunk.
    /// A decoded Library or checkpoint belongs only to this exact file version.
    static func read<Value>(from file: URL, maximumBytes: Int,
                            decode: (Data, Self) throws -> Value) throws -> Value? {
        let revision = try TripFileRevision.at(file)
        guard case .file(let stamp, _, _) = revision else { return nil }
        guard stamp.size >= 0, stamp.size <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard try TripFileRevision.of(handle) == revision else { throw TripLibraryLoadGate.AccessError.fileChanged }
        var data = Data()
        data.reserveCapacity(Int(stamp.size))
        while data.count <= maximumBytes {
            let length = min(1_048_576, maximumBytes + 1 - data.count)
            guard let chunk = try handle.read(upToCount: length), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count == stamp.size else { throw TripLibraryLoadGate.AccessError.fileChanged }
        let value = try decode(data, revision)
        guard try TripFileRevision.of(handle) == revision, revision.matches(file) else {
            throw TripLibraryLoadGate.AccessError.fileChanged
        }
        return value
    }

    func matches(_ file: URL) -> Bool {
        (try? Self.at(file)) == self && (self == .missing || access(file.path, R_OK) == 0)
    }
}

/// A load belongs to one captured workspace and one request. Neither an old
/// completion nor a placeholder empty list may authorize a disk write.
struct TripLibraryLoadGate {
    enum Phase: Equatable { case loading, ready, failed }
    enum AccessError: Error, Equatable { case workspaceChanged, loading, unreadable, fileChanged, commitUnverified }
    struct Request: Equatable, Sendable {
        fileprivate let id = UUID()
        fileprivate let workspaceGeneration: UUID
    }
    struct Selection: Equatable, Sendable {
        let tripID: UUID
        fileprivate let id = UUID()
    }

    let workspaceGeneration: UUID
    let file: URL
    private(set) var phase = Phase.loading
    private(set) var invalidation = UUID()
    private var request: Request?
    private(set) var selection: Selection?
    private var revision: TripFileRevision?
    // Shared by independent gates in this process. Keep encoding, I/O of
    // the staged bytes and any UI work outside this short commit window.
    private static let commitLock = NSLock()

    /// Reselecting the same trip is still a new request. A late result must
    /// never take the place of a newer tap, even when both IDs match.
    mutating func select(_ tripID: UUID, currentWorkspace: UUID) -> Selection? {
        guard isReady, currentWorkspace == workspaceGeneration else { return nil }
        let next = Selection(tripID: tripID)
        selection = next
        return next
    }

    mutating func cancelSelection() { selection = nil }

    func accepts(_ request: Selection, currentWorkspace: UUID) -> Bool {
        isReady && currentWorkspace == workspaceGeneration && request == selection
    }

    init(workspaceGeneration: UUID, file: URL) {
        self.workspaceGeneration = workspaceGeneration
        self.file = file
    }

    mutating func begin(currentWorkspace: UUID) -> Request? {
        guard currentWorkspace == workspaceGeneration, phase == .loading, request == nil else { return nil }
        let next = Request(workspaceGeneration: workspaceGeneration)
        request = next
        return next
    }

    @discardableResult
    mutating func finish(_ completed: Request, loaded: TripFileRevision?, currentWorkspace: UUID) -> Bool {
        guard currentWorkspace == workspaceGeneration, completed == request else { return false }
        request = nil
        revision = loaded.flatMap { $0.matches(file) ? $0 : nil }
        phase = revision == nil ? .failed : .ready
        return true
    }

    @discardableResult
    mutating func retry(currentWorkspace: UUID) -> Bool {
        guard currentWorkspace == workspaceGeneration, phase == .failed else { return false }
        request = nil
        invalidation = UUID()
        phase = .loading
        return true
    }

    var isReady: Bool { phase == .ready }

    func requireWritable(currentWorkspace: UUID) throws {
        guard currentWorkspace == workspaceGeneration else { throw AccessError.workspaceChanged }
        switch phase {
        case .loading: throw AccessError.loading
        case .failed: throw AccessError.unreadable
        case .ready: return
        }
    }

    // Check before preparing side effects such as a Recently Deleted entry.
    @discardableResult
    mutating func verify(currentWorkspace: UUID) throws -> TripFileRevision {
        try requireWritable(currentWorkspace: currentWorkspace)
        guard let revision, revision.matches(file) else { throw conflict() }
        return revision
    }

    /// Stage protected bytes in the same container and check again immediately
    /// before replacement. Only explicit clearing may ignore a changed revision.
    mutating func persist(_ document: TripLibraryDocument, currentWorkspace: UUID) throws {
        let expected = try verify(currentWorkspace: currentWorkspace)
        let data = try document.encoded()
        let directory = file.deletingLastPathComponent()
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        #if canImport(Darwin)
        let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: file, create: true)
        #else
        let staging = directory.appendingPathComponent(".trips-" + UUID().uuidString)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        #endif
        defer { try? manager.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(file.lastPathComponent)
        try data.write(to: staged, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        let handle = try FileHandle(forReadingFrom: staged)
        defer { try? handle.close() }
        guard case .file(let stagedStamp, _, _) = try TripFileRevision.of(handle) else {
            throw CocoaError(.fileWriteUnknown)
        }
        Self.commitLock.lock()
        defer { Self.commitLock.unlock() }
        guard expected.matches(file) else { throw conflict() }
        if expected == .missing {
            // Exclusive creation also closes the last check-to-rename gap
            // when a previously absent destination has just appeared.
            #if canImport(Darwin)
            let status = renamex_np(staged.path, file.path, UInt32(RENAME_EXCL))
            #else
            let status = link(staged.path, file.path)
            if status == 0 { _ = unlink(staged.path) }
            #endif
            if status != 0 {
                if errno == EEXIST { throw conflict() }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } else if rename(staged.path, file.path) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        // A rename can update ctime. The open handle still belongs to our
        // committed file, even if another writer has since replaced the path.
        guard let committed = try? TripFileRevision.of(handle), case .file(let installed, _, _) = committed,
              installed == stagedStamp, committed.matches(file) else { throw conflict(.commitUnverified) }
        revision = committed
    }

    private mutating func conflict(_ error: AccessError = .fileChanged) -> AccessError {
        cancelSelection()
        invalidation = UUID()
        revision = nil
        phase = .failed
        return error
    }

    /// Explicit user-confirmed clearing is allowed even for unreadable/loading
    /// storage. Invalidate the old result first, including if deletion fails.
    mutating func clear(currentWorkspace: UUID) throws {
        guard currentWorkspace == workspaceGeneration else { throw AccessError.workspaceChanged }
        cancelSelection()
        request = nil
        invalidation = UUID()
        revision = nil
        phase = .failed
        Self.commitLock.lock()
        defer { Self.commitLock.unlock() }
        // Remove only the Library file. Never recurse into a directory
        // at this path or mistake an inaccessible parent for an empty library.
        if unlink(file.path) != 0, errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        revision = .missing
        phase = .ready
    }
}
