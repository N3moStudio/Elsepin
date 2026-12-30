import Foundation

/// Route history can contain 100,000 points. Keep the payload out of preferences.
final class RecentRouteStore {
    static let relativePath = "RecentRouteHistory/RecentRoutes.json"
    static let completedPath = "RecentRouteHistory/CompletedTrips.json"
    private static let legacyKey = "locus.recentRoutes"
    private static let legacyAvailableKey = "locus.recentRoutesAvailable"
    private static let queue = DispatchQueue(label: "locus.recent-routes", qos: .utility)
    private let workspace: AppDataWorkspace
    // Only accessed on Self.queue. Keep a retry receipt solely for a failed
    // local save whose previous rows could still be verified on disk.
    private final class Writes: @unchecked Sendable {
        var pending: (generation: UUID, original: Data?, proposed: [RecentRoute])?
        // A failed read has no writable revision. A missing file is a valid
        // first-save revision and must still be missing when we commit.
        var source: (generation: UUID, revision: TripFileRevision?)?
        func didWrite(in context: AppDataWorkspace.Context) {
            source = (context.generation, try? TripFileRevision.at(context.file(RecentRouteStore.relativePath)))
            pending = nil
        }
    }
    private let writes = Writes()

    init(workspace: AppDataWorkspace = .shared) {
        self.workspace = workspace
    }

    func load(onFailure: () -> Void = {}) -> [RecentRoute] {
        let context = workspace.context
        let result: [RecentRoute]? = Self.queue.sync {
            writes.pending = nil
            writes.source = (context.generation, nil)
            let file = context.file(Self.relativePath)
            if FileManager.default.fileExists(atPath: file.path) {
                guard let snapshot = try? TripFileRevision.read(from: file, maximumBytes: LibraryBackup.maximumBytes,
                    decode: { data, revision in (try JSONDecoder().decode([RecentRoute].self, from: data), revision) })
                else { return nil }
                writes.source = (context.generation, snapshot.1)
                Self.removeLegacyKeys(from: context.defaults)
                return snapshot.0
            }
            let defaults = context.defaults
            let legacy = defaults.data(forKey: Self.legacyKey)
            guard defaults.object(forKey: Self.legacyAvailableKey) != nil || defaults.object(forKey: Self.legacyKey) != nil else {
                guard TripFileRevision.missing.matches(file) else { return nil }
                writes.source = (context.generation, .missing)
                return []
            }
            // Keep a readable legacy copy if the migration cannot write its replacement.
            if defaults.bool(forKey: Self.legacyAvailableKey), let legacy, let routes = Self.decode(legacy) {
                try? Self.write(legacy, to: context)
                writes.didWrite(in: context)
                return routes
            }
            // Only an explicit legacy clear permits us to remove the old bytes.
            guard defaults.object(forKey: Self.legacyAvailableKey) as? Bool == false else { return nil }
            try? Self.write(Data("[]".utf8), to: context)
            writes.didWrite(in: context)
            return []
        }
        guard let result else { onFailure(); return [] }
        return result
    }

    func save(_ routes: [RecentRoute], replacing previous: [RecentRoute]? = nil,
              onConflict: @escaping @MainActor () -> Void = {}) {
        let context = workspace.context
        let commit: @Sendable () -> Void = { [writes] in
            let held = writes.pending?.generation == context.generation ? writes.pending : nil
            do {
                if let held {
                    guard previous == held.proposed else { return }
                    writes.pending = (context.generation, held.original, routes)
                }
                let encoded = try Self.encode(routes)
                if let held, try Self.readForDeletion(in: context) != held.original { return }
                if held == nil {
                    let current: Bool
                    if let source = writes.source, source.generation == context.generation {
                        current = source.revision?.matches(context.file(Self.relativePath)) == true
                    } else if let existing = try Self.readForDeletion(in: context) {
                        // A new store can be given an existing list before its
                        // first load. Verify that list before replacing it.
                        current = previous != nil && Self.decode(existing) == previous
                    } else {
                        current = context.defaults.object(forKey: Self.legacyKey) == nil &&
                            context.defaults.object(forKey: Self.legacyAvailableKey) == nil
                    }
                    guard current else {
                        DispatchQueue.main.async { onConflict() }
                        return
                    }
                }
                try Self.write(encoded, to: context)
                writes.didWrite(in: context)
            } catch {
                guard !routes.isEmpty, held == nil, let previous else { return }
                // A missing, corrupt or different prior visit list is never
                // permission to overwrite it. Absence is valid for first save.
                do {
                    let original = try Self.readForDeletion(in: context)
                    if let original {
                        guard Self.decode(original) == previous else { return }
                    } else {
                        guard previous.isEmpty, context.defaults.object(forKey: Self.legacyKey) == nil,
                              context.defaults.object(forKey: Self.legacyAvailableKey) == nil else { return }
                    }
                    writes.pending = (context.generation, original, routes)
                } catch { return }
            }
        }
        // Retention can prune all rows. Keep that write synchronous, but
        // do not bypass a pending conflict via the explicit user-clear path.
        if routes.isEmpty { Self.queue.sync(execute: commit) }
        else { Self.queue.async(execute: commit) }
    }

    func clear() throws {
        let context = workspace.context
        // Wait out earlier saves and atomically replace their payload. The empty
        // file also prevents legacy fallback if the app exits during cleanup.
        try Self.queue.sync {
            try Self.write(Data("[]".utf8), to: context)
            writes.didWrite(in: context)
        }
    }

    // A failed opt-out must survive relaunch, re-enabling and settings-only
    // resets. Never infer opt-out from an unregistered UserDefaults.bool.
    private static let pendingKey = "locus.recentHistoryClearPending"
    var hasPendingClear: Bool { workspace.context.defaults.bool(forKey: Self.pendingKey) }

    /// Only invoked for explicit opt-out or an outstanding opt-out cleanup.
    func clearForOptOut(in context: AppDataWorkspace.Context) throws {
        try Self.queue.sync {
            guard context.generation == workspace.context.generation else { throw CancellationError() }
            writes.pending = nil
            var failure: Error?
            do {
                let file = context.file(Self.relativePath)
                let size = try Self.regularFileSize(file)
                // A successful clear leaves an atomic [] tombstone. A missing
                // file needs one only when legacy history could reappear.
                let empty = Data("[]".utf8)
                if size == 2, (try? Data(contentsOf: file)) == empty {
                    Self.removeLegacyKeys(from: context.defaults)
                } else if size != nil || context.defaults.object(forKey: Self.legacyKey) != nil ||
                          context.defaults.object(forKey: Self.legacyAvailableKey) != nil {
                    try Self.write(empty, to: context)
                }
            } catch { failure = error }
            do {
                let file = context.file(Self.completedPath)
                if try Self.regularFileSize(file) != nil { try FileManager.default.removeItem(at: file) }
            } catch { failure = error }
            let pending = context.defaults.bool(forKey: Self.pendingKey)
            if let failure {
                if !pending { context.defaults.set(true, forKey: Self.pendingKey) }
                throw failure
            }
            writes.didWrite(in: context)
            if pending { context.defaults.removeObject(forKey: Self.pendingKey) }
        }
    }

    private static func regularFileSize(_ file: URL) throws -> Int? {
        // fileExists reports false for an unreadable directory too.
        do {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize else { throw CocoaError(.fileReadUnknown) }
            return size
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    /// Wait for earlier saves and prepare both JSON operations off the main actor.
    /// Rebase on a newer list only while the same visit still exists. A newly
    /// opened route can have the same trip ID but a different visit time.
    @MainActor
    func remove(_ visit: RecentRoute, in context: AppDataWorkspace.Context,
                current: () -> [RecentRoute]?, publish: ([RecentRoute]) -> Void) async throws {
        func activeRows() -> [RecentRoute]? {
            guard !Task.isCancelled, context.generation == workspace.context.generation,
                  !hasPendingClear else { return nil }
            return current()
        }
        while let snapshot = activeRows(), let index = snapshot.firstIndex(of: visit) {
            guard snapshot.filter({ $0.id == visit.id }).count == 1 else { throw CocoaError(.fileReadCorruptFile) }
            var rows = snapshot
            rows.remove(at: index)
            let remaining = rows
            let prepared = await Task.detached(priority: .userInitiated) { [writes] in
                let (original, pending) = try Self.queue.sync { (try Self.readForDeletion(in: context), writes.pending) }
                if let pending, pending.generation == context.generation {
                    guard pending.proposed == snapshot, pending.original == original else { throw CocoaError(.fileReadCorruptFile) }
                } else {
                    guard original.flatMap(Self.decode) == snapshot else { throw CocoaError(.fileReadCorruptFile) }
                }
                return (original, try Self.encode(remaining))
            }.result
            guard let latest = activeRows() else { return }
            guard latest == snapshot else { continue }
            let (original, replacement) = try prepared.get()
            // No suspension between checking current state, replacing the
            // verified file and updating the owner. Never publish on failure.
            try Self.queue.sync {
                guard try Self.readForDeletion(in: context) == original else { throw CocoaError(.fileReadCorruptFile) }
                try Self.write(replacement, to: context)
                writes.didWrite(in: context)
            }
            publish(remaining)
            return
        }
    }

    private static func readForDeletion(in context: AppDataWorkspace.Context) throws -> Data? {
        let file = context.file(relativePath)
        guard let size = try regularFileSize(file) else { return nil }
        guard size > 0, size <= LibraryBackup.maximumBytes else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var data = Data()
        data.reserveCapacity(size)
        while data.count <= size {
            guard let part = try handle.read(upToCount: min(1_048_576, size + 1 - data.count)), !part.isEmpty else { break }
            data.append(part)
        }
        guard data.count == size else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    func finishPendingWrites() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Self.queue.async { continuation.resume() }
        }
    }

    /// Dev Mode seeds its unpublished workspace before activating it.
    static func seed(_ routes: [RecentRoute], in context: AppDataWorkspace.Context) throws {
        try write(encode(routes), to: context)
    }

    private static func encode(_ routes: [RecentRoute]) throws -> Data {
        let data = try JSONEncoder().encode(routes)
        guard data.count <= LibraryBackup.maximumBytes else { throw BackupError.tooLarge }
        return data
    }

    private static func decode(_ data: Data) -> [RecentRoute]? {
        guard data.count <= LibraryBackup.maximumBytes else { return nil }
        return try? JSONDecoder().decode([RecentRoute].self, from: data)
    }

    /// Completed trips share the protected, backup-excluded directory and
    /// serial queue. Clearing and Dev Mode transitions drain earlier writes.
    static func loadCompleted(in context: AppDataWorkspace.Context) throws -> [CompletedTrip] {
        try queue.sync { try readCompleted(in: context) }
    }

    private static func readCompleted(in context: AppDataWorkspace.Context) throws -> [CompletedTrip] {
        try TripFileRevision.read(from: context.file(completedPath), maximumBytes: 524_288) { data, _ in
            try JSONDecoder().decode([CompletedTrip].self, from: data)
        } ?? []
    }

    static func saveCompleted(_ trips: [CompletedTrip], in context: AppDataWorkspace.Context,
                              onFailure: @escaping @MainActor () -> Void) {
        queue.async {
            do {
                // A new arrival or a retention pass cannot authorize erasing
                // an unreadable summary file. Explicit Clear remains available.
                _ = try readCompleted(in: context)
                try writeCompleted(trips, in: context)
            } catch { DispatchQueue.main.async { onFailure() } }
        }
    }

    /// Explicit deletions must succeed before the UI reports removal.
    static func replaceCompleted(_ trips: [CompletedTrip], in context: AppDataWorkspace.Context) throws {
        try queue.sync { try writeCompleted(trips, in: context) }
    }

    private static func writeCompleted(_ trips: [CompletedTrip], in context: AppDataWorkspace.Context) throws {
        if trips.isEmpty {
            let file = context.file(completedPath)
            if try regularFileSize(file) != nil { try FileManager.default.removeItem(at: file) }
            return
        }
        let data = try JSONEncoder().encode(trips)
        guard data.count <= 524_288 else { throw BackupError.tooLarge }
        try write(data, to: context, path: completedPath)
    }

    private static func write(_ data: Data, to context: AppDataWorkspace.Context, path: String = relativePath) throws {
        let file = context.file(path)
        var folder = file.deletingLastPathComponent()
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if !manager.fileExists(atPath: folder.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
            // Demo activation creates its workspace. A queued stale write must
            // never recreate that workspace after Dev Mode removes it.
            try manager.createDirectory(at: folder, withIntermediateDirectories: context.id == nil)
        }
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        try folder.setResourceValues(resource)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        if path == relativePath { removeLegacyKeys(from: context.defaults) }
    }

    private static func removeLegacyKeys(from defaults: UserDefaults) {
        for key in [legacyKey, legacyAvailableKey] where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }
}
