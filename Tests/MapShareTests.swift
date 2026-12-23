import Foundation
import XCTest
@testable import SessionPresentation

final class MapShareTests: XCTestCase {
    func testWidgetSigningGuidanceDistinguishesInstallationFromStorageAccess() {
        let group = ElsepinSharedGroup.group
        let team = group + ".TEAM"
        let issue = ElsepinSharedGroup.widgetIssue(installed:accessible:app:widget:)
        XCTAssertEqual(issue(false, true, [group], nil), .missingExtension)
        XCTAssertEqual(issue(true, true, [group], [team]), .differentGroups)
        XCTAssertEqual(issue(true, false, [group], [team]), .differentGroups)
        XCTAssertEqual(issue(true, false, [], [team]), .missingPermission)
        XCTAssertEqual(issue(true, true, [team], ["group.unrelated", group + ".*"]), .missingPermission)
        XCTAssertEqual(issue(true, false, [team], [team]), .inaccessible)
        XCTAssertEqual(issue(true, false, nil, nil), .inaccessible)
        XCTAssertEqual(issue(true, true, [group, team], [team]), .ambiguous)
        XCTAssertNil(issue(true, true, nil, nil))
        XCTAssertNil(issue(true, true, [team, "group.unrelated"], [team]))
    }

    func testProfileDiagnosticsDistinguishUnknownAbsentAndMismatchedGroups() throws {
        let group = ElsepinSharedGroup.group
        let team = group + ".TEAM"
        func read(_ entitlements: [String: Any]) throws -> [String]? {
            let data = try PropertyListSerialization.data(fromPropertyList: ["Entitlements": entitlements], format: .xml, options: 0)
            return ElsepinSharedGroup.profileGroups(in: data)
        }
        XCTAssertEqual(try read([:]), [])
        XCTAssertNil(ElsepinSharedGroup.profileGroups(in: Data("invalid".utf8)))
        XCTAssertNil(ElsepinSharedGroup.profileGroups(in: Data(count: 2_000_001)))
        let names = try read(["com.apple.security.application-groups": [team, "group.other"]])
        XCTAssertEqual(ElsepinSharedGroup.profileStatus(names, matching: nil), "Group listed")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus(nil, matching: names), "Can’t inspect")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus([], matching: names), "No App Groups")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus(["group.other", group + ".*"], matching: names), "No Elsepin group")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus([group], matching: names), "Different group")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus([team], matching: names), "Matches app")
        XCTAssertEqual(ElsepinSharedGroup.profileStatus([group, team], matching: names), "Check signing")
    }

    func testGoogleAndApplePlacesIgnoreCameraCoordinates() async throws {
        for text in ["https://www.google.com/maps/place/Oak+Walk/@10,12,15z",
                     "https://maps.apple.com/?q=Oak%20Walk&ll=10,12",
                     "https://www.google.com/maps/search/?api=1&query=Oak+Walk"] {
            let link = try await MapsDirectionsLink.resolve(text, includingPlaces: true)
            XCTAssertTrue(link.isSinglePlace)
            XCTAssertEqual(link.places, [.plannerStart, .search("Oak Walk")])
        }
        let link = try await MapsDirectionsLink.resolve("https://maps.apple/p/abcd", includingPlaces: true) { _ in
            URL(string: "https://maps.apple.com/place?coordinate=40,-73&name=Door")!
        }
        XCTAssertEqual(link.places, [.plannerStart, .coordinate(RoutePoint(latitude: 40, longitude: -73))])
    }

    func testAppleDirectionsPreserveStopsAndMode() async throws {
        let trip = try await MapsDirectionsLink.resolve("https://maps.apple.com/directions?source=A&waypoint=B&waypoint=C&destination=D&mode=walking")
        XCTAssertEqual(trip.places, ["A","B","C","D"].map { .search($0) })
        XCTAssertEqual(trip.mode, .walk)
        let old = try await MapsDirectionsLink.resolve("https://maps.apple.com/?daddr=Park&dirflg=d")
        XCTAssertEqual(old.places, [.plannerStart, .search("Park")])
        XCTAssertEqual(old.mode, .drive)
    }

    func testUntrustedAndAmbiguousInputFails() async {
        for bad in ["http://maps.apple.com/?q=A", "https://maps.apple.com.evil.test/?q=A",
                    "https://maps.apple.com/?q=A https://maps.google.com/?q=B",
                    "https://maps.apple.com@evil.test/?q=A", "https://maps.apple.com:8443/?q=A"] {
            XCTAssertNil(SharedMapLink(bad))
        }
        for text in ["https://maps.apple.com/?ll=34,118", "https://maps.apple.com/place?coordinate=91,180",
                     "https://maps.apple.com/directions?destination=A&destination=B",
                     "https://maps.apple.com/directions?destination=A&mode=transit",
                     "https://maps.apple/p/x"] {
            do {
                _ = try await MapsDirectionsLink.resolve(text, includingPlaces: true) { _ in
                    URL(string: "https://maps.google.com/?q=B")!
                }
                XCTFail("Rejected malformed or cross-provider link")
            } catch {}
        }
    }

    func testInboxBoundExpiryAndIndependentRemoval() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = SharedMapInbox(container: directory)
        let text = "https://maps.apple.com/?daddr=Park"
        let items = try (0...8).map { i in try XCTUnwrap(SharedMapLink(text, date: Date().addingTimeInterval(Double(i-9)))) }
        for item in items.prefix(8) { try inbox.save(item) }
        XCTAssertThrowsError(try inbox.save(items[8]))
        XCTAssertEqual(inbox.pending().map(\.id), items.prefix(8).map(\.id))
        try inbox.remove(items[0].id)
        try inbox.save(items[8])
        XCTAssertEqual(inbox.pending().first?.id, items[1].id)
        XCTAssertTrue(inbox.pending(now: Date().addingTimeInterval(86_401)).isEmpty)
        try inbox.clear()
    }
}
