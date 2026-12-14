import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// During review each leg belongs to the index of its destination. Only the
/// confirmed import has waypoint IDs, even when two places have the same name.
struct MapsImportMovement: Equatable {
    let standard: RouteLegChoice
    var overrides: [Int: RouteLegChoice] = [:]
    var smoothMovement = false

    func choice(to index: Int) -> RouteLegChoice { overrides[index] ?? standard }

    func sections(for stopIDs: [UUID]) -> [UUID: RouteLegChoice]? {
        let targets = stopIDs + [RouteLegChoice.destinationID]
        guard standard.isValid, stopIDs.count <= 8, Set(targets).count == targets.count,
              overrides.allSatisfy({ (1...targets.count).contains($0.key) && $0.value.isValid }) else { return nil }
        // A uniform trip can keep the planner's normal speed control and
        // alternate paths. A mixed trip must pin every incoming leg.
        let first = choice(to: 1)
        let legs = targets.indices.map { choice(to: $0 + 1) }
        guard legs.contains(where: { $0 != first }) else { return [:] }
        return Dictionary(uniqueKeysWithValues: zip(targets, legs))
    }
}

/// Only the user-visible itinerary. A map camera, alternative route identifier
/// or proprietary data blob is never a stop.
struct MapsDirectionsLink: Equatable, Sendable {
    enum Place: Equatable, Sendable {
        case plannerStart
        case coordinate(RoutePoint)
        case search(String)
    }

    enum Problem: LocalizedError, Equatable {
        case unsupported, missingDirections, invalidPlace, tooManyStops, unsupportedMode, shortLink

        var errorDescription: String? {
            switch self {
            case .unsupported: return "Use one HTTPS link from Google Maps or Apple Maps."
            case .missingDirections: return "Share a specific place or directions with a destination."
            case .invalidPlace: return "A place is missing or invalid. Check the places in Maps and share again."
            case .tooManyStops: return "Elsepin supports up to eight stops between the start and destination. Split this trip into two routes."
            case .unsupportedMode: return "Share driving, walking or cycling directions."
            case .shortLink: return "Couldn’t expand this link. Open it in a browser and copy the full Maps link."
            }
        }
    }

    let places: [Place]
    let mode: TravelMode?
    var isSinglePlace = false
    var destinationName: String?
    static let maxBytes = SharedMapLink.maxBytes

    /// The only possible network requests are HEADs to recognized short-link
    /// services. Full links, including their text queries, are parsed locally.
    static func resolve(_ text: String, includingPlaces: Bool = false, redirect: (URL) async throws -> URL = MapsShortLink.redirect) async throws -> Self {
        guard let original = SharedMapLink(text) else { throw Problem.unsupported }
        var url = original.url
        var visited = Set<URL>()
        while true {
            try Task.checkCancellation()
            guard let parts = SharedMapLink.validated(url), let host = parts.host?.lowercased(),
                  original.isApple == SharedMapLink.apple(url) else { throw Problem.unsupported }
            guard ["maps.app.goo.gl", "goo.gl", "maps.apple"].contains(host) else {
                if original.isApple { return try apple(parts, includingPlaces: includingPlaces) }
                do { return try directions(from: parts) }
                catch Problem.missingDirections where includingPlaces { return try googlePlace(parts) }
            }
            let prefix = host == "goo.gl" ? "/maps/" : host == "maps.apple" ? "/p/" : "/"
            let path = parts.percentEncodedPath
            let code = path.dropFirst(prefix.count)
            guard path.hasPrefix(prefix), (1...128).contains(code.count),
                  code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
                  visited.count < 3, visited.insert(url).inserted else { throw Problem.shortLink }
            do { url = try await redirect(url) }
            catch is CancellationError { throw CancellationError() }
            catch { throw Problem.shortLink }
        }
    }

    private static func fields(_ parts: URLComponents, keys: Set<String>) throws -> [String: String] {
        var result: [String: String] = [:]
        for field in parts.queryItems ?? [] where keys.contains(field.name) {
            guard result[field.name] == nil else { throw Problem.invalidPlace }
            result[field.name] = field.value ?? ""
        }
        return result
    }

    private static func apple(_ parts: URLComponents, includingPlaces: Bool) throws -> Self {
        let params = try fields(parts, keys: ["source", "destination", "mode", "saddr", "daddr", "dirflg",
                                             "address", "coordinate", "ll", "q", "query", "name"])
        let stops = (parts.queryItems ?? []).filter { $0.name == "waypoint" }.map { $0.value ?? "" }
        if parts.path.hasPrefix("/directions") || params["destination"] != nil || params["daddr"] != nil {
            guard let end = params["destination"] ?? params["daddr"],
                  !(params["destination"] != nil && params["daddr"] != nil),
                  !(params["source"] != nil && params["saddr"] != nil),
                  !(params["mode"] != nil && params["dirflg"] != nil) else { throw Problem.invalidPlace }
            guard stops.count <= 8 else { throw Problem.tooManyStops }
            let mode: TravelMode?
            switch (params["mode"] ?? params["dirflg"])?.lowercased() {
            case "d", "driving": mode = .drive
            case "w", "walking": mode = .walk
            case "b", "cycling", "bicycling": mode = .cycle
            case nil: mode = nil
            default: throw Problem.unsupportedMode
            }
            let start = params["source"] ?? params["saddr"] ?? ""
            let route = [start] + stops + [end]
            return Self(places: try route.enumerated().map { try place($1, start: $0 == 0) }, mode: mode)
        }
        guard includingPlaces, stops.isEmpty, params["source"] == nil, params["saddr"] == nil else {
            throw Problem.missingDirections
        }
        // A camera center or a search region alone never identifies a destination.
        let destination = params["coordinate"] ?? params["address"] ?? params["q"] ?? params["query"] ?? params["name"]
        guard let destination else { throw Problem.missingDirections }
        let pin = try place(destination, start: false)
        if params["coordinate"] != nil, case .search = pin { throw Problem.invalidPlace }
        var result = Self(places: [.plannerStart, pin], mode: nil, isSinglePlace: true)
        if case .coordinate = pin, let name = params["name"] ?? params["q"] ?? params["address"],
           case let .search(label)? = try? place(name, start: false) {
            result.destinationName = String(label.prefix(120))
        }
        return result
    }

    private static func googlePlace(_ parts: URLComponents) throws -> Self {
        let path = parts.percentEncodedPath
        guard path == "/maps" || path == "/maps/" || path.hasPrefix("/maps/place/") ||
              path.hasPrefix("/maps/search/") || path == "/maps/search" ||
              (parts.host?.lowercased() == "maps.google.com" && (path.isEmpty || path == "/")) else {
            throw Problem.missingDirections
        }
        var form = parts
        form.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        let params = try fields(form, keys: ["query", "q", "origin", "destination", "saddr", "daddr"])
        guard params["origin"] == nil, params["destination"] == nil, params["saddr"] == nil, params["daddr"] == nil,
              !(params["q"] != nil && params["query"] != nil) else { throw Problem.invalidPlace }
        var query = params["query"] ?? params["q"]
        let components = path.split(separator: "/")
        if components.count >= 3 {
            let name = String(components[2])
            if !name.hasPrefix("@") && !name.hasPrefix("data=") {
                guard query == nil else { throw Problem.invalidPlace }
                query = name.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            }
        }
        guard let query else { throw Problem.missingDirections }
        return Self(places: [.plannerStart, try place(query, start: false)], mode: nil, isSinglePlace: true)
    }

    private static func directions(from components: URLComponents) throws -> Self {
        let path = components.percentEncodedPath
        let legacyHost = components.host?.lowercased() == "maps.google.com"
        let dir = "/maps/dir/"
        guard path == "/maps" || path == "/maps/" || path == "/maps/dir" || path.hasPrefix(dir)
            || (legacyHost && (path.isEmpty || path == "/")) else { throw Problem.missingDirections }
        var form = components
        form.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        var fields: [String: String] = [:]
        for item in form.queryItems ?? [] where
            ["origin", "destination", "waypoints", "travelmode", "saddr", "daddr", "dirflg"].contains(item.name) {
            guard fields[item.name] == nil else { throw Problem.invalidPlace }
            fields[item.name] = item.value ?? ""
        }

        var names: [String] = []
        if path.hasPrefix(dir) {
            var segments = path.dropFirst(dir.count).split(separator: "/", omittingEmptySubsequences: false)
            if segments.last == "" { segments.removeLast() }
            for raw in segments {
                guard let value = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
                else { throw Problem.invalidPlace }
                if value.hasPrefix("@") || value.hasPrefix("data=") { break }
                names.append(value)
            }
        }

        if fields["destination"] != nil || fields["origin"] != nil || fields["waypoints"] != nil {
            guard names.isEmpty, fields["daddr"] == nil, fields["saddr"] == nil,
                  let end = fields["destination"] else { throw Problem.invalidPlace }
            names = [fields["origin"] ?? ""]
            if let waypoints = fields["waypoints"] {
                names += waypoints.components(separatedBy: "|")
            }
            names.append(end)
        } else if let end = fields["daddr"] {
            guard names.isEmpty else { throw Problem.invalidPlace }
            names = [fields["saddr"] ?? ""] + end.components(separatedBy: " to:")
        } else if fields["saddr"] != nil {
            throw Problem.invalidPlace
        }

        guard names.count >= 2 else { throw Problem.missingDirections }
        guard names.count <= 10 else { throw Problem.tooManyStops }
        let mode: TravelMode?
        switch (fields["travelmode"] ?? fields["dirflg"])?.lowercased() {
        case "driving", "d": mode = .drive
        case "walking", "w": mode = .walk
        case "bicycling", "b": mode = .cycle
        case nil: mode = nil
        default: throw Problem.unsupportedMode
        }
        let places = try names.enumerated().map { try place($1, start: $0 == 0) }
        return Self(places: places, mode: mode)
    }

    private static func place(_ raw: String, start: Bool) throws -> Place {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if start && ["", "your location", "my location", "current location"].contains(name.lowercased()) {
            return .plannerStart
        }
        guard !name.isEmpty, name.count <= 300, !name.contains("://"), !name.hasPrefix("@"),
              !name.hasPrefix("data="), !name.lowercased().hasPrefix("place_id:"),
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Problem.invalidPlace }
        let pair = name.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if pair.count == 2, let lat = Double(pair[0]), let lon = Double(pair[1]) {
            let point = RoutePoint(latitude: lat, longitude: lon)
            guard point.isValid else { throw Problem.invalidPlace }
            return .coordinate(point)
        }
        if pair.count >= 2 && name.allSatisfy({ $0.isNumber || "+-. ,".contains($0) }) {
            throw Problem.invalidPlace
        }
        return .search(name)
    }
}

/// Never follow a redirect automatically, even to a second short link. Each
/// hop must pass the same scheme, host, path and loop checks as the first.
private final class MapsShortLink: NSObject, URLSessionTaskDelegate {
    private static let client: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 9
        return URLSession(configuration: config, delegate: MapsShortLink(), delegateQueue: nil)
    }()

    static func redirect(_ url: URL) async throws -> URL {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        let (_, response) = try await client.data(for: request)
        guard let http = response as? HTTPURLResponse, [301, 302, 303, 307, 308].contains(http.statusCode),
              let location = http.value(forHTTPHeaderField: "Location"),
              let next = URL(string: location, relativeTo: url)?.absoluteURL else { throw MapsDirectionsLink.Problem.shortLink }
        return next
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
