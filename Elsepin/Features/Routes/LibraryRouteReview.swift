import SwiftUI
import MapKit

/// Only the optional GPX save action can write to the library. This view has
/// no planner, no route-start callback and no binding to the active path.
struct LibraryRouteReview: Identifiable {
    let context: RouteReviewContext
    let route: PlannedRoute
    let currentName: String
    let saveImport: (() -> String?)?
    var id: UUID { route.id }
}

struct LibraryRouteReviewSheet: View {
    let review: LibraryRouteReview
    let returnToMap: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false
    @State private var saveError: String?
    @State private var pendingStop: StopRequest?

    private var route: PlannedRoute { review.route }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Current route", value: review.currentName)
                        .accessibilityIdentifier("library.review.current")
                    Button("Return to current route", action: returnToMap)
                        .elsepinRowAction().accessibilityIdentifier("library.review.return")
                }.elsepinSettingsRows()
                Section {
                    PreparedRouteMap(route: route) { line in
                        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
                            if let line { MapPolyline(line).stroke(ElsepinTheme.accent, lineWidth: 5) }
                            Marker("Start", systemImage: "circle", coordinate: route.origin.coordinate)
                            Marker("Finish", systemImage: "flag.checkered", coordinate: route.destination.coordinate)
                        }
                    }
                    .frame(height: 260)
                    .accessibilityLabel("Preview of " + route.name)
                    .accessibilityIdentifier("library.review.map")
                    LabeledContent(route.name, value: JourneyText.distance(route.track.length))
                    if let save = review.saveImport {
                        if saved { Label("Saved to Library", systemImage: "checkmark") }
                        else {
                            Button("Save to Library") {
                                guard !saved else { return }
                                saveError = save()
                                saved = saveError == nil
                            }.elsepinRowAction().accessibilityIdentifier("library.review.save")
                            if let saveError { Text(saveError).foregroundStyle(ElsepinTheme.statusWarn) }
                        }
                    }
                } header: { Text("Preview") }.elsepinSettingsRows()
                Section("Steps") {
                    if route.instructions.isEmpty { Text("No directions supplied.") }
                    ForEach(route.instructions) { step in
                        Text(step.text).fixedSize(horizontal: false, vertical: true)
                    }
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen().loggedNavigationTitle("Route preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    StopSpoofingButton(pendingStop: $pendingStop) {
                        Label("Stop current session", systemImage: "stop.circle")
                    }.accessibilityIdentifier("library.review.stop")
                }
            }
            .background { StopConfirmationHost(pendingStop: $pendingStop) }
        }
    }
}
