import Foundation

/// A setup check opens the developer service without touching the location.
/// It is deliberately separate from an acknowledged location or clear.
enum ConnectionDoctor {
    enum Session: Equatable {
        case readyToCheck, busy, active, interrupted, lost
        case clearing, needsClear, acceptedClear, verifiedClear

        var canProbe: Bool {
            switch self {
            case .readyToCheck, .verifiedClear, .acceptedClear: return true
            default: return false
            }
        }

        var title: String {
            switch self {
            case .readyToCheck: "No active session"
            case .busy: "Connection in use"
            case .active: "Last update accepted"
            case .interrupted: "Session interrupted"
            case .lost: "Connection unverified"
            case .clearing: "Waiting for clear confirmation"
            case .needsClear: "Clear unconfirmed"
            case .acceptedClear: "Clear request accepted"
            case .verifiedClear: "Device reading received"
            }
        }

        var detail: String {
            switch self {
            case .readyToCheck: "The connection check sends no location."
            case .busy: "Wait for the current command to finish."
            case .active: "Your iPhone accepted the last location update. Other apps can show older information."
            case .interrupted: "Elsepin closed during a session. The last simulated location may still be set."
            case .lost: "Check your connection. Your iPhone may still use the last simulated location."
            case .clearing: "Movement has stopped. Your iPhone hasn’t confirmed the clear request yet."
            case .needsClear: "Your location may still be simulated. Check your connection and retry."
            case .acceptedClear: "The phone accepted the request. A fresh device reading has yet to confirm the result."
            case .verifiedClear: "A fresh iPhone reading no longer flags simulation. Other apps may take time to refresh."
            }
        }
    }

    static func session(phase: SessionPhase, hasSession: Bool, busy: Bool, interrupted: Bool,
                        stopping: Bool, needsClear: Bool, acceptedClear: Bool, postClear: PostClearFix) -> Session {
        if stopping { return .clearing }
        if needsClear || postClear == .simulated { return .needsClear }
        if interrupted { return .interrupted }
        if hasSession {
            if phase == .active { return .active }
            if busy || phase == .connecting || phase == .reconnecting { return .busy }
            return .lost
        }
        if busy { return .busy }
        guard acceptedClear else { return .readyToCheck }
        return postClear == .device ? .verifiedClear : .acceptedClear
    }

    /// A single retry is reserved for failures that can plausibly clear on
    /// their own. Never retry a timed-out call still inside the native library.
    static func shouldRetry(_ issue: SetupIssue?, retries: Int, sameConfiguration: Bool,
                            prerequisite: SetupIssue?) -> Bool {
        guard retries == 0, sameConfiguration, prerequisite == nil else { return false }
        switch issue {
        case .tunnelUnavailable, .directWiFiUnavailable, .serviceUnavailable, .wireGuardRoute, .wireGuardNoReply, .clashRoute: return true
        default: return false
        }
    }

    static func shouldRetrySetup(_ issue: SetupIssue?, provider: DevelopmentProvider) -> Bool {
        guard provider.external else { return false }
        switch issue {
        case .tunnelUnavailable: return true
        case .wireGuardRoute, .wireGuardNoReply: return provider == .wireGuard
        case .clashRoute: return provider == .clashMi
        default: return false
        }
    }

    /// This is a local interface hint. It never asserts pairing or sends a
    /// location to see whether a saved trip can resume.
    static func recoveryHint(provider: DevelopmentProvider, available: Bool) -> String {
        if available { return "Wi-Fi detected. Resume when ready." }
        switch provider {
        case .directWiFi: return "Review Direct Wi-Fi before resuming."
        case .wireGuard: return "Check WireGuard before resuming."
        case .clashMi: return "Check Clash Mi before resuming."
        case .localDevVPN: return "Check LocalDevVPN before resuming."
        case .builtIn: return "Check Elsepin VPN before resuming."
        }
    }
}
