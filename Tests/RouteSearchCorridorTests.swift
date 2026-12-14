import XCTest
@testable import SessionPresentation

final class RouteSearchCorridorTests: XCTestCase {
    private func point(_ longitude: Double, latitude: Double = 0) -> RoutePoint {
        RoutePoint(latitude: latitude, longitude: longitude)
    }

    func testBentRouteFiltersByPathRatherThanItsBoundingBox() throws {
        let track = try XCTUnwrap(RouteTrack([point(0), point(0, latitude: 0.1), point(0.2, latitude: 0.1)]))
        let corridor = RouteSearchCorridor(track: track, width: 500)
        XCTAssertNotNil(corridor.match(point(0.1, latitude: 0.101)))
        XCTAssertNil(corridor.match(point(0.19, latitude: 0.01)))
        XCTAssertNil(corridor.match(point(.nan)))
    }

    func testWindowOrderReachesEverySectionWithoutRepeatsAcrossPageBoundaries() {
        for count in [0, 1, 2, 3, 4, 11, 12, 127, 256, 1_501] {
            var order = RouteSearchCorridor.WindowOrder(count: count)
            let windows = (0..<count).compactMap { _ in order.next() }
            XCTAssertEqual(windows.sorted(), Array(0..<count))
            XCTAssertNil(order.next())
            if count > 2 {
                XCTAssertEqual(windows[0], 0)
                XCTAssertEqual(windows[1], count / 2)
                XCTAssertEqual(windows[2], count - 1)
            }
        }
    }

    func testProgressiveLocalWindowsHaveNoGapsOnShortOrContinentalTrips() throws {
        for end in [0.001, 0.29, 2.0, 9.0, 42.0] {
            let track = try XCTUnwrap(RouteTrack([point(0), point(end)]))
            let corridor = RouteSearchCorridor(track: track, fromMetres: track.length * 0.23)
            let windows = (0..<corridor.windowCount).map { corridor.region(at: $0) }
            XCTAssertTrue(windows.allSatisfy { $0.diameter <= 18_001 && $0.centreMetres >= corridor.startMetres })
            for step in 0...100 {
                let position = corridor.startMetres + corridor.remaining * Double(step) / 100
                XCTAssertTrue(windows.contains {
                    $0.center.distance(to: track.point(at: position)) <= $0.diameter / 2 - corridor.width + 1
                })
            }
            if end > 2 { XCTAssertGreaterThan(windows.count, 11) }
        }
    }

    func testPartialSegmentExcludesBehindAndKeepsUpcomingMatchesAtAbsoluteMetres() throws {
        let track = try XCTUnwrap(RouteTrack([point(0), point(0.1)]))
        let start = track.length / 2
        let corridor = RouteSearchCorridor(track: track, fromMetres: start)
        XCTAssertNil(corridor.match(track.point(at: start - 600)))
        XCTAssertEqual(try XCTUnwrap(corridor.match(track.point(at: start + 600))).metresAlong, start + 600, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(corridor.match(point(0.05, latitude: 0.002))).metresAlong, start, accuracy: 1)
        let complete = RouteSearchCorridor(track: track, fromMetres: track.length + 50)
        XCTAssertEqual(complete.windowCount, 0)
        XCTAssertNil(complete.match(track.point(at: track.length)))
    }

    func testReturnPassOnOverlappingGeometryInsertsAfterTheTurnaround() throws {
        let track = try XCTUnwrap(RouteTrack([point(0), point(0.2), point(0)]))
        let stops = [0.20, 0.5, 0.90].map { $0 * track.length }
        let place = point(0.1)
        let planned = RouteSearchCorridor(track: track)
        let outbound = try XCTUnwrap(planned.match(place, preferredMetres: track.length * 0.2))
        let inbound = try XCTUnwrap(planned.match(place, preferredMetres: track.length * 0.8))
        XCTAssertEqual(outbound.metresAlong, track.length * 0.25, accuracy: 1)
        XCTAssertEqual(inbound.metresAlong, track.length * 0.75, accuracy: 1)
        XCTAssertEqual(RouteSearchCorridor.insertionIndex(at: inbound.metresAlong, stopMetres: stops), 2)
        let live = RouteSearchCorridor(track: track, fromMetres: track.length * 0.55)
        XCTAssertEqual(try XCTUnwrap(live.match(place)).metresAlong, inbound.metresAlong, accuracy: 1)
    }

    func testDenseStartDoesNotDisplaceLaterSectionsOrAnExactNameMatch() throws {
        let track = try XCTUnwrap(RouteTrack([point(0), point(9)]))
        let corridor = RouteSearchCorridor(track: track)
        var matches = (0..<40).map { RouteSearchCorridor.Match(metresAlong: Double($0) * 100, metresAway: 25) }
        let exact = matches.count
        matches.append(.init(metresAlong: 5_000, metresAway: 150))
        let middle = matches.count
        matches.append(.init(metresAlong: track.length / 2, metresAway: 500))
        let end = matches.count
        matches.append(.init(metresAlong: track.length - 200, metresAway: 200))
        var relevance = Array(repeating: 3, count: matches.count)
        relevance[exact] = 0
        let selected = corridor.representativeIndices(for: matches, relevance: relevance, limit: 3)
        XCTAssertEqual(selected, [exact, middle, end])
        let full = corridor.representativeIndices(for: matches, relevance: relevance)
        XCTAssertEqual(full.count, 30)
        XCTAssertTrue(full.contains(exact))
        XCTAssertTrue(full.contains(middle))
        XCTAssertEqual(full.last, end)
    }

    func testDateLineMatchAndFallbackInsertion() throws {
        let track = try XCTUnwrap(RouteTrack([point(179.9), point(-179.9)]))
        let corridor = RouteSearchCorridor(track: track)
        let middle = try XCTUnwrap(corridor.match(point(180)))
        XCTAssertEqual(middle.metresAlong, track.length / 2, accuracy: 1)
        let stops = [track.length * 0.2, track.length * 0.8]
        XCTAssertEqual(RouteSearchCorridor.insertionIndex(at: middle.metresAlong, stopMetres: stops), 1)
        XCTAssertEqual(RouteSearchCorridor.insertionIndex(at: nil, stopMetres: stops), 2)
        XCTAssertEqual(RouteSearchCorridor.insertionIndex(at: .nan, stopMetres: stops), 2)
    }

    func testPagingKeepsVisibleRowsInPlaceAndMakesEveryFoundPlaceReachable() throws {
        let track = try XCTUnwrap(RouteTrack([point(0), point(1)]))
        let corridor = RouteSearchCorridor(track: track)
        let matches = (0..<143).map { number in
            RouteSearchCorridor.Match(metresAlong: Double((number * 43) % 143) * 600, metresAway: Double(number))
        }
        let first = corridor.displayIndices(keeping: [], matches: Array(matches.prefix(8)), relevance: [], limit: 30)
        var visible = first
        for limit in [30, 60, 90, 120, 150] {
            let next = corridor.displayIndices(keeping: visible, matches: matches, relevance: [], limit: limit)
            XCTAssertEqual(Array(next.prefix(visible.count)), visible)
            XCTAssertEqual(next.count, min(matches.count, limit))
            visible = next
        }
        XCTAssertEqual(Set(visible), Set(matches.indices))
    }

    func testFallbackDedupPreservesNearbyBusinessesAndDistantBranches() {
        XCTAssertTrue(RouteSearchCorridor.isDuplicate(name: "Café   Shop", point: point(0), ofName: "CAFE SHOP", point: point(0.0001)))
        XCTAssertFalse(RouteSearchCorridor.isDuplicate(name: "Cafe", point: point(0), ofName: "Grocery", point: point(0)))
        XCTAssertFalse(RouteSearchCorridor.isDuplicate(name: "Cafe", point: point(0), ofName: "Cafe", point: point(0.02)))
        XCTAssertLessThan(RouteSearchCorridor.relevance(name: "Café Shop", query: "CAFE SHOP"),
                          RouteSearchCorridor.relevance(name: "Café Shop Annex", query: "CAFE SHOP"))
        XCTAssertEqual(RouteSearchCorridor.relevance(name: "Corner Market", query: "Groceries"), 0)
    }
}
