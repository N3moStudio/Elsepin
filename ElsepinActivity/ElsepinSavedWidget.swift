import SwiftUI
import WidgetKit
import AppIntents

private struct SavedWidgetEntry: TimelineEntry {
    let date = Date()
    let library: WidgetLibrary?
    let widget: SavedWidget?
    #if targetEnvironment(simulator)
    var hasSelection = false
    #endif
    let style = ElsepinWidgetAppearance.read().style

    static func current(_ configuration: SavedWidgetConfiguration) -> Self {
        let library = WidgetLibrary.read()
        let id = configuration.preset?.id
        let widget = library?.savedWidget(id: id)
        #if targetEnvironment(simulator)
        return Self(library: library, widget: widget, hasSelection: id != nil)
        #else
        return Self(library: library, widget: widget)
        #endif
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
                        #if targetEnvironment(simulator)
                        // Distinguish a missing intent from a stale selection in
                        // system accessibility captures without exporting its ID.
                        .accessibilityIdentifier(entry.hasSelection ? "widget.preset.unresolved" : "widget.preset.unselected")
                        #endif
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
