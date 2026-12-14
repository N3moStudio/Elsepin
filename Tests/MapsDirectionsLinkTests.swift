import Foundation
import XCTest
@testable import SessionPresentation

final class MapsDirectionsLinkTests: XCTestCase {
    typealias Link = MapsDirectionsLink
    let base = "https://www.google.com/maps/dir/"

    func testMixedLegsFollowIncomingStopsAndFinalDestination() async throws {
        let trip = try await Link.resolve(base + "/Park/Park/Home?travelmode=walking")
        XCTAssertEqual(trip.places, [.plannerStart, .search("Park"), .search("Park"), .search("Home")])
        let walk = RouteLegChoice(mode: try XCTUnwrap(trip.mode), speedMPH: 3.1)
        let drive = RouteLegChoice(mode: .drive, speedMPH: 35)
        let jog = RouteLegChoice(mode: .run, speedMPH: 7.3)
        let choices = MapsImportMovement(standard: walk, overrides: [1: drive, 3: jog])
        let stops = [UUID(), UUID()]
        let sections = try XCTUnwrap(choices.sections(for: stops))
        XCTAssertEqual(choices.choice(to: 1), drive)
        XCTAssertEqual(sections, [stops[0]: drive, stops[1]: walk, RouteLegChoice.destinationID: jog])
        let replacement = [UUID(), UUID()]
        XCTAssertEqual(choices.sections(for: replacement),
                       [replacement[0]: drive, replacement[1]: walk, RouteLegChoice.destinationID: jog])
        XCTAssertNil(choices.sections(for: [stops[0]]))
        XCTAssertEqual(MapsImportMovement(standard: walk).sections(for: []), [:])
    }

    func testSpeedOnlyDifferencesAndInvalidImportOverrides() {
        let walk = RouteLegChoice(mode: .walk, speedMPH: 3)
        let brisk = RouteLegChoice(mode: .walk, speedMPH: 4)
        let stop = UUID()
        var movement = MapsImportMovement(standard: walk, overrides: [2: brisk])
        XCTAssertEqual(movement.sections(for: [stop]), [stop: walk, RouteLegChoice.destinationID: brisk])
        movement.overrides[1] = brisk
        XCTAssertEqual(movement.sections(for: [stop]), [:])
        XCTAssertEqual(movement.choice(to: 1), brisk)
        XCTAssertNil(movement.sections(for: [stop, stop]))
        XCTAssertNil(movement.sections(for: [RouteLegChoice.destinationID]))
        movement.overrides[0] = walk
        XCTAssertNil(movement.sections(for: [stop]))
        movement.overrides = [1: RouteLegChoice(mode: .walk, speedMPH: 45)]
        XCTAssertNil(movement.sections(for: [stop]))
    }

    func testSharedPinNameIsSanitizedAndLimitedToThatLink() async throws {
        let base = "https://maps.apple.com/place?coordinate=40,-73"
        let named = try await Link.resolve(base + "&name=Museum%20Door", includingPlaces: true)
        XCTAssertEqual(named.destinationName, "Museum Door")
        XCTAssertTrue(named.isSinglePlace)
        let unsafe = try await Link.resolve(base + "&name=https%3A%2F%2Fexample.org", includingPlaces: true)
        let next = try await Link.resolve(base, includingPlaces: true)
        XCTAssertNil(unsafe.destinationName)
        XCTAssertNil(next.destinationName)
        XCTAssertEqual(next.places, [.plannerStart, .coordinate(.init(latitude: 40, longitude: -73))])
    }

    func testOfficialQueryPreservesOrderedStopsAndPlusCodes() async throws {
        let text = base + "?api=1&origin=Union+Station&destination=Los+Angeles%2C+CA&waypoints=849VCWC8%2BR9%7C34.002,-118.3&travelmode=driving"
        let trip = try await Link.resolve(text) { _ in XCTFail("Full URL must stay local"); throw Link.Problem.shortLink }
        XCTAssertEqual(trip.mode, .drive)
        XCTAssertEqual(trip.places, [.search("Union Station"), .search("849VCWC8+R9"),
                                    .coordinate(RoutePoint(latitude: 34.002, longitude: -118.3)), .search("Los Angeles, CA")])
    }

    func testPathIgnoresCameraAndPrivateMetadataAndKeepsLoop() async throws {
        let text = "Here’s our route\n" + base + "Home+Base/5th+%26+Main/1%2F2+Bay/Home+Base/@40,-74,12z/am=t/data=!3m1!1d12!2d34?entry=tts"
        let trip = try await Link.resolve(text)
        XCTAssertEqual(trip.places, [.search("Home Base"), .search("5th & Main"), .search("1/2 Bay"), .search("Home Base")])
        XCTAssertNil(trip.mode)
    }

    func testMissingOriginStaysExplicitAndDestinationCannotBeMissing() async throws {
        for link in [base + "/Park/@1,2,10z", base + "Your+location/Park", base + "?api=1&destination=Park"] {
            let trip = try await Link.resolve(link)
            XCTAssertEqual(trip.places, [.plannerStart, .search("Park")])
        }
        await reject(base + "Start/@1,2,10z")
        await reject(base + "Start//End")
        await reject(base + "?api=1&origin=Boston&destination=")
    }

    func testLegacyAndOtherTravelModes() async throws {
        let old = try await Link.resolve("https://maps.google.com/?saddr=A&daddr=B+to:C&dirflg=b")
        XCTAssertEqual(old.places, [.search("A"), .search("B"), .search("C")])
        XCTAssertEqual(old.mode, .cycle)
        let walk = try await Link.resolve(base + "?api=1&travelmode=walking&destination=Park")
        XCTAssertEqual(walk.mode, .walk)
        await reject(base + "?destination=Park&travelmode=transit", .unsupportedMode)
    }

    func testEightStopsPlusEndpointsAllowedWithoutTruncation() async throws {
        let path = (1...10).map { "Place+\($0)" }.joined(separator: "/")
        let trip = try await Link.resolve(base + path)
        XCTAssertEqual(trip.places.count, 10)
        await reject(base + path + "/Another", .tooManyStops)
    }

    func testAmbiguousOrMalformedDirectionsFailClosed() async {
        for text in [base + "91,-40/B", base + "A/1,181", base + "NaN,80/B",
                     base + "A/1,2,3", base + "A/B?destination=D", base + "A/AA%00B",
                     base + "?destination=D&destination=C", base + "?waypoints=A%7C%7CB&destination=D",
                     base + "A/" + String(repeating: "x", count: 301), base + "A/B\n" + base + "C/D",
                     base + "A/" + String(repeating: "x", count: 8200),
                     "https://www.google.com/maps/place/A/@0,1,12z", "https://www.google.com/maps/search/?api=1&query=Park"] {
            await reject(text)
        }
    }

    func testShortLinkRedirectsOnlyToPermittedTargets() async throws {
        var hits: [String] = []
        let trip = try await Link.resolve("https://maps.app.goo.gl/Ab12?g_st=ic") { url in
            hits.append(url.host ?? "")
            return URL(string: hits.count == 1 ? "https://goo.gl/maps/abc" : self.base + "LA/OC")!
        }
        XCTAssertEqual(hits, ["maps.app.goo.gl", "goo.gl"])
        XCTAssertEqual(trip.places, [.search("LA"), .search("OC")])
        for target in ["https://example.com/maps/dir/A/B", "http://maps.app.goo.gl/B",
                       "https://google.com@example.org/maps/dir/A/B", "https://maps.app.goo.gl/Ab12"] {
            var calls = 0
            do {
                _ = try await Link.resolve("https://maps.app.goo.gl/Ab12") { _ in
                    calls += 1
                    return URL(string: target)!
                }
                XCTFail("Untrusted or looping destination")
            } catch {}
            XCTAssertEqual(calls, 1)
        }
    }

    func testInvalidHostsAndShortcodesNeverRequest() async {
        for link in ["https://maps.app.goo.gl.evil.example/t", "https://www.google.com.example/maps/dir/A/B",
                     "https://evil.example@maps.app.goo.gl/A", "https://maps.app.goo.gl:443/A",
                     "https://goo.gl/other/Ab1", "https://maps.app.goo.gl/aa/bb", "http://maps.app.goo.gl/A",
                     "https://maps.app.goo.gl/A%2fB", "file:///maps/dir/A/B", "https://maps.app.goo.gl/",
                     "https://maps.app.goo.gl\\@example.org/maps/dir/A/B"] {
            await reject(link)
        }
    }

    private func reject(_ link: String, _ expected: Link.Problem? = nil, line: UInt = #line) async {
        do {
            _ = try await Link.resolve(link) { _ in
                XCTFail("Unexpected network access", line: line)
                throw Link.Problem.shortLink
            }
            XCTFail("Invalid link accepted", line: line)
        } catch {
            if let expected { XCTAssertEqual(error as? Link.Problem, expected, line: line) }
        }
    }
}
