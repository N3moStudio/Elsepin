import Foundation
#if canImport(ElsepinRouteIndexC)
import ElsepinRouteIndexC
#elseif ELSEPIN_REQUIRE_RUST
#error("The app requires its built Rust route index; refusing a silent Swift-only build")
#endif

struct RoutePoint: Equatable, Codable, Sendable {
    let latitude: Double
    let longitude: Double
    var isValid: Bool { latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude) }

    static func longitudeDelta(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 360)
        if result > 180 { result -= 360 }
        if result < -180 { result += 360 }
        return result
    }
    func distance(to other: RoutePoint) -> Double {
        let a = latitude * .pi / 180, b = other.latitude * .pi / 180
        let d = (b - a) / 2, l = Self.longitudeDelta(other.longitude - longitude) * .pi / 360
        let h = min(1, max(0, sin(d) * sin(d) + cos(a) * cos(b) * sin(l) * sin(l)))
        return 6_371_000 * 2 * atan2(sqrt(h), sqrt(1 - h))
    }
    func interpolated(to other: RoutePoint, fraction: Double) -> RoutePoint {
        interpolated(to: other, fraction: fraction, projectedYs: nil)
    }
    fileprivate func interpolated(to other: RoutePoint, fraction: Double, projectedYs: (Double, Double)?) -> RoutePoint {
        let t = min(1, max(0, fraction))
        if t == 0 { return self }
        if t == 1 { return other }
        // MapKit draws polyline segments in Mercator space. Use that same
        // line for the distance cursor, marker, and nearest-point calculation.
        let (startY, endY) = projectedYs ?? (mercatorY, other.mercatorY)
        let y = startY + (endY - startY) * t
        return RoutePoint(latitude: atan(sinh(y)) * 180 / .pi,
                          longitude: Self.longitudeDelta(longitude + Self.longitudeDelta(other.longitude - longitude) * t))
    }
    var mercatorY: Double {
        let radians = min(85.05112878, max(-85.05112878, latitude)) * .pi / 180
        return log(tan(.pi / 4 + radians / 2))
    }
}

/// A short, display-only traverse between two acknowledged positions.
struct RouteMarkerTravel {
    static let frameInterval = 1.0 / 30

    let fromMetres: Double
    let toMetres: Double
    let duration: TimeInterval

    static func rapidTurn(on track: RouteTrack, from: Double, to: Double,
                          speed: Double, acknowledgementInterval: TimeInterval) -> Self? {
        // Keep straight, low-speed, stalled and unusually large updates on their
        // normal path. The native route worker still writes the approved endpoints.
        guard speed.isFinite, speed >= 150 * 0.44704, (30...60).contains(to - from),
              (0.25...0.7).contains(acknowledgementInterval) else { return nil }
        let span = track.turnSpan(from: from, to: to)
        guard !span.truncated, span.turns > 0, span.chordError >= 3.5 else { return nil }
        return Self(fromMetres: from, toMetres: to, duration: min(0.36, acknowledgementInterval * 0.72))
    }

    func point(on track: RouteTrack, elapsed: TimeInterval) -> RoutePoint {
        let fraction = elapsed.isFinite ? min(1, max(0, elapsed / duration)) : 1
        return track.point(at: fromMetres + fraction * (toMetres - fromMetres))
    }
}

struct RouteTrack: Sendable {
    let points: [RoutePoint]
    let cumulative: [Double]
    fileprivate let projectedY: [Double]
    var length: Double { cumulative.last ?? 0 }

    init?(_ input: [RoutePoint]) {
        guard input.count > 1, input.allSatisfy(\.isValid) else { return nil }
        var clean: [RoutePoint] = [], distances: [Double] = []
        clean.reserveCapacity(input.count)
        distances.reserveCapacity(input.count)
        for point in input {
            if let previous = clean.last {
                let distance = previous.distance(to: point)
                if distance < 0.001 { continue }
                distances.append((distances.last ?? 0) + distance)
            } else { distances.append(0) }
            clean.append(point)
        }
        guard clean.count > 1, let length = distances.last, length.isFinite, length > 0 else { return nil }
        points = clean
        cumulative = distances
        projectedY = clean.map(\.mercatorY)
    }

    func point(at metres: Double) -> RoutePoint {
        let target = metres.isFinite ? min(length, max(0, metres)) : 0
        if target <= 0 { return points[0] }
        if target >= length { return points[points.count - 1] }
        let end = segmentEnd(at: target)
        let start = cumulative[end - 1], span = cumulative[end] - start
        return points[end - 1].interpolated(to: points[end], fraction: (target - start) / span,
                                           projectedYs: (projectedY[end - 1], projectedY[end]))
    }

    /// Screen bearing of the current polyline segment, including date-line crossings.
    func course(at metres: Double) -> Double {
        segmentCourse(endingAt: segmentEnd(at: metres.isFinite ? metres : 0))
    }

    private func segmentCourse(endingAt end: Int) -> Double {
        let east = RoutePoint.longitudeDelta(points[end].longitude - points[end - 1].longitude) * .pi / 180
        let north = projectedY[end] - projectedY[end - 1]
        return (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    static let sharpTurnDegrees = 60.0

    func turnAngle(atVertex index: Int) -> Double {
        Self.turnAngle(from: segmentCourse(endingAt: index), to: segmentCourse(endingAt: index + 1))
    }

    /// Distances stay fixed when the target changes. Reuse the outgoing
    /// bearing as the next incoming one while scanning a dense track.
    var sharpCornerDistances: [Double] {
        guard points.count > 2 else { return [] }
        var distances: [Double] = []
        var incoming = segmentCourse(endingAt: 1)
        for vertex in 1..<(points.count - 1) {
            let outgoing = segmentCourse(endingAt: vertex + 1)
            if Self.turnAngle(from: incoming, to: outgoing) >= Self.sharpTurnDegrees {
                distances.append(cumulative[vertex])
            }
            incoming = outgoing
        }
        return distances
    }

    private static func turnAngle(from incoming: Double, to outgoing: Double) -> Double {
        abs(RoutePoint.longitudeDelta(outgoing - incoming))
    }

    private func segmentEnd(at metres: Double) -> Int {
        var low = 1, high = cumulative.count - 1
        while low < high {
            let mid = (low + high) / 2
            if cumulative[mid] <= metres { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// A turn can be an exact write endpoint. Do not treat a nearby sample
    /// on the approach or the departure as another corner.
    func isSharpTurn(at metres: Double) -> Bool {
        guard metres.isFinite, metres > 0, metres < length else { return false }
        let index = firstVertex(after: metres) - 1
        return index > 0 && cumulative[index] == metres
            && turnAngle(atVertex: index) >= Self.sharpTurnDegrees
    }

    func firstVertex(after metres: Double) -> Int {
        guard metres < length else { return points.endIndex }
        return metres < 0 ? points.startIndex : segmentEnd(at: metres)
    }

    /// Keep every acknowledged segment within one metre of the travelled polyline.
    /// Dense tracks bound the work per command, and a corner can become a write endpoint.
    func nextWrite(from start: Double, toward end: Double) -> Double {
        guard end > start else { return start }
        let span = turnSpan(from: start, to: end)
        // Even a slow approach can cut across a right angle by less than a
        // metre. Land on the actual vertex and validate the shorter chord too.
        if let corner = span.firstCorner {
            return nextWrite(from: start, toward: corner)
        }
        guard span.truncated || span.chordError > 1 else { return end }
        var low = firstVertex(after: start)
        var high = min(firstVertex(after: end) - 1, low + 63)
        while low < high {
            let middle = (low + high + 1) / 2
            let prefix = turnSpan(from: start, to: cumulative[middle])
            if prefix.chordError <= 1 { low = middle } else { high = middle - 1 }
        }
        return min(end, cumulative[low])
    }

    /// Geometry between two playback samples. Bounds work even for a pathological track.
    func turnSpan(from start: Double, to end: Double) -> (turns: Int, examined: Int, truncated: Bool, chordError: Double, firstCorner: Double?) {
        guard start.isFinite, end.isFinite, start >= 0, end <= length, end > start else {
            return (0, 0, false, 0, nil)
        }
        let first = firstVertex(after: start)
        let last = firstVertex(after: end)
        let limit = min(first + 64, last)
        if first == last { return (0, 0, false, 0, nil) }
        var firstCorner: Double?
        let origin = point(at: start)
        let target = point(at: end)
        let metresPerRadian = 6_371_000 * max(0.000001, cos(origin.latitude * .pi / 180))
        let dx = RoutePoint.longitudeDelta(target.longitude - origin.longitude) * .pi / 180
        let dy = target.mercatorY - origin.mercatorY
        let squared = dx * dx + dy * dy
        var turns = 0, examined = 0, error = 0.0
        for index in first..<limit where index < points.count - 1 && cumulative[index] < end {
            examined += 1
            let angle = turnAngle(atVertex: index)
            if angle >= 25 { turns += 1 }
            if firstCorner == nil, angle >= Self.sharpTurnDegrees { firstCorner = cumulative[index] }
            let x = RoutePoint.longitudeDelta(points[index].longitude - origin.longitude) * .pi / 180
            let y = projectedY[index] - origin.mercatorY
            let t = squared > 0 ? min(1, max(0, (x * dx + y * dy) / squared)) : 0
            error = max(error, hypot(x - dx * t, y - dy * t) * metresPerRadian)
        }
        return (turns, examined, last > limit && cumulative[limit] < end, error, firstCorner)
    }

    func nearest(to query: RoutePoint, preferredDistance: Double = 0,
                 continuityTolerance: Double = 0) -> (metres: Double, point: RoutePoint)? {
        guard query.isValid else { return nil }
        let queryY = query.mercatorY
        let metresPerRadian = 6_371_000 * max(0.000001, cos(query.latitude * .pi / 180))
        func candidate(_ index: Int) -> (metres: Double, distance: Double) {
            let a = points[index - 1], b = points[index]
            let dx = RoutePoint.longitudeDelta(b.longitude - a.longitude) * .pi / 180
            let dy = projectedY[index] - projectedY[index - 1]
            let qx = RoutePoint.longitudeDelta(query.longitude - a.longitude) * .pi / 180
            let qy = queryY - projectedY[index - 1]
            let denominator = dx * dx + dy * dy
            let t = denominator > 0 ? min(1, max(0, (qx * dx + qy * dy) / denominator)) : 0
            let metres = cumulative[index - 1] + (cumulative[index] - cumulative[index - 1]) * t
            return (metres, hypot(qx - dx * t, qy - dy * t) * metresPerRadian)
        }
        var bestMetres = 0.0, bestDistance = Double.infinity
        for index in 1..<points.count {
            let (metres, distance) = candidate(index)
            if distance < bestDistance - 0.05 || (abs(distance - bestDistance) <= 0.05 && abs(metres - preferredDistance) < abs(bestMetres - preferredDistance)) {
                bestDistance = distance
                bestMetres = metres
            }
        }
        // A tiny screen-derived tolerance keeps a drag on its current branch
        // at intersections. Move clearly onto the other branch to select it.
        if continuityTolerance.isFinite, continuityTolerance > 0 {
            let limit = bestDistance + continuityTolerance
            for index in 1..<points.count {
                let (metres, distance) = candidate(index)
                if distance <= limit, abs(metres - preferredDistance) < abs(bestMetres - preferredDistance) {
                    bestMetres = metres
                }
            }
        }
        return (bestMetres, point(at: bestMetres))
    }
}

/// Owns one immutable backend. Copies of a planned route keep sharing this object.
/// The existing route cache constructs it off the main actor. The app's build
/// requires the real C module; portable Foundation-only tests use the Swift path.
final class RouteSnapIndex: Sendable {
    enum Backend: String, Sendable { case swift, rust }
    private let track: RouteTrack
    private let native: SwiftRouteSnapIndex?
    #if canImport(ElsepinRouteIndexC)
    private let foreign: RustRouteIndex?
    #endif
    let backend: Backend

    init(track: RouteTrack, preferRust: Bool = true) {
        self.track = track
        #if canImport(ElsepinRouteIndexC)
        if preferRust, let index = RustRouteIndex(track: track) {
            foreign = index
            native = nil
            backend = .rust
            return
        }
        foreign = nil
        #endif
        native = SwiftRouteSnapIndex(track: track)
        backend = .swift
    }

    func nearest(to point: RoutePoint, preferredDistance: Double = 0,
                 within range: ClosedRange<Double>? = nil) -> (metres: Double, segmentIndex: Int)? {
        // Malformed cursors cannot select an arbitrary route branch. In
        // particular, keep nonfinite values away from the foreign boundary.
        guard point.isValid, preferredDistance.isFinite else { return nil }
        if let range, !range.lowerBound.isFinite || !range.upperBound.isFinite { return nil }
        // Before departure the search corridor covers the entire track.
        // Every segment already clamps projections to its own endpoints.
        let range = range == 0...track.length ? nil : range
        #if canImport(ElsepinRouteIndexC)
        if let foreign {
            switch foreign.nearest(to: point, preferredDistance: preferredDistance, within: range) {
            case .match(let metres, let segment): return (metres, segment)
            case .noMatch: return nil
            case .unavailable:
                // A foreign failure is not a valid no-match. Preserve selection
                // correctness without allocating/rebuilding a tree on the UI thread.
                return exhaustiveNearest(to: point, preferredDistance: preferredDistance, within: range)
            }
        }
        #endif
        return native?.nearest(to: point, preferredDistance: preferredDistance, within: range)
    }

    func candidateSegments(near point: RoutePoint, preferredDistance: Double) -> [Int] {
        guard let nearest = nearest(to: point, preferredDistance: preferredDistance) else { return [] }
        let cumulative = track.cumulative
        var low = 1, high = cumulative.count - 1
        while low < high {
            let middle = (low + high) / 2
            if cumulative[middle] < preferredDistance { low = middle + 1 } else { high = middle }
        }
        // Merge the two ordered neighborhoods directly on each drag update.
        var result = [Int]()
        result.reserveCapacity(6)
        for center in [min(low, nearest.segmentIndex), max(low, nearest.segmentIndex)] {
            let first = max((result.last ?? 0) + 1, center - 1)
            let last = min(cumulative.count - 1, center + 1)
            if first <= last { result.append(contentsOf: first...last) }
        }
        return result
    }

    // Same finite-input Mercator metric, inclusive range clipping and tie policy
    // as the indexed Swift path. Exposed internally for fallback parity checks.
    func exhaustiveNearest(to point: RoutePoint, preferredDistance: Double = 0,
                           within range: ClosedRange<Double>? = nil) -> (metres: Double, segmentIndex: Int)? {
        guard point.isValid, preferredDistance.isFinite else { return nil }
        if let range, !range.lowerBound.isFinite || !range.upperBound.isFinite { return nil }
        let queryY = point.mercatorY
        let queryX = point.longitude * .pi / 180
        var bestDistance = Double.infinity, bestMetres = 0.0, bestIndex = 1
        var radiusSquared = Double.infinity
        let tie = 1e-12
        for shift in [0, -2 * Double.pi, 2 * Double.pi] {
            for end in 1..<track.points.count {
                let start = track.cumulative[end - 1]
                let length = track.cumulative[end] - start
                if let range, start + length < range.lowerBound || start > range.upperBound { continue }
                let a = track.points[end - 1], b = track.points[end]
                let dx = RoutePoint.longitudeDelta(b.longitude - a.longitude) * .pi / 180
                let dy = track.projectedY[end] - track.projectedY[end - 1]
                let qx = queryX + shift - a.longitude * .pi / 180
                let qy = queryY - track.projectedY[end - 1]
                let denominator = dx * dx + dy * dy
                var fraction = denominator > 0 ? min(1, max(0, (qx * dx + qy * dy) / denominator)) : 0
                if let range {
                    fraction = max((range.lowerBound - start) / length,
                                   min((range.upperBound - start) / length, fraction))
                }
                let ex = qx - dx * fraction, ey = qy - dy * fraction
                let squared = ex * ex + ey * ey
                guard squared <= radiusSquared else { continue }
                let metres = start + length * fraction
                let distance = sqrt(squared)
                if distance >= bestDistance - tie {
                    let preference = abs(metres - preferredDistance)
                    let bestPreference = abs(bestMetres - preferredDistance)
                    let earlier = metres < bestMetres || (metres == bestMetres && end < bestIndex)
                    guard abs(distance - bestDistance) <= tie,
                          preference < bestPreference || (preference == bestPreference && earlier) else { continue }
                }
                bestDistance = distance; bestMetres = metres; bestIndex = end
                radiusSquared = (distance + tie) * (distance + tie)
            }
        }
        return bestDistance.isFinite ? (bestMetres, bestIndex) : nil
    }
}

#if canImport(ElsepinRouteIndexC)
/// The C implementation owns its copied vertices and exposes immutable queries.
/// ARC owns the sole handle; each query retains this owner until the call returns.
/// There is no explicit close method that could race a reader or destroy it twice.
private final class RustRouteIndex: @unchecked Sendable {
    enum Result { case match(Double, Int), noMatch, unavailable }
    private let handle: OpaquePointer
    private let segmentCount: Int
    private let length: Double

    init?(track: RouteTrack) {
        guard track.points.count <= Int(EP_ROUTE_MAX_VERTICES) else { return nil }
        let vertices = track.points.indices.map { i in
            EPRouteVertex(longitude_degrees: track.points[i].longitude,
                          mercator_y: track.projectedY[i], cumulative_metres: track.cumulative[i])
        }
        var created: OpaquePointer?
        let status = vertices.withUnsafeBufferPointer {
            ep_index_create($0.baseAddress, $0.count, &created)
        }
        guard status == Int32(EP_ROUTE_OK), let created else { return nil }
        handle = created
        segmentCount = track.points.count - 1
        length = track.length
    }

    deinit { _ = ep_index_destroy(handle) }

    func nearest(to point: RoutePoint, preferredDistance: Double,
                 within range: ClosedRange<Double>?) -> Result {
        withExtendedLifetime(self) {
            var result = EPNearestResult(metres: 0, segment_index: 0)
            let status = ep_index_nearest(handle, point.latitude, point.longitude, preferredDistance,
                range == nil ? 0 : 1, range?.lowerBound ?? 0, range?.upperBound ?? 0, &result)
            if status == Int32(EP_ROUTE_NO_MATCH) { return .noMatch }
            guard status == Int32(EP_ROUTE_OK), result.metres.isFinite,
                  result.metres >= 0, result.metres <= length,
                  let segment = Int(exactly: result.segment_index),
                  segment > 0, segment <= segmentCount else { return .unavailable }
            return .match(result.metres, segment)
        }
    }
}
#endif

/// A cached Mercator index supplies the nearest segment without rescanning a
/// long route on every finger movement. The map refines these candidates in
/// its own screen coordinates before selecting an exact distance cursor.
final class SwiftRouteSnapIndex: Sendable {
    private struct Segment {
        let index: Int
        let x: Double, y: Double, dx: Double, dy: Double
        let startMetres: Double, length: Double
        var minX: Double { min(x, x + dx) }
        var maxX: Double { max(x, x + dx) }
        var minY: Double { min(y, y + dy) }
        var maxY: Double { max(y, y + dy) }
        func centerSum(horizontal: Bool) -> Double { horizontal ? x + (x + dx) : y + (y + dy) }
    }
    private struct Node {
        var minX: Double, minY: Double, maxX: Double, maxY: Double
        var lower: Int, upper: Int
        var left = -1, right = -1
        init(segments: [Segment], range: Range<Int>) {
            lower = range.lowerBound
            upper = range.upperBound
            let first = segments[lower]
            minX = first.minX; maxX = first.maxX
            minY = first.minY; maxY = first.maxY
            for index in (lower + 1)..<upper {
                let segment = segments[index]
                minX = min(minX, segment.minX); maxX = max(maxX, segment.maxX)
                minY = min(minY, segment.minY); maxY = max(maxY, segment.maxY)
            }
        }
        mutating func enclose(_ other: Node) {
            minX = min(minX, other.minX); maxX = max(maxX, other.maxX)
            minY = min(minY, other.minY); maxY = max(maxY, other.maxY)
        }
        func centerSum(horizontal: Bool) -> Double { horizontal ? minX + maxX : minY + maxY }
        func distanceSquared(x: Double, y: Double) -> Double {
            let dx = max(minX - x, max(0, x - maxX))
            let dy = max(minY - y, max(0, y - maxY))
            return dx * dx + dy * dy
        }
    }
    private let segments: [Segment]
    private let nodes: [Node]

    init(track: RouteTrack) {
        let segments = (1..<track.points.count).map { index in
            let a = track.points[index - 1], b = track.points[index]
            let startY = track.projectedY[index - 1]
            return Segment(index: index, x: a.longitude * .pi / 180, y: startY,
                dx: RoutePoint.longitudeDelta(b.longitude - a.longitude) * .pi / 180,
                dy: track.projectedY[index] - startY, startMetres: track.cumulative[index - 1],
                length: track.cumulative[index] - track.cumulative[index - 1])
        }
        // Adjacent route segments usually occupy one small area. Compute their
        // bounds once, then spatially partition blocks instead of sorting each
        // individual segment at every level on winding routes.
        let leafSize = 8
        let blocks = stride(from: 0, to: segments.count, by: leafSize).map { lower in
            Node(segments: segments, range: lower..<min(lower + leafSize, segments.count))
        }
        var extent = blocks[0]
        for block in blocks.dropFirst() { extent.enclose(block) }
        // A widely scattered import or date-line crossing can span many search
        // cells in just a few vertices. Split those blocks back into individual
        // segments so their large boxes do not defeat nearest-query pruning.
        let cellFraction = min(1, 4 / sqrt(Double(blocks.count)))
        let maxWidth = (extent.maxX - extent.minX) * cellFraction
        let maxHeight = (extent.maxY - extent.minY) * cellFraction
        // Sample the bounds already computed above. When most blocks span
        // multiple cells, partition segments directly and skip block expansion.
        let samples = min(32, blocks.count)
        var scattered = 0
        for sample in 0..<samples {
            let block = blocks[sample * blocks.count / samples]
            if block.maxX - block.minX > maxWidth || block.maxY - block.minY > maxHeight { scattered += 1 }
        }
        let tree: (order: [Int], nodes: [Node])
        if scattered * 2 >= samples {
            tree = Self.segmentTree(segments, leafSize: leafSize)
        } else {
            tree = Self.blockTree(segments, blocks: blocks, maxWidth: maxWidth, maxHeight: maxHeight, leafSize: leafSize)
        }
        // Store leaves contiguously so queries do not chase a second array.
        // Segment.index still identifies the original route segment.
        self.segments = tree.order.map { segments[$0] }
        nodes = tree.nodes
    }

    private static func segmentTree(_ segments: [Segment], leafSize: Int) -> (order: [Int], nodes: [Node]) {
        var order = Array(segments.indices)
        var nodes: [Node] = []
        nodes.reserveCapacity(max(1, segments.count / 2))
        func build(_ lower: Int, _ upper: Int, sortedHorizontally: Bool? = nil) -> Int {
            let first = order[lower]
            var node = Node(segments: segments, range: first..<(first + 1))
            node.lower = lower
            node.upper = upper
            for offset in (lower + 1)..<upper {
                let segment = segments[order[offset]]
                node.minX = min(node.minX, segment.minX); node.maxX = max(node.maxX, segment.maxX)
                node.minY = min(node.minY, segment.minY); node.maxY = max(node.maxY, segment.maxY)
            }
            let index = nodes.count
            nodes.append(node)
            if upper - lower > leafSize {
                let horizontal = partition(&order, range: lower..<upper, node: node, sortedHorizontally: sortedHorizontally) {
                    segments[$0].centerSum(horizontal: $1)
                }
                let middle = (lower + upper) / 2
                node.left = build(lower, middle, sortedHorizontally: horizontal)
                node.right = build(middle, upper, sortedHorizontally: horizontal)
                nodes[index] = node
            }
            return index
        }
        _ = build(0, segments.count)
        return (order, nodes)
    }

    private static func blockTree(_ segments: [Segment], blocks: [Node], maxWidth: Double, maxHeight: Double,
                                  leafSize: Int) -> (order: [Int], nodes: [Node]) {
        var items: [Node] = []
        items.reserveCapacity(blocks.count)
        for block in blocks {
            if block.maxX - block.minX <= maxWidth && block.maxY - block.minY <= maxHeight {
                items.append(block)
            } else {
                for i in block.lower..<block.upper {
                    items.append(Node(segments: segments, range: i..<(i + 1)))
                }
            }
        }
        var itemOrder = Array(items.indices)
        var order: [Int] = []
        order.reserveCapacity(segments.count)
        var nodes: [Node] = []
        nodes.reserveCapacity(2 * blocks.count)
        func build(_ lower: Int, _ upper: Int, sortedHorizontally: Bool? = nil) -> Int {
            var node = items[itemOrder[lower]]
            var count = node.upper - node.lower
            for offset in (lower + 1)..<upper {
                let item = items[itemOrder[offset]]
                node.enclose(item)
                count += item.upper - item.lower
            }
            let index = nodes.count
            nodes.append(node)
            if count > leafSize {
                let horizontal = partition(&itemOrder, range: lower..<upper, node: node, sortedHorizontally: sortedHorizontally) {
                    items[$0].centerSum(horizontal: $1)
                }
                let middle = (lower + upper) / 2
                node.left = build(lower, middle, sortedHorizontally: horizontal)
                node.right = build(middle, upper, sortedHorizontally: horizontal)
            } else {
                node.lower = order.count
                for offset in lower..<upper {
                    let item = items[itemOrder[offset]]
                    order.append(contentsOf: item.lower..<item.upper)
                }
                node.upper = order.count
            }
            nodes[index] = node
            return index
        }
        _ = build(0, items.count)
        return (order, nodes)
    }

    private static func partition(_ order: inout [Int], range: Range<Int>, node: Node, sortedHorizontally: Bool?,
                                  center: (Int, Bool) -> Double) -> Bool {
        let horizontal = node.maxX - node.minX >= node.maxY - node.minY
        // A slice inherited from a same-axis split is already stably sorted.
        if sortedHorizontally != horizontal {
            order[range].sort { center($0, horizontal) < center($1, horizontal) }
        }
        return horizontal
    }

    func nearest(to point: RoutePoint, preferredDistance: Double = 0,
                 within range: ClosedRange<Double>? = nil) -> (metres: Double, segmentIndex: Int)? {
        guard point.isValid, !nodes.isEmpty else { return nil }
        let queryY = point.mercatorY
        var bestDistance = Double.infinity, bestMetres = 0.0, bestIndex = 1
        var radiusSquared = Double.infinity
        let tie = 1e-12
        func search(_ nodeIndex: Int, lowerBound: Double, x: Double) {
            // The parent computed this bound to choose traversal order. Check it
            // against the latest radius, which the first child may have reduced.
            guard lowerBound <= radiusSquared else { return }
            let node = nodes[nodeIndex]
            if node.left < 0 {
                for offset in node.lower..<node.upper {
                    let segment = segments[offset]
                    let endMetres = segment.startMetres + segment.length
                    if let range, endMetres < range.lowerBound || segment.startMetres > range.upperBound { continue }
                    let qx = x - segment.x, qy = queryY - segment.y
                    let denominator = segment.dx * segment.dx + segment.dy * segment.dy
                    var fraction = denominator > 0 ? min(1, max(0, (qx * segment.dx + qy * segment.dy) / denominator)) : 0
                    if let range {
                        let lower = (range.lowerBound - segment.startMetres) / segment.length
                        let upper = (range.upperBound - segment.startMetres) / segment.length
                        fraction = max(lower, min(upper, fraction))
                    }
                    let dx = qx - segment.dx * fraction, dy = qy - segment.dy * fraction
                    let squared = dx * dx + dy * dy
                    guard squared <= radiusSquared else { continue }
                    let metres = segment.startMetres + segment.length * fraction
                    let distance = sqrt(squared)
                    if distance >= bestDistance - tie {
                        let preference = abs(metres - preferredDistance), bestPreference = abs(bestMetres - preferredDistance)
                        let earlier = metres < bestMetres || (metres == bestMetres && segment.index < bestIndex)
                        guard abs(distance - bestDistance) <= tie,
                              preference < bestPreference || (preference == bestPreference && earlier) else { continue }
                    }
                    bestDistance = distance; bestMetres = metres; bestIndex = segment.index
                    radiusSquared = (distance + tie) * (distance + tie)
                }
            } else {
                let left = nodes[node.left].distanceSquared(x: x, y: queryY)
                let right = nodes[node.right].distanceSquared(x: x, y: queryY)
                if left <= right {
                    search(node.left, lowerBound: left, x: x)
                    search(node.right, lowerBound: right, x: x)
                } else {
                    search(node.right, lowerBound: right, x: x)
                    search(node.left, lowerBound: left, x: x)
                }
            }
        }
        // Each segment follows the shortest longitude span. Check adjacent
        // world copies so routes crossing the date line remain continuous.
        let x = point.longitude * .pi / 180
        // Start with the local world so distant world copies can be pruned
        // immediately when a route does not cross the date line.
        for shift in [0, -2 * Double.pi, 2 * Double.pi] {
            let queryX = x + shift
            search(0, lowerBound: nodes[0].distanceSquared(x: queryX, y: queryY), x: queryX)
        }
        return bestDistance.isFinite ? (bestMetres, bestIndex) : nil
    }
}

struct RouteScreenPoint: Equatable {
    let x: Double
    let y: Double
}

struct RouteScreenSegment {
    let start: RouteScreenPoint
    let end: RouteScreenPoint
    let startMetres: Double
    let endMetres: Double
}

struct RouteScreenSnap: Equatable {
    let metres: Double
    let point: RouteScreenPoint
    let distance: Double

    /// Map-projected endpoints are authoritative. Only subpixel ties prefer
    /// the prior branch; no multi-pixel allowance can hold a marker at a corner.
    static func closest(to query: RouteScreenPoint, segments: [RouteScreenSegment], preferredDistance: Double) -> Self? {
        guard query.x.isFinite, query.y.isFinite else { return nil }
        var best: Self?
        for segment in segments {
            guard segment.start.x.isFinite, segment.start.y.isFinite, segment.end.x.isFinite, segment.end.y.isFinite,
                  segment.startMetres.isFinite, segment.endMetres.isFinite, segment.endMetres > segment.startMetres else { continue }
            let dx = segment.end.x - segment.start.x, dy = segment.end.y - segment.start.y
            let qx = query.x - segment.start.x, qy = query.y - segment.start.y
            let denominator = dx * dx + dy * dy
            guard denominator > 0 else { continue }
            let fraction = min(1, max(0, (qx * dx + qy * dy) / denominator))
            let point = RouteScreenPoint(x: segment.start.x + fraction * dx, y: segment.start.y + fraction * dy)
            let candidate = Self(metres: segment.startMetres + fraction * (segment.endMetres - segment.startMetres),
                                 point: point, distance: hypot(query.x - point.x, query.y - point.y))
            if let current = best {
                if candidate.distance < current.distance - 0.25 ||
                    (abs(candidate.distance - current.distance) <= 0.25 && abs(candidate.metres - preferredDistance) < abs(current.metres - preferredDistance)) {
                    best = candidate
                }
            } else { best = candidate }
        }
        return best
    }
}

/// The same distance cursor drives normal playback and explicit forward/back seeks.
struct RouteSeek: Equatable {
    let routeID: UUID
    let metres: Double
    let expiresAt: Date
    func isValid(routeID current: UUID?, now: Date) -> Bool {
        routeID == current && metres.isFinite && metres >= 0 && now < expiresAt
    }
}

struct RouteDrawing {
    static let pointLimit = 5_000
    private(set) var points: [RoutePoint] = []
    private var undoFrames: [[RoutePoint]] = []
    private var redoFrames: [[RoutePoint]] = []
    private var strokeStart: [RoutePoint]?
    var canUndo: Bool { !undoFrames.isEmpty }
    var canRedo: Bool { !redoFrames.isEmpty }
    private(set) var distance: Double = 0

    mutating func replacePoints(_ edited: [RoutePoint]) {
        guard edited.count <= Self.pointLimit, edited.allSatisfy(\.isValid), edited != points else { return }
        endStroke(); remember(points); points = edited; updateDistance()
    }
    mutating func beginStroke() { if strokeStart == nil { strokeStart = points } }
    mutating func append(_ point: RoutePoint, spacing: Double = 2) {
        guard point.isValid, points.count < Self.pointLimit,
              points.last.map({ $0.distance(to: point) >= spacing }) ?? true else { return }
        if strokeStart == nil { remember(points) }
        if let previous = points.last { distance += previous.distance(to: point) }
        points.append(point)
    }
    mutating func endStroke() {
        if let before = strokeStart, before != points { remember(before) }
        strokeStart = nil
    }
    mutating func undo() {
        endStroke()
        guard let previous = undoFrames.popLast() else { return }
        redoFrames.append(points)
        points = previous
        updateDistance()
    }
    mutating func redo() {
        endStroke()
        guard let next = redoFrames.popLast() else { return }
        undoFrames.append(points)
        points = next
        updateDistance()
    }
    mutating func clear() {
        endStroke()
        guard !points.isEmpty else { return }
        remember(points)
        points = []
        distance = 0
    }
    private mutating func updateDistance() {
        distance = zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }
    private mutating func remember(_ frame: [RoutePoint]) {
        undoFrames.append(frame)
        if undoFrames.count > 40 { undoFrames.removeFirst() }
        redoFrames = []
    }
}
