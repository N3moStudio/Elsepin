import Foundation

/// Main-actor-owned in the app. Intent is separate from checkpoint writes so an
/// explicit Pause/Stop revokes auto-resume even if a queued file save is unfinished.
final class TripResumePolicy {
    private let defaults: UserDefaults
    private let key = "locus.tripRecoveryAutoResume"
    private var validation: TripCheckpoint.ValidationCache
    init(defaults: UserDefaults, validation: TripCheckpoint.ValidationCache = .init()) {
        self.defaults = defaults
        self.validation = validation
    }
    // Only the terminating process can establish that no write was in flight.
    // A kill between a native write and its acknowledgement leaves this absent.
    private let settledExitKey = "elsepin.settledRouteExit"

    func recordSettledExit(_ point: RoutePoint) {
        guard point.isValid, let data = try? JSONEncoder().encode(point) else { return }
        defaults.set(data, forKey: settledExitKey)
    }

    func consumeSettledExit() -> RoutePoint? {
        defer { defaults.removeObject(forKey: settledExitKey) }
        guard let data = defaults.data(forKey: settledExitKey),
              let point = try? JSONDecoder().decode(RoutePoint.self, from: data), point.isValid else { return nil }
        return point
    }

    func setAllowed(_ allowed: Bool) {
        // Recheck the current value, including after reset or a consumed attempt.
        if defaults.bool(forKey: key) != allowed { defaults.set(allowed, forKey: key) }
    }

    func isEligible(_ checkpoint: TripCheckpoint?, now: Date = Date()) -> Bool {
        guard defaults.bool(forKey: key), let checkpoint, validation.accepts(checkpoint) else { return false }
        let age = now.timeIntervalSince(checkpoint.savedAt)
        return age >= 0 && age <= 24 * 60 * 60
    }

    func takeAttempt(_ checkpoint: TripCheckpoint?, now: Date = Date(),
                     foreground: Bool, wifi: Bool, paired: Bool, busy: Bool) -> Bool {
        guard foreground, wifi, paired, !busy, isEligible(checkpoint, now: now) else { return false }
        // Consume before connecting. Failure/relaunch cannot cause a retry loop.
        // Only confirmed playback checkpoints can re-arm automatic recovery.
        setAllowed(false)
        return true
    }
}
