import Combine
import Foundation

@MainActor
final class TripRecoveryStore: ObservableObject {
    struct PauseIdentity: Equatable {
        let worker: UUID
        let route: UUID
        let linkedTrip: UUID?
    }

    var resumePolicy: TripResumePolicy { TripResumePolicy(defaults: AppDataWorkspace.defaults, validation: validation) }
    // Recheck progress and limits. Reuse only bounds from the same validated trip.
    var validatedCheckpoint: TripCheckpoint? {
        guard let checkpoint, validation.accepts(checkpoint) else { return nil }
        return checkpoint
    }
    @Published private(set) var checkpoint: TripCheckpoint?
    @Published private(set) var error: String?
    @Published var enabled = AppDataWorkspace.defaults.object(forKey: "locus.tripRecovery") as? Bool ?? true {
        didSet {
            guard !reloadingWorkspace else { return }
            AppDataWorkspace.defaults.set(enabled, forKey: "locus.tripRecovery")
            if !enabled { discard() }
        }
    }
    private let queue = DispatchQueue(label: "locus.trip-checkpoint", qos: .utility)
    private static let pauseRefreshInterval: TimeInterval = 300
    private var savedPause: PauseIdentity?
    private var validation = TripCheckpoint.ValidationCache()
    // A pending or failed write, reload or discard invalidates the last pause.
    private var revision = UUID() {
        didSet { savedPause = nil }
    }
    private var lastWrite = Date.distantPast
    private var file: URL { AppDataWorkspace.file("TripCheckpoint.json") }
    private let pending = DispatchGroup()
    private var reloadingWorkspace = false

    init() { reloadWorkspace() }
    func finishPendingWrites() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            pending.notify(queue: queue) { continuation.resume() }
        }
    }
    func reloadWorkspace() {
        revision = UUID(); checkpoint = nil; error = nil; lastWrite = .distantPast
        validation = .init()
        reloadingWorkspace = true
        enabled = AppDataWorkspace.defaults.object(forKey: "locus.tripRecovery") as? Bool ?? true
        reloadingWorkspace = false
        guard enabled, AppDataWorkspace.defaults.bool(forKey: "locus.checkpointAvailable"), FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationRecoveryTrace.active?.beganRead()
            #endif
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= LibraryBackup.maximumBytes else { throw BackupError.tooLarge }
            let value = try JSONDecoder().decode(TripCheckpoint.self, from: Data(contentsOf: file))
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationRecoveryTrace.active?.didDecode(bytes: size)
            #endif
            guard validation.accepts(value) else { throw BackupError.invalid }
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationRecoveryTrace.active?.didValidate()
            #endif
            checkpoint = value
        } catch { self.error = "The saved trip checkpoint couldn't be read. Your saved library is unaffected." }
    }

    func resolveLegacyLink(in trips: [SavedTrip]) {
        checkpoint?.resolveLegacyLink(in: trips)
    }

    /// The interrupted route can be bookmarked before Resume. Publish the link
    /// immediately for Resume, then save it on the normal, ordered writer for
    /// relaunch. A bookmark cannot renew timestamps or grant recovery consent.
    func linkInterruptedTrip(to id: UUID, replacing previousID: UUID?) {
        guard enabled, var saved = validatedCheckpoint, saved.libraryID == previousID,
              previousID != id else { return }
        saved.trip.id = id
        saved.linkedToLibrary = true
        checkpoint = saved
        persist(saved, unchanged: false, pauseID: nil)
    }

    func shouldSave(force: Bool, now: Date = Date()) -> Bool {
        guard enabled else { return false }
        if force || now.timeIntervalSince(lastWrite) >= 10 { return true }
        // Throttle duplicate checks too, without letting them delay the refresh.
        guard savedPause != nil, let checkpoint else { return false }
        return now.timeIntervalSince(checkpoint.savedAt) >= Self.pauseRefreshInterval
    }

    private func matchesSavedPause(_ value: TripCheckpoint, pauseID: PauseIdentity?) -> Bool {
        guard let pauseID, savedPause == pauseID, var previous = checkpoint,
              value.savedAt >= previous.savedAt,
              value.savedAt.timeIntervalSince(previous.savedAt) < Self.pauseRefreshInterval,
              value.confirmedAt >= previous.confirmedAt, value.confirmedAt <= value.savedAt,
              value.trip.savedAt >= previous.trip.savedAt, value.trip.savedAt.timeIntervalSinceReferenceDate.isFinite
        else { return false }
        // Only timestamps and the generated ID of an unlinked plan may differ
        // from the validated checkpoint. Compare all route and stop data.
        previous.savedAt = value.savedAt
        previous.confirmedAt = value.confirmedAt
        previous.trip.savedAt = value.trip.savedAt
        if pauseID.linkedTrip == nil { previous.trip.id = value.trip.id }
        return previous == value
    }

    func save(_ value: TripCheckpoint, resumeAutomatically: Bool, pauseID: PauseIdentity?, force: Bool) {
        guard enabled else { return }
        let unchanged = !force && !resumeAutomatically && matchesSavedPause(value, pauseID: pauseID)
        guard unchanged || validation.accepts(value) else { return }
        resumePolicy.setAllowed(resumeAutomatically)
        lastWrite = Date()
        persist(value, unchanged: unchanged, pauseID: resumeAutomatically ? nil : pauseID)
    }

    private func persist(_ value: TripCheckpoint, unchanged: Bool, pauseID: PauseIdentity?) {
        let token = UUID()
        revision = token
        let file = file
        let workspace = AppDataWorkspace.shared.context
        let pending = pending; pending.enter()
        queue.async { [weak self] in
            do {
                var isDirectory: ObjCBool = false
                let reuse = unchanged && workspace.defaults.bool(forKey: "locus.checkpointAvailable")
                    && FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory)
                    && !isDirectory.boolValue
                if !reuse {
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    var protected = file
                    var values = URLResourceValues(); values.isExcludedFromBackup = true
                    try protected.setResourceValues(values)
                }
                Task { @MainActor [weak self] in
                    defer { pending.leave() }
                    guard let self, self.revision == token else { return }
                    self.savedPause = pauseID
                    guard !reuse else { return }
                    if !workspace.defaults.bool(forKey: "locus.checkpointAvailable") {
                        workspace.defaults.set(true, forKey: "locus.checkpointAvailable")
                    }
                    // A late callback must preserve the link resolved during its write.
                    var committed = value
                    if value.linkedToLibrary == nil, self.checkpoint?.trip.id == value.trip.id {
                        committed.linkedToLibrary = self.checkpoint?.linkedToLibrary
                    }
                    self.checkpoint = committed
                    if self.error != nil { self.error = nil }
                }
            } catch {
                Task { @MainActor [weak self] in
                    defer { pending.leave() }
                    guard let self, self.revision == token else { return }
                    self.error = "Couldn't save the latest recovery point. Movement can continue, but recovery may use an older point."
                }
            }
        }
    }
    func discard() {
        resumePolicy.setAllowed(false)
        AppDataWorkspace.defaults.set(false, forKey: "locus.checkpointAvailable")
        revision = UUID()
        checkpoint = nil
        validation = .init()
        let file = file
        let token = revision
        let pending = pending; pending.enter()
        queue.async { [weak self] in
            do {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                Task { @MainActor [weak self] in
                    defer { pending.leave() }
                    guard self?.revision == token else { return }; self?.error = nil
                }
            } catch {
                Task { @MainActor [weak self] in
                    defer { pending.leave() }
                    guard self?.revision == token else { return }
                    self?.error = "Couldn't remove the saved recovery point. Try again in Trip recovery."
                }
            }
        }
    }

    func resetAll() async throws {
        resumePolicy.setAllowed(false)
        // A barrier on the same queue waits out earlier saves before removing their output.
        revision = UUID()
        let file = file
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        checkpoint = nil; error = nil; lastWrite = .distantPast
        validation = .init()
        AppDataWorkspace.defaults.removeObject(forKey: "locus.checkpointAvailable")
    }
}
