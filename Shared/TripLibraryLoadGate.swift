import Foundation

/// A load belongs to one captured workspace and one request. Neither an old
/// completion nor a placeholder empty list may authorize a disk write.
struct TripLibraryLoadGate {
    enum Phase: Equatable { case loading, ready, failed }
    enum AccessError: Error, Equatable { case workspaceChanged, loading, unreadable }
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
    mutating func finish(_ completed: Request, succeeded: Bool, currentWorkspace: UUID) -> Bool {
        guard currentWorkspace == workspaceGeneration, completed == request else { return false }
        request = nil
        phase = succeeded ? .ready : .failed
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

    /// Authorization precedes encoding and any filesystem mutation. Keep the
    /// destination captured here; never resolve the active workspace mid-write.
    func persist(_ document: TripLibraryDocument, currentWorkspace: UUID) throws {
        try requireWritable(currentWorkspace: currentWorkspace)
        let data = try document.encoded()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Explicit user-confirmed clearing is allowed even for unreadable/loading
    /// storage. Invalidate the old result first, including if deletion fails.
    mutating func clear(currentWorkspace: UUID) throws {
        guard currentWorkspace == workspaceGeneration else { throw AccessError.workspaceChanged }
        cancelSelection()
        request = nil
        invalidation = UUID()
        phase = .failed
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        phase = .ready
    }
}
