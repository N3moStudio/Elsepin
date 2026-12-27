import Foundation

/// Only optional rendering/waiting work. Never changes movement speed, sample
/// cadence, provider verification, connection keep-alives or recovery windows.
enum DisplayEnergyPolicy {
    // Map power saving begins on the map. Welcome always follows Reduce Motion.
    static func welcomeDuration(betweenQuestions: Bool, reduceMotion: Bool, remaining: Double = 1) -> Double? {
        guard !reduceMotion, remaining > 0 else { return nil }
        return (betweenQuestions ? 0.34 : 0.18) * min(1, remaining)
    }

    enum MapPower: Int {
        case followPhone, on, off
        static let key = "locus.mapPower"
        func enabled(systemLowPower: Bool) -> Bool {
            self == .on || (self == .followPhone && systemLowPower)
        }
    }

    static func stopWaitInterval(remaining: Double, foreground: Bool, constrained: Bool) -> Double {
        min(max(0, remaining), foreground ? (constrained ? 2 : 1) : 5)
    }
    static func cameraInterval(lowPower: Bool, thermallyLimited: Bool, reducedResources: Bool = false) -> Double {
        thermallyLimited ? 3 : (lowPower || reducedResources) ? 2 : 1
    }

    /// The joystick shares the map projection with saved pins, even when the
    /// pin layer is off. Settled cameras always get a fresh measurement.
    static func needsLiveProjection(joystickActive: Bool, pinsEnabled: Bool, hasPins: Bool) -> Bool {
        joystickActive || (pinsEnabled && hasPins)
    }
}
