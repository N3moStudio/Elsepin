import SwiftUI
import WidgetKit
import AppIntents

struct SavedWidgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "My widget"
    static let defaultQuery = SavedWidgetQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SavedWidgetQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SavedWidgetEntity] {
        let values = WidgetLibrary.read()?.presets ?? []
        return identifiers.compactMap { id in
            guard UUID(uuidString: id) != nil else { return nil }
            let widget = values.first { $0.id.uuidString == id }
            return SavedWidgetEntity(id: id, name: widget?.name ?? "Widget unavailable")
        }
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

private struct SavedWidgetEntry: TimelineEntry {
    let date = Date()
    let library: WidgetLibrary?
    let widget: SavedWidget?
    let style = ElsepinWidgetAppearance.read().style

    static func current(_ configuration: SavedWidgetConfiguration) -> Self {
        let library = WidgetLibrary.read()
        let preset = library?.presets?.first { $0.id.uuidString == configuration.preset?.id }
        return Self(library: library, widget: preset)
    }

    static var sample: Self {
        let items: [WidgetLibraryItem] = [
            .init(id: UUID(), title: "Riverside Walk", kind: "trip"),
            .init(id: UUID(), title: "Oak Terrace", kind: "place"),
            .init(id: UUID(), title: "Garden loop", kind: "trip")
        ]
        var widget = SavedWidget(name: "Weekend", theme: .lagoon)
        items.forEach { widget.append($0) }
        return Self(library: WidgetLibrary(items: items), widget: widget)
    }
}

private struct SavedWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SavedWidgetEntry { .sample }
    func snapshot(for configuration: SavedWidgetConfiguration, in context: Context) async -> SavedWidgetEntry {
        context.isPreview && configuration.preset == nil ? .sample : .current(configuration)
    }
    func timeline(for configuration: SavedWidgetConfiguration, in context: Context) async -> Timeline<SavedWidgetEntry> {
        Timeline(entries: [.current(configuration)], policy: .never)
    }
}

private struct SavedWidgetEntryView: View {
    let entry: SavedWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    private var theme: HomeWidgetTheme { entry.widget?.theme ?? .matchApp }

    var body: some View {
        Group {
            if let widget = entry.widget, let library = entry.library {
                let single = widget.keys.count == 1 ? library.pinDestination(id: widget.keys[0]) : nil
                SavedWidgetCard(widget: widget, library: library, style: entry.style, family: family)
                    .widgetURL(single?.url)
            } else {
                let colors = theme.colors(app: entry.style, dark: scheme == .dark)
                VStack(alignment: .leading, spacing: 7) {
                    Label("My widget", systemImage: "square.grid.2x2").font(.headline)
                    Text(entry.library == nil ? "Open Elsepin to check widget access." :
                            entry.library?.presets?.isEmpty != false ? "Create a widget in Elsepin settings." :
                            "Hold this widget and choose Edit Widget to select a saved layout.")
                        .font(.subheadline)
                }.foregroundStyle(colors.color(colors.text))
            }
        }.containerBackground(for: .widget) {
            HomeWidgetSurface(theme: theme, style: entry.style, illustration: entry.widget?.keys.count == 1)
        }
    }
}

struct ElsepinSavedWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: SavedWidget.kind, intent: SavedWidgetConfiguration.self, provider: SavedWidgetProvider()) {
            SavedWidgetEntryView(entry: $0)
        }
        .configurationDisplayName("My widget")
        .description("Create a layout with pins and routes in Elsepin, then choose it in Edit Widget.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
