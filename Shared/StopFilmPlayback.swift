import Foundation

/// One local viewing record per film and workspace. Elapsed wall time never
/// unlocks Skip. Only the player's end notification may finish a viewing.
struct StopFilmPlayback {
    private static let key = "elsepin.stopFilm.daisies.v1.completed"
    private let defaults: UserDefaults
    let canSkip: Bool
    private var lastTime: TimeInterval = 0
    private var lastProgress: TimeInterval?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        canSkip = defaults.bool(forKey: Self.key)
    }

    mutating func stalled(at time: TimeInterval, uptime: TimeInterval, playing: Bool) -> Bool {
        guard playing else { lastProgress = nil; return false }
        if lastProgress == nil || (time.isFinite && time > lastTime) {
            lastProgress = uptime
            if time.isFinite { lastTime = time }
        }
        return uptime - (lastProgress ?? uptime) >= 4
    }

    func reachedEnd(at time: TimeInterval, duration: TimeInterval, visible: Bool) {
        guard visible, duration.isFinite, duration > 0, time.isFinite,
              abs(duration - time) < 0.15 else { return }
        defaults.set(true, forKey: Self.key)
    }
}
