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
    var inMovementSheet = false

    private func adjust(_ delta: Double) {
        let unit = preferences.speedUnit
        mph = mode.clampedSpeedMPH(unit.mph(from: unit.value(fromMPH: mph) + delta))
    }

    var body: some View {
        // The inset sheet scales a 44 pt control to about 42 pt. Take the
        // extra width out of the gaps so the slider keeps its full travel.
        let side: CGFloat = inMovementSheet ? 48 : 44
        VStack(alignment: .leading, spacing: inMovementSheet ? 2 : 8) {
            HStack {
                Label(title, systemImage: "speedometer")
                Spacer()
                Text(preferences.speedUnit.formatted(mph: mph)).monospacedDigit().bold()
                    .accessibilityIdentifier("movement.targetSpeed")
            }
            .font(.subheadline)
            HStack(spacing: inMovementSheet ? 4 : 8) {
                Button { adjust(-1) } label: {
                    Image(systemName: "minus.circle").frame(width: side, height: side).contentShape(Rectangle())
                }
                .accessibilityLabel("Decrease speed")
                SpeedSlider(mph: $mph, mode: mode).frame(minHeight: side)
                Button { adjust(1) } label: {
                    Image(systemName: "plus.circle").frame(width: side, height: side).contentShape(Rectangle())
                }
                .accessibilityLabel("Increase speed")
            }
            .buttonStyle(.borderless)
        }
    }
}

struct DriveSpeedPicker: View {
    @Binding var followsLimits: Bool
    var detail: String
    var minimumRowHeight: CGFloat = 44
    var rowTitle: LocalizedStringKey = "Follow mapped limits"

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Route progress refreshes this form during a touch. Give the whole
            // row one action and render the thumb from the accepted route value.
            Button {
                followsLimits.toggle()
            } label: {
                HStack {
                    Text(rowTitle)
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Toggle("", isOn: .constant(followsLimits))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(ElsepinTheme.accent)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, minHeight: minimumRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(rowTitle, isOn: $followsLimits)
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("movement.driveSpeedMode")
                    .accessibilityHint("Turn off to use one driving speed. Turn on to restore saved limits and speeds.")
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

    private struct RestoreScope: Equatable {
        let route, profile: UUID?
        let sections: [RouteTravelSection]
        let fallback: Double
        let drive: Bool
    }
    @State private var streetChanges = false
    private var restoreTitle: LocalizedStringKey {
        streetChanges ? "Restore street speeds" : "Restore leg speeds"
    }

    // An explicit live edit sets one driving target. Leave all per-leg and
    // gap choices untouched so a single action can restore the whole plan.
    private func changeTarget(_ mph: Double) {
        if mode == .drive, !session.joystickActive, let route = session.activeRoute {
            session.setManualDriveMPH(mph, routeID: route.id)
            editedRoute = route.id
        } else {
            changeCurrentSpeed(mph)
        }
    }

    // Reset is separate from a slider edit. While following a plan it restores
    // only the current leg's usual target, preserving mapped caps and gaps.
    private func changeCurrentSpeed(_ mph: Double) {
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

    // A live edit applies to the whole drive, even when the plan currently
    // supplies a different target for each leg.
    private var speedTitle: String { mode == .drive ? "Driving speed" : "Speed" }

    private func driveSpeedDetail(at metres: Double, manual: Bool) -> String {
        let limit = session.activeRoute?.roadLimits?.limit(at: metres)
        let mapped = limit.map { preferences.speedUnit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
        if manual { return "One speed for all driving legs. Mapped limits are off." }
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
        // Compute scope when the original plan changes, never on each drag or
        // location update. Limit data can contain tens of thousands of zones.
        let plan = session.activeRoute
        let driveTarget = mode == .drive && !session.joystickActive && plan != nil
        let canEditSpeed = driveTarget ? session.canEditDriveSpeed : session.canEditRouteMovement
        let sections = session.routeSectionSettingsEnabled ? plan?.travelSections ?? [] : []
        let fallback = sections.isEmpty ? session.plannedSpeedMPH(for: .drive) : 0
        let scope = RestoreScope(route: plan?.id, profile: plan?.roadLimits?.id,
                                 sections: sections, fallback: fallback, drive: mode == .drive)
        TargetSpeedControl(mph: Binding(get: { session.speedMPH(for: mode) }, set: changeTarget), mode: mode,
                           title: speedTitle, inMovementSheet: true)
            .disabled(driveTarget && !canEditSpeed)
            .tint(ElsepinTheme.accent)
            .task(id: scope) {
                guard scope.drive, let plan, let profile = plan.roadLimits else {
                    streetChanges = false
                    return
                }
                let length = plan.track.length
                let stops = plan.stops.map(\.metres)
                let result = await Task.detached(priority: .userInitiated) {
                    profile.variesWithinDrivingLeg(sections: sections, stops: stops,
                                                  length: length, fallbackMPH: fallback)
                }.value
                if !Task.isCancelled { streetChanges = result }
            }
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
                }), detail: driveSpeedDetail(at: trip.travelledMetres, manual: manual), minimumRowHeight: 48,
                rowTitle: manual ? restoreTitle : "Follow mapped limits")
                .disabled(!canEditSpeed)
        }
        let canReset = preferences.speedUnit.formatted(mph: session.speedMPH(for: mode)) != usualSpeed
        if manual, let route = session.activeRoute, route.roadLimits?.zones.isEmpty != false {
            Button {
                session.setManualDriveMPH(nil, routeID: route.id)
            } label: {
                Label(restoreTitle, systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEditSpeed)
        }
        let needsStatus = !manual && mode == .drive && session.journey != nil && session.activeRoute?.roadLimits?.zones.isEmpty != false
        let showScope = session.routeSectionSettingsEnabled && session.journey != nil && !manual
        let hasTraffic = session.activeRoute?.traffic != nil && session.journey != nil
        if canReset || needsStatus || showScope || hasTraffic || session.joystickActive {
            VStack(alignment: .leading, spacing: 4) {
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
                    let thisLeg = showScope && mode == .drive && session.currentPlannedSection?.mode == .drive
                    let resetTitle = thisLeg ? "Use usual speed for this leg" : "Use usual speed"
                    Button {
                        changeCurrentSpeed(session.usualSpeedMPH(for: mode))
                    } label: {
                        Label("\(resetTitle) · \(usualSpeed)", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .background(ElsepinTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEditSpeed)
                    .accessibilityLabel(Text(resetTitle))
                    .accessibilityValue(usualSpeed)
                    .accessibilityIdentifier("movement.resetSpeed")
                }
                if showScope {
                    Text(mode == .drive ? "The slider and +/− set speed for all driving legs." : "Speed changes this section. Mode changes the rest of the route.")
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.interfaceScale) private var scale

    // Choose a size from the route context, never from the changing speed.
    // Appearing or hiding the reset action must not move a held slider.
    private var detents: Set<PresentationDetent> {
        guard !typeSize.isAccessibilitySize, !session.routeRerouting else { return [.large] }
        var height: CGFloat = session.journey == nil ? 248 : 296
        if session.journey != nil {
            if session.travelMode == .drive {
                height += session.activeRoute?.roadLimits?.zones.isEmpty == false ? 80 : 48
            }
            if session.routeSectionSettingsEnabled { height += 36 }
            if session.activeRoute?.traffic != nil { height += 48 }
        }
        height += scale.compactMetric(regular: 18, compact: 4, step: 2, textSize: typeSize)
        return [.height(height), .large]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                ElsepinSettingsCard {
                    VStack(alignment: .leading, spacing: 4 + scale.extraTextSpacing) {
                        MovementSpeedControl()
                        if session.journey != nil {
                            Divider()
                            if session.activeRoute?.traffic == nil {
                                Toggle("Smooth route movement", isOn: Binding(get: { session.currentSmoothMovement },
                                    set: { session.setCurrentRouteSmoothing($0) }))
                                    .frame(minHeight: 48)
                                    .disabled(!session.canEditRouteMovement)
                            } else {
                                Text("Simulated traffic varies speed and smooths braking.").font(.footnote)
                            }
                            RecentRouteSpeedLabel(showTitle: true).font(.footnote).foregroundStyle(.secondary)
                                .accessibilityIdentifier("movement.recentSpeed")
                        }
                        if session.routeRerouting {
                            Divider()
                            ProgressView("Finding your new route…")
                            Button("Cancel route change") { session.cancelReroute() }
                                .buttonStyle(ElsepinActionStyle(kind: .row))
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background { ElsepinSettingsCanvas() }
            .loggedNavigationTitle("Mode & speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { RouteModeMenu() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents(detents)
    }
}

/// One expiry update if replies stop. No polling when a trip is idle or paused.
struct RecentRouteSpeedLabel: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    var showTitle = false
    var distinguishFromTarget = false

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
        let reading = value ?? "— \(unit.symbol)"
        return Group {
            if showTitle {
                Text("Recent speed · \(value ?? "Unavailable")")
            } else if distinguishFromTarget {
                ViewThatFits(in: .horizontal) {
                    Text("Recent · \(reading)")
                    Text(reading)
                }
            } else {
                Text(reading)
            }
        }
        .monospacedDigit()
        .accessibilityLabel("Recent speed, \(value ?? "unavailable")")
    }
}
