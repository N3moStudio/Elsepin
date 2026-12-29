#if ELSEPIN_UI_TESTING
import AppIntents
import SwiftUI
import WidgetKit

/// Exercise the real widget views, URLs and RootView on a disposable library.
/// The test host supplies the links directly to avoid dependence on a developer's
/// provisioning profile. This cannot verify SpringBoard refresh or signing.
struct ValidationWidgetGallery: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @Binding var shortcut: ElsepinShortcut?
    @Binding var details: Bool
    @State private var gallery = true

    var body: some View {
        ZStack {
            RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details)
            if gallery {
                LinearGradient(colors: [Color(red: 0.74, green: 0.8, blue: 0.82),
                                        Color(red: 0.39, green: 0.49, blue: 0.51)],
                               startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                if library.isReady, let trip = library.trips.first, session.savedPins.count >= 3 {
                    let route = WidgetLibraryItem(id: trip.id, title: trip.name, kind: "trip")
                    let items = HomeWidgetPublisher.choices(places: session.savedPins, trips: [])
                    let all = [items[0], route, items[1], items[2]]
                    VStack(spacing: 24) {
                        if ValidationFixture.scenario == "widget-saved-links" {
                            // Read back the exact shared snapshot the extension sees.
                            if let shared = WidgetLibrary.read(), let saved = shared.presets?.first {
                                SavedWidgetPreview(widget: saved, choices: shared.availableItems ?? [], style: .porcelain)
                            } else {
                                Text("Widget snapshot unavailable")
                            }
                        } else if ProcessInfo.processInfo.arguments.contains("--name-only-gallery") {
                            nameExamples(place: items[0], route: route)
                        } else {
                            standardExamples(items: items, all: all, route: route)
                        }
                    }
                    .padding(.horizontal, 18).frame(maxWidth: 408)
                    .environment(\.openURL, OpenURLAction { url in
                        guard let value = ElsepinShortcut(url: url) else { return .discarded }
                        gallery = false
                        shortcut = value
                        return .handled
                    })
                }
            }
        }
    }

    @ViewBuilder private func nameExamples(place: WidgetLibraryItem, route: WidgetLibraryItem) -> some View {
        let pin = HomeWidgetContent.location(WidgetPinDestination(place), configured: true)
        let trip = HomeWidgetContent.location(WidgetPinDestination(route), configured: true)
        HStack(spacing: 16) {
            small(pin, theme: .apricot, nameOnly: false, id: "pin")
            small(pin, theme: .apricot, nameOnly: true, id: "pinName")
        }
        HStack(spacing: 16) {
            small(trip, theme: .lagoon, nameOnly: false, id: "trip")
            small(trip, theme: .lagoon, nameOnly: true, id: "tripName")
        }
        HStack(spacing: 16) {
            small(.location(nil, configured: false), theme: .porcelain, nameOnly: true, id: "empty")
            small(.location(nil, configured: true), theme: .dusk, nameOnly: true, id: "removed")
        }
        panel(trip.displayed(in: .systemMedium, nameOnly: true), theme: .porcelain)
    }

    private func small(_ content: HomeWidgetContent, theme: HomeWidgetTheme, nameOnly: Bool, id: String) -> some View {
        panel(content.displayed(in: .systemSmall, nameOnly: nameOnly), theme: theme, family: .systemSmall)
            .frame(width: 158)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("example." + id)
    }

    @ViewBuilder private func standardExamples(items: [WidgetLibraryItem], all: [WidgetLibraryItem],
                                               route: WidgetLibraryItem) -> some View {
        HStack(spacing: 16) {
            panel(.favorite(items[0]), theme: .lagoon, family: .systemSmall)
            panel(.favorite(route), theme: .porcelain, family: .systemSmall)
        }
        panel(.shortcuts(all, layout: .grid, available: true), theme: .dusk)
        panel(.location(WidgetPinDestination(route), configured: true), theme: .apricot)
        Text("Elsepin · Widget previews").font(.footnote.weight(.medium)).foregroundStyle(.white)
    }

    private func panel(_ content: HomeWidgetContent, theme: HomeWidgetTheme, family: WidgetFamily = .systemMedium) -> some View {
        HomeWidgetCard(content: content, theme: theme, style: .porcelain, family: family)
            .padding(15).frame(maxWidth: .infinity).frame(height: 158)
            .background { HomeWidgetSurface(theme: theme, style: .porcelain, illustration: content.illustrated) }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Color.black.opacity(0.10), radius: 9, y: 4)
    }
}
struct ValidationWidgetRegistration: View {
    @Environment(\.scenePhase) private var phase
    @State private var installed: [WidgetInfo]?

    // Report every entry, including duplicates. Equivalence within one read
    // helps distinguish two configurations from two copies of the same ID.
    // Never publish the intent payload or compare IDs across host launches.
    private var details: String {
        guard let installed else { return "pending" }
        if installed.isEmpty { return "none" }
        let library = WidgetLibrary.read()
        return installed.map { info in
            let first = installed.firstIndex { $0.id == info.id } ?? -1
            let row = "\(info.kind)/\(info.family)/#\(first)"
            if info.kind == "ShiftLocation", info.family == .systemSmall {
                let small = row + "/small-location"
                guard let intent = info.widgetConfigurationIntent(of: LocationWidgetConfiguration.self) else {
                    return small + "/no-intent"
                }
                guard let id = intent.destination?.id else { return small + "/unset" }
                guard let pin = library?.pinDestination(id: id) else { return small + "/unresolved" }
                guard pin.isRoute, pin.title == "Riverside Walk" else { return small + "/other" }
                return small + (intent.nameOnly ? "/route-name" : "/route-full")
            }
            guard info.kind == SavedWidget.kind else { return row }
            guard let intent = info.widgetConfigurationIntent(of: SavedWidgetConfiguration.self) else {
                return row + "/no-intent"
            }
            guard let id = intent.preset?.id else { return row + "/unset" }
            guard let preset = library?.savedWidget(id: id) else { return row + "/unresolved" }
            return row + (preset.name == "Weekend" ? "/preset-matched" : "/other")
        }.joined(separator: ", ")
    }

    var body: some View {
        VStack {
            Text(installed == nil ? "Checking widget registration" : "Shared widget data ready")
                .accessibilityIdentifier("validation.widgetInstall")
                .accessibilityValue(Text(details))
            if let installed {
                ForEach(installed.indices, id: \.self) { index in
                    Text("Installed · " + installed[index].kind)
                }
            }
        }
            .font(.caption.bold()).padding(8)
            .background(Color.yellow, in: Capsule()).foregroundStyle(.black)
            .task(id: phase) {
                installed = nil
                guard phase == .active else { return }
                // A single transient count cannot establish either a baseline
                // or a successful Add/Edit. Poll for the entire XCTest wait.
                var previous: [String]?
                for _ in 0..<21 {
                    guard !Task.isCancelled else { return }
                    let entries: [WidgetInfo]? = await withCheckedContinuation { continuation in
                        WidgetCenter.shared.getCurrentConfigurations { response in
                            continuation.resume(returning: try? response.get())
                        }
                    }
                    guard !Task.isCancelled else { return }
                    let ready = WidgetLibrary.read()?.items.count == 4
                    let current = ready ? entries?.map { "\($0.kind)/\($0.family)" }.sorted() : nil
                    installed = current != nil && current == previous ? entries : nil
                    previous = current
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}
#endif
