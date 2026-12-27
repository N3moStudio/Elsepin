import SwiftUI

struct UsualSpeedsSettingsView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var restorePresets = false

    var body: some View {
        List {
            Section {
                Picker("Default path type", selection: $preferences.newRouteDefaults.path) {
                    Text("Last used").tag(nil as RouteNetwork?)
                    Text("Walking").tag(Optional(RouteNetwork.walking))
                    Text("Cycling").tag(Optional(RouteNetwork.cycling))
                    Text("Driving").tag(Optional(RouteNetwork.driving))
                }.pickerStyle(.menu).accessibilityIdentifier("speeds.path")
                Picker("Default movement speed", selection: $preferences.newRouteDefaults.movement) {
                    Text("Match path").tag(nil as TravelMode?)
                    ForEach(TravelMode.allCases) { mode in
                        Text(mode.title).tag(Optional(mode))
                    }
                }.pickerStyle(.menu).accessibilityIdentifier("speeds.movement")
            } footer: {
                let resolved = preferences.newRouteDefaults.resolve(last: session.travelMode)
                let speed = preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: resolved.movement))
                Text("New routes · \(resolved.directions.routeNetwork.title) at \(resolved.movement.title) speed (\(speed)). Saved routes keep their settings.")
            }.elsepinSettingsRows()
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
                        .foregroundStyle(ElsepinTheme.accent)
                        .overlay { Capsule().strokeBorder(ElsepinTheme.accent.opacity(0.45)) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("speeds.restore")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Route defaults")
        .navigationBarTitleDisplayMode(.inline)
        // A popover can omit the cancel action. Always offer an explicit exit.
        .loggedAlert("Restore path and speed defaults?", isPresented: $restorePresets) {
            Button("Restore presets") {
                preferences.newRouteDefaults = NewRouteDefaults()
                session.restoreStartingUsualSpeeds()
            }
            Button("Cancel", role: .cancel) { }
        }
    }

    private func speedSlider(_ mode: TravelMode) -> some View {
        SpeedSlider(mph: Binding(get: { session.usualSpeedMPH(for: mode) },
                                 set: { session.setUsualSpeedMPH($0, for: mode) }), mode: mode, touchHeight: 48)
    }

    @ViewBuilder private func speedRow(_ mode: TravelMode) -> some View {
        if typeSize.isAccessibilitySize {
            stackedSpeedRow(mode)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Image(systemName: mode.icon).frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title)
                        // Keep the track still as the number of digits changes.
                        Text(preferences.speedUnit.formatted(mph: TravelMode.drive.speedRangeMPH.upperBound))
                            .hidden()
                            .overlay(alignment: .leading) {
                                Text(preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: mode)))
                            }
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .frame(minWidth: 80, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityHidden(true)
                    speedSlider(mode).frame(minWidth: 180)
                }
                stackedSpeedRow(mode)
            }
            // Reuse four points of padding for the slider. The row stays 60 pt.
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        }
    }

    private func stackedSpeedRow(_ mode: TravelMode) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: mode.icon).frame(width: 26)
                Text(mode.title)
            }
                .accessibilityHidden(true)
            layout {
                Text(preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: mode)))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .accessibilityHidden(true)
                speedSlider(mode)
            }
        }
        .padding(.vertical, 2)
    }
}
