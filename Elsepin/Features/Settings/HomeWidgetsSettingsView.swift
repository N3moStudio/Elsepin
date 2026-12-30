import SwiftUI
import WidgetKit

struct HomeWidgetsSettingsView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var theme = HomeWidgetTheme.matchApp
    @State private var layout = HomeWidgetLayout.rows
    @State private var preview = WidgetPreviewKind.saved
    @State private var selected: [String] = []
    @State private var primary = ""
    @State private var message: String?
    @State private var initializedGeneration: UUID?
    @State private var lastSaved: Selection?
    var body: some View {
        let ready = library.isReady && library.isCurrentWorkspace && !session.pinReadFailed
        let choices = ready ? HomeWidgetPublisher.choices(places: session.savedPins, trips: library.trips) : []
        List {
            if ready {
                let items = selected.compactMap { id in choices.first { $0.id.uuidString == id } }
                let primaryItem = items.first { $0.id.uuidString == primary } ?? items.first
                Section {
                    NavigationLink {
                        MyWidgetsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("My widgets").font(.headline)
                                Text("Create and name layouts with your own pins and routes.").font(.footnote)
                                    .foregroundStyle(ElsepinPalette.color(.muted, style: preferences.visualStyle))
                            }.padding(.vertical, 5)
                        } icon: { Image(systemName: "square.grid.2x2.fill") }
                    }.accessibilityIdentifier("widgets.mine")
                }.elsepinSettingsRows()
                Section {
                    WidgetPreviewPanel(kind: preview, theme: theme, layout: layout, items: items,
                                       favorite: primaryItem, style: preferences.visualStyle)
                    Picker("Preview", selection: $preview) {
                        ForEach(WidgetPreviewKind.allCases) { kind in Text(kind.title).tag(kind) }
                    }.pickerStyle(.segmented).labelsHidden()
                } header: {
                    Text("Built-in widget previews")
                } footer: {
                    Text(preview.caption)
                }.elsepinSettingsRows()
                Section {
                    NavigationLink {
                        WidgetThemeChooser(theme: $theme, style: preferences.visualStyle, items: items)
                    } label: {
                        HStack {
                            Label("Widget theme", systemImage: "paintpalette")
                            Spacer()
                            Text(theme.title).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("widgets.theme")
                    Picker("Saved shortcuts", selection: $layout) {
                        ForEach(HomeWidgetLayout.allCases) { value in Text(value.title).tag(value) }
                    }.pickerStyle(.segmented)
                    NavigationLink {
                        LockWidgetExamples()
                    } label: {
                        Label("Lock Screen widgets", systemImage: "lock.rectangle")
                    }.accessibilityIdentifier("widgets.lockScreen")
                } header: {
                    Text("Widget defaults")
                } footer: {
                    Text("These choices only affect widgets. To customize one, hold it on the Home Screen and choose Edit Widget.")
                }.elsepinSettingsRows()
                if let issue = InstalledExtensions.widgetIssue {
                    Section("Widget signing") {
                        Text(issue.action).elsepinSupportingText(.footnote)
                        Text("See Connection Doctor → Extensions & signing for details.").elsepinSupportingText(.footnote)
                    }.elsepinSettingsRows()
                }
                if let message, message != HomeWidgetPublisher.unavailableMessage {
                    Section("Widget status") {
                        Text(message).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                    }.elsepinSettingsRows()
                }
                Section("Favorite shortcut") {
                    Picker("Show", selection: $primary) {
                        Text("First selected item").tag("")
                        ForEach(choices.filter { selected.contains($0.id.uuidString) }) { Text($0.title).tag($0.id.uuidString) }
                    }
                }.elsepinSettingsRows().disabled(!HomeWidgetPublisher.available)
                Section {
                    if choices.isEmpty { Text("Save a place or trip first.").foregroundStyle(.secondary) }
                    ForEach(choices) { item in
                        Toggle(item.title, isOn: Binding(get: { selected.contains(item.id.uuidString) }, set: { enabled in
                            if enabled { if selected.count < 4 { selected.append(item.id.uuidString) } }
                            else { selected.removeAll { $0 == item.id.uuidString }; if primary == item.id.uuidString { primary = "" } }
                        })).disabled(selected.count >= 4 && !selected.contains(item.id.uuidString))
                    }
                } header: { Text("Up to 4 saved shortcuts") } footer: {
                    Text("Selected names are visible on your Home Screen.")
                }.elsepinSettingsRows().disabled(!HomeWidgetPublisher.available)
            } else if session.pinReadFailed {
                Section {
                    Text(BackupError.unreadablePins.localizedDescription).elsepinSupportingText()
                }.elsepinSettingsRows()
            } else {
                Section { TripLibraryLoadStatus() }.elsepinSettingsRows()
            }
            Section {
                SettingsHelp(title: "Add a widget", lines: [
                    "Hold an empty spot on the Home Screen, then choose Edit → Add Widget → Elsepin.",
                    "For a saved layout, add My widget. Hold it, tap Edit Widget and pick the layout by name.",
                    "For a Location shortcut, hold the widget and tap Edit Widget to choose a place or route.",
                    "You confirm movement in Elsepin. A widget tap only opens a preview."
                ])
            }.elsepinSettingsRows()
        }.elsepinSettingsScreen().loggedNavigationTitle("Home Screen widgets").navigationBarTitleDisplayMode(.inline)
        .onAppear { initializeIfReady(force: true) }
        .onChange(of: library.isReady) { _, _ in initializeIfReady() }
        .onChange(of: AppDataWorkspace.shared.context.generation) { _, _ in initializeIfReady() }
        .onChange(of: theme) { _, _ in save() }.onChange(of: layout) { _, _ in save() }
        .onChange(of: selected) { _, _ in save() }.onChange(of: primary) { _, _ in save() }
    }

    private func initializeIfReady(force: Bool = false) {
        guard library.isReady, library.isCurrentWorkspace, !session.pinReadFailed else {
            initializedGeneration = nil
            lastSaved = nil
            message = nil
            return
        }
        let context = AppDataWorkspace.shared.context
        guard force || initializedGeneration != context.generation else { return }
        let choices = HomeWidgetPublisher.choices(places: session.savedPins, trips: library.trips)
        let available = Set(choices.map { $0.id.uuidString })
        let stored = context.defaults.stringArray(forKey: "locus.widget.selected")
            ?? Array(choices.prefix(4).map { $0.id.uuidString })
        let retained = stored.filter { available.contains($0) }
        let storedPrimary = context.defaults.string(forKey: "locus.widget.primary") ?? ""
        theme = context.defaults.string(forKey: HomeWidgetTheme.key).flatMap(HomeWidgetTheme.init(rawValue:)) ?? .matchApp
        layout = context.defaults.string(forKey: HomeWidgetLayout.key).flatMap(HomeWidgetLayout.init(rawValue:)) ?? .rows
        selected = retained
        primary = retained.contains(storedPrimary) ? storedPrimary : ""
        initializedGeneration = context.generation
        lastSaved = nil
        save()
    }

    private func save() {
        let context = AppDataWorkspace.shared.context
        guard library.isReady, library.isCurrentWorkspace, !session.pinReadFailed,
              initializedGeneration == context.generation else { return }
        let selection = Selection(ids: selected, primary: primary, theme: theme, layout: layout)
        // Initialization updates both fields. Subsequent onChange callbacks must
        // not repeat the same writes/publication or persist an incomplete library.
        guard selection != lastSaved else { return }
        lastSaved = selection
        context.defaults.set(selection.ids, forKey: "locus.widget.selected")
        context.defaults.set(selection.primary, forKey: "locus.widget.primary")
        context.defaults.set(selection.theme.rawValue, forKey: HomeWidgetTheme.key)
        context.defaults.set(selection.layout.rawValue, forKey: HomeWidgetLayout.key)
        message = HomeWidgetPublisher.publish(places: session.savedPins, trips: library.trips)
    }

    private struct Selection: Equatable {
        let ids: [String]
        let primary: String
        let theme: HomeWidgetTheme
        let layout: HomeWidgetLayout
    }
}

private enum WidgetPreviewKind: String, CaseIterable, Identifiable {
    case saved, location, favorite
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var caption: String {
        switch self {
        case .saved: return "Medium shows two shortcuts in a list or four in a grid. Large shows up to four."
        case .location: return "Choose a route on a medium Location widget to preview its start or review the full route."
        case .favorite: return "The small Favorite widget opens the place or route selected below."
        }
    }
}

private struct WidgetPreviewPanel: View {
    let kind: WidgetPreviewKind
    let theme: HomeWidgetTheme
    let layout: HomeWidgetLayout
    let items: [WidgetLibraryItem]
    let favorite: WidgetLibraryItem?
    let style: ElsepinVisualStyle
    private var content: HomeWidgetContent {
        switch kind {
        case .saved: return .shortcuts(items, layout: layout, available: true)
        case .favorite: return .favorite(favorite)
        case .location:
            let route = items.first { $0.kind == "trip" }
            return .location((route ?? items.first).flatMap(WidgetPinDestination.init), configured: false)
        }
    }
    var body: some View {
        let displayed = content
        HomeWidgetCard(content: displayed, theme: theme, style: style,
                       family: kind == .favorite ? .systemSmall : .systemMedium)
            .padding(15)
            .frame(maxWidth: kind == .favorite ? 158 : 348)
            .frame(height: 158)
            .background { HomeWidgetSurface(theme: theme, style: style, illustration: displayed.illustrated) }
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            .frame(maxWidth: .infinity).padding(.vertical, 8).allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(kind.title) preview")
            .accessibilityValue("\(theme.title), \(layout.title), \(style.title) app")
            .accessibilityIdentifier("widgets.preview")
    }
}

struct WidgetThemeChooser: View {
    @Binding var theme: HomeWidgetTheme
    let style: ElsepinVisualStyle
    var draft: SavedWidget? = nil
    var items: [WidgetLibraryItem] = []
    @Environment(\.colorScheme) private var scheme

    private var preview: SavedWidget {
        if var draft, !draft.keys.isEmpty {
            draft.theme = theme
            return draft
        }
        var example = SavedWidget(name: "Preview", theme: theme)
        if let route = items.first(where: { $0.kind == "trip" }) { example.append(route) }
        else { items.prefix(2).forEach { example.append($0) } }
        return example
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text(theme.title).font(.title2.bold())
                    Spacer()
                    if theme.exclusive { Label("Widget only", systemImage: "paintpalette").font(.caption.weight(.semibold)) }
                }
                if !items.isEmpty {
                    SavedWidgetPreview(widget: preview, choices: items, style: style)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                Button {
                    theme = .matchApp
                } label: {
                    HStack {
                        Label("Match app", systemImage: "iphone")
                        Spacer()
                        Text(style.title).foregroundStyle(.secondary)
                        Image(systemName: theme == .matchApp ? "checkmark.circle.fill" : "circle")
                    }.padding(.horizontal, 14).frame(minHeight: 51).contentShape(Rectangle())
                        .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(.plain).accessibilityIdentifier("widgets.theme.matchApp")
                    .accessibilityAddTraits(theme == .matchApp ? .isSelected : [])
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(HomeWidgetTheme.allCases.filter(\.exclusive) +
                            HomeWidgetTheme.allCases.filter { !$0.exclusive && $0 != .matchApp }) { value in
                        tile(value)
                    }
                }
                Text("Your app theme stays \(style.title). iOS may adjust colors when Home Screen tinting is on.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(.horizontal, 21).padding(.vertical, 12)
        }.elsepinSettingsScreen().navigationTitle("Widget theme").navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ value: HomeWidgetTheme) -> some View {
        let ink = value.colors(app: style, dark: scheme == .dark)
        let chosen = value == theme
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button { theme = value } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "bookmark.fill").foregroundStyle(ink.color(ink.accent))
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").opacity(chosen ? 1 : 0)
                }
                Text(value.title).font(.subheadline.weight(.semibold))
            }.foregroundStyle(ink.color(ink.text)).padding(15)
                .background(LinearGradient(colors: [ink.color(ink.canvas), ink.color(ink.accent).opacity(0.11)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
                .background(ink.color(ink.canvas), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.09)))
                .overlay(shape.inset(by: -3).stroke(ElsepinTheme.accent, lineWidth: chosen ? 2 : 0))
                .contentShape(Rectangle()).padding(2)
        }.buttonStyle(.plain).accessibilityLabel(value.title)
            .accessibilityIdentifier("widgets.theme.\(value.rawValue)")
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// No active session, additional permission or WidgetKit request is needed for
/// these examples. The real extension uses these same views and visibility rules.
private struct LockWidgetExamples: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var example = Example.moving
    private enum Example: String, CaseIterable { case moving = "Moving", paused = "Paused", stale = "Stale" }
    private static let sample = WidgetLibraryItem(id: UUID(), title: "Riverside Walk", kind: "trip")

    var body: some View {
        let now = Date()
        let sample = SessionSnapshot(
            phase: .active, startedAt: now.addingTimeInterval(-240),
            lastConfirmedAt: now, lowPower: false,
            journey: JourneyActivity(state: example == .paused ? .paused : .moving, progress: 0.42,
                                     remainingMetres: 960, estimatedArrival: now.addingTimeInterval(720)),
            lockScreenShowsProgress: true, islandShowsProgress: true,
            visualStyle: preferences.visualStyle.rawValue, iconDesign: preferences.iconSelection.design.rawValue)
        let palette = ActivityPalette(sample)
        let stale = example == .stale
        List {
            Section {
                accessories(palette)
            } header: {
                Text("Shortcut examples")
            } footer: {
                Text("Hold the Lock Screen, tap Customize, then add Elsepin above or below the clock. Tap the widget to choose a saved pin or route. Leave it empty for session details.")
            }.elsepinSettingsRows()
            Section {
                Picker("Preview route", selection: $example) {
                    ForEach(Example.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        ActivityBrand(state: sample)
                        Spacer()
                        if let route = ActivityRouteProgress(state: sample, onIsland: true, at: now, systemIsStale: stale) {
                            ActivityProgressRing(route: route, palette: palette)
                        }
                    }
                    ActivityContentDetails(state: sample, onIsland: false, systemIsStale: stale, now: now)
                }
                .padding(14)
                .background(palette.color(.canvas), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } header: {
                Text("Live Activity example")
            } footer: {
                Text("Shortcuts open previews. For progress during a trip, enable route progress in Settings → Live Activities. A stale update hides the progress until your phone confirms a new update.")
            }.elsepinSettingsRows()
            Section {
                Label("Names are hidden by default", systemImage: "eye.slash")
                    .font(.subheadline.weight(.medium))
            } footer: {
                Text("Turn on Show saved name when editing a widget to display its label. App Lock and Hide location name take priority. iOS chooses the Lock Screen tint.")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen()
        .navigationTitle("Lock Screen widgets")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func accessories(_ palette: ActivityPalette) -> some View {
        let sample = Self.sample
        let route = LockShortcut(library: WidgetLibrary(items: [sample]),
                                 destinationID: WidgetPinDestination(sample)?.id,
                                 useStartPin: false, showName: false)
        let session = LockShortcut(library: nil, destinationID: nil, useStartPin: false, showName: false)
        return VStack(spacing: 12) {
            LockShortcutView(shortcut: session, family: .accessoryInline).font(.subheadline.weight(.medium))
            HStack(spacing: 20) {
                LockShortcutView(shortcut: session, family: .accessoryCircular)
                    .frame(width: 54, height: 54)
                    .background(.white.opacity(0.14), in: Circle())
                LockShortcutView(shortcut: route, family: .accessoryRectangular)
                    .frame(width: 152, height: 66)
            }
        }
        .foregroundStyle(palette.color(.text))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [palette.color(.surface), palette.color(.canvas)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
