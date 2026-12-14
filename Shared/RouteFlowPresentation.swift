import Foundation

/// Presentation only: these states never authorize movement or change a draft.
enum RoutePlanningReadiness: Equatable {
    case choosingPlaces, finding, ready, needsDirections, failed

    static func resolve(hasOrigin: Bool, hasDestination: Bool, hasRoute: Bool,
                        isLoading: Bool, hasError: Bool) -> Self {
        if isLoading { return .finding }
        if hasRoute { return .ready }
        guard hasOrigin && hasDestination else { return .choosingPlaces }
        return hasError ? .failed : .needsDirections
    }

    var offersDirections: Bool { self == .failed || self == .needsDirections }

    func guidance(nextRoute: Bool, cyclingUnavailable: Bool) -> String? {
        switch self {
        case .choosingPlaces: return nil
        case .finding: return "Building your preview. No movement has started."
        case .ready: return nextRoute ? "Returns to next-route setup." : nil
        case .failed, .needsDirections:
            return cyclingUnavailable
                ? "Your places are kept. Try a nearby street or path, or retry directions."
                : "Your places are kept. Find directions again or edit a stop."
        }
    }
}

enum RouteJourneyPresentation {
    /// JourneyProgress starts in .moving while the first write is still pending.
    /// Connection evidence takes priority over that optimistic worker state.
    static func subtitle(phase: SessionPhase, state: JourneyState,
                         restored: Bool, recovering: Bool, stop: RouteStop? = nil, remaining: Double = 0) -> String {
        if phase == .stopping { return phase.title }
        if restored { return "Saved route position" }
        if recovering { return "Reconnecting route…" }
        switch phase {
        case .active:
            guard state == .waiting, let stop, remaining.isFinite, remaining > 0 else { return state.title }
            return "\(StopDuration.formatted(ceil(remaining))) left · \(stop.name)"
        case .connecting: return "Starting route…"
        case .reconnecting: return "Checking connection…"
        case .unverified: return "Connection unverified"
        case .disconnected: return "Route interrupted"
        case .idle: return "Route not running"
        case .stopping: return phase.title
        }
    }
}

/// A display-only abbreviation. Keep the original text, exit numbers and
/// qualifiers available to VoiceOver and the full Directions sheet.
struct CompactTurn {
    let label: String
    let symbol: String?

    init(_ original: String) {
        var text = original
        if text.hasPrefix("Turn left onto ") {
            text = "Left on " + text.dropFirst("Turn left onto ".count)
            symbol = "arrow.turn.up.left"
        } else if text.hasPrefix("Turn right onto ") {
            text = "Right on " + text.dropFirst("Turn right onto ".count)
            symbol = "arrow.turn.up.right"
        } else {
            symbol = nil
        }
        for (full, short) in [("Street", "St"), ("Avenue", "Ave"), ("Boulevard", "Blvd"),
                              ("Drive", "Dr"), ("Road", "Rd"), ("Parkway", "Pkwy"), ("Highway", "Hwy")] {
            if text.hasSuffix(" " + full) {
                text = String(text.dropLast(full.count)) + short
                break
            }
        }
        label = text
    }
}
