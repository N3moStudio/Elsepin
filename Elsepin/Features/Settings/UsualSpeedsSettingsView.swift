import SwiftUI

struct UsualSpeedsSettingsView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var restorePresets = false

    var body: some View {
        List {
            Section {
                Picker("Speed units", selection: $preferences.speedUnit) {
                    ForEach(SpeedUnit.allCases) { Text($0.title).tag($0) }
                }
            }.elsepinSettingsRows()
            Section {
                ForEach(TravelMode.allCases) { mode in speedRow(mode) }
            }.elsepinSettingsRows()
            Section {
                Button { restorePresets = true } label: {
                    Label("Restore starting presets", systemImage: "arrow.counterclockwise")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.secondary.opacity(0.09), in: Capsule())
                        .overlay { Capsule().strokeBorder(.secondary.opacity(0.28)) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("speeds.restore")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Usual speeds")
        .navigationBarTitleDisplayMode(.inline)
        .loggedConfirmationDialog("Restore starting speed presets?", isPresented: $restorePresets, titleVisibility: .visible) {
            Button("Restore presets") { session.restoreStartingUsualSpeeds() }
            Button("Cancel", role: .cancel) { }
        }
    }

    private func speedRow(_ mode: TravelMode) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 0) {
            Label(mode.title, systemImage: mode.icon)
                .accessibilityHidden(true)
            layout {
                Text(preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: mode)))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .accessibilityHidden(true)
                SpeedSlider(mph: Binding(get: { session.usualSpeedMPH(for: mode) },
                                         set: { session.setUsualSpeedMPH($0, for: mode) }), mode: mode)
            }
        }
        .padding(.vertical, 4)
    }
}
