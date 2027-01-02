import Foundation

/// A visible map may use foreground location. Only a confirmed, still-running
/// session owns the background keep-alive; changing tabs must not release it.
enum LocationTrackingDemand: Equatable {
    case stopped, map, session

    static func resolve(appActive: Bool, mapVisible: Bool, sessionKeepsAlive: Bool) -> Self {
        if sessionKeepsAlive { return .session }
        return appActive && mapVisible ? .map : .stopped
    }
}

/// Shared by the app and its Live Activity. A successful command is evidence of
/// the developer session only; it cannot verify what Find My or Life360 displays.
enum SessionPhase: String, Codable, Hashable {
    case idle, connecting, active, reconnecting, stopping, unverified, disconnected

    /// A restored trip has a separate checkpoint review. Retry must never replace
    /// a pending clear or interrupt a healthy session.
    /// Reconnect resends the last target. A completed one-time pin has no
    /// standing target to resend even though its status becomes unverified.
    func allowsReconnect(hasSession: Bool, pendingClear: Bool, restoredTrip: Bool, hasTarget: Bool,
                         oneShotAccepted: Bool = false) -> Bool {
        (self == .disconnected || self == .unverified) && hasSession && !pendingClear &&
            !restoredTrip && hasTarget && !oneShotAccepted
    }

    func allowsTunnelAddressChange(sessionRequested: Bool, commandPending: Bool) -> Bool {
        // An unverified session may still have a working connection to clear.
        !commandPending && (!sessionRequested || self == .disconnected)
    }

    var title: String {
        switch self {
        case .idle: return "No active session"
        case .connecting: return "Connecting"
        case .active: return "Location update sent"
        case .reconnecting: return "Checking connection"
        case .stopping: return "Stopping session"
        case .unverified: return "Status unverified"
        case .disconnected: return "Location update failed"
        }
    }

    var symbol: String {
        switch self {
        case .idle: return "location.circle"
        case .connecting, .reconnecting: return "arrow.triangle.2.circlepath"
        case .active: return "paperplane.fill"
        case .stopping: return "stop.circle"
        case .unverified: return "questionmark.circle.fill"
        case .disconnected: return "exclamationmark.triangle.fill"
        }
    }

    func presented(isStale: Bool) -> SessionPhase {
        guard isStale else { return self }
        switch self {
        case .active, .connecting, .reconnecting, .stopping: return .unverified
        default: return self
        }
    }

    var explanation: String {
        switch self {
        case .idle: return "Choose a place on the map."
        case .connecting: return "Opening the developer connection."
        case .active: return "Your phone accepted the last update. Check other apps separately."
        case .reconnecting: return "Waiting for a fresh location update."
        case .stopping: return "Waiting for iOS to clear the simulation."
        case .unverified: return "Open Elsepin to check. Location may still be simulated."
        case .disconnected: return "Simulation may remain. Open Elsepin to retry or stop."
        }
    }
}

/// While the paused writer owns the point, the monitor can sleep past the
/// next refresh. Once that writer has joined, reconsider the original due date.
@MainActor
final class SessionMonitorSchedule {
    var pausedRefreshID: UUID?
    private let released = RouteWakeSignal()

    func wait(for delay: TimeInterval) async throws {
        if pausedRefreshID == nil {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        } else {
            await released.wait(after: released.revision, timeout: delay)
        }
        try Task.checkCancellation()
    }

    // Pause and Skip wait while paused leave the confirmed point unchanged.
    // Closing its writer here would make renewal depend on a UI wake-up.
    func stopWaitChanged(paused: Bool, in gate: SessionLifetime) {
        guard !paused, let id = pausedRefreshID, gate.pausedRefresh(id)?.owner == .timedStop else { return }
        gate.closeRefresh(id)
    }

    func releasePausedRefresh(_ id: UUID, in gate: SessionLifetime) {
        guard pausedRefreshID == id else { return }
        // Stop can revoke the writer before its final callback. Retire only
        // that monitor entry, never a replacement or a write still in flight.
        if let refresh = gate.pausedRefresh(id) {
            guard refresh.closing, refresh.started == nil else { return }
            gate.releaseRefresh(id)
        }
        pausedRefreshID = nil
        released.signal()
    }
}

enum SessionTiming {
    static let refreshInterval: TimeInterval = 5
    static let evidenceLifetime: TimeInterval = 12
    static let operationDeadline: TimeInterval = 12
    static let defaultCheckSeconds = 10
    static func checkSeconds(_ value: Int) -> Int { min(15, max(3, value)) }
    static func evidenceLifetime(checkSeconds: Int) -> TimeInterval {
        TimeInterval(Self.checkSeconds(checkSeconds)) + 7
    }

    /// A held location uses the selected refresh cadence, without one-second polling.
    /// Wake sooner for command/evidence deadlines or a due helper check.
    static func monitorDelay(now: Date, fast: Bool, refreshAt: Date?, evidenceAt: Date?,
                             operationAt: Date?, helperAt: Date?, interval: TimeInterval = refreshInterval) -> TimeInterval {
        let ceiling: TimeInterval = fast ? 1 : interval
        if let refreshAt, refreshAt <= now { return 0.01 }
        let future = [refreshAt, evidenceAt, operationAt, helperAt].compactMap { $0 }
            .map { $0.timeIntervalSince(now) }.filter { $0 > 0 }
        return max(0.01, min(ceiling, future.min() ?? ceiling))
    }

    static func isFresh(_ date: Date?, now: Date = Date(), lifetime: TimeInterval = evidenceLifetime) -> Bool {
        guard let date else { return false }
        let age = now.timeIntervalSince(date)
        return age >= 0 && age < lifetime
    }
}

struct SessionSnapshot: Codable, Hashable {
    var phase: SessionPhase
    var startedAt: Date
    var lastConfirmedAt: Date?
    var expiresAt: Date?
    var place: String?
    var lowPower: Bool
    var journey: JourneyActivity? = nil
    // Optional fields allow an extension to decode activities from older builds.
    var islandPlace: String? = nil
    var lockScreenShowsProgress: Bool? = nil
    var islandShowsProgress: Bool? = nil
    var islandShowsTimer: Bool? = nil
    var remoteFindMy: RemoteFindMyActivity? = nil
    var connectionCheckSeconds: Int? = nil
    var visualStyle: String? = nil
    var iconDesign: String? = nil
    var remoteLife360: RemoteFindMyActivity? = nil
    var pairing: PairingActivity? = nil

    func visibleJourney(onIsland: Bool, at now: Date, systemIsStale: Bool = false) -> JourneyActivity? {
        let enabled = onIsland ? islandShowsProgress : lockScreenShowsProgress
        return enabled == false ? nil : presentedJourney(at: now, systemIsStale: systemIsStale)
    }

    func presentedPhase(at now: Date, systemIsStale: Bool = false) -> SessionPhase {
        let lifetime = connectionCheckSeconds.map { SessionTiming.evidenceLifetime(checkSeconds: $0) } ?? SessionTiming.evidenceLifetime
        let evidenceMissing = phase == .active && !SessionTiming.isFresh(lastConfirmedAt, now: now, lifetime: lifetime)
        return phase.presented(isStale: evidenceMissing || systemIsStale || expiresAt.map { now >= $0 } == true)
    }

    func presentedJourney(at now: Date, systemIsStale: Bool = false) -> JourneyActivity? {
        presentedPhase(at: now, systemIsStale: systemIsStale) == .active ? journey : nil
    }

    var explanation: String { phase.explanation }

    /// Names can occur twice in ActivityKit's 4 KB payload. A single Unicode
    /// grapheme can contain arbitrarily many combining scalars.
    static func activityName(_ name: String?) -> String? {
        guard let name else { return nil }
        var result = ""
        var budget = 192
        for character in name.prefix(96) {
            let size = String(character).utf8.count
            guard size <= budget else { break }
            result.append(character)
            budget -= size
        }
        return result.isEmpty ? nil : result
    }
}

/// A user label belongs to one confirmed spot, never to the moving dot forever.
/// This value is deliberately not persisted in preferences, recents, or trips.
struct SessionSpotName: Equatable {
    static let nearbyMetres = 5.0
    let name: String
    let point: RoutePoint

    init?(_ text: String, at point: RoutePoint) {
        let clean = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard point.isValid, !clean.isEmpty else { return nil }
        name = String(clean.prefix(60))
        self.point = point
    }

    func display(at current: RoutePoint) -> String? {
        guard current.isValid else { return nil }
        return point.distance(to: current) <= Self.nearbyMetres ? name : nil
    }

    static func preferredPlaceLabel(at point: RoutePoint, explicit: [Self],
                                    route: [(point: RoutePoint, name: String)], exactSaved: String?,
                                    exactRemembered: String? = nil, allowsNearby: Bool = true) -> String? {
        if let exact = explicit.first(where: { $0.point == point }) { return exact.name }
        if let exact = route.first(where: { $0.point == point }) { return exact.name }
        if let exactSaved { return exactSaved }
        if let exactRemembered { return exactRemembered }
        guard allowsNearby else { return nil }
        if let nearby = explicit.lazy.compactMap({ $0.display(at: point) }).first { return nearby }
        return route.first(where: { $0.point.distance(to: point) <= nearbyMetres })?.name
    }
}
