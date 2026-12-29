import SwiftUI
import WidgetKit
import AppIntents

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
        return identifiers.compactMap { library?.pinDestination(id: $0) }.map(WidgetPinEntity.init)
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

enum WidgetLayoutIntentValue: String, AppEnum {
    case settings, rows, grid
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Shortcut layout"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .settings: "Widget default", .rows: "List", .grid: "Grid"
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

struct FavoriteConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Favorite shortcut"
    @Parameter(title: "Theme", default: .settings) var theme: WidgetThemeIntentValue
}

struct ShortcutsConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Saved shortcuts"
    @Parameter(title: "Layout", default: .settings) var layout: WidgetLayoutIntentValue
    @Parameter(title: "Theme", default: .settings) var theme: WidgetThemeIntentValue
}

private struct HomeEntry: TimelineEntry {
    let date = Date()
    let content: HomeWidgetContent
    let theme: HomeWidgetTheme
    let url: URL?
    var nameOnly = false
    let appearance = ElsepinWidgetAppearance.read()
    static let fallback = URL(string: "shift://session")
    static var preview: WidgetLibrary {
        WidgetLibrary(items: [
            .init(id: UUID(), title: "Oak Terrace", kind: "place"),
            .init(id: UUID(), title: "Riverside Walk", kind: "trip"),
            .init(id: UUID(), title: "East Gate", kind: "place"),
            .init(id: UUID(), title: "Lake Loop", kind: "trip")
        ])
    }

    static func location(_ configuration: LocationWidgetConfiguration?, preview: Bool) -> HomeEntry {
        let value = preview ? Self.preview : WidgetLibrary.read()
        let identifier = configuration?.destination?.id
        let pin = preview ? value?.pinDestinations.last : value?.pinDestination(id: identifier)
        return HomeEntry(content: .location(pin, configured: identifier != nil),
                         theme: resolve(configuration?.theme, value), url: pin?.url,
                         nameOnly: configuration?.nameOnly == true)
    }

    static func favorite(_ configuration: FavoriteConfiguration?, preview: Bool) -> HomeEntry {
        let value = preview ? Self.preview : WidgetLibrary.read()
        return HomeEntry(content: .favorite(value?.primary), theme: resolve(configuration?.theme, value),
                         url: value?.primary?.url ?? fallback)
    }

    static func shortcuts(_ configuration: ShortcutsConfiguration?, preview: Bool, large: Bool) -> HomeEntry {
        let value = preview ? Self.preview : WidgetLibrary.read()
        let layout = configuration.flatMap { HomeWidgetLayout(rawValue: $0.layout.rawValue) } ?? value?.layout ?? .rows
        let items = value?.visibleItems(layout: layout, large: large) ?? []
        return HomeEntry(content: .shortcuts(items, layout: layout, available: value != nil),
                         theme: resolve(configuration?.theme, value), url: fallback)
    }

    private static func resolve(_ choice: WidgetThemeIntentValue?, _ value: WidgetLibrary?) -> HomeWidgetTheme {
        let override = choice.flatMap { HomeWidgetTheme(rawValue: $0.rawValue) }
        return (value ?? WidgetLibrary(items: [])).resolvedTheme(override: override)
    }
}

private struct LocationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .location(nil, preview: true) }
    func snapshot(for configuration: LocationWidgetConfiguration, in context: Context) async -> HomeEntry {
        .location(configuration, preview: context.isPreview)
    }
    func timeline(for configuration: LocationWidgetConfiguration, in context: Context) async -> Timeline<HomeEntry> {
        Timeline(entries: [.location(configuration, preview: false)], policy: .never)
    }
}

private struct FavoriteProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .favorite(nil, preview: true) }
    func snapshot(for configuration: FavoriteConfiguration, in context: Context) async -> HomeEntry {
        .favorite(configuration, preview: context.isPreview)
    }
    func timeline(for configuration: FavoriteConfiguration, in context: Context) async -> Timeline<HomeEntry> {
        Timeline(entries: [.favorite(configuration, preview: false)], policy: .never)
    }
}

private struct LibraryProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .shortcuts(nil, preview: true, large: context.family == .systemLarge) }
    func snapshot(for configuration: ShortcutsConfiguration, in context: Context) async -> HomeEntry {
        .shortcuts(configuration, preview: context.isPreview, large: context.family == .systemLarge)
    }
    func timeline(for configuration: ShortcutsConfiguration, in context: Context) async -> Timeline<HomeEntry> {
        Timeline(entries: [.shortcuts(configuration, preview: false, large: context.family == .systemLarge)], policy: .never)
    }
}

private struct WidgetEntryView: View {
    let entry: HomeEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let content = entry.content.displayed(in: family, nameOnly: entry.nameOnly)
        HomeWidgetCard(content: content, theme: entry.theme, style: entry.appearance.style, family: family)
            .containerBackground(for: .widget) {
                HomeWidgetSurface(theme: entry.theme, style: entry.appearance.style, illustration: content.illustrated)
            }
            .widgetURL(entry.url)
    }
}

struct ElsepinLocationWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ShiftLocation", intent: LocationWidgetConfiguration.self, provider: LocationProvider()) {
            WidgetEntryView(entry: $0)
        }
        .configurationDisplayName("Location shortcut")
        .description("Preview a saved pin or route start. Use medium for a separate Review route action.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ElsepinFavoriteWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LocusFavorite", intent: FavoriteConfiguration.self, provider: FavoriteProvider()) {
            WidgetEntryView(entry: $0)
        }
        .configurationDisplayName("Favorite shortcut")
        .description("Open your favorite pin or route. You choose when to start.")
        .supportedFamilies([.systemSmall])
    }
}

struct ElsepinLibraryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LocusLibrary", intent: ShortcutsConfiguration.self, provider: LibraryProvider()) {
            WidgetEntryView(entry: $0)
        }
        .configurationDisplayName("Saved shortcuts")
        .description("See your saved places and routes as a list or grid. Choose up to four in Elsepin.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

enum LockRouteAction: String, AppEnum {
    case review, startPin
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Route action"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .review: "Review route", .startPin: "Preview start pin"
    ]
}

struct LockShortcutConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lock Screen shortcut"
    static var description = IntentDescription("Leave the location empty for session details. Choose a saved pin or route to open its preview in Elsepin.")
    @Parameter(title: "Saved place or route") var destination: WidgetPinEntity?
    @Parameter(title: "Route action", default: .review) var routeAction: LockRouteAction
    @Parameter(title: "Show saved name", default: false) var showName: Bool
}

private struct LockEntry: TimelineEntry {
    let date = Date()
    let shortcut: LockShortcut
}

private struct LockProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LockEntry {
        LockEntry(shortcut: LockShortcut(library: nil, destinationID: nil, useStartPin: false, showName: false))
    }

    func snapshot(for configuration: LockShortcutConfiguration, in context: Context) async -> LockEntry {
        context.isPreview ? placeholder(in: context) : entry(for: configuration)
    }

    func timeline(for configuration: LockShortcutConfiguration, in context: Context) async -> Timeline<LockEntry> {
        Timeline(entries: [entry(for: configuration)], policy: .never)
    }

    private func entry(for configuration: LockShortcutConfiguration) -> LockEntry {
        let id = configuration.destination?.id
        return LockEntry(shortcut: LockShortcut(library: id == nil ? nil : WidgetLibrary.read(),
                                               destinationID: id, useStartPin: configuration.routeAction == .startPin,
                                               showName: configuration.showName))
    }
}

private struct LockEntryView: View {
    let entry: LockEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        LockShortcutView(shortcut: entry.shortcut, family: family)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(entry.shortcut.url)
    }
}

struct ElsepinLockWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: LockShortcut.kind, intent: LockShortcutConfiguration.self, provider: LockProvider()) {
            LockEntryView(entry: $0)
        }
        .configurationDisplayName("Lock Screen shortcut")
        .description("Open session details or preview a saved place or route. Names stay hidden by default.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
