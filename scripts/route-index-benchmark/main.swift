import Foundation

// Independent exhaustive projection for off-route queries. All benchmark
// fixtures lie within one longitude span, away from the date line.
private struct ReferenceSegment {
    let x: Double, y: Double, dx: Double, dy: Double, start: Double, length: Double
    init(_ a: RoutePoint, _ b: RoutePoint, start: Double, length: Double) {
        x = a.longitude * .pi / 180
        y = a.mercatorY
        dx = RoutePoint.longitudeDelta(b.longitude - a.longitude) * .pi / 180
        dy = b.mercatorY - y
        self.start = start
        self.length = length
    }
}

private func exhaustive(_ segments: [ReferenceSegment], query: RoutePoint) -> Double {
    let x = query.longitude * .pi / 180, y = query.mercatorY
    var closest = Double.infinity, earliest = Double.infinity
    for segment in segments {
        let vx = x - segment.x, vy = y - segment.y
        let span = segment.dx * segment.dx + segment.dy * segment.dy
        let t = span == 0 ? 0 : max(0, min(1, (vx * segment.dx + vy * segment.dy) / span))
        let deviation = hypot(vx - t * segment.dx, vy - t * segment.dy)
        let metres = segment.start + t * segment.length
        if deviation < closest - 1e-12 || (abs(deviation - closest) <= 1e-12 && metres < earliest) {
            closest = deviation
            earliest = metres
        }
    }
    return earliest
}

// Compile with -O alongside Shared/RouteGeometry.swift. The checksum keeps the
// lookups observable and makes it possible to compare equivalent implementations.
func measure(_ name: String, points: [RoutePoint]) {
    let track = RouteTrack(points)!
    let minX = points.map(\.longitude).min()!, maxX = points.map(\.longitude).max()!
    let minY = points.map(\.latitude).min()!, maxY = points.map(\.latitude).max()!
    let offRoute = (1...128).map { i in
        let x = Double((i * 79) % 131) / 131, y = Double((i * 43) % 137) / 137
        return RoutePoint(latitude: minY + (maxY - minY) * (y * 1.8 - 0.4),
                          longitude: minX + (maxX - minX) * (x * 1.8 - 0.4))
    }
    let reference = (1..<track.points.count).map { i in
        ReferenceSegment(track.points[i - 1], track.points[i], start: track.cumulative[i - 1],
                         length: track.cumulative[i] - track.cumulative[i - 1])
    }
    let expected = offRoute.map { exhaustive(reference, query: $0) }
    var builds: [Double] = [], queries: [Double] = [], cursorTimes: [Double] = []
    var checksum = 0.0, cursorChecksum = 0.0
    var offRouteBatches: [Double] = [], queryMicros: [Double] = []
    var maxError = 0.0
    for pass in 0...5 {
        let start = DispatchTime.now().uptimeNanoseconds
        let index = RouteSnapIndex(track: track)
        let built = DispatchTime.now().uptimeNanoseconds
        for sample in 1...128 {
            let query = points[sample * (points.count - 1) / 129]
            checksum += index.nearest(to: query)!.metres
        }
        let finished = DispatchTime.now().uptimeNanoseconds
        for sample in 1...4096 {
            let cursor = track.point(at: track.length * Double(sample) / 4097)
            cursorChecksum += cursor.latitude + cursor.longitude
        }
        let sampled = DispatchTime.now().uptimeNanoseconds
        for (query, referenceMetres) in zip(offRoute, expected) {
            let before = DispatchTime.now().uptimeNanoseconds
            let result = index.nearest(to: query)!
            let after = DispatchTime.now().uptimeNanoseconds
            maxError = max(maxError, abs(result.metres - referenceMetres))
            if pass > 0 { queryMicros.append(Double(after - before) / 1_000) }
        }
        let checked = DispatchTime.now().uptimeNanoseconds
        if pass > 0 {
            builds.append(Double(built - start) / 1_000_000)
            queries.append(Double(finished - built) / 1_000_000)
            cursorTimes.append(Double(sampled - finished) / 1_000_000)
            offRouteBatches.append(Double(checked - sampled) / 1_000_000)
        }
    }
    print(name, String(format: "%d points, median build %.2f ms, 128 queries %.2f ms, checksum %.3f, 4096 cursor samples %.2f ms, cursor checksum %.6f",
                       points.count, builds.sorted()[2], queries.sorted()[2], checksum, cursorTimes.sorted()[2], cursorChecksum))
    let sorted = queryMicros.sorted()
    print(String(format: "  128 off-route queries %.2f ms, individual p95 %.2f us, max %.2f us, maximum reference error %.6f m",
                 offRouteBatches.sorted()[2], sorted[sorted.count * 95 / 100], sorted.last!, maxError))
    precondition(maxError < 0.001, "Nearest location differs from the exhaustive projection")
}

for count in [2_000, 80_000] {
    measure("Rolling path", points: (0..<count).map { i in
        RoutePoint(latitude: 37 + sin(Double(i) / 140) * 0.003,
                   longitude: -122 + Double(i) * 0.00001)
    })
}

// Alternate direction on closely spaced, curved traverses so the index has
// to group neighboring branches from different portions of the route.
measure("Hairpins", points: (0..<80_000).map { i in
    let row = i / 240, offset = i % 240
    let column = Double(row.isMultiple(of: 2) ? offset : 239 - offset)
    return RoutePoint(latitude: 37 + Double(row) * 0.000035 + sin(column * 0.035) * 0.0004,
                      longitude: -122 + column * 0.00002)
})

// Intentionally nonlocal segments defeat contiguous leaf grouping. This
// measures both pruning and large off-route lookups on a scattered import.
var seed: UInt64 = 107
func nextFraction() -> Double {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1
    return Double(seed >> 32) / Double(UInt32.max)
}
measure("Scattered", points: (0..<16_000).map { _ in
    RoutePoint(latitude: 37 + nextFraction() * 0.05, longitude: -122 + nextFraction() * 0.08)
})
