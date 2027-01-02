import Foundation

/// Process-local command gate plus the existing durable unknown-location marker.
/// Termination is not evidence of a clear. UIKit may never deliver its callback.
final class SessionLifetime: @unchecked Sendable {
    private struct Evidence: Equatable {
        var unfinished: Bool
        var stopPending: Bool
    }

    static let shared = SessionLifetime(defaults: .standard,
        markerURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("SessionState/location-may-remain"))
    private let defaults: UserDefaults
    private static let stopKey = "elsepin.explicitStopPending"
    private static let unfinishedKey = "locus.unfinishedSession"
    private let lock = NSLock()
    private var terminating = false
    private var writeToken: UUID?
    private var clearToken: UUID?
    private var paused: PausedRefresh?
    private var firstWriteDeadline: TimeInterval?
    private var autoStopDeadline: Date?
    private var evidence: Evidence
    private let markerURL: URL?
    private let removeMarker: (URL) throws -> Void
    private var markerPersisted = false

    init(defaults: UserDefaults, markerURL: URL? = nil,
         removeMarker: @escaping (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) {
        self.defaults = defaults
        self.markerURL = markerURL
        self.removeMarker = removeMarker
        evidence = Evidence(unfinished: defaults.bool(forKey: Self.unfinishedKey),
                            stopPending: defaults.bool(forKey: Self.stopKey))
        markerPersisted = markerURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    var previousLocationMayRemain: Bool {
        lock.lock(); defer { lock.unlock() }
        return markerPersisted || evidence.unfinished
    }
    /// UserDefaults persists asynchronously. Before the native write, also
    /// acknowledge a tiny file on disk so an abrupt process exit cannot forget
    /// an attempted write. Only the first write in a session performs disk I/O.
    @discardableResult func locationMayRemain() -> Bool {
        let (savedMarker, needsPublication) = lock.withLock {
            let changed = !evidence.unfinished
            evidence.unfinished = true
            return (persistMarkerIfNeeded(), changed || markerURL == nil)
        }
        if needsPublication { publishEvidence() }
        return savedMarker
    }

    // Only called with the command gate held, so a concurrent clear cannot
    // remove or replace the marker while it is being synchronized.
    private func persistMarkerIfNeeded() -> Bool {
        guard let markerURL, !markerPersisted else { return true }
        do {
            try FileManager.default.createDirectory(at: markerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: markerURL, options: .atomic)
            let file = try FileHandle(forWritingTo: markerURL)
            defer { try? file.close() }
            try file.synchronize()
            markerPersisted = true
            return true
        } catch { return false }
    }
    // Check ownership and remove evidence under the same lock. The tokenless
    // path is for a failed opening with proof no location was ever sent.
    @discardableResult func locationCleared(for token: UUID? = nil) -> Bool {
        let cleared = lock.withLock {
            if let token, terminating || token != clearToken { return false }
            if let markerURL, FileManager.default.fileExists(atPath: markerURL.path) {
                do { try removeMarker(markerURL) }
                catch { return false } // A cleanup failure preserves uncertainty on relaunch.
            }
            clearToken = nil
            markerPersisted = false
            evidence = Evidence(unfinished: false, stopPending: false)
            return true
        }
        if cleared {
            publishEvidence()
            defaults.synchronize()
        }
        return cleared
    }

    /// A marker removal can finish just before an abrupt exit while the old
    /// stop flag is still in defaults. Discard that flag only when neither
    /// the marker nor unfinished-session evidence remains.
    @discardableResult func reconcileStopEvidence() -> Bool {
        let changed = lock.withLock {
            guard evidence.stopPending, !markerPersisted, !evidence.unfinished else { return false }
            evidence.stopPending = false
            return true
        }
        if changed {
            publishEvidence()
            defaults.synchronize()
        }
        return changed
    }

    var stopPending: Bool {
        lock.lock(); defer { lock.unlock() }
        return evidence.stopPending
    }

    func beginWrites(deadline: TimeInterval? = nil, autoStop: Date? = nil) -> UUID {
        let token = lock.withLock {
            let token = UUID()
            clearToken = nil
            paused = nil
            firstWriteDeadline = deadline
            autoStopDeadline = autoStop
            writeToken = token
            evidence.stopPending = false
            return token
        }
        publishEvidence()
        return token
    }

    func updateAutoStop(_ deadline: Date?, for token: UUID) {
        lock.lock(); defer { lock.unlock() }
        guard writeToken == token else { return }
        autoStopDeadline = deadline
    }

    // Enforce the limit on the native queue too. A sleeping main actor cannot
    // authorize a late command by delaying its auto-stop task.
    private var beforeAutoStop: Bool { autoStopDeadline.map { Date() < $0 } ?? true }

    // A busy UI may resume seconds after the serial writer accepted a point.
    // Delivering the callback must never reset the evidence clock.
    static func confirmationDate(at acceptedUptime: TimeInterval, now: Date = Date(),
                                 uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Date {
        now.addingTimeInterval(-max(0, uptime - acceptedUptime))
    }

    // Delegate the existing writer slot to a single stationary refresh. Its
    // child token cannot be used after a seek, Resume or return to steering.
    struct PausedRefresh: Sendable {
        enum Owner: Sendable { case pausedRoute, timedStop, arrivedRoute, idleJoystick, heartbeat }
        let id = UUID()
        let owner: Owner
        let interval: TimeInterval
        var lifetime: TimeInterval
        var confirmed: Date
        var next: Date
        var started: Date?
        var attempts = 0
        var admitted = false
        var closing = false
        var failed = false

        func fresh(at now: Date) -> Bool {
            SessionTiming.isFresh(confirmed, now: now, lifetime: lifetime) &&
                (started.map { SessionTiming.isFresh($0, now: now, lifetime: SessionTiming.operationDeadline) } ?? true)
        }
    }

    func pauseWrites(_ token: UUID, confirmed: Date, next: Date, seconds: Int,
                     owner: PausedRefresh.Owner = .pausedRoute) -> UUID? {
        lock.lock(); defer { lock.unlock() }
        guard !terminating, beforeAutoStop, writeToken == token, firstWriteDeadline == nil, paused == nil else { return nil }
        let refresh = PausedRefresh(owner: owner, interval: TimeInterval(SessionTiming.checkSeconds(seconds)),
            lifetime: SessionTiming.evidenceLifetime(checkSeconds: seconds), confirmed: confirmed, next: next)
        guard refresh.fresh(at: Date()) else { return nil }
        paused = refresh
        return refresh.id
    }

    func pausedRefresh(_ id: UUID) -> PausedRefresh? {
        lock.withLock { paused?.id == id ? paused : nil }
    }

    func startRefresh(_ id: UUID, now: Date = Date()) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !terminating, beforeAutoStop, let state = paused, state.id == id,
              !state.closing, !state.failed, state.started == nil,
              state.owner != .heartbeat || state.attempts == 0,
              now >= state.next, state.fresh(at: now) else { return false }
        paused?.started = now
        paused?.attempts += 1
        return true
    }

    // Count only a timely acknowledgement of a write actually admitted by
    // the native queue. A late response cannot revive an expired session.
    func finishRefresh(_ id: UUID, acceptedAt: Date?, invalidated: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let state = paused, state.id == id, let started = state.started else { return false }
        paused?.started = nil
        paused?.admitted = false
        guard !terminating, beforeAutoStop, state.admitted, let acceptedAt, state.fresh(at: acceptedAt) else {
            paused?.failed = state.admitted || !state.closing || !invalidated
            return false
        }
        paused?.confirmed = acceptedAt
        paused?.next = started.addingTimeInterval(state.interval)
        return true
    }

    /// Moving and held writes both renew an active session. An opening or
    /// explicit reconnect starts its own evidence window.
    enum ActiveUpdate: Equatable, Sendable {
        case held, movement

        init?(phase: SessionPhase, refreshHeldPoint: Bool) {
            guard phase == .active else { return nil }
            self = refreshHeldPoint ? .held : .movement
        }
    }

    // Each active update is also a heartbeat. Use the same exclusive admission
    // and native deadlines as a paused refresh without a second refresh loop.
    func beginHeartbeat(_ token: UUID, previous: Date?, seconds: Int, now: Date = Date()) -> UUID? {
        guard let previous,
              let id = pauseWrites(token, confirmed: previous, next: now, seconds: seconds, owner: .heartbeat) else { return nil }
        guard startRefresh(id, now: now) else { releaseRefresh(id); return nil }
        return id
    }

    // A shorter interval applies even while a stationary writer is
    // sleeping, before the UI has delivered the settings change.
    func limitHeartbeat(to seconds: Int) {
        lock.lock(); defer { lock.unlock() }
        guard let state = paused else { return }
        switch state.owner {
        case .pausedRoute: return
        case .heartbeat where state.started == nil: return
        case .heartbeat, .idleJoystick, .timedStop, .arrivedRoute: break
        }
        paused?.lifetime = min(SessionTiming.evidenceLifetime(checkSeconds: seconds), state.lifetime)
    }

    // Decide under the writer lock so a recorded reply cannot race revocation.
    // Only the pending one-shot write may bridge a delayed main-actor callback.
    func heartbeatOrRevoke(_ token: UUID, id: UUID?, previous: Date?, lifetime: TimeInterval,
                           now: Date = Date()) -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard writeToken == token else { return nil }
        if !terminating, beforeAutoStop, let state = paused, id == state.id,
           state.owner == .heartbeat, state.started == nil, !state.failed, !state.closing,
           // Use the policy in force at acceptance for the old evidence.
           // A subsequent cadence change only affects the new stamp's age.
           SessionTiming.isFresh(previous, now: state.confirmed, lifetime: state.lifetime),
           SessionTiming.isFresh(state.confirmed, now: now, lifetime: min(lifetime, state.lifetime)) {
            return state.confirmed
        }
        writeToken = nil
        paused = nil
        return nil
    }

    func closeRefresh(_ id: UUID) {
        lock.withLock { if paused?.id == id { paused?.closing = true } }
    }

    // The route worker joins the refresh before releasing its writer slot.
    func releaseRefresh(_ id: UUID) {
        lock.withLock { if paused?.id == id, paused?.started == nil { paused = nil } }
    }

    private func acceptsWriteLocked(_ token: UUID) -> Bool {
        guard !terminating, beforeAutoStop else { return false }
        if let state = paused {
            return token == state.id && !state.closing && !state.failed && !state.admitted &&
                state.started != nil && state.fresh(at: Date())
        }
        return writeToken == token && (firstWriteDeadline.map { ProcessInfo.processInfo.systemUptime < $0 } ?? true)
    }

    func acceptsWrite(_ token: UUID) -> Bool {
        lock.withLock { acceptsWriteLocked(token) }
    }

    enum WriteAdmission: Equatable {
        case admitted, rejected, evidenceStorage
    }

    /// Called on the serialized writer immediately before the native set.
    /// Admission and durable evidence share one lock: a timeout that revokes
    /// writes never observes an admitted native write without its marker.
    func admitWriteForNativeSet(_ token: UUID) -> WriteAdmission {
        let outcome = lock.withLock { () -> (WriteAdmission, Bool) in
            guard acceptsWriteLocked(token) else { return (.rejected, false) }
            let changed = !evidence.unfinished
            evidence.unfinished = true
            guard persistMarkerIfNeeded() else { return (.evidenceStorage, changed) }
            paused?.admitted = true
            firstWriteDeadline = nil
            return (.admitted, changed || markerURL == nil)
        }
        if outcome.1 { publishEvidence() }
        return outcome.0
    }

    @discardableResult
    func admitWrite(_ token: UUID) -> Bool {
        admitWriteForNativeSet(token) == .admitted
    }

    func revokeWrites(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        if writeToken == token { writeToken = nil; paused = nil }
    }

    func acceptsClear(_ token: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !terminating && clearToken == token
    }

    @discardableResult func requestStop() -> UUID {
        let token = lock.withLock {
            writeToken = nil
            paused = nil
            let token = UUID()
            clearToken = token
            evidence.stopPending = true
            return token
        }
        publishEvidence()
        defaults.synchronize()
        return token
    }

    private func publishEvidence() {
        // UserDefaults can synchronously notify SwiftUI while the caller is on
        // the route worker. An observer may need to read the command gate.
        // Recheck the state after publication to converge if an older writer
        // finished after a newer Stop, clear, or session start.
        while true {
            let snapshot = lock.withLock { evidence }
            if defaults.bool(forKey: Self.unfinishedKey) != snapshot.unfinished {
                defaults.set(snapshot.unfinished, forKey: Self.unfinishedKey)
            }
            if defaults.bool(forKey: Self.stopKey) != snapshot.stopPending {
                if snapshot.stopPending {
                    defaults.set(true, forKey: Self.stopKey)
                } else {
                    defaults.removeObject(forKey: Self.stopKey)
                }
            }
            if lock.withLock({ evidence == snapshot }) { return }
        }
    }

    var acceptsCommands: Bool {
        lock.lock(); defer { lock.unlock() }
        return !terminating
    }

    /// Closes queued/new commands without blocking a vendor call already in flight.
    /// Closing the process preserves the user’s last location intent.
    func beginTermination() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !terminating else { return false }
        terminating = true
        paused = nil
        return true
    }
}

/// Workspace-specific evidence. A restored coordinate never grants a live status.
struct LastAcceptedLocation: Codable {
    var point: RoutePoint
    var acceptedAt: Date

    static let key = "elsepin.lastAcceptedLocation"

    static func load(from defaults: UserDefaults) -> Self? {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.point.isValid else { return nil }
        return value
    }

    func save(in defaults: UserDefaults) {
        guard point.isValid, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// Wall-clock schedule for a single continuous session. Pausing a route,
/// changing pins or reconnecting never extends the selected time limit.
struct SessionSafety: Codable, Equatable {
    static let autoStopOptions = [0, 60, 120, 180, 240, 300]
    static let checkInOptions = [30, 60, 120, 180, 240, 300]
    static let storageKey = "locus.sessionSafety"
    static let nextLimitKey = "shift.nextSessionLimit"

    // A recurring legacy preference cannot express whether its owner intended
    // to arm the next session. Preserve only an existing live schedule.
    static func nextLimit(in defaults: UserDefaults) -> Int {
        defaults.removeObject(forKey: "locus.autoStopMinutes")
        return limitMinutes(defaults.integer(forKey: nextLimitKey))
    }

    static func setNextLimit(_ minutes: Int, in defaults: UserDefaults) {
        let value = limitMinutes(minutes)
        if value == 0 { defaults.removeObject(forKey: nextLimitKey) }
        else { defaults.set(value, forKey: nextLimitKey) }
    }

    static func checkInMinutes(_ value: Int) -> Int {
        if value == 15 { return 30 }
        return checkInOptions.contains(value) ? value : 60
    }
    static func limitMinutes(_ value: Int) -> Int { autoStopOptions.contains(value) ? value : 0 }

    let start: Date
    private(set) var limit: Int
    private(set) var interval: Int
    private(set) var next: Date
    private(set) var due = false
    var spacing: TimeInterval { TimeInterval(interval * 60) }
    var deadline: Date? { limit == 0 ? nil : start.addingTimeInterval(TimeInterval(limit * 60)) }
    var wake: Date { min(deadline ?? next, next) }

    init(start: Date, reminderMinutes: Int, autoStopMinutes: Int) {
        self.start = start
        limit = Self.limitMinutes(autoStopMinutes)
        interval = Self.checkInMinutes(reminderMinutes)
        next = start.addingTimeInterval(TimeInterval(interval * 60))
    }

    /// Never let a late settings change erase an already expired deadline.
    /// Coalesce all missed reminders into a single in-app check-in.
    mutating func shouldStop(at now: Date, reminderMinutes: Int, autoStopMinutes: Int) -> Bool {
        if let deadline, now >= deadline { return true }
        limit = Self.limitMinutes(autoStopMinutes)
        if let deadline, now >= deadline { return true }
        if next <= now {
            due = true
            let steps = floor(now.timeIntervalSince(next) / spacing) + 1
            next = next.addingTimeInterval(steps * spacing)
        }
        if interval != Self.checkInMinutes(reminderMinutes) {
            interval = Self.checkInMinutes(reminderMinutes)
            next = now.addingTimeInterval(spacing)
        }
        return false
    }

    func pendingCheckIns(at now: Date) -> [Date] {
        guard let deadline else { return [] }
        return (0..<10).map { next.addingTimeInterval(Double($0) * spacing) }
            .filter { $0 > now && $0 < deadline }
    }

    mutating func acknowledge() { due = false }

    func persist(in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }
    static func restore(from defaults: UserDefaults) -> Self? {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              autoStopOptions.contains(value.limit), checkInOptions.contains(value.interval),
              value.start.timeIntervalSinceReferenceDate.isFinite, value.next.timeIntervalSinceReferenceDate.isFinite
        else { return nil }
        return value
    }
}

/// Submit from the main actor in event order. Each request waits for the
/// previous one to finish, including asynchronous notification center replies.
/// Cleanup always runs, even when a newer schedule supersedes a pending one.
@MainActor
final class NotificationWorkQueue {
    private var tail: Task<Void, Never>?
    private var schedules: [String: Task<Void, Never>] = [:]

    @discardableResult
    func enqueue(replacing identifier: String? = nil,
                 _ work: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        if let identifier { cancel(identifier) }
        let task = Task.detached(priority: .userInitiated) { [previous = tail] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await work()
        }
        if let identifier { schedules[identifier] = task }
        tail = task
        return task
    }

    func cancel(_ identifier: String) {
        schedules.removeValue(forKey: identifier)?.cancel()
    }

    // Removing notifications can block in a synchronous system call. Keep
    // that wait off both the main thread and Swift's cooperative thread pool.
    nonisolated static func remove(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                work()
                continuation.resume()
            }
        }
    }

    nonisolated static func interval(until deadline: Date, now: Date = Date()) -> TimeInterval {
        max(1, deadline.timeIntervalSince(now))
    }
}

/// A post-clear sample is separate from the transport result. Never infer what
/// another app displays from a coordinate or distance to the simulated point.
enum PostClearFix: Equatable {
    case unknown, device, simulated

    static func classify(after clear: Date, timestamp: Date, now: Date,
                         accuracy: Double, simulated: Bool?, accessory: Bool?) -> Self {
        guard timestamp > clear, timestamp <= now, now.timeIntervalSince(timestamp) < 15,
              accuracy.isFinite, accuracy >= 0, accessory == false, let simulated else { return .unknown }
        return simulated ? .simulated : .device
    }
}
