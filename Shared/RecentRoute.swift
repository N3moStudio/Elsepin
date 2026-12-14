import Foundation

/// History is optional, local-only and bounded independently of the saved library.
struct RecentRoute: Codable, Identifiable, Equatable {
    var trip: SavedTrip
    var visitedAt: Date
    var id: UUID { trip.id }

    private func isRetained(_ retention: RecentHistoryRetention, at now: Date) -> Bool {
        visitedAt.timeIntervalSince1970.isFinite && visitedAt <= now && retention.keeps(visitedAt: visitedAt, now: now)
    }

    /// Only for in-memory entries already admitted by kept(_:retention:enabled:now:).
    /// On foreground refresh, only the clock and the privacy settings can have changed.
    static func pruningValidated(_ values: [Self], retention: RecentHistoryRetention, enabled: Bool, now: Date = Date()) -> [Self] {
        guard enabled else { return [] }
        return values.filter { $0.isRetained(retention, at: now) }
    }

    static func kept(_ values: [Self], retention: RecentHistoryRetention, enabled: Bool, now: Date = Date()) -> [Self] {
        guard enabled else { return [] }
        return bounded(values.sorted { $0.visitedAt > $1.visitedAt }.filter {
            $0.isRetained(retention, at: now) && $0.trip.isValid
        })
    }

    /// Both the new snapshot and the in-memory list have passed validation.
    /// Reopening a route must not rebuild all the other recent tracks.
    static func insertingValidated(_ value: Self, into existing: [Self], retention: RecentHistoryRetention,
                                   enabled: Bool, now: Date = Date()) -> [Self] {
        bounded(pruningValidated([value] + existing, retention: retention, enabled: enabled, now: now))
    }

    private static func bounded(_ values: [Self]) -> [Self] {
        var ids = Set<UUID>()
        var pointCount = 0
        return Array(values.filter {
            guard ids.insert($0.id).inserted, pointCount + $0.trip.points.count <= 100_000 else { return false }
            pointCount += $0.trip.points.count
            return true
        }.prefix(10))
    }
}

/// Each completed run has its own identity. The summary cannot reconstruct a
/// route: it has no points, instructions, saved-route ID or per-write samples.
struct CompletedTrip: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let completedAt: Date
    let elapsed: TimeInterval
    let metres: Double

    var overallMPH: Double { SpeedConversion.mph(metresPerSecond: metres / elapsed) }

    static let limit = 100
    static func kept(_ trips: [Self], retention: RecentHistoryRetention, enabled: Bool,
                     now: Date = Date()) -> [Self] {
        guard enabled else { return [] }
        var seen = Set<UUID>()
        return Array(trips.filter {
            $0.completedAt.timeIntervalSince1970.isFinite && $0.completedAt <= now &&
            retention.keeps(visitedAt: $0.completedAt, now: now) &&
            $0.elapsed.isFinite && $0.elapsed > 0 && $0.metres.isFinite && $0.metres > 0 &&
            $0.overallMPH.isFinite && !$0.name.isEmpty && $0.name.count <= 120 && seen.insert($0.id).inserted
        }.sorted { $0.completedAt > $1.completedAt }.prefix(limit))
    }
}

/// In memory only. Count accepted movement, excluding seeks. The continuous
/// clock includes stop waits, pauses and reconnects, even if wall time changes.
struct TripRun {
    private var start: ContinuousClock.Instant?
    private var metres = 0.0
    private var finished = false

    mutating func begin(recording: Bool = true, now: ContinuousClock.Instant = ContinuousClock().now) {
        guard recording else { stopRecording(); return }
        guard start == nil, !finished else { return }
        start = now
    }

    mutating func stopRecording() {
        start = nil
        metres = 0
        finished = true
    }

    mutating func advance(metres distance: Double) {
        guard start != nil, !finished, distance.isFinite, distance > 0 else { return }
        metres += distance
    }

    mutating func finish(name: String, completedAt: Date = Date(),
                         now: ContinuousClock.Instant = ContinuousClock().now) -> CompletedTrip? {
        guard !finished else { return nil }
        finished = true
        guard let start, now > start, metres > 0, metres.isFinite else { return nil }
        let duration = start.duration(to: now).components
        let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompletedTrip(id: UUID(), name: title.isEmpty ? "Trip" : String(title.prefix(120)),
                             completedAt: completedAt, elapsed: seconds, metres: metres)
    }
}
