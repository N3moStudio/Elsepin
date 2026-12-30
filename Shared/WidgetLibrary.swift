import Foundation
#if os(iOS)
import AppIntents
import WidgetKit
#if targetEnvironment(simulator)
import OSLog
#endif
#endif

struct ElsepinShortcut: Equatable {
    enum Kind: String { case place, trip, tripStart = "trip-start" }
    let kind: Kind
    let id: UUID
    var url: URL { URL(string: "shift://\(kind.rawValue)/\(id.uuidString)")! }
    init(kind: Kind, id: UUID) { self.kind = kind; self.id = id }
    init?(url: URL) {
        guard ["shift", "locus"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil,
              url.port == nil, url.query == nil, url.fragment == nil,
              let host = url.host, let kind = Kind(rawValue: host),
              url.pathComponents.count == 2, let id = UUID(uuidString: url.lastPathComponent) else { return nil }
        self.init(kind: kind, id: id)
    }
}

struct WidgetLibraryItem: Codable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let kind: String
    var url: URL? { ElsepinShortcut.Kind(rawValue: kind).map { ElsepinShortcut(kind: $0, id: id).url } }
}

struct WidgetLibrary: Codable, Equatable {
    static let group = ElsepinSharedGroup.group
    static let filename = "WidgetLibrary.json"
    var items: [WidgetLibraryItem]
    var primaryID: UUID?
    var availableItems: [WidgetLibraryItem]? = nil
    var themeName: String? = nil
    var layoutName: String? = nil
    var lockScreenNamesAllowed: Bool? = nil
    var presets: [SavedWidget]? = nil
    static let maximumBytes = 1_048_576
    var valid: Bool {
        func validItems(_ values: [WidgetLibraryItem], limit: Int) -> Bool {
            values.count <= limit && values.allSatisfy { !$0.title.isEmpty && $0.title.count <= 120 && ["place", "trip"].contains($0.kind) } && Set(values.map(\.id)).count == values.count
        }
        return SavedWidget.validCollection(presets ?? []) && validItems(items, limit: 4) && (availableItems.map { validItems($0, limit: 1050) } ?? true)
    }
    var primary: WidgetLibraryItem? { items.first(where: { $0.id == primaryID }) ?? items.first }
    var pinDestinations: [WidgetPinDestination] { (availableItems ?? items).compactMap(WidgetPinDestination.init) }
    func pinDestination(id: String?) -> WidgetPinDestination? {
        guard let id else { return nil }
        // A single shortcut should never allocate the entire destination list.
        guard let split = id.firstIndex(of: ":"), let uuid = UUID(uuidString: String(id[id.index(after: split)...])),
              let item = (availableItems ?? items).first(where: { $0.id == uuid }),
              let destination = WidgetPinDestination(item), destination.id == id else { return nil }
        return destination
    }

    static func groups(in profile: Data) -> [String] { ElsepinSharedGroup.groups(in: profile) }
    #if os(iOS)
    static func read() -> Self? {
        guard let file = containerURL?.appendingPathComponent(filename),
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maximumBytes,
              let data = try? Data(contentsOf: file), data.count <= maximumBytes,
              let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else { return nil }
        return value
    }
    static let containerURL = ElsepinSharedGroup.containerURL
    #endif
}

/// Only preview links are exposed. There is deliberately no start/teleport action.
struct WidgetPinDestination: Identifiable, Equatable {
    let item: WidgetLibraryItem
    var id: String { "\(item.kind):\(item.id.uuidString)" }
    var title: String { item.title }
    var isRoute: Bool { item.kind == "trip" }
    var subtitle: String { isRoute ? "Route start" : "Saved place" }
    var url: URL { ElsepinShortcut(kind: isRoute ? .tripStart : .place, id: item.id).url }
    init?(_ item: WidgetLibraryItem) {
        guard ["place", "trip"].contains(item.kind) else { return nil }
        self.item = item
    }
}

/// These values travel with the opt-in widget snapshot, never with the
/// app's appearance or Live Activity preferences.
enum HomeWidgetTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case matchApp
    case porcelain, glacier, afterhours, sand, ion, ember, bloom, blueprint, titanium
    case lagoon, dusk, apricot

    static let key = "locus.widget.theme"
    var id: String { rawValue }
    var title: String { self == .matchApp ? "Match app" : rawValue.capitalized }
    var exclusive: Bool { self == .lagoon || self == .dusk || self == .apricot }

    struct Ink: Equatable {
        let canvas, text, accent, onAccent: Int
    }
    func colors(app: ElsepinVisualStyle, dark: Bool) -> Ink {
        switch self {
        case .lagoon: return Ink(canvas: 0x0A393F, text: 0xEDFFFD, accent: 0x7EE5D0, onAccent: 0x0A393F)
        case .dusk: return Ink(canvas: 0x292243, text: 0xFCF8FF, accent: 0xFFB4BD, onAccent: 0x292243)
        case .apricot: return Ink(canvas: 0xFFE2C9, text: 0x3E251D, accent: 0x9F3D1E, onAccent: 0xFFFFFF)
        default:
            let style = ElsepinVisualStyle(rawValue: rawValue) ?? app
            // A widget can have a different color scheme from its host app.
            let useDark = style.defaultAppearance == "dark" || (style.defaultAppearance == "system" && dark)
            return Ink(canvas: style.hex(.canvas, dark: useDark), text: style.hex(.text, dark: useDark),
                       accent: style.hex(.accent, dark: useDark), onAccent: style.hex(.onAccent, dark: useDark))
        }
    }
}

enum HomeWidgetLayout: String, CaseIterable, Identifiable, Sendable {
    case rows, grid
    static let key = "locus.widget.layout"
    var id: String { rawValue }
    var title: String { self == .rows ? "List" : "Grid" }
    func capacity(large: Bool) -> Int { large || self == .grid ? 4 : 2 }
}

extension WidgetLibrary {
    var theme: HomeWidgetTheme { themeName.flatMap(HomeWidgetTheme.init(rawValue:)) ?? .matchApp }
    var layout: HomeWidgetLayout { layoutName.flatMap(HomeWidgetLayout.init(rawValue:)) ?? .rows }
    func resolvedTheme(override: HomeWidgetTheme?) -> HomeWidgetTheme { override ?? theme }
    func visibleItems(layout override: HomeWidgetLayout? = nil, large: Bool) -> [WidgetLibraryItem] {
        Array(items.prefix((override ?? layout).capacity(large: large)))
    }
}

#if os(iOS)
// WidgetCenter resolves the same intent in the app and its extension.
// Both use only the opt-in snapshot, never the host's private library.
struct WidgetPinEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Saved location"
    static var defaultQuery = WidgetPinQuery()
    var id: String
    var title: String
    var subtitle: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }
    init(_ destination: WidgetPinDestination) {
        id = destination.id; title = destination.title; subtitle = destination.subtitle
    }
}

struct WidgetPinQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetPinEntity] {
        let library = WidgetLibrary.read()
        let matches = identifiers.compactMap { library?.pinDestination(id: $0) }.map(WidgetPinEntity.init)
        #if targetEnvironment(simulator)
        let log = Logger(subsystem: "com.n3mostudio.elsepin.validation", category: "LocationWidget")
        log.notice("location query requested=\(identifiers.count) library=\(library != nil) returned=\(matches.count)")
        #endif
        return matches
    }
    func suggestedEntities() async throws -> [WidgetPinEntity] {
        (WidgetLibrary.read()?.pinDestinations ?? []).map(WidgetPinEntity.init)
    }
    func entities(matching string: String) async throws -> [WidgetPinEntity] {
        (WidgetLibrary.read()?.pinDestinations ?? []).filter {
            $0.title.localizedCaseInsensitiveContains(string) || $0.subtitle.localizedCaseInsensitiveContains(string)
        }.map(WidgetPinEntity.init)
    }
}

enum WidgetThemeIntentValue: String, AppEnum {
    case settings, matchApp, porcelain, glacier, afterhours, sand, ion, ember, bloom, blueprint, titanium
    case lagoon, dusk, apricot
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Widget theme"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .settings: "Widget default", .matchApp: "Match app", .porcelain: "Porcelain", .glacier: "Glacier",
        .afterhours: "Afterhours", .sand: "Sand", .ion: "Ion", .ember: "Ember", .bloom: "Bloom",
        .blueprint: "Blueprint", .titanium: "Titanium", .lagoon: "Lagoon", .dusk: "Dusk", .apricot: "Apricot"
    ]
}

struct LocationWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Location shortcut"
    static var description = IntentDescription("Preview a place or route start. Medium widgets can also open the full route.")
    @Parameter(title: "Saved place or route start") var destination: WidgetPinEntity?
    @Parameter(title: "Theme", default: .settings) var theme: WidgetThemeIntentValue
    @Parameter(title: "Name only", default: false) var nameOnly: Bool

    static var parameterSummary: some ParameterSummary {
        Switch(.widgetFamily) {
            Case(.systemSmall) {
                Summary {
                    \.$destination
                    \.$theme
                    \.$nameOnly
                }
            }
            DefaultCase {
                Summary {
                    \.$destination
                    \.$theme
                }
            }
        }
    }
}
#endif
