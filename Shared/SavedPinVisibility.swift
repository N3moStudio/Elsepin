import Foundation

/// Visibility follows the ground span of the map, never camera altitude or the
/// distance from the phone. Saved pins appear within a one-mile viewport.
/// Selected pins, route markers and the simulated location are separate layers.
enum SavedPinVisibility {
    static let rangeMiles = 0.5...20.0
    static let defaultMiles = 1.0
    static let metersPerMile = 1_609.344

    static func boundedMiles(_ value: Double) -> Double {
        value.isFinite ? min(rangeMiles.upperBound, max(rangeMiles.lowerBound, value)) : defaultMiles
    }

    /// Extrapolate a short horizontal sample at screen center. A camera's map
    /// rect is an axis-aligned bounding box, not its screen width when rotated.
    static func mapWidthMeters(sampleMeters: Double, samplePoints: Double, viewportPoints: Double) -> Double? {
        guard sampleMeters.isFinite, sampleMeters > 0, samplePoints.isFinite,
              samplePoints > 0, viewportPoints.isFinite, viewportPoints >= samplePoints else { return nil }
        let meters = sampleMeters * (viewportPoints / samplePoints)
        guard meters.isFinite else { return nil }
        return meters
    }

    static func isVisible(mapWidthMeters: Double?, maximumMiles: Double) -> Bool {
        guard let mapWidthMeters, mapWidthMeters.isFinite, mapWidthMeters > 0 else { return false }
        return mapWidthMeters <= boundedMiles(maximumMiles) * metersPerMile
    }

    static func label(miles: Double) -> String {
        "\(miles.formatted(.number.precision(.fractionLength(0...1)))) mi across"
    }
}

/// A short legend segment, measured in the same horizontal projection as pin visibility.
struct MapDistanceLegend: Equatable {
    static let maximumBarPoints = 110.0
    let value: Double
    let unit: String
    let points: Double

    static func measure(widthMeters: Double?, viewportPoints: Double, metric: Bool) -> Self? {
        guard let widthMeters, widthMeters.isFinite, widthMeters > 0,
              viewportPoints.isFinite, viewportPoints > 0 else { return nil }
        let groundPerPoint = widthMeters / viewportPoints
        let capacity = groundPerPoint * min(maximumBarPoints, viewportPoints / 3)
        guard capacity.isFinite, capacity > 0 else { return nil }
        let unit: String
        let metersPerUnit: Double
        if metric {
            (unit, metersPerUnit) = capacity >= 1_000 ? ("km", 1_000) : ("m", 1)
        } else {
            (unit, metersPerUnit) = capacity >= SavedPinVisibility.metersPerMile / 4
                ? ("mi", SavedPinVisibility.metersPerMile) : ("ft", 0.3048)
        }
        let maxValue = capacity / metersPerUnit
        let magnitude = pow(10, floor(log10(maxValue)))
        let fraction = maxValue / magnitude
        let step = fraction >= 5 ? 5.0 : fraction >= 2.5 ? 2.5 : fraction >= 2 ? 2.0 : 1.0
        let value = step * magnitude
        let points = (value * metersPerUnit / groundPerPoint).rounded()
        guard value.isFinite, value > 0, points.isFinite, points >= 1 else { return nil }
        return Self(value: value, unit: unit, points: points)
    }
}

/// Crossing the cutoff is immediate in either direction. Only repeated spatial
/// filtering while panning is throttled; a settled camera always gets a final pass.
struct SavedPinRefreshCadence {
    static let interval: TimeInterval = 0.1
    private var lastRefresh: TimeInterval?
    private var lastVisibility: Bool?

    mutating func shouldRefresh(visible: Bool, now: TimeInterval, force: Bool = false) -> Bool {
        let elapsed = now - (lastRefresh ?? -.infinity)
        guard force || lastVisibility != visible || (visible && elapsed >= Self.interval) else { return false }
        lastRefresh = now
        lastVisibility = visible
        return true
    }
}

/// A bounded, single-library cache owned by one viewport. Array equality is
/// constant time while both values share Swift's immutable backing storage.
/// Keep order and metadata changes intact, including moved and renamed pins.
struct SavedPinProjectionCache<Pin: Equatable, Projected> {
    private var pins: [Pin] = []
    private var points: [Projected] = []

    mutating func visible(_ newPins: [Pin], projecting: (Pin) -> Projected,
                          contains: (Projected) -> Bool) -> [Pin] {
        if newPins != pins {
            pins = newPins
            points = newPins.map(projecting)
        }
        var result: [Pin] = []
        for i in points.indices where contains(points[i]) {
            result.append(pins[i])
        }
        return result
    }
}

extension RoutePoint {
    /// North/south distance alone is a lower bound on spherical distance.
    /// Use a slightly conservative bound before the full date-line-safe check.
    func couldBeWithin(_ metres: Double, of other: RoutePoint) -> Bool {
        abs(latitude - other.latitude) * 110_000 <= metres
    }
}
