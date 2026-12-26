import Foundation

/// Saved trips retain MPH for compatibility; route geometry and playback use SI.
/// Convert only at the UI boundary, never round the stored or playback speed.
enum SpeedUnit: String, Codable, CaseIterable, Identifiable {
    case mph, kilometersPerHour

    var id: String { rawValue }
    var symbol: String { self == .mph ? "mph" : "km/h" }
    var title: String { self == .mph ? "Miles per hour (mph)" : "Kilometers per hour (km/h)" }
    var spokenName: String { self == .mph ? "miles per hour" : "kilometers per hour" }
    var alternate: Self { self == .mph ? .kilometersPerHour : .mph }

    func value(fromMPH mph: Double) -> Double { self == .mph ? mph : mph * 1.609344 }
    func mph(from value: Double) -> Double { self == .mph ? value : value / 1.609344 }
    /// Snap user edits to the selected unit's scale, not to a converted MPH grid.
    func selectedMPH(_ value: Double, mode: TravelMode) -> Double {
        guard value.isFinite else { return mode.defaultSpeedMPH }
        // The physical endpoints may lie between steps on the metric grid.
        let bounds = range(for: mode)
        if value <= bounds.lowerBound { return mode.speedRangeMPH.lowerBound }
        if value >= bounds.upperBound { return mode.speedRangeMPH.upperBound }
        let step = mode == .walk || mode == .run ? 0.1 : 1.0
        return mode.clampedSpeedMPH(mph(from: (value / step).rounded() * step))
    }
    func range(for mode: TravelMode) -> ClosedRange<Double> {
        value(fromMPH: mode.speedRangeMPH.lowerBound)...value(fromMPH: mode.speedRangeMPH.upperBound)
    }
    func formatted(mph: Double) -> String {
        "\(value(fromMPH: mph).formatted(.number.precision(.fractionLength(1)))) \(symbol)"
    }
    func rangeLabel(for mode: TravelMode) -> String {
        let bounds = range(for: mode)
        return "\(bounds.lowerBound.formatted(.number.precision(.fractionLength(1))))–\(bounds.upperBound.formatted(.number.precision(.fractionLength(1)))) \(symbol)"
    }
}

/// Keep the original grab offset. Every sample refers to the same start,
/// so delayed slider callbacks cannot reverse a drag or accumulate rounding.
struct SpeedSliderDrag {
    let startX: CGFloat
    let startFraction: Double
    let minimumX: CGFloat
    let maximumX: CGFloat

    func fraction(at x: CGFloat) -> Double? {
        let width = maximumX - minimumX
        guard width.isFinite, width != 0, startX.isFinite, x.isFinite,
              (0...1).contains(startFraction) else { return nil }
        let movement = Double((x - startX) / width)
        return min(1, max(0, startFraction + movement))
    }
}

/// Resolve only a drag that passes the actual end of the thumb's travel.
/// The two centers may be reversed in right-to-left interfaces.
enum SpeedSliderEndpoint {
    case minimum, maximum

    static func reached(from start: CGPoint, to end: CGPoint,
                        minimumX: CGFloat, maximumX: CGFloat) -> Self? {
        guard start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite,
              minimumX.isFinite, maximumX.isFinite, minimumX != maximumX else { return nil }
        let dx = end.x - start.x
        guard abs(dx) >= 4, abs(dx) > abs(end.y - start.y) else { return nil }
        if dx < 0, end.x <= min(minimumX, maximumX) {
            return minimumX < maximumX ? .minimum : .maximum
        }
        if dx > 0, end.x >= max(minimumX, maximumX) {
            return minimumX < maximumX ? .maximum : .minimum
        }
        return nil
    }
}

enum SpeedConversion {
    static func metresPerSecond(mph: Double) -> Double { mph * 0.44704 }
    static func mph(metresPerSecond: Double) -> Double { metresPerSecond / 0.44704 }
}

enum DriveSpeedSummary {
    /// Recorded limits use hundredths of a km/h. A 25 mph tag can round down
    /// to 40.23 km/h in the file. Don't describe that as a reduced target.
    static func capsTarget(_ targetMPH: Double, limit: Double) -> Bool {
        limit > 0 && SpeedConversion.metresPerSecond(mph: targetMPH) - limit > 0.005 / 3.6
    }

    static func text(targetMPH: Double, manual: Bool, limit: Double?, unit: SpeedUnit) -> String {
        let target = unit.formatted(mph: targetMPH)
        guard let limit else { return "\(manual ? "Manual" : "No mapped limit") · \(target)" }
        if manual { return "Manual · \(target)" }
        if capsTarget(targetMPH, limit: limit) {
            return "Road limit · \(unit.formatted(mph: SpeedConversion.mph(metresPerSecond: limit)))"
        }
        return "Driving speed · \(target)"
    }
}

enum StopDuration {
    static let range: ClosedRange<Double> = 0...86_400
    enum Component: CaseIterable {
        case hours, minutes, seconds
        var title: String {
            switch self {
            case .hours: return "Hours"
            case .minutes: return "Minutes"
            case .seconds: return "Seconds"
            }
        }
        var maximum: Int { self == .hours ? 24 : 59 }
        var multiplier: Int {
            switch self {
            case .hours: return 3600
            case .minutes: return 60
            case .seconds: return 1
            }
        }
    }
    static func isValid(_ seconds: Double) -> Bool { seconds.isFinite && range.contains(seconds) }
    static func normalized(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return min(range.upperBound, max(range.lowerBound, seconds.rounded()))
    }
    static func value(_ component: Component, in seconds: Double) -> Int {
        let total = Int(normalized(seconds))
        return component == .hours ? total / 3600 : (total / component.multiplier) % 60
    }
    static func replacing(_ component: Component, in seconds: Double, with value: Int) -> Double {
        let total = Int(normalized(seconds))
        let previous = self.value(component, in: seconds)
        let next = min(component.maximum, max(0, value))
        return normalized(Double(total + (next - previous) * component.multiplier))
    }
    static func label(_ seconds: Double) -> String {
        let total = Int(normalized(seconds))
        if total == 0 { return "Pass through" }
        return formatted(Double(total))
    }
    /// Aggregate route waits may exceed the per-stop limit; do not clamp display totals.
    static func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "—" }
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = (total % 3600) / 60, remainder = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) hr") }
        if minutes > 0 { parts.append("\(minutes) min") }
        if remainder > 0 || parts.isEmpty { parts.append("\(remainder) sec") }
        return parts.joined(separator: " ")
    }
}

#if SWIFT_PACKAGE || (ELSEPIN_UI_TESTING && targetEnvironment(simulator))
/// One uninterrupted joystick hold, with one adapter write in flight at a time.
struct PlaybackAudit {
    struct Write {
        let point: RoutePoint
        let sent: TimeInterval
        let accepted: TimeInterval
    }

    let sentMPH: Double
    let acceptedMPH: Double
    let acceptedWritesPerSecond: Double
    let medianWriteIntervalMilliseconds: Double
    let medianAdapterLatencyMilliseconds: Double

    init?(_ writes: [Write]) {
        guard writes.count >= 2, let first = writes.first, let last = writes.last,
              writes.allSatisfy({ $0.point.isValid && $0.sent.isFinite && $0.accepted.isFinite &&
                  $0.accepted > $0.sent }) else { return nil }

        var metres = 0.0
        var dispatchIntervals: [TimeInterval] = []
        for (prior, next) in zip(writes, writes.dropFirst()) {
            guard next.sent >= prior.accepted else { return nil }
            metres += prior.point.distance(to: next.point)
            dispatchIntervals.append(next.sent - prior.sent)
        }
        let sentSpan = last.sent - first.sent
        let acceptedSpan = last.accepted - first.accepted
        guard sentSpan.isFinite, acceptedSpan.isFinite else { return nil }
        sentMPH = SpeedConversion.mph(metresPerSecond: metres / sentSpan)
        acceptedMPH = SpeedConversion.mph(metresPerSecond: metres / acceptedSpan)
        acceptedWritesPerSecond = Double(writes.count - 1) / acceptedSpan
        medianWriteIntervalMilliseconds = Self.median(dispatchIntervals) * 1_000
        medianAdapterLatencyMilliseconds = Self.median(writes.map { $0.accepted - $0.sent }) * 1_000
        guard sentMPH.isFinite, acceptedMPH.isFinite, acceptedWritesPerSecond.isFinite,
              medianWriteIntervalMilliseconds.isFinite, medianAdapterLatencyMilliseconds.isFinite else { return nil }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
#endif
