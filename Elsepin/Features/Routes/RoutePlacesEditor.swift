import SwiftUI

/// Drag in a local copy to keep the selected route intact until Apply. Start
/// and destination are outside the movable collection, even in VoiceOver.
struct RoutePlacesEditor: View {
    static let startID = UUID(uuidString: "A6000000-0000-0000-0000-000000000002")!
    @Environment(\.dismiss) private var dismiss
    @State private var stops: [TripWaypoint]
    @State private var confirmReplacement = false
    private let original: [TripWaypoint]
    private let start: String
    private let finish: String
    private let legDetails: [UUID: String]
    private let storedPath: Bool
    private let onApply: ([UUID]) -> Void

    init(route: PlannedRoute, stops: [TripWaypoint], legDetails: [UUID: String],
         storedPath: Bool, onApply: @escaping ([UUID]) -> Void) {
        self.start = route.origin.name
        self.finish = route.destination.name
        self.legDetails = legDetails
        self.storedPath = storedPath
        self.onApply = onApply
        original = stops
        _stops = State(initialValue: stops)
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                    HStack(spacing: 14) {
                        Text(String(index + 1)).font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(width: 30, height: 30)
                            .background(ElsepinTheme.accent.opacity(0.10), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stop.name).font(.headline).lineLimit(2)
                            HStack(spacing: 6) {
                                if let detail = legDetails[stop.id] {
                                    Text(detail)
                                    Text("·")
                                }
                                Text(stop.waitSeconds == 0 ? "Pass through" : "Wait \(StopDuration.label(stop.waitSeconds))")
                            }.font(.footnote).foregroundStyle(.secondary)
                        }
                    }.frame(minHeight: 48)
                        .accessibilityElement(children: .combine)
                }
                .onMove { stops.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Label(start, systemImage: "circle").lineLimit(2)
            } footer: {
                VStack(alignment: .leading, spacing: 16) {
                    Label(finish, systemImage: "flag.checkered").lineLimit(2)
                    Text(stops == original
                         ? "Drag to reorder. Speed and wait stay with each stop."
                         : "Order changed. Tap Apply for new directions.")
                }
            }
            .elsepinSettingsRows()
        }
        .environment(\.editMode, .constant(.active))
        .elsepinSettingsScreen().textCase(nil)
        .loggedNavigationTitle("Reorder stops").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    if storedPath { confirmReplacement = true } else { apply() }
                }
                .disabled(stops == original)
                .accessibilityIdentifier("route.order.apply")
            }
        }
        .confirmationDialog("Recalculate this path?", isPresented: $confirmReplacement, titleVisibility: .visible) {
            Button("Recalculate route") { apply() }
            Button("Keep current path", role: .cancel) {}
        } message: {
            Text("New directions replace this preview. Your Library copy stays unchanged until you save.")
        }
    }

    private func apply() {
        onApply(stops.map(\.id))
        dismiss()
    }
}
