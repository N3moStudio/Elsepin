import SwiftUI
import UIKit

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
            if session.routeSectionSettingsEnabled, let trip = session.journey,
               session.activeRoute?.travelSections.contains(where: {
                   $0.startMetres > trip.travelledMetres &&
                   ($0.mode != session.travelMode || $0.speedMPH != session.speedMPH(for: session.travelMode))
               }) == true {
                Divider()
                Button("Apply this mode and speed to remaining legs") {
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
    var title = "Speed"

    private func adjust(_ delta: Double) {
        let unit = preferences.speedUnit
        mph = mode.clampedSpeedMPH(unit.mph(from: unit.value(fromMPH: mph) + delta))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: "speedometer")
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

/// A moving trip publishes location updates while the user is touching the
/// switch. Leave the gesture with UIKit and only sync actual model changes.
private struct MappedLimitSwitch: UIViewRepresentable {
    @Binding var followsLimits: Bool
    @Environment(\.isEnabled) private var enabled

    init(followsLimits: Binding<Bool>) { _followsLimits = followsLimits }
    func makeCoordinator() -> Coordinator { Coordinator($followsLimits) }

    func makeUIView(context: Context) -> UISwitch {
        let control = UISwitch()
        control.onTintColor = UIColor(ElsepinTheme.accent)
        control.accessibilityIdentifier = "movement.driveSpeedMode"
        control.accessibilityLabel = "Follow mapped limits"
        control.accessibilityHint = "Turn off to use one driving speed. Turn on to restore saved limits and speeds."
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISwitch, context: Context) {
        context.coordinator.selection = $followsLimits
        if control.isEnabled != enabled { control.isEnabled = enabled }
        // UISwitch can move its thumb before sending valueChanged. A map
        // refresh with the same model value must not undo that animation.
        let follow = followsLimits
        guard !control.isTracking, context.coordinator.lastModelValue != follow else { return }
        context.coordinator.lastModelValue = follow
        if control.isOn != follow { control.setOn(follow, animated: false) }
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<Bool>
        var lastModelValue: Bool?
        init(_ selection: Binding<Bool>) { self.selection = selection }

        @objc func changed(_ control: UISwitch) {
            selection.wrappedValue = control.isOn
            // A trip may have ended between touch-down and valueChanged.
            let accepted = selection.wrappedValue
            lastModelValue = accepted
            if accepted != control.isOn { control.setOn(accepted, animated: false) }
        }
    }
}

struct DriveSpeedPicker: View {
    @Binding var followsLimits: Bool
    var detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Button { followsLimits.toggle() } label: {
                    Text("Follow mapped limits")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true) // The switch speaks both the label and state.
                MappedLimitSwitch(followsLimits: $followsLimits).fixedSize()
            }
            Text(detail)
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 16).padding(.bottom, 6)
                .accessibilityIdentifier("movement.driveSpeedStatus")
        }
    }
}

struct MovementSpeedControl: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var editedRoute: UUID?
    private var mode: TravelMode { session.travelMode }

    private func changeTarget(_ mph: Double) {
        if mode == .drive, let route = session.activeRoute, route.manualDriveMPH != nil {
            session.setManualDriveMPH(mph, routeID: route.id)
            editedRoute = route.id
        } else {
            let sectionRoute = session.currentPlannedSection?.mode == mode ? session.activeRoute?.id : nil
            session.setSpeedMPH(mph, for: mode, coalesceSectionEdits: sectionRoute != nil)
            if let sectionRoute { editedRoute = sectionRoute }
        }
    }

    private func trafficLevel(_ name: String) -> some View {
        Text("\(name) traffic").font(.subheadline).fixedSize(horizontal: true, vertical: false)
    }

    private var turnOffTraffic: some View {
        Button("Turn off traffic") { session.disableTraffic() }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .font(.subheadline.weight(.semibold))
            .disabled(!session.canEditRouteMovement)
            .accessibilityLabel("Turn off simulated traffic")
    }

    private var speedTitle: String {
        guard mode == .drive else { return "Speed" }
        guard let route = session.activeRoute else { return "Driving speed" }
        if route.manualDriveMPH == nil, session.currentPlannedSection?.mode == .drive {
            return "Speed for this leg"
        }
        return route.stops.isEmpty ? "Speed for this leg" : "Speed for all driving legs"
    }

    private func driveSpeedDetail(at metres: Double, manual: Bool) -> String {
        let limit = session.activeRoute?.roadLimits?.limit(at: metres)
        let mapped = limit.map { preferences.speedUnit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
        if manual { return "Using one speed on all driving legs." }
        if let mph = session.activeRoute?.appliedRoadLimits?.stretchMPH(at: metres) {
            return "Custom speed here · \(preferences.speedUnit.formatted(mph: mph)). Only for this stretch."
        }
        guard let mapped, let limit else {
            return "No mapped limit here. Using your driving speed."
        }
        return DriveSpeedSummary.capsTarget(session.speedMPH(for: .drive), limit: limit)
            ? "Limited to \(mapped) here." : "Road limit here · \(mapped)"

    }

    var body: some View {
        let usualSpeed = preferences.speedUnit.formatted(mph: session.usualSpeedMPH(for: mode))
        let manual = mode == .drive && session.activeRoute?.manualDriveMPH != nil
        // Keep the switch in a dedicated native row. In a shared form cell the
        // expanded settings and speed controls can intercept its tap.
        TargetSpeedControl(mph: Binding(get: { session.speedMPH(for: mode) }, set: changeTarget), mode: mode,
                           title: speedTitle)
            .tint(ElsepinTheme.accent)
            .onDisappear {
                if let editedRoute { session.finishRouteSpeedEdit(routeID: editedRoute) }
                editedRoute = nil
            }
        if mode == .drive, let route = session.activeRoute, let trip = session.journey,
           route.roadLimits?.zones.isEmpty == false {
            let routeID = route.id
            DriveSpeedPicker(followsLimits: Binding(
                get: { session.activeRoute?.manualDriveMPH == nil },
                set: { follow in
                    session.setManualDriveMPH(follow ? nil : session.speedMPH(for: .drive), routeID: routeID)
                }), detail: driveSpeedDetail(at: trip.travelledMetres, manual: manual))
                .disabled(!session.canEditRouteMovement || !session.routeActive)
        }
        // An empty VStack still occupies a white Form row at the usual speed.
        let canReset = preferences.speedUnit.formatted(mph: session.speedMPH(for: mode)) != usualSpeed
        let needsStatus = mode == .drive && session.journey != nil && session.activeRoute?.roadLimits?.zones.isEmpty != false
        let showScope = session.routeSectionSettingsEnabled && session.journey != nil && !manual
        let hasTraffic = session.activeRoute?.traffic != nil && session.journey != nil
        if canReset || needsStatus || showScope || hasTraffic || session.joystickActive {
            VStack(alignment: .leading, spacing: 8) {
                if needsStatus, let trip = session.journey {
                    Text(driveSpeedDetail(at: trip.travelledMetres, manual: manual))
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("movement.driveSpeedStatus")
                }
                if let traffic = session.activeRoute?.traffic, session.journey != nil {
                    Divider()
                    ViewThatFits(in: .horizontal) {
                        HStack { trafficLevel(traffic.pace.level.title); Spacer(); turnOffTraffic }
                        VStack(alignment: .leading) { trafficLevel(traffic.pace.level.title); turnOffTraffic }
                    }
                }
                if canReset {
                    Button {
                        changeTarget(session.usualSpeedMPH(for: mode))
                    } label: {
                        Label("Use usual speed · \(usualSpeed)", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .background(ElsepinTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!session.canEditRouteMovement)
                    .accessibilityLabel("Use usual speed")
                    .accessibilityValue(usualSpeed)
                    .accessibilityIdentifier("movement.resetSpeed")
                }
                if showScope {
                    Text("Speed changes this section. Mode changes the rest of the route.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if session.joystickActive {
                    Text("Push farther to reach your chosen speed. Release to stop moving.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .tint(ElsepinTheme.accent)
        }
    }
}

struct MovementControlsSheet: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section { MovementSpeedControl() }.elsepinSettingsRows()
                if session.journey != nil {
                    Section {
                        if session.activeRoute?.traffic == nil {
                            Toggle("Smooth route movement", isOn: Binding(get: { session.currentSmoothMovement },
                                set: { session.setCurrentRouteSmoothing($0) }))
                                .disabled(!session.canEditRouteMovement)
                        } else {
                            Text("Simulated traffic varies speed and smooths braking.").font(.footnote)
                        }
                        RecentRouteSpeedLabel(showTitle: true).font(.footnote).foregroundStyle(.secondary)
                    }.elsepinSettingsRows()
                }
                if session.routeRerouting {
                    Section {
                        ProgressView("Finding your new route…")
                        Button("Cancel route change") { session.cancelReroute() }
                    }.elsepinSettingsRows()
                }
            }
            .elsepinScreen().loggedNavigationTitle("Mode & speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { RouteModeMenu() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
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
