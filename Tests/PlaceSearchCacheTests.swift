import Dispatch
import XCTest
@testable import SessionPresentation

final class PlaceSearchCacheTests: XCTestCase {
    private let workspace = UUID()
    private let access = PlaceSearchCacheKey.LocationAccess(authorization: 4, accuracy: 0)

    private func key(_ query: String = "café", title: String? = nil, subtitle: String? = nil,
                     latitude: Double = 40, span: Double = 1, required: Bool = false,
                     locale: String = "en_US", languages: [String] = ["en"],
                     workspace: UUID? = nil, access: PlaceSearchCacheKey.LocationAccess? = nil) -> PlaceSearchCacheKey {
        .init(query: query, suggestionTitle: title, suggestionSubtitle: subtitle,
              viewport: .init(latitude: latitude, longitude: -74, latitudeDelta: span, longitudeDelta: span, required: required),
              locale: Locale(identifier: locale), languages: languages, workspace: workspace ?? self.workspace, access: access ?? self.access)
    }

    func testNormalizesUserInputAndKeepsDistinctSuggestionLabels() {
        var cache = PlaceSearchCache<Int>()
        cache.insert(1, for: key("  Café  near  me "), now: 0)
        cache.insert(2, for: key("park", title: " Park ", subtitle: "North   Street"), now: 0)
        XCTAssertEqual(cache.value(for: key("CAFÉ\nNear me"), now: 1), 1)
        XCTAssertEqual(cache.value(for: key("PARK", title: "park", subtitle: "NORTH STREET"), now: 1), 2)
        XCTAssertNil(cache.value(for: key("cafe near me"), now: 1))
        XCTAssertNil(cache.value(for: key("park"), now: 1))
        XCTAssertNil(cache.value(for: key("park", title: "Park", subtitle: "South Street"), now: 1))
    }

    func testViewportPriorityLanguageWorkspaceAndPermissionChangesMiss() {
        var cache = PlaceSearchCache<String>()
        cache.insert("place", for: key(), now: 10)
        let changed = [
            key(latitude: 40.0001), key(span: 1.01), key(required: true),
            key(locale: "en_GB"), key(languages: ["fr"]), key(languages: ["en", "fr"]), key(workspace: UUID()),
            key(access: .init(authorization: 2, accuracy: 0)), key(access: .init(authorization: 4, accuracy: 1))
        ]
        for other in changed { XCTAssertNil(cache.value(for: other, now: 11)) }
    }

    func testExpirationIsMeasuredFromResponseAndCapacityIsBounded() {
        var cache = PlaceSearchCache<Int>()
        for i in 0...12 { cache.insert(i, for: key("place \(i)"), now: 0) }
        XCTAssertNil(cache.value(for: key("place 0"), now: 1))
        XCTAssertEqual(cache.value(for: key("place 1"), now: 89), 1)
        XCTAssertNil(cache.value(for: key("place 1"), now: 90))
        cache.insert(90, for: key("place 1"), now: 90)
        XCTAssertEqual(cache.value(for: key("place 1"), now: 91), 90)
        XCTAssertNil(cache.value(for: key("place 2"), now: 91))
    }

    #if !DEBUG
    func testReleaseKeyConstructionAndFullCacheLookupLatency() {
        let viewport = PlaceSearchCacheKey.Viewport(latitude: 40.77, longitude: -73.97,
            latitudeDelta: 0.1, longitudeDelta: 0.1, required: false)
        func requestKey(_ text: String) -> PlaceSearchCacheKey {
            PlaceSearchCacheKey(query: text, viewport: viewport, workspace: workspace, access: access)
        }
        var cache = PlaceSearchCache<Int>()
        for i in 0..<12 { cache.insert(i, for: requestKey("Place \(i)")) }
        var elapsed: [UInt64] = []
        var checksum = 0
        for index in 0..<525 {
            let start = DispatchTime.now().uptimeNanoseconds
            checksum += cache.value(for: requestKey(" PLACE   11 ")) ?? -1
            let duration = DispatchTime.now().uptimeNanoseconds - start
            if index >= 25 { elapsed.append(duration) }
        }
        XCTAssertEqual(checksum, 11 * 525)
        elapsed.sort()
        let p50 = Double(elapsed[249]) / 1_000
        let p95 = Double(elapsed[474]) / 1_000
        print("PLACE_SEARCH_CACHE release key_and_full_cache_lookup samples=500 p50_us=\(p50) p95_us=\(p95)")
    }
    #endif
}
