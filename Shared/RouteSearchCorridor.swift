import Foundation

/// Distances always refer to the original itinerary, even when a search starts mid-leg.
struct RouteSearchCorridor {
    struct Region {
        let center: RoutePoint
        let centreMetres: Double
        let diameter: Double
    }
    struct Match: Equatable {
        let metresAlong: Double
        let metresAway: Double
    }

    /// Visit both ends and then bisect the intervening gaps. The queue grows only
    /// as requests are made, including for very long imported tracks.
    struct WindowOrder {
        private let count: Int
        private var issued = 0
        private var gaps: [Range<Int>]
        private var head = 0

        init(count: Int) {
            self.count = max(0, count)
            gaps = count > 2 ? [1..<(count - 1)] : []
        }

        mutating func next() -> Int? {
            guard issued < count else { return nil }
            defer { issued += 1 }
            if issued == 0 { return 0 }
            if (count == 2 && issued == 1) || issued == 2 { return count - 1 }
            let gap = gaps[head]
            head += 1
            let middle = gap.lowerBound + gap.count / 2
            if gap.lowerBound < middle { gaps.append(gap.lowerBound..<middle) }
            if middle + 1 < gap.upperBound { gaps.append((middle + 1)..<gap.upperBound) }
            if head >= 64 && head * 2 >= gaps.count {
                gaps.removeFirst(head)
                head = 0
            }
            return middle
        }
    }

    let track: RouteTrack
    let index: RouteSnapIndex
    private(set) var startMetres: Double
    let width: Double
    var remaining: Double { track.length - startMetres }

    init(track: RouteTrack, index: RouteSnapIndex? = nil, fromMetres: Double = 0, width: Double = 5_000) {
        self.track = track
        self.index = index ?? RouteSnapIndex(track: track)
        startMetres = fromMetres.isFinite ? min(track.length, max(0, fromMetres)) : 0
        self.width = width.isFinite ? max(100, min(20_000, width)) : 5_000
    }

    mutating func start(at metres: Double) {
        if metres.isFinite { startMetres = min(track.length, max(0, metres)) }
    }

    var windowCount: Int {
        guard remaining > 0.001 else { return 0 }
        // Local windows keep a dense neighborhood near the origin from consuming
        // every provider result. Every section is reachable in subsequent batches.
        return Int(ceil(remaining / 8_000))
    }

    func region(at index: Int) -> Region {
        let span = remaining / Double(max(1, windowCount))
        let middle = startMetres + (Double(index) + 0.5) * span
        return Region(center: track.point(at: middle), centreMetres: middle, diameter: span + width * 2)
    }

    func nearestMetres(to point: RoutePoint, preferredMetres: Double? = nil) -> Double? {
        index.nearest(to: point, preferredDistance: preferredMetres ?? startMetres,
                      within: startMetres...track.length)?.metres
    }

    func match(_ point: RoutePoint, preferredMetres: Double? = nil) -> Match? {
        guard remaining > 0.001, let metres = nearestMetres(to: point, preferredMetres: preferredMetres) else { return nil }
        let away = track.point(at: metres).distance(to: point)
        guard away <= width else { return nil }
        // A place behind the cursor can fall inside its circular end cap.
        // Keep it if the remaining path actually passes the place again.
        if startMetres > 0, metres <= startMetres + 0.01,
           let full = index.nearest(to: point, preferredDistance: startMetres),
           full.metres < startMetres - 1, track.point(at: full.metres).distance(to: point) + 1 < away {
            return nil
        }
        return Match(metresAlong: metres, metresAway: away)
    }

    /// Retain relevant places across the itinerary, then display them in travel
    /// order. The input order breaks ties and stays stable between provider pages.
    func representativeIndices(for matches: [Match], relevance: [Int] = [], limit: Int = 30,
                               excluding prior: Set<Int> = []) -> [Int] {
        guard limit > 0, remaining > 0 else { return [] }
        let sectionCount = min(limit, max(3, min(11, windowCount)))
        var sections = Array(repeating: [Int](), count: sectionCount)
        let ranked = matches.indices.filter { !prior.contains($0) }.sorted { left, right in
            if relevance.count == matches.count, relevance[left] != relevance[right] { return relevance[left] < relevance[right] }
            let a = matches[left].metresAway, b = matches[right].metresAway
            return a == b ? left < right : a < b
        }
        for index in ranked {
            let fraction = min(1, max(0, (matches[index].metresAlong - startMetres) / remaining))
            sections[min(sectionCount - 1, Int(fraction * Double(sectionCount)))].append(index)
        }
        var selected: [Int] = []
        for round in 0..<min(limit, sections.map(\.count).max() ?? 0) {
            for section in sections where section.indices.contains(round) && selected.count < limit {
                selected.append(section[round])
            }
        }
        return selected.sorted {
            let left = matches[$0].metresAlong, right = matches[$1].metresAlong
            return left == right ? $0 < $1 : left < right
        }
    }

    /// Keep rows already on screen in place when a provider window or a page arrives.
    func displayIndices(keeping visible: [Int], matches: [Match], relevance: [Int], limit: Int) -> [Int] {
        guard visible.count < matches.count, visible.count < limit else { return visible }
        return visible + representativeIndices(for: matches, relevance: relevance, limit: limit - visible.count,
                                               excluding: Set(visible))
    }

    static func insertionIndex(at metres: Double?, stopMetres: [Double]) -> Int {
        guard let metres, metres.isFinite else { return stopMetres.count }
        return stopMetres.firstIndex { $0 > metres + 0.01 } ?? stopMetres.count
    }

    static func normalized(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func relevance(name: String, query: String) -> Int {
        guard PlaceSearchIntent.category(for: query) == nil else { return 0 }
        let term = normalized(query), title = normalized(name)
        if title == term { return 0 }
        if title.hasPrefix(term) { return 1 }
        if title.contains(term) { return 2 }
        return 3
    }

    static func isDuplicate(name: String, point: RoutePoint, ofName otherName: String, point other: RoutePoint) -> Bool {
        normalized(name) == normalized(otherName) && point.isValid && other.isValid && point.distance(to: other) <= 40
    }
}
