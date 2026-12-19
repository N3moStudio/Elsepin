import Foundation

/// Reads three independent, contiguous FHWA section geometries per line.
/// Receives no labels. Each output describes the middle section in mph.
@main
enum RoadGapProbe {
    private static func mph(_ speed: Double?) -> Int {
        speed.map { Int(($0 / 0.44704).rounded()) } ?? 0
    }

    static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let map = try RoadLimitMap(data: Data(contentsOf: file, options: .alwaysMapped))
        while let line = readLine() {
            let values = line.split(separator: " ")
            let a = Int(values[0])!, b = Int(values[1])!
            let points = stride(from: 2, to: values.count, by: 2).map { i in
                RoutePoint(latitude: Double(values[i+1])!, longitude: Double(values[i])!)
            }
            let path = RouteTrack(points)!
            let limits = try map.match(path)
            let start = path.cumulative[a], end = path.cumulative[b]
            let middle = (start + end) / 2
            let centre = mph(limits.limit(at: middle))
            // Query only the two adjoining sections, 15 m outside each end.
            let before = mph(limits.limit(at: start - 15))
            let after = mph(limits.limit(at: end + 15))
            let flank = before == after ? before : 0
            var estimate = 0
            if centre == 0 {
                // Only interior gaps. Both ends must be inside the reference
                // section, so a single reference speed applies to this gap.
                for (left, right) in zip(limits.zones, limits.zones.dropFirst()) {
                    guard left.end <= middle, middle < right.start,
                          left.end >= start, right.start <= end,
                          right.start - left.end >= 25,
                          left.metresPerSecond == right.metresPerSecond else { continue }
                    estimate = mph(left.metresPerSecond)
                }
            }
            print(centre, flank, estimate)
        }
    }
}
