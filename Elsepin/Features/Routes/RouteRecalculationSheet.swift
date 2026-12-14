import SwiftUI

/// An explicit replacement of the draft's directions, never an active trip or
/// a Library write. Reuse the planner's normal failure/restore handling.
struct RouteRecalculationSheet: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dismiss) private var dismiss
    @State private var mode: TravelMode
    @State private var speed: Double?
    let onRecalculate: (RouteLegChoice) -> Void

    init(mode: TravelMode, onRecalculate: @escaping (RouteLegChoice) -> Void) {
        _mode = State(initialValue: mode)
        self.onRecalculate = onRecalculate
    }

    private var chosenSpeed: Double { speed ?? session.usualSpeedMPH(for: mode) }

    var body: some View {
        List {
            Section {
                ForEach(TravelMode.allCases) { item in
                    Button {
                        guard mode != item else { return }
                        mode = item
                        speed = session.usualSpeedMPH(for: item)
                    } label: {
                        HStack {
                            Label(item.title, systemImage: item.icon)
                            Spacer()
                            if mode == item { Image(systemName: "checkmark").foregroundStyle(ElsepinTheme.accent) }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mode == item ? .isSelected : [])
                }
            } header: {
                Text("Travel mode")
            } footer: {
                Text("Applies to every leg. Stops, names, and waits stay in place.")
            }.elsepinSettingsRows()
            Section {
                LabeledContent("Speed", value: preferences.speedUnit.formatted(mph: chosenSpeed))
                SpeedSlider(mph: Binding(get: { chosenSpeed }, set: { speed = $0 }), mode: mode)
            }.elsepinSettingsRows()
            Section {
                Button("Recalculate route") {
                    onRecalculate(.init(mode: mode, speedMPH: mode.clampedSpeedMPH(chosenSpeed)))
                    dismiss()
                }.accessibilityIdentifier("route.recalculate.confirm")
            } footer: {
                Text("Recalculation can replace a drawn or imported path. Save the draft to update your Library copy.")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen()
        .loggedNavigationTitle("Recalculate route")
        .navigationBarTitleDisplayMode(.inline)
    }
}
