import Foundation
#if os(iOS)
import AppIntents
import WidgetKit
#if targetEnvironment(simulator)
import OSLog
#endif
#endif

/// Positions have a stable reading order. Changing the layout never changes the
/// destination order. The editor and the extension use exactly the same frames.
enum WidgetArrangement: String, Codable, CaseIterable, Identifiable {
    case single, columns, rows, top, bottom, left, right, grid
    var id: Self { self }
    static func options(for count: Int) -> [Self] {
        switch count {
        case 1: return [.single]
        case 2: return [.columns, .rows]
        case 3: return [.top, .bottom, .left, .right]
        case 4: return [.grid]
        default: return []
        }
    }
    var title: String {
        switch self {
        case .columns: return "Side by side"
        case .rows: return "Stacked"
        default: return rawValue.capitalized
        }
    }
    var positions: [String] {
        switch self {
        case .single: return ["Full width"]
        case .columns: return ["Left", "Right"]
        case .rows: return ["Top", "Bottom"]
        case .top: return ["Top", "Bottom left", "Bottom right"]
        case .bottom: return ["Top left", "Top right", "Bottom"]
        case .left: return ["Left", "Top right", "Bottom right"]
        case .right: return ["Top left", "Right", "Bottom left"]
        case .grid: return ["Top left", "Top right", "Bottom left", "Bottom right"]
        }
    }

    func frames(in size: CGSize, gap: CGFloat = 7) -> [CGRect] {
        let full = CGRect(origin: .zero, size: size)
        let w = max(0, (size.width - gap) / 2), h = max(0, (size.height - gap) / 2)
        let left = CGRect(x: 0, y: 0, width: w, height: size.height)
        let right = left.offsetBy(dx: w + gap, dy: 0)
        let top = CGRect(x: 0, y: 0, width: size.width, height: h)
        let bottom = top.offsetBy(dx: 0, dy: h + gap)
        let tl = CGRect(x: 0, y: 0, width: w, height: h)
        let tr = tl.offsetBy(dx: w + gap, dy: 0)
        let bl = tl.offsetBy(dx: 0, dy: h + gap)
        let br = bl.offsetBy(dx: w + gap, dy: 0)
        switch self {
        case .single: return [full]
        case .columns: return [left, right]
        case .rows: return [top, bottom]
        case .top: return [top, bl, br]
        case .bottom: return [tl, tr, bottom]
        case .left: return [left, tr, br]
        case .right: return [tl, right, bl]
        case .grid: return [tl, tr, bl, br]
        }
    }
}

struct SavedWidget: Equatable, Codable, Identifiable {
    static let kind = "ElsepinSavedWidget"
    static let storageKey = "locus.widget.presets.v1"
    static let capacity = 4
    static let nameLimit = 30
    var id = UUID()
    var name = ""
    var theme = HomeWidgetTheme.matchApp
    private(set) var arrangement = WidgetArrangement.single
    // Kind-qualified references prevent a deleted pin from becoming a different
    // route. Only the widget library holds the latest titles. Never copy coordinates.
    private(set) var keys: [String] = []

    var valid: Bool {
        !name.isEmpty && name.count <= Self.nameLimit &&
        name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !name.contains(where: \.isNewline) &&
        WidgetArrangement.options(for: keys.count).contains(arrangement) &&
        Set(keys).count == keys.count && keys.allSatisfy { key in
            let parts = key.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == "place" || parts[0] == "trip",
                  let uuid = UUID(uuidString: String(parts[1])) else { return false }
            return uuid.uuidString == String(parts[1])
        }
    }

    static func validCollection(_ values: [Self]) -> Bool {
        Set(values.map(\.id)).count == values.count && values.allSatisfy(\.valid)
    }

    mutating func arrange(_ value: WidgetArrangement) {
        guard WidgetArrangement.options(for: keys.count).contains(value) else { return }
        arrangement = value
    }

    mutating func append(_ item: WidgetLibraryItem) {
        guard keys.count < Self.capacity, let key = WidgetPinDestination(item)?.id, !keys.contains(key) else { return }
        keys.append(key)
        arrangement = WidgetArrangement.options(for: keys.count).first ?? .single
    }

    mutating func remove(_ index: Int) {
        guard keys.indices.contains(index) else { return }
        keys.remove(at: index)
        arrangement = WidgetArrangement.options(for: keys.count).first ?? .single
    }

    mutating func swap(_ first: Int, _ second: Int) {
        guard keys.indices.contains(first), keys.indices.contains(second) else { return }
        keys.swapAt(first, second)
    }

    mutating func replace(_ index: Int, with item: WidgetLibraryItem) {
        guard keys.indices.contains(index), let key = WidgetPinDestination(item)?.id, !keys.contains(key) else { return }
        keys[index] = key
    }

    func slots(in library: WidgetLibrary) -> [WidgetLibraryItem?] {
        // Leave a vacant tile in its original position if a destination is gone.
        keys.map { library.pinDestination(id: $0)?.item }
    }

    func named(_ proposed: String, among others: [Self]) -> Self? {
        var result = self
        result.name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.valid, !others.contains(where: {
            $0.id != id && $0.name.localizedCaseInsensitiveCompare(result.name) == .orderedSame
        }) else { return nil }
        return result
    }

    func copyName(_ index: Int) -> String {
        let suffix = index == 1 ? " copy" : " copy \(index)"
        return String(name.prefix(Self.nameLimit - suffix.count)) + suffix
    }

    func duplicate(among others: [Self]) -> Self {
        var copy = self
        copy.id = UUID()
        var index = 1
        repeat {
            copy.name = copyName(index)
            index += 1
        } while others.contains(where: { $0.name.localizedCaseInsensitiveCompare(copy.name) == .orderedSame })
        return copy
    }
}

enum SavedWidgetStore {
    enum Failure: Error { case invalid }
    static func load(from defaults: UserDefaults) throws -> [SavedWidget] {
        guard defaults.object(forKey: SavedWidget.storageKey) != nil else { return [] }
        guard let data = defaults.data(forKey: SavedWidget.storageKey), data.count <= WidgetLibrary.maximumBytes,
              let result = try? JSONDecoder().decode([SavedWidget].self, from: data),
              SavedWidget.validCollection(result) else { throw Failure.invalid }
        return result
    }

    static func encoded(_ widgets: [SavedWidget]) throws -> Data {
        guard SavedWidget.validCollection(widgets) else { throw Failure.invalid }
        let data = try JSONEncoder().encode(widgets)
        guard data.count <= WidgetLibrary.maximumBytes else { throw Failure.invalid }
        return data
    }

    // Validate before a multi-part library import commits any of its changes.
    static func prepareSave(_ widgets: [SavedWidget], to defaults: UserDefaults) throws -> () -> Void {
        let data = try encoded(widgets)
        return { defaults.set(data, forKey: SavedWidget.storageKey) }
    }

    static func save(_ widgets: [SavedWidget], to defaults: UserDefaults) throws {
        try prepareSave(widgets, to: defaults)()
    }
}

extension WidgetLibrary {
    /// Widget selections refer to a particular saved layout. Match UUIDs by
    /// value and never substitute another layout, even one with the same name.
    func savedWidget(id: String?) -> SavedWidget? {
        guard let id, let uuid = UUID(uuidString: id) else { return nil }
        return presets?.first { $0.id == uuid }
    }
}

#if os(iOS)
// WidgetCenter decodes configuration intents in the containing app as well
// as the extension. Both targets need the same intent, parameter and query.
// Read only the published app-group snapshot, never the host's private store.
struct SavedWidgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "My widget"
    static let defaultQuery = SavedWidgetQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SavedWidgetQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SavedWidgetEntity] {
        let library = WidgetLibrary.read()
        let matches: [SavedWidgetEntity] = identifiers.compactMap { id in
            guard UUID(uuidString: id) != nil else { return nil }
            let widget = library?.savedWidget(id: id)
            return SavedWidgetEntity(id: id, name: widget?.name ?? "Widget unavailable")
        }
        #if targetEnvironment(simulator)
        let log = Logger(subsystem: "com.n3mostudio.elsepin.validation", category: "LocationWidget")
        log.notice("saved query requested=\(identifiers.count) library=\(library != nil) returned=\(matches.count)")
        #endif
        return matches
    }

    func suggestedEntities() async throws -> [SavedWidgetEntity] {
        (WidgetLibrary.read()?.presets ?? []).map { SavedWidgetEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func entities(matching string: String) async throws -> [SavedWidgetEntity] {
        try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

struct SavedWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "My widget"
    static var description = IntentDescription("Choose a layout you saved in Elsepin.")
    @Parameter(title: "Saved widget") var preset: SavedWidgetEntity?
}
#endif
