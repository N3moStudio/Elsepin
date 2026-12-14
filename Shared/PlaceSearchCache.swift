import Foundation

struct PlaceSearchCacheKey: Hashable {
    struct LocationAccess: Hashable {
        let authorization: Int
        let accuracy: Int
    }

    struct Viewport: Hashable {
        let latitude: Double
        let longitude: Double
        let latitudeDelta: Double
        let longitudeDelta: Double
        let required: Bool
    }

    let query: String
    let suggestionTitle: String?
    let suggestionSubtitle: String?
    let viewport: Viewport
    let localeIdentifier: String
    let languages: [String]
    let workspace: UUID
    let access: LocationAccess

    static func trimmedQuery(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func matchesSuggestion(title: String, subtitle: String) -> Bool {
        let locale = Locale(identifier: localeIdentifier)
        return suggestionTitle == Self.trimmedQuery(title).lowercased(with: locale) &&
            suggestionSubtitle == Self.trimmedQuery(subtitle).lowercased(with: locale)
    }

    init(query: String, suggestionTitle: String? = nil, suggestionSubtitle: String? = nil,
         viewport: Viewport, locale: Locale = .current,
         languages: [String] = Locale.preferredLanguages, workspace: UUID, access: LocationAccess) {
        self.query = Self.trimmedQuery(query).lowercased(with: locale)
        self.suggestionTitle = suggestionTitle.map { Self.trimmedQuery($0).lowercased(with: locale) }
        self.suggestionSubtitle = suggestionSubtitle.map { Self.trimmedQuery($0).lowercased(with: locale) }
        self.viewport = viewport
        self.localeIdentifier = locale.identifier
        self.languages = languages
        self.workspace = workspace
        self.access = access
    }
}

/// A small insertion-ordered cache of successful provider responses. Reads never extend expiry.
struct RecentSearchValues<Key: Hashable, Value> {
    private var entries: [(key: Key, expiry: TimeInterval, value: Value)] = []
    private let capacity = 12
    private let lifetime: TimeInterval = 90

    func value(for key: Key, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Value? {
        entries.first { $0.key == key && now < $0.expiry }?.value
    }

    mutating func insert(_ value: Value, for key: Key,
                         now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        entries.removeAll { $0.expiry <= now || $0.key == key }
        if entries.count == capacity { entries.removeFirst() }
        entries.append((key, now + lifetime, value))
    }
}

typealias PlaceSearchCache<Value> = RecentSearchValues<PlaceSearchCacheKey, Value>
