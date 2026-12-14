import SwiftUI

struct RouteModeMenu: View {
    @EnvironmentObject private var session: SpoofSession

    var body: some View {
        Menu {
            ForEach(TravelMode.allCases) { mode in
                Button {
                    guard mode != session.travelMode else { return }
                    session.changeTravelMode(mode, keepCurrentPath: true)
                } label: {
                    Label(mode.title, systemImage: mode == session.travelMode ? "checkmark" : mode.icon)
                }
            }
            if session.routeSectionSettingsEnabled {
                Divider()
                Button("Use \(session.travelMode.title.lowercased()) for the rest") {
                    session.changeTravelMode(session.travelMode, keepCurrentPath: true)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: session.travelMode.icon)
                Text(session.travelMode.title)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(!session.canEditRouteMovement || (session.journey != nil && !session.isSpoofing))
        .accessibilityLabel("Change travel mode")
        .accessibilityValue(session.travelMode.title)
    }
}

struct TargetSpeedControl: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @Binding var mph: Double
    let mode: TravelMode

    private func adjust(_ delta: Double) {
        let unit = preferences.speedUnit
        mph = mode.clampedSpeedMPH(unit.mph(from: unit.value(fromMPH: mph) + delta))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Target speed", systemImage: "speedometer")
                Spacer()
                Text(preferences.speedUnit.formatted(mph: mph)).monospacedDigit().bold()
                    .accessibilityIdentifier("movement.targetSpeed")
            }
            .font(.subheadline)
            HStack(spacing: 8) {
                Button { adjust(-1) } label: {
                    Image(systemName: "minus.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Decrease speed")
                SpeedSlider(mph: $mph, mode: mode)
                Button { adjust(1) } label: {
                    Image(systemName: "plus.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Increase speed")
            }
            .buttonStyle(.borderless)
        }
    }
}

struct DriveSpeedPicker: View {
    @Binding var manual: Bool

    var body: some View {
        Picker("Drive speed", selection: $manual) {
            Text("Road limits").tag(false)
            Text("Manual").tag(true)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("movement.driveSpeedMode")
    }
}

struct MovementSpeedControl: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var editedManualRoute: UUID?
    private var mode: TravelMode { session.travelMode }

    private func changeTarget(_ mph: Double) {
        if mode == .drive, let route = session.activeRoute, route.manualDriveMPH != nil {
            session.setManualDriveMPH(mph, routeID: route.id)
            editedManualRoute = route.id
        } else {
            session.setSpeedMPH(mph, for: mode)
        }
    }

    private func driveSpeedDetail(at metres: Double, manual: Bool) -> String {
        let limit = session.activeRoute?.roadLimits?.limit(at: metres)
        let mapped = limit.map { preferences.speedUnit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
        let context = mapped.map { "Mapped limit · \($0)." } ?? "No speed limit data here."
        if manual { return "\(context) Your manual target applies to all driving sections." }
        if let limit, let mapped, DriveSpeedSummary.capsTarget(session.speedMPH(for: .drive), limit: limit) {
            return "The recorded limit caps your target at \(mapped)."
        }
        return "\(context) Your target speed applies."
    }

    var body: some View {
        let usualSpeed = preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: mode))
        let manual = mode == .drive && session.activeRoute?.manualDriveMPH != nil
        VStack(alignment: .leading, spacing: 8) {
            if mode == .drive, let route = session.activeRoute, route.roadLimits?.zones.isEmpty == false {
                DriveSpeedPicker(manual: Binding(get: { manual }, set: { enabled in
                    session.setManualDriveMPH(enabled ? session.speedMPH(for: .drive) : nil, routeID: route.id)
                }))
                .disabled(!session.canEditRouteMovement || !session.routeActive)
            }
            TargetSpeedControl(mph: Binding(get: { session.speedMPH(for: mode) }, set: changeTarget), mode: mode)
            if mode == .drive, let trip = session.journey {
                Text(driveSpeedDetail(at: trip.travelledMetres, manual: manual))
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("movement.driveSpeedStatus")
            }
            Button {
                changeTarget(session.usualSpeedMPH(for: mode))
            } label: {
                Label("Reset speed · \(usualSpeed)", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true))
            .disabled(!session.canEditRouteMovement)
            .accessibilityLabel("Reset speed")
            .accessibilityValue(usualSpeed)
            .accessibilityIdentifier("movement.resetSpeed")
            if session.journey != nil {
                Toggle("Smooth route movement", isOn: Binding(get: { session.currentSmoothMovement },
                    set: { session.setCurrentRouteSmoothing($0) }))
                    .font(.subheadline)
                    .disabled(!session.canEditRouteMovement)
                Text(mode == .drive ? "Brake for turns and stops, then accelerate gradually. This route only." : "This route only.").font(.caption).foregroundStyle(.secondary)
            }
            if session.routeSectionSettingsEnabled && !manual {
                Text("Speed applies to this section. Mode applies to the rest of the route.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if session.journey != nil {
                RecentRouteSpeedLabel(showTitle: true)
                    .font(.caption).foregroundStyle(.secondary)
            } else if session.joystickActive {
                Text("Push farther for more speed, up to your target. Release to stop moving.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .tint(ElsepinTheme.accent)
        .onDisappear {
            if let editedManualRoute { session.finishManualDriveEdit(routeID: editedManualRoute) }
            editedManualRoute = nil
        }
    }
}

struct MovementControlsSheet: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section { RouteModeMenu(); MovementSpeedControl() }.elsepinSettingsRows()
                if session.routeRerouting {
                    Section {
                        ProgressView("Finding your new route…")
                        Button("Cancel route change") { session.cancelReroute() }
                    }.elsepinSettingsRows()
                }
            }
            .elsepinScreen().loggedNavigationTitle("Mode & speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One expiry update if replies stop. No polling when a trip is idle or paused.
struct RecentRouteSpeedLabel: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    var showTitle = false

    var body: some View {
        if let expiry = session.speedReadingExpiry {
            let delay = max(0, expiry - ProcessInfo.processInfo.systemUptime)
            TimelineView(.explicit([Date(), Date().addingTimeInterval(delay + 0.01)])) { _ in
                reading
            }
            .id(expiry)
        } else {
            reading
        }
    }

    private var reading: some View {
        let unit = preferences.speedUnit
        let value = session.currentRouteSpeed.map { unit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
        return Text(showTitle ? "Recent speed · \(value ?? "Unavailable")" : value ?? "— \(unit.symbol)")
            .monospacedDigit()
            .accessibilityLabel("Recent speed, \(value ?? "unavailable")")
    }
}
