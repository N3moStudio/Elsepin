import Foundation

/// Optional simulation for one drive. Never used as a source of road limits.
/// A preview, its live trip and its recovery checkpoint share the same draws.
struct DriveTraffic: Codable, Equatable {
    enum Level: String, CaseIterable, Codable {
        case light, normal, heavy
        var title: String { rawValue.capitalized }

        // Fractions of the lower of the chosen target and the mapped cap.
        // Higher limits are a speed band, not proof of a particular road class.
        func range(fast: Bool) -> ClosedRange<Double> {
            switch self {
            case .light: return fast ? 0.96...1 : 0.92...1
            case .normal: return fast ? 0.85...0.96 : 0.74...0.92
            case .heavy: return fast ? 0.53...0.81 : 0.42...0.72
            }
        }
        var stopChance: Double {
            switch self { case .light: return 0.18; case .normal: return 0.40; case .heavy: return 0.70 }
        }
        var maxWait: Int {
            switch self { case .light: return 12; case .normal: return 24; case .heavy: return 42 }
        }
    }

    struct Pace: Codable, Equatable {
        let level: Level
        let seed: UInt32
        static let bandLength = 180.0

        // Stateless, distance-indexed draws. No polling, GPS jitter or new
        // random values when the user scrubs, pauses or reopens the app.
        func fraction(_ index: Int, stream: UInt64) -> Double {
            var x = (UInt64(seed) << 32) ^ UInt64(truncatingIfNeeded: index)
            x &+= 0x9e3779b97f4a7c15 &* stream
            x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
            x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
            return Double((x ^ (x >> 31)) >> 11) / 9_007_199_254_740_992
        }

        func speed(at metres: Double, cruise: Double, limit: Double?) -> Double {
            let cap = min(cruise, limit ?? cruise)
            let range = level.range(fast: (limit ?? cruise) >= DriveTraffic.fastThreshold)
            let draw = fraction(Int(metres / Self.bandLength), stream: 1)
            return cap * (range.lowerBound + draw * (range.upperBound - range.lowerBound))
        }

        func nextChange(after metres: Double) -> Double {
            (floor(metres / Self.bandLength) + 1) * Self.bandLength
        }
    }

    static let fastThreshold = SpeedConversion.metresPerSecond(mph: 50)
    let pace: Pace
    private(set) var delays: [RouteStop]
    private static let signalName = "Simulated red light"
    private static let queueName = "Simulated traffic stop"

    init(level: Level, seed: UInt32, track: RouteTrack, source: RoutePathSource,
         instructions: [RouteInstruction], planned: [RouteStop], sections: [RouteTravelSection],
         limits: RoadSpeedProfile?, fallback: TravelMode, speedMPH: Double) {
        let pace = Pace(level: level, seed: seed)
        self.pace = pace
        var waits: [RouteStop] = []
        // A maneuver is only a plausible place for a simulated delay. Never
        // infer signals from arbitrary GPS vertices, GPX paths or straight miles.
        for (i, instruction) in instructions.enumerated() {
            if waits.count == 64 { break }
            guard let anchor = instruction.jumpAnchor(on: track, source: source,
                    previousEnd: i == 0 ? 0 : instructions[i - 1].endDistance),
                  pace.fraction(i, stream: 2) < level.stopChance else { continue }
            let queue = pace.fraction(i, stream: 3) < 0.32
            let position = anchor.metres - (queue ? 35 : 5)
            guard position >= 100, anchor.metres < track.length - 65,
                  position - (waits.last?.metres ?? -200) >= 200,
                  !planned.contains(where: { abs($0.metres - position) < 90 }) else { continue }
            let leg = RouteTravelSection.current(in: sections, at: position)
            guard (leg?.mode ?? fallback) == .drive,
                  (leg?.startMetres ?? 0) <= position - 80,
                  (leg?.endMetres ?? track.length) >= anchor.metres else { continue }
            let target = leg?.metresPerSecond ?? SpeedConversion.metresPerSecond(mph: speedMPH)
            guard [position - 60, position, anchor.metres].allSatisfy({
                (limits?.limit(at: $0) ?? target) < Self.fastThreshold
            }) else { continue }
            let duration = 4 + floor(pace.fraction(i, stream: 4) * Double(level.maxWait - 3))
            waits.append(RouteStop(name: queue ? Self.queueName : Self.signalName,
                                   metres: position, waitSeconds: duration))
        }
        delays = waits
    }

    static func supports(mode: TravelMode, sections: [RouteTravelSection]) -> Bool {
        mode == .drive && sections.allSatisfy { $0.mode == .drive }
    }

    /// Editing a plan should never move or redraw the other simulated waits.
    mutating func reserve(_ stops: [RouteStop]) {
        delays.removeAll { delay in
            stops.contains { abs($0.metres - delay.metres) < 90 }
        }
    }

    func combined(with stops: [RouteStop]) -> [RouteStop] {
        guard !delays.isEmpty else { return stops }
        return (stops + delays).sorted { $0.metres < $1.metres }
    }

    func valid(length: Double, planned: [RouteStop]) -> Bool {
        guard delays.count <= 64 else { return false }
        var ids = Set(planned.map(\.id))
        var previous = -200.0
        for stop in delays {
            guard ids.insert(stop.id).inserted, stop.isValid(length: length),
                  !planned.contains(where: { abs($0.metres - stop.metres) < 90 }),
                  stop.name == Self.queueName || stop.name == Self.signalName,
                  stop.metres >= 100, stop.metres < length - 65, stop.metres - previous >= 200,
                  stop.waitSeconds >= 4, stop.waitSeconds <= Double(pace.level.maxWait) else { return false }
            previous = stop.metres
        }
        return true
    }
}
