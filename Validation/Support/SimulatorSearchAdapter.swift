#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Validation search adapter must never compile into a device app")
#endif
import MapKit
import Combine

struct PlaceSearchResponse { let mapItems: [MKMapItem] }
@MainActor final class PlaceSearchRequest {
    private let query: String
    private let restaurantLookup: Bool
    private let requiredRegion: MKCoordinateRegion?
    private var cancelled = false
    private var pendingSlowResponse: CheckedContinuation<Void, Never>?
    private static var retryAttempts = 0
    private static var restaurantAttempts = 0
    private(set) static var cacheProbeRequests = 0
    init(_ request: MKLocalSearch.Request) {
        query = request.naturalLanguageQuery ?? ""
        restaurantLookup = false
        requiredRegion = request.regionPriority == .required ? request.region : nil
    }
    init(pointsOfInterest request: MKLocalPointsOfInterestRequest) {
        // Resolving the fixture pin can make an unfiltered landmark request
        // before the sheet opens. Only the filtered food fallback owns its retry.
        restaurantLookup = request.pointOfInterestFilter.map {
            $0.includes(.restaurant) && !$0.includes(.park)
        } ?? false
        query = "poi"
        requiredRegion = nil
    }
    func cancel() {
        cancelled = true
        // Release only after the real view cancels/replaces the request. A timer
        // could finish while XCTest was locating Cancel, moving the target away.
        let pending = pendingSlowResponse
        pendingSlowResponse = nil
        pending?.resume()
    }
    func start(seconds: Double = 7) async throws -> PlaceSearchResponse {
        guard ValidationFixture.enabled else { throw URLError(.unsupportedURL) }
        let cacheProbe = query.caseInsensitiveCompare("cache probe") == .orderedSame
        if cacheProbe { Self.cacheProbeRequests += 1 }
        // 'retry' fails both normal and broader lookup once, then succeeds.
        if query == "retry" {
            Self.retryAttempts += 1
            if Self.retryAttempts <= 2 { throw URLError(.notConnectedToInternet) }
        }
        if ValidationFixture.scenario == "search-cache" {
            func place(_ name: String, _ latitude: Double) -> MKMapItem {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: latitude, longitude: -73.973)))
                item.name = name
                return item
            }
            switch query {
            case "food bank":
                return .init(mapItems: [place("Food Bank East", 40.772), place("Food Bank West", 40.773)])
            case "food": return .init(mapItems: []) // Triggers the production restaurant fallback.
            case "poi" where restaurantLookup:
                Self.restaurantAttempts += 1
                if Self.restaurantAttempts == 1 { throw URLError(.notConnectedToInternet) }
                return .init(mapItems: [place("Test restaurant", 40.774)])
            default: break
            }
        }
        // Deliberately return a stale response after cancellation. The production
        // view must reject it using its task/generation guards, not fixture timing.
        if query == "slow" {
            await withCheckedContinuation { continuation in
                if cancelled { continuation.resume() }
                else { pendingSlowResponse = continuation }
            }
        } else { try await Task.sleep(for: .milliseconds(150)) }
        if ValidationFixture.scenario == "home-professional-demo",
           ProcessInfo.processInfo.arguments.contains("--area-search-fixture") {
            func place(_ name: String, _ latitude: Double, _ longitude: Double) -> MKMapItem {
                let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                item.name = name
                return item
            }
            switch query.lowercased() {
            case "new york": return .init(mapItems: [place("New York, NY", 40.772, -73.973)])
            case "boston": return .init(mapItems: [place("Boston, MA", 42.360, -71.058)])
            case "chicago": return .init(mapItems: [place("Chicago, IL", 41.878, -87.630)])
            case "bakery":
                // Deliberately ignore the viewport. The production search must
                // reject out-of-area results. Neither bakery is in Chicago.
                return .init(mapItems: [place("Park Bakery", 40.773, -73.974),
                                        place("Harbor Bakery", 42.359, -71.057)])
            default: break
            }
        }
        if ["route-identity-travel", "studio-search"].contains(ValidationFixture.scenario), query == "Coffee" {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 40.774, longitude: -73.981)))
            item.name = "Westside Coffee"
            return .init(mapItems: [item])
        }
        if ValidationFixture.scenario == "route-search-coverage" {
            if query == "Coffee" { return .init(mapItems: corridorResults()) }
            if query == "Many places" { return .init(mapItems: marketsAlongRoute()) }
            if query == "Groceries" || (query == "Parks" && requiredRegion != nil) {
                return .init(mapItems: [])
            }
        }
        // Keep search results away from named fixture pins: the real search flow
        // deliberately substitutes a saved name at matching coordinates.
        let fallback = CLLocationCoordinate2D(latitude: 40.772, longitude: -73.973)
        let coordinate = cacheProbe && ValidationFixture.scenario == "route-search-coverage"
            ? requiredRegion?.center ?? fallback : fallback
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = query == "slow" ? "OBSOLETE TEST RESULT" : "Test cafe result for \(query)"
        if cacheProbe { item.name = "Cache probe provider call \(Self.cacheProbeRequests)" }
        return PlaceSearchResponse(mapItems: [item])
    }

    private func marketsAlongRoute() -> [MKMapItem] {
        guard let requiredRegion else { return [] }
        let points = ValidationFixture.searchCorridorPoints
        let start = RoutePoint(points[0]), end = RoutePoint(points[2])
        return (0..<48).compactMap { number in
            let point = start.interpolated(to: end, fraction: Double(number + 1) / 49)
            guard requiredRegion.containsPlace(point.coordinate) else { return nil }
            let item = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
            item.name = "Test market \(number + 1)"
            return item
        }
    }

    private func corridorResults() -> [MKMapItem] {
        guard let region = requiredRegion else { return [] }
        let points = ValidationFixture.searchCorridorPoints
        let candidates = [
            ("Start cafe", points[0].latitude + 0.002, points[0].longitude + 0.015),
            ("Start café", points[0].latitude + 0.002, points[0].longitude + 0.015),
            ("Middle cafe", points[1].latitude - 0.008, points[1].longitude),
            ("Destination cafe", points[2].latitude + 0.002, points[2].longitude - 0.015),
            ("Off-route cafe", points[1].latitude + 0.055, points[1].longitude)
        ]
        return candidates.compactMap { name, latitude, longitude in
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            // A bounded local response represents places near each request's
            // center, including the off-route item within the provider area.
            guard region.containsPlace(coordinate),
                  RoutePoint(region.center).distance(to: RoutePoint(coordinate)) < 7_000 else { return nil }
            let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
            item.name = name
            return item
        }
    }
    static func configure(_ request: MKLocalSearch.Request, query: String) { request.naturalLanguageQuery = query }
    static func message(for error: Error) -> String {
        "You’re offline. Reconnect to search the map."
    }
}
extension PlaceSearchIntent {
    var mapCategories: [MKPointOfInterestCategory] { [.restaurant] }
}
@MainActor final class PlaceSearchCompleter: ObservableObject {
    @Published private(set) var results: [PlaceSearchSuggestion] = []
    var query = "" {
        didSet {
            guard ValidationFixture.enabled else { results = []; return }
            let values: [String]
            switch query {
            case "suggested": values = ["slow", "cafe"]
            case "cache hint": values = ["cache probe"]
            case "food" where ValidationFixture.scenario == "search-cache": values = ["food bank"]
            default: results = []; return
            }
            results = values.map { value in
                PlaceSearchSuggestion(label: .init(title: "Suggested \(value)", subtitle: "Test address")) {
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = value
                    return request
                }
            }
        }
    }
    func setRegion(_ region: MKCoordinateRegion?, required: Bool) {}
}
