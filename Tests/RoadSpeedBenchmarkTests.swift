import Foundation
#if !ELSEPIN_SIMULATOR_BENCHMARK
import XCTest
@testable import SessionPresentation
#endif

/// Synthetic ELSPRD01 cells around a straight route. Each contains a limit in
/// each direction, plus optional unrelated streets and deliberate conflicts.
/// Construct the map once, outside the timed match, without network or GPS.
private struct RoadBenchmark {
    let map: RoadLimitMap
    let track: RouteTrack

    init(cells: Int, adjacent: Int, reverse: Bool = false, gaps: Bool = false, seed: UInt64 = 1) throws {
        var data = Data("ELSPRD01".utf8)
        func append<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
        var state = seed
        func random(_ upper: UInt64) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 16) % upper)
        }

        let firstKey = (37 + 90) * 200 * 72000 + (180 - 122) * 200
        append(UInt32(20261212))
        append(UInt32(cells))
        for i in 0..<cells {
            append(UInt32(firstKey + i))
            append(UInt32(i * (adjacent + 2)))
        }
        func line(_ x: Int, _ y: Int, _ u: Int, _ v: Int, _ east: Int, _ west: Int) {
            for n in [x, y, u, v, east, west] { append(UInt16(truncatingIfNeeded: n)) }
        }
        for i in 0..<cells {
            // The road alternates between two known limits about every 440 m.
            let tagged = !gaps || i % 4 != 1
            line(-50, 2500, 5050, 2500, tagged ? (i.isMultiple(of: 2) ? 4023 : 8851) : 0, tagged ? 6437 : 0)
            let y = gaps && i % 4 == 2 ? 2520 : 2700
            line(-50, y, 5050, y, 3000, 3000)
            for j in 0..<adjacent {
                let x = random(4000), y = random(2100) + (j.isMultiple(of: 2) ? 0 : 2800)
                if j.isMultiple(of: 3) {
                    line(x, 0, x, 5000, 3000, 3000)
                } else {
                    line(x, y, x + random(1000), y + random(180), 5000, 5000)
                }
            }
        }
        map = try RoadLimitMap(data: data)
        let a = RoutePoint(latitude: 37.0025, longitude: -121.9999)
        let b = RoutePoint(latitude: 37.0025, longitude: -122 + Double(cells) * 0.005 - 0.0001)
        track = RouteTrack(reverse ? [b, a] : [a, b])!
    }
}

#if ELSEPIN_SIMULATOR_BENCHMARK
/// Build with -O for the target simulator. The application and this executable
/// link the same architecture's release Rust archive. Timings are evidence only.
@main
private enum RoadSpeedBenchmark {
    static func main() throws {
        precondition(RoadLimitMap.hasRust, "Expected the native matcher")
        for seed in 1...32 {
            let fixture = try RoadBenchmark(cells: 8 + seed, adjacent: 3 * seed,
                reverse: seed.isMultiple(of: 2), gaps: seed.isMultiple(of: 3), seed: UInt64(seed))
            let reference = try fixture.map.match(fixture.track, backend: .swift)
            let native = try fixture.map.match(fixture.track, backend: .rust)
            let automatic = try fixture.map.match(fixture.track)
            precondition(reference.zones == native.zones && automatic.zones == native.zones,
                         "Road matching changed for seed \(seed)")
        }
        // A single uninterrupted run must survive both the 10 km spatial
        // windows and the 1,000 km work counter. Keep it outside timed runs.
        let interstate = try RoadBenchmark(cells: 2_500, adjacent: 0, reverse: true)
        let swiftRun = try interstate.map.match(interstate.track, backend: .swift)
        let rustRun = try interstate.map.match(interstate.track, backend: .rust)
        precondition(interstate.track.length > 1_000_000 && swiftRun.zones.count == 1
                     && swiftRun.zones == rustRun.zones
                     && abs(swiftRun.coveredMetres - interstate.track.length) < 0.001)
        for (name, cells, adjacent) in [("sparse", 128, 0), ("dense", 128, 128), ("long", 1024, 8)] {
            let fixture = try RoadBenchmark(cells: cells, adjacent: adjacent)
            let expected = try fixture.map.match(fixture.track, backend: .swift)
            precondition(expected.zones.count == cells && abs(expected.coveredMetres - fixture.track.length) < 0.001)
            let warm = try fixture.map.match(fixture.track, backend: .rust)
            precondition(warm.zones == expected.zones)
            var swift: [Double] = [], rust: [Double] = []
            func measure(_ backend: RoadLimitMap.Backend) throws -> Double {
                let start = DispatchTime.now().uptimeNanoseconds
                let result = try fixture.map.match(fixture.track, backend: backend)
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                precondition(result.zones == expected.zones)
                return Double(elapsed) / 1e6
            }
            for run in 0..<20 {
                if run.isMultiple(of: 2) {
                    swift.append(try measure(.swift))
                    rust.append(try measure(.rust))
                } else {
                    rust.append(try measure(.rust))
                    swift.append(try measure(.swift))
                }
            }
            swift.sort()
            rust.sort()
            func median(_ times: [Double]) -> Double { (times[9] + times[10]) / 2 }
            let metrics = String(format: "swift_median_ms=%.3f rust_median_ms=%.3f swift_p95_ms=%.3f rust_p95_ms=%.3f",
                                 median(swift), median(rust), swift[18], rust[18])
            print("ROAD_BENCH \(name) metres=\(Int(fixture.track.length)) zones=\(cells) runs=20 \(metrics)")
        }
        print("ROAD_BENCH status=passed parity_cases=33")
    }
}
#else
final class RoadSpeedBenchmarkTests: XCTestCase {
    func testInterstateRunIsContinuousAcrossTileAndWorkBoundaries() throws {
        let fixture = try RoadBenchmark(cells: 2_500, adjacent: 0, reverse: true)
        XCTAssertGreaterThan(fixture.track.length, 1_000_000)
        let result = try fixture.map.match(fixture.track)
        XCTAssertEqual(result.zones.count, 1)
        XCTAssertEqual(result.coveredMetres, fixture.track.length, accuracy: 0.001)
        XCTAssertTrue(result.missingStretches(length: fixture.track.length).isEmpty)
    }

    func testNoisyCellsPreserveLimitsInBothDirections() throws {
        for reverse in [false, true] {
            let fixture = try RoadBenchmark(cells: 16, adjacent: 64, reverse: reverse)
            let result = try fixture.map.match(fixture.track)
            XCTAssertEqual(result.zones.count, reverse ? 1 : 16)
            XCTAssertEqual(result.coveredMetres, fixture.track.length, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(result.limit(at: 100)), (reverse ? 6437.0 : 4023.0) / 360, accuracy: 0.0001)
        }
    }

    func testUnknownAndConflictingCellsAreNotFilled() throws {
        let fixture = try RoadBenchmark(cells: 8, adjacent: 17, gaps: true)
        let result = try fixture.map.match(fixture.track)
        for i in 0..<8 {
            let mid = (Double(i) + 0.5) * fixture.track.length / 8
            XCTAssertEqual(result.limit(at: mid) == nil, i % 4 == 1 || i % 4 == 2)
        }
    }

    func testCancelledRouteDoesNotPublishPartialMatches() async throws {
        let fixture = try RoadBenchmark(cells: 32, adjacent: 8)
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try fixture.map.match(fixture.track)
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled route returned matches")
        } catch is CancellationError {}
    }
}
#endif
