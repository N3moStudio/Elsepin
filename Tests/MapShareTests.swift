import Foundation
import XCTest
@testable import SessionPresentation

final class MapShareTests: XCTestCase {
    private func groupProfile(_ names: [String]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList:
            ["Entitlements": ["com.apple.security.application-groups": names]], format: .xml, options: 0)
    }

    func testExtensionsWithoutProfilesCanResolveOneDedicatedHostGroup() throws {
        let host = URL(fileURLWithPath: "/test/Elsepin.app", isDirectory: true)
        let group = ElsepinSharedGroup.group + ".TEAM"
        let listed = try groupProfile(["group.unrelated", group])
        let folder = URL(fileURLWithPath: "/test/Shared", isDirectory: true)
        for bundle in [host, host.appendingPathComponent("PlugIns/ElsepinActivity.appex"),
                       host.appendingPathComponent("PlugIns/ElsepinShare.appex")] {
            let resolved = ElsepinSharedGroup.container(for: bundle,
                profile: { $0.path == host.path ? listed : nil }, resolve: { $0 == group ? folder : nil })
            XCTAssertEqual(resolved, folder, "Host and both extensions must agree on the same permitted group")
            XCTAssertNil(ElsepinSharedGroup.container(for: bundle,
                profile: { $0.path == host.path ? listed : nil }, resolve: { _ in nil }),
                "A profile does not grant container access")
        }
    }

    func testGroupDiscoveryRejectsGenericAmbiguousAndUnrelatedProfiles() throws {
        let host = URL(fileURLWithPath: "/test/Elsepin.app", isDirectory: true)
        let widget = host.appendingPathComponent("PlugIns/ElsepinActivity.appex")
        let base = ElsepinSharedGroup.group
        let valid = try groupProfile([base + ".TEAM"])
        let unrelated = try groupProfile((1...5).map { "group.numbered.\($0)" })
        let ambiguous = try groupProfile([base + ".ONE", base + ".TWO"])
        let wildcard = try groupProfile([base + ".*"])
        let malformed = Data("unreadable".utf8)
        for (bundle, own, parent) in [(widget, nil, unrelated), (widget, nil, ambiguous),
                (widget, nil, wildcard), (widget, nil, malformed), (widget, unrelated, valid),
                (widget, malformed, valid), (host.appendingPathComponent("other/Fake.appex"), nil, valid),
                (host.appendingPathComponent("PlugIns/Nested.app"), nil, valid),
                (URL(fileURLWithPath: "/test/Other.bundle/PlugIns/Fake.appex"), nil, valid)] as [(URL, Data?, Data)] {
            var attempts: [String] = []
            let resolved = ElsepinSharedGroup.container(for: bundle,
                profile: { $0.path == bundle.path ? own : parent },
                resolve: { attempts.append($0); return nil })
            XCTAssertNil(resolved)
            XCTAssertEqual(attempts, [base])
        }
        let named = try groupProfile([base, base + ".TEAM"])
        var lookups = 0
        XCTAssertEqual(ElsepinSharedGroup.container(for: widget,
            profile: { _ in lookups += 1; return named },
            resolve: { $0 == base ? host : nil }), host)
        XCTAssertEqual(lookups, 1, "A readable extension uses its own profile")
    }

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
