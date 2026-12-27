import Dispatch
import ElsepinRouteIndexC
import Foundation

private func expectMatch(_ actual: (metres: Double, segmentIndex: Int)?,
                         _ expected: (metres: Double, segmentIndex: Int)?) {
    if let actual, let expected {
        precondition(abs(actual.metres - expected.metres) < 0.00001, "Nearest route distance mismatch")
        precondition(actual.segmentIndex == expected.segmentIndex, "Nearest segment end mismatch")
    } else {
        precondition(actual == nil && expected == nil, "Nearest match availability mismatch")
    }
}

private func verifyParity() -> (nearest: Int, candidates: Int) {
    // These are the seven fixtures used for the standalone Swift/Rust benchmark.
    var seed: UInt64 = 107
    func fraction() -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Double(seed >> 32) / Double(UInt32.max)
    }
    let scattered = (0..<1025).map { _ in
        RoutePoint(latitude: 37 + fraction() * 0.05, longitude: -122 + fraction() * 0.08)
    }
    let outward = (0...80).map { i in
        RoutePoint(latitude: 32 + sin(Double(i) / 5) * 0.001, longitude: -110 + Double(i) * 0.0001)
    }
    let center = RoutePoint(latitude: 0, longitude: 0)
    let east = RoutePoint(latitude: 0, longitude: 0.002)
    let north = RoutePoint(latitude: 0.002, longitude: 0)
    let west = RoutePoint(latitude: 0, longitude: -0.002)
    let south = RoutePoint(latitude: -0.002, longitude: 0)
    let fixtures: [[RoutePoint]] = [
        scattered,
        outward + outward.dropLast().reversed(),
        [center, east, north, west, center, south, west, north, east, center],
        [center, center, east, east, north],
        (0..<257).map { i in RoutePoint(latitude: 1 + Double(i) * 0.001,
                                        longitude: i.isMultiple(of: 2) ? 179.99 : -179.99) },
        [RoutePoint(latitude: 86, longitude: 179), RoutePoint(latitude: 87, longitude: -179),
         RoutePoint(latitude: 83, longitude: -177)],
        (0..<1000).map { i in
            let row = i / 40, offset = i % 40
            let column = Double(row.isMultiple(of: 2) ? offset : 39 - offset)
            return RoutePoint(latitude: 37 + Double(row) * 0.000035 + sin(column * 0.035) * 0.0004,
                              longitude: -122 + column * 0.00002)
        }
    ]

    var nearestChecks = 0
    var candidateChecks = 0
    for points in fixtures {
        guard let track = RouteTrack(points) else { fatalError("Invalid route parity fixture") }
        let swift = RouteSnapIndex(track: track, preferRust: false)
        let rust = RouteSnapIndex(track: track)
        guard case .swift = swift.backend, case .rust = rust.backend else {
            fatalError("Route parity fixture did not select both backends")
        }
        func compare(_ query: RoutePoint, preference: Double, range: ClosedRange<Double>? = nil) {
            let expected = swift.nearest(to: query, preferredDistance: preference, within: range)
            expectMatch(rust.nearest(to: query, preferredDistance: preference, within: range), expected)
            expectMatch(rust.exhaustiveNearest(to: query, preferredDistance: preference, within: range), expected)
            nearestChecks += 1
            if range == nil {
                precondition(rust.candidateSegments(near: query, preferredDistance: preference)
                             == swift.candidateSegments(near: query, preferredDistance: preference),
                             "Candidate segment ends mismatch")
                candidateChecks += 1
            }
        }

        for end in stride(from: 1, to: track.points.count, by: max(1, track.points.count / 40)) {
            let start = track.cumulative[end - 1]
            let length = track.cumulative[end] - start
            for fraction in [0.0, 0.25, 0.65, 1.0] {
                let query = track.points[end - 1].interpolated(to: track.points[end], fraction: fraction)
                for preference in [0, start, track.length] {
                    compare(query, preference: preference)
                    compare(query, preference: preference, range: (start + length * 0.2)...(start + length * 0.4))
                    compare(query, preference: preference, range: start...start)
                }
                compare(RoutePoint(latitude: query.latitude + 0.001, longitude: query.longitude), preference: 0)
            }
        }
        // A search at the start of the route can omit full-track clipping.
        // Compare it independently to the clipped exhaustive implementation.
        for point in [track.points[0], track.points[track.points.count / 2], track.points.last!] {
            let full = 0...track.length
            let expected = swift.exhaustiveNearest(to: point, preferredDistance: track.length, within: full)
            for index in [swift, rust] {
                expectMatch(index.nearest(to: point, preferredDistance: track.length, within: full), expected)
            }
        }
        compare(track.points[0], preference: 0, range: (track.length + 1)...(track.length + 2))
        for invalid in [RoutePoint(latitude: .nan, longitude: 0),
                        RoutePoint(latitude: .infinity, longitude: 0),
                        RoutePoint(latitude: 91, longitude: 0),
                        RoutePoint(latitude: 0, longitude: 181)] {
            compare(invalid, preference: 0)
        }
    }
    precondition(nearestChecks == 7_115 && candidateChecks == 2_860, "Incomplete route parity checks")
    return (nearestChecks, candidateChecks)
}

private func verifyABIStatuses() {
    let vertices = [EPRouteVertex(longitude_degrees: 0, mercator_y: 0, cumulative_metres: 0),
                    EPRouteVertex(longitude_degrees: 0.001, mercator_y: 0, cumulative_metres: 100)]
    var created: OpaquePointer?
    let creationStatus = vertices.withUnsafeBufferPointer {
        ep_index_create($0.baseAddress, $0.count, &created)
    }
    guard creationStatus == Int32(EP_ROUTE_OK), let handle = created else {
        fatalError("C ABI did not create the status fixture")
    }
    defer { precondition(ep_index_destroy(handle) == Int32(EP_ROUTE_OK), "C ABI destroy failed") }

    var result = EPNearestResult(metres: -1, segment_index: 0)
    let match = ep_index_nearest(handle, 0, 0.0005, 0, 0, 0, 0, &result)
    precondition(match == Int32(EP_ROUTE_OK), "C ABI did not return the expected match")
    precondition(abs(result.metres - 50) < 0.00001 && result.segment_index == 1,
                 "C ABI did not preserve the nearest distance and original segment end")

    let noMatch = ep_index_nearest(handle, 0, 0, 0, 1, 101, 102, &result)
    precondition(noMatch == Int32(EP_ROUTE_NO_MATCH), "C ABI did not report a disjoint window")
    precondition(result.metres == 0 && result.segment_index == 0, "C ABI no-match output was not cleared")

    result = EPNearestResult(metres: -1, segment_index: 1)
    let invalid = ep_index_nearest(handle, 0, 181, 0, 0, 0, 0, &result)
    precondition(invalid == Int32(EP_ROUTE_INVALID_ARGUMENT), "C ABI did not report invalid coordinates")
    precondition(result.metres == 0 && result.segment_index == 0, "C ABI invalid output was not cleared")
}

private func verifyFacadeBoundaries() {
    let points = (0...8).map { RoutePoint(latitude: 0, longitude: Double($0) * 0.001) }
    guard let track = RouteTrack([points[0]] + points + [points[8]]) else {
        fatalError("Invalid candidate boundary fixture")
    }
    let rust = RouteSnapIndex(track: track)
    let swift = RouteSnapIndex(track: track, preferRust: false)
    guard case .rust = rust.backend, case .swift = swift.backend else {
        fatalError("Boundary fixture did not select both backends")
    }
    let nearStart = RoutePoint(latitude: 0, longitude: 0.0015)
    let nearEnd = RoutePoint(latitude: 0, longitude: 0.00775)
    precondition(rust.candidateSegments(near: nearStart, preferredDistance: track.cumulative[7])
                 == [1, 2, 3, 6, 7, 8], "Candidate neighborhoods were not combined")
    precondition(rust.candidateSegments(near: nearStart, preferredDistance: track.cumulative[3])
                 == [1, 2, 3, 4], "Overlapping candidate neighborhoods were not deduplicated")
    precondition(rust.candidateSegments(near: nearEnd, preferredDistance: -1)
                 == [1, 2, 7, 8], "Candidate neighborhoods are not in track order")
    precondition(rust.candidateSegments(near: points[0], preferredDistance: -1) == [1, 2],
                 "Candidates before the first segment were not removed")
    precondition(rust.candidateSegments(near: nearEnd, preferredDistance: track.length + 1) == [7, 8],
                 "Candidates after the last segment were not removed")

    for end in 1..<track.points.count {
        let point = track.points[end - 1].interpolated(to: track.points[end], fraction: 0.5)
        for preferred in 1..<track.points.count {
            let expected = (1..<track.points.count).filter { abs($0 - end) <= 1 || abs($0 - preferred) <= 1 }
            precondition(rust.candidateSegments(near: point, preferredDistance: track.cumulative[preferred]) == expected,
                         "Candidate windows must merge in original order without gaps or duplicates")
        }
    }

    let invalid = RoutePoint(latitude: 0, longitude: 181)
    for index in [swift, rust] {
        precondition(index.nearest(to: invalid) == nil, "Facade accepted invalid coordinates")
        for preference in [Double.nan, .infinity, -.infinity] {
            precondition(index.nearest(to: nearStart, preferredDistance: preference) == nil,
                         "Facade accepted a nonfinite preferred distance")
            precondition(index.candidateSegments(near: nearStart, preferredDistance: preference).isEmpty,
                         "Facade selected candidates for a nonfinite preferred distance")
        }
        precondition(index.nearest(to: nearStart, within: (-Double.infinity)...0) == nil,
                     "Facade accepted a nonfinite lower window bound")
        precondition(index.nearest(to: nearStart, within: 0...Double.infinity) == nil,
                     "Facade accepted a nonfinite upper window bound")
        precondition(index.nearest(to: nearStart, within: (track.length + 1)...(track.length + 2)) == nil,
                     "Facade returned a match outside a disjoint window")
        expectMatch(index.nearest(to: nearStart, within: track.length...track.length), (track.length, 8))
    }
}

private func verifyOversizeFallback() {
    let points = (0...100_000).map { RoutePoint(latitude: 0, longitude: -125 + Double($0) * 0.0001) }
    guard let track = RouteTrack(points), track.points.count == 100_001 else {
        fatalError("Oversize fixture did not retain every vertex")
    }
    let index = RouteSnapIndex(track: track)
    guard case .swift = index.backend else { fatalError("Oversize index did not fall back to Swift") }
    let end = 62_501
    let midpoint = (track.cumulative[end - 1] + track.cumulative[end]) / 2
    expectMatch(index.nearest(to: track.point(at: midpoint)), (midpoint, end))
}

private func verifyOwnerLifetime() -> (concurrent: Int, recreateCycles: Int) {
    let points = (0...32).map { RoutePoint(latitude: 0, longitude: Double($0) * 0.001) }
    guard let track = RouteTrack(points) else { fatalError("Invalid owner lifetime fixture") }
    let probes = (1..<track.points.count).map { end in
        let midpoint = (track.cumulative[end - 1] + track.cumulative[end]) / 2
        return (point: track.point(at: midpoint), metres: midpoint, end: end)
    }
    let concurrentChecks = 256
    let recreateCycles = 16
    for cycle in 0..<recreateCycles {
        weak var releasedIndex: RouteSnapIndex?
        do {
            let index = RouteSnapIndex(track: track)
            guard case .rust = index.backend else { fatalError("Owner lifetime fixture did not select Rust") }
            releasedIndex = index
            if cycle == 0 {
                DispatchQueue.concurrentPerform(iterations: concurrentChecks) { iteration in
                    let probe = probes[iteration % probes.count]
                    withExtendedLifetime(index) {
                        expectMatch(index.nearest(to: probe.point), (probe.metres, probe.end))
                    }
                }
            }
            let probe = probes[cycle]
            expectMatch(index.nearest(to: probe.point), (probe.metres, probe.end))
        }
        precondition(releasedIndex == nil, "Route index owner outlived its last use")
    }
    return (concurrentChecks, recreateCycles)
}

private func measureProductionAdapter() {
    func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))]
    }
    func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    for (name, count) in [("rolling_2k", 2_000), ("rolling_80k", 80_000), ("hairpins_80k", 80_000)] {
        let points = (0..<count).map { i -> RoutePoint in
            if name.hasPrefix("hairpins") {
                let row = i / 400, offset = i % 400
                let column = Double(row.isMultiple(of: 2) ? offset : 399 - offset)
                return RoutePoint(latitude: 37 + Double(row) * 0.000035 + sin(column * 0.035) * 0.0004,
                                  longitude: -122 + column * 0.00002)
            }
            return RoutePoint(latitude: 37 + sin(Double(i) * 0.015) * 0.002,
                              longitude: -122 + Double(i) * 0.000005)
        }
        guard let track = RouteTrack(points) else { fatalError("Invalid performance fixture") }
        let queries = (0..<128).map { i in
            let point = track.point(at: track.length * Double(i) / 127)
            return RoutePoint(latitude: point.latitude + 0.0007, longitude: point.longitude)
        }
        // Nearby results can fall behind the cursor. Match only against
        // the remaining route, including the original start of the window.
        let cursor = track.length * 0.75
        let span = min(2_000, track.length / 8)
        let nearby = (0..<128).map { i in
            let point = track.point(at: cursor + (Double(i) * 3 / 127 - 1) * span)
            return RoutePoint(latitude: point.latitude + 0.0007, longitude: point.longitude)
        }
        var corridorTimes: [String: [Double]] = [:]
        var firstPass: [(metres: Double, segmentIndex: Int)] = []
        var builds: [String: [Double]] = ["swift": [], "rust": []]
        var queryTimes: [String: [Double]] = ["swift": [], "rust": []]
        var checksum = 0.0
        // Paired and alternating; the first two pairs warm both backends.
        for sample in 0..<13 {
            for preferRust in sample.isMultiple(of: 2) ? [false, true] : [true, false] {
                let start = now()
                let index = RouteSnapIndex(track: track, preferRust: preferRust)
                let built = now()
                precondition(index.backend == (preferRust ? .rust : .swift))
                let key = index.backend.rawValue
                if sample >= 2 { builds[key, default: []].append(Double(built - start) / 1_000_000) }
                for point in queries {
                    let begin = now()
                    guard let result = index.nearest(to: point, preferredDistance: track.length * 0.4) else {
                        fatalError("Performance query unexpectedly failed")
                    }
                    let elapsed = now() - begin
                    checksum += result.metres
                    if sample >= 2 { queryTimes[key, default: []].append(Double(elapsed) / 1_000) }
                }
                let window = cursor...track.length
                let begin = now()
                let matches = nearby.compactMap { index.nearest(to: $0, preferredDistance: cursor, within: window) }
                let elapsed = now() - begin
                precondition(matches.count == nearby.count, "Lost a remaining-route match")
                if firstPass.isEmpty { firstPass = matches }
                for (match, expected) in zip(matches, firstPass) { expectMatch(match, expected) }
                if sample >= 2 { corridorTimes[key, default: []].append(Double(elapsed) / 1_000_000) }
                withExtendedLifetime(index) {}
            }
        }
        precondition(checksum.isFinite && checksum > 0)
        for key in ["swift", "rust"] {
            print("ROUTE_INDEX_APP_PERF fixture=\(name) backend=\(key) build_ms_median=\(percentile(builds[key]!, 0.5)) "
                  + "query_us_p50=\(percentile(queryTimes[key]!, 0.5)) query_us_p95=\(percentile(queryTimes[key]!, 0.95)) "
                  + "corridor_128_ms_median=\(percentile(corridorTimes[key]!, 0.5))")
        }
    }
}

let parity = verifyParity()
verifyABIStatuses()
verifyFacadeBoundaries()
verifyOversizeFallback()
let ownership = verifyOwnerLifetime()
measureProductionAdapter()
print("ROUTE_INDEX_APP_CHECK nearest=\(parity.nearest) exhaustive=\(parity.nearest) candidates=\(parity.candidates) "
      + "concurrent=\(ownership.concurrent) recreate_cycles=\(ownership.recreateCycles) status=passed")
