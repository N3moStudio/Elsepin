import Foundation

struct RouteManeuverAnchor: Codable, Equatable {
    let metres: Double
    let point: RoutePoint

    func matches(_ track: RouteTrack, endingAt end: Double) -> Bool {
        metres.isFinite && metres > 0 && metres <= track.length && metres <= end
            && point.isValid && point.distance(to: track.point(at: metres)) <= 1
    }
}

enum RouteManeuverAvailability: Equatable {
    enum Reason: String, Equatable {
        case routeStart, noTurn, missingAnchor, unverifiedAnchor

        var title: String {
            self == .routeStart ? "Start of route" : "No jump point for this instruction"
        }
    }

    case available(RouteManeuverAnchor)
    case unavailable(Reason)

    var anchor: RouteManeuverAnchor? {
        guard case .available(let anchor) = self else { return nil }
        return anchor
    }

    var diagnosticCode: String {
        switch self {
        case .available: return "available"
        case .unavailable(let reason): return reason.rawValue
        }
    }
}

/// Verifies each MapKit step in travel order, including steps without instruction
/// text. An intersection may appear several times on the same route.
struct RouteStepGeometry {
    enum Match: String { case matched, emptyStep, invalidDistance, missingShape, discontinuity, earlierGap }

    let track: RouteTrack
    private var vertex: Int? = 0
    private(set) var lastMatch: Match?

    init(track: RouteTrack) { self.track = track }

    mutating func consume(_ shape: [RoutePoint], reportedDistance: Double) -> ClosedRange<Double>? {
        guard let start = vertex else { lastMatch = .earlierGap; return nil }
        guard reportedDistance.isFinite, reportedDistance >= 0 else {
            vertex = nil; lastMatch = .invalidDistance; return nil
        }
        guard let first = shape.first else {
            lastMatch = reportedDistance == 0 ? .emptyStep : .missingShape
            if reportedDistance != 0 { vertex = nil }
            return nil
        }
        vertex = nil
        lastMatch = .discontinuity
        guard first.isValid, track.points[start].distance(to: first) <= 1 else { return nil }
        var index = start
        var previous = first
        for next in shape.dropFirst() {
            guard next.isValid else { return nil }
            let length = previous.distance(to: next)
            let expected = track.cumulative[index] + length
            // All source vertices survive route sampling. Limit the search to
            // this segment's length so a later visit cannot satisfy a mismatch.
            let tolerance = max(1, length * 0.0001)
            while index + 1 < track.points.count,
                  abs(track.cumulative[index + 1] - expected) < abs(track.cumulative[index] - expected) {
                index += 1
            }
            guard abs(track.cumulative[index] - expected) <= tolerance,
                  track.points[index].distance(to: next) <= 1 else { return nil }
            previous = next
        }
        guard index != start || reportedDistance <= 1 else { return nil }
        vertex = index
        lastMatch = .matched
        return track.cumulative[start]...track.cumulative[index]
    }
}

enum TurnJumpLead {
    static let range = 2...8
    static let defaultSeconds = 4
    static let defaultsKey = "locus.turnJumpLeadSeconds"

    static func bounded(_ seconds: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, seconds))
    }

    static func stored(in defaults: UserDefaults) -> Int {
        bounded(defaults.object(forKey: defaultsKey) as? Int ?? defaultSeconds)
    }
}

/// Each review starts on Auto. These intervals are inputs to the playback
/// model, never a promise of wall-clock time or a persisted preference.
enum TurnApproach: String, CaseIterable {
    case closer = "Closer"
    case auto = "Auto"
    case farther = "Farther back"

    var seconds: Int {
        switch self {
        case .closer: 2
        case .auto: 4
        case .farther: 8
        }
    }

    /// Keep enough room after the preceding maneuver or stop to avoid
    /// replaying it. On short blocks preserve three distinct approaches.
    func target(candidate: Double, after boundary: Double, turn: Double) -> Double? {
        guard candidate.isFinite, boundary.isFinite, turn.isFinite, boundary >= 0,
              turn > boundary, candidate >= 0, candidate < turn else { return nil }
        let fraction: Double
        switch self {
        case .closer: fraction = 0.3
        case .auto: fraction = 0.6
        case .farther: fraction = 0.9
        }
        return max(candidate, turn - (turn - boundary) * fraction)
    }
}
