#if ELSEPIN_UI_TESTING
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
    @State private var installed: [String]?
    var body: some View {
        VStack {
            Text(installed == nil ? "Checking widget registration" : "Shared widget data ready")
                .accessibilityIdentifier("validation.widgetInstall")
            if let installed {
                ForEach(installed.indices, id: \.self) { index in
                    Text("Installed · " + installed[index])
                }
            }
        }
            .font(.caption.bold()).padding(8)
            .background(Color.yellow, in: Capsule()).foregroundStyle(.black)
            .task(id: phase) {
                guard phase == .active else { return }
                for _ in 0..<12 {
                    guard !Task.isCancelled else { return }
                    let kinds: [String]? = await withCheckedContinuation { continuation in
                        WidgetCenter.shared.getCurrentConfigurations { response in
                            continuation.resume(returning: (try? response.get())?.map(\.kind).sorted())
                        }
                    }
                    guard !Task.isCancelled else { return }
                    installed = WidgetLibrary.read()?.items.count == 4 ? kinds : nil
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}
#endif
