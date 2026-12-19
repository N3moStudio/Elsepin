import Foundation
import XCTest
@testable import SessionPresentation

final class RoadMapCatalogTests: XCTestCase {
    private func catalog() throws -> RoadMapCatalog {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try RoadMapCatalog(data: Data(contentsOf: root.appendingPathComponent("Elsepin/Resources/RoadMaps.json")))
    }

    private func track(_ points: [(Double, Double)]) throws -> RouteTrack {
        try XCTUnwrap(RouteTrack(points.map { RoutePoint(latitude: $0.0, longitude: $0.1) }))
    }

    func testNewportOnlyOffersCaliforniaAndNeverSendsCoordinates() throws {
        let maps = try catalog().regions(for: track([(33.616382,-117.915305), (33.612834,-117.891658)]))
        XCTAssertEqual(maps.map(\.code), ["CA"])
        let ca = try XCTUnwrap(maps.first)
        XCTAssertEqual(ca.bytes, 24_668_436)
        XCTAssertEqual(ca.url.host, "raw.githubusercontent.com")
        XCTAssertEqual(ca.url.lastPathComponent, "us-california.elspeeds")
        XCTAssertNil(ca.url.query)
    }

    func testTranscontinentalRouteIncludesInteriorStatesOnlyOnce() throws {
        let maps = try catalog().regions(for: track([(33.616382,-117.915305), (40.773,-73.981)]))
        let states = Set(maps.map(\.code))
        XCTAssertTrue(states.isSuperset(of: ["CA", "NY", "AZ", "OK"]))
        XCTAssertTrue(states.isDisjoint(with: ["HI", "AK", "WA", "FL"]))
        XCTAssertEqual(states.count, maps.count)
    }

    func testNoMapsOutsideUSAndCorruptCatalogRejected() throws {
        XCTAssertTrue(try catalog().regions(for: track([(51.51,-0.14), (51.49,-0.12)])).isEmpty)
        XCTAssertThrowsError(try RoadMapCatalog(data: Data("[]".utf8)))
    }

    func testBorderingLimitsNeverFillTheGapOrApplyAcrossLongGaps() throws {
        let profile = RoadSpeedProfile(date: 20260810, zones: [
            .init(start: 30, end: 100, metresPerSecond: 12),
            .init(start: 200, end: 250, metresPerSecond: 15),
            .init(start: 600, end: 660, metresPerSecond: 15)
        ])
        let spans = profile.missingStretches(length: 710)
        let context = try XCTUnwrap(profile.borderingLimits(for: spans[1], length: 710))
        XCTAssertEqual(context.before, 12)
        XCTAssertEqual(context.after, 15)
        XCTAssertNil(profile.limit(at: 140))
        XCTAssertEqual(profile.cruise(at: 140, fallback: 8), 8)
        for index in [0, 2, 3] {
            XCTAssertNil(profile.borderingLimits(for: spans[index], length: 710))
        }
    }

    func testNewLimitsPreserveTargetsOnlyOnRemainingSubgaps() throws {
        let old = RoadSpeedProfile(date: 20260810, zones: [.init(start: 0, end: 40, metresPerSecond: 14)])
        let edited = try XCTUnwrap(old.settingStretchMPH(25, for: XCTUnwrap(old.missingStretches(length: 200).last), length: 200))
        let current = RoadSpeedProfile(date: 20260810, zones: old.zones + [.init(start: 85, end: 130, metresPerSecond: 16)])
        let updated = current.preservingTargets(from: edited, length: 200)
        XCTAssertEqual(updated.stretchMPH(at: 70), 25)
        XCTAssertEqual(updated.stretchMPH(at: 175), 25)
        XCTAssertNil(updated.stretchMPH(at: 100))
        XCTAssertEqual(updated.limit(at: 100), 16)
        XCTAssertEqual(updated.coveredMetres, 85)
    }
}
