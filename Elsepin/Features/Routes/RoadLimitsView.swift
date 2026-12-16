import MapKit
import SwiftUI
import UniformTypeIdentifiers

struct RoadLimitsView: View {
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var showFiles = false
    @State private var cachedCount = 0
    @State private var showMapSettings = false
    @State private var confirmRemoval = false
    @State private var notice: String?
    @State private var request: Request?
    @State private var stretches: [RoadSpeedProfile.Span] = []

    let routeID: UUID
    private let files = RoadLimitFiles(workspace: AppDataWorkspace.shared.context)

    private struct Request: Identifiable {
        let id = UUID()
        let sources: [URL]?
    }

    var body: some View {
        List {
            if let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace {
                let length = route.track.length
                let profile = route.roadLimits
                Section {
                    VStack(alignment: .leading, spacing: 9) {
                        if let profile, !profile.zones.isEmpty {
                            HStack {
                                Text(profile.summary(length: length)).font(.headline)
                                    .accessibilityIdentifier("roadLimits.coverage")
                                Spacer()
                                Text(distance(length)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            CoverageBar(profile: profile, length: length)
                                .equatable().frame(height: 7).clipShape(Capsule())
                            let missing = max(0, length - profile.coveredMetres)
                            if missing > 0.001 {
                                Text("\(distance(missing)) without mapped limits")
                                    .font(.footnote).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("roadLimits.gap")
                            } else {
                                Text("Mapped for the entire route").font(.footnote).foregroundStyle(.secondary)
                            }
                        } else {
                            Label("No speed limit data", systemImage: "road.lanes").font(.headline)
                            Text("Set a speed below or check a road map.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityIdentifier("roadLimits.noData")
                        }
                    }.padding(.vertical, 5)
                    VStack(alignment: .leading, spacing: 4) {
                        TargetSpeedControl(mph: Binding(
                            get: { route.manualDriveMPH ?? planner.draftSpeedMPH },
                            set: { target in
                                if route.manualDriveMPH != nil {
                                    planner.setManualDriveMPH(target, routeID: routeID)
                                } else { planner.draftSpeedMPH = target }
                            }), mode: .drive)
                        if profile?.zones.isEmpty == false {
                            Divider()
                            DriveSpeedPicker(manual: Binding(get: { route.manualDriveMPH != nil }, set: { enabled in
                                planner.setManualDriveMPH(enabled ? planner.draftSpeedMPH : nil, routeID: routeID)
                            }))
                        }
                        if route.manualDriveMPH != nil {
                            Text("Your target replaces mapped limits and stretch speeds on all driving sections.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if !route.travelSections.isEmpty {
                            Text(stretches.isEmpty ? "Sections with custom speeds keep them." :
                                "Section speeds apply unless you set a stretch speed. Lower mapped limits still apply.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if profile != nil {
                            Text("Lower mapped limits apply.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 3)
                }.elsepinSettingsRows()

                if let profile = route.appliedRoadLimits, !stretches.isEmpty {
                    MissingStretches(route: route, profile: profile, stretches: stretches,
                                    target: planner.draftSpeedMPH, unit: preferences.speedUnit)
                        .disabled(request != nil)
                }

                Section {
                    if let profile {
                        NavigationLink("Limits by distance") {
                            List {
                                RoadLimitDistances(profile: profile, length: length,
                                    target: route.manualDriveMPH ?? planner.draftSpeedMPH,
                                    unit: preferences.speedUnit, manual: route.manualDriveMPH != nil)
                            }.elsepinSettingsScreen().navigationTitle("Limits by distance")
                        }
                        Button("Turn off for this route") { set(nil) }
                            .disabled(request != nil)
                            .accessibilityIdentifier("roadLimits.turnOff")
                    }
                    if request != nil {
                        ProgressView("Matching roads…")
                    } else {
                        if cachedCount > 0, profile == nil {
                            Button {
                                request = Request(sources: nil)
                            } label: {
                                Label(cachedCount == 1 ? "Use saved road map" : "Use \(cachedCount) saved road maps", systemImage: "map")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(ElsepinActionStyle(kind: .primary))
                            .accessibilityIdentifier("roadLimits.useSaved")
                        } else if cachedCount == 0 {
                            Button("Choose road map") { showFiles = true }
                                .accessibilityIdentifier("roadLimits.choose")
                        }
                        if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                    }
                    DisclosureGroup("Map settings & credits", isExpanded: $showMapSettings) {
                        if cachedCount > 0 {
                            Button("Choose another map") { showFiles = true }
                                .disabled(request != nil).accessibilityIdentifier("roadLimits.choose")
                        }
                        if let profile {
                            LabeledContent(cachedCount > 1 ? "Oldest map date" : "Map date", value: profile.mapDate)
                        }
                        Text("Choose up to 128 .elspeeds files totaling 4 GB. Matching stays on this iPhone. Reapply maps after reopening or rebuilding a route. A successful match replaces saved maps. Keep the originals in Files.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Link("MotoSema road data", destination: URL(string: "https://motosema.com/documents-and-data")!)
                        Link("Open Database License (ODbL)", destination: URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!)
                        if cachedCount > 0 {
                            Button("Remove saved maps", role: .destructive) { confirmRemoval = true }
                                .disabled(request != nil)
                                .accessibilityIdentifier("roadLimits.remove")
                                .confirmationDialog("Remove saved maps from this iPhone?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                                    Button("Remove saved maps", role: .destructive) {
                                        guard library.isCurrentWorkspace, request == nil else { return }
                                        do {
                                            try files.clear()
                                            cachedCount = 0
                                            set(nil)
                                        } catch {
                                            cachedCount = files.savedCount
                                            notice = "Couldn’t remove the saved maps. Try again."
                                        }
                                    }
                                    Button("Cancel", role: .cancel) {}
                                }
                        }
                    }
                } header: {
                    Text("Map coverage")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if cachedCount == 0 { Text("Choose an .elspeeds file from Files.") }
                        Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    }
                }.elsepinSettingsRows()
            } else {
                Text("The route changed. Return to the planner to match the new route.")
            }
        }
        .elsepinSettingsScreen().navigationTitle("Road limits").navigationBarTitleDisplayMode(.inline)
        .onAppear { cachedCount = files.savedCount }
        .onChange(of: planner.selectedRoute?.roadLimits?.id, initial: true) { _, _ in
            guard let route = planner.selectedRoute, route.id == routeID, let profile = route.roadLimits,
                  route.track.length - profile.coveredMetres > 0.001 else { stretches = []; return }
            let gaps = profile.missingStretches(length: route.track.length)
            stretches = route.travelSections.isEmpty ? gaps : gaps.filter { !$0.drivingSections(in: route).isEmpty }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.data], allowsMultipleSelection: true) { selection in
            do {
                let urls = try selection.get()
                if !urls.isEmpty { request = Request(sources: urls) }
            } catch { notice = "Couldn’t open that file. Choose a downloaded road map." }
        }
        .task(id: request?.id) {
            guard let request, let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace else { return }
            notice = nil
            defer {
                if self.request?.id == request.id {
                    self.request = nil
                    cachedCount = files.savedCount
                }
            }
            do {
                let result = try await files.match(route.track, importing: request.sources)
                try Task.checkCancellation()
                guard self.request?.id == request.id, library.isCurrentWorkspace, planner.selectedID == routeID else { return }
                if let result {
                    set(result)
                } else {
                    set(nil)
                    notice = "No speed limit data for this route in the selected maps. Your target speed applies."
                }
            } catch {
                guard !Task.isCancelled, self.request?.id == request.id else { return }
                if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
                    notice = "Free up storage or choose fewer maps."
                } else {
                    notice = (error as? LocalizedError)?.errorDescription ?? "Couldn’t read the maps. Try another selection."
                }
            }
        }
    }

    private func distance(_ metres: Double) -> String {
        let metric = preferences.speedUnit == .kilometersPerHour
        let value = metres / (metric ? 1000 : 1609.344)
        if value < 0.01 { return metric ? "<0.01 km" : "<0.01 mi" }
        return String(format: metric ? "%.2f km" : "%.2f mi", value)
    }

    private func set(_ limits: RoadSpeedProfile?) {
        guard library.isCurrentWorkspace else { return }
        planner.setRoadLimits(limits, routeID: routeID)
        notice = nil
    }
}

/// Repaint only when the matched map changes, independent of slider updates.
struct CoverageBar: View, Equatable {
    let profile: RoadSpeedProfile
    let length: Double
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.profile.id == rhs.profile.id && lhs.length == rhs.length
    }

    var body: some View {
        Canvas { context, size in
            guard length > 0 else { return }
            let scale = size.width / length
            var path = Path()
            for zone in profile.zones {
                path.addRect(CGRect(x: zone.start * scale, y: 0, width: (zone.end - zone.start) * scale, height: size.height))
            }
            context.fill(path, with: .foreground)
        }
        .foregroundStyle(ElsepinTheme.accent).background(.secondary.opacity(0.18))
        .accessibilityHidden(true)
    }
}

private extension RoadSpeedProfile.Span {
    func distanceRange(_ unit: SpeedUnit) -> String {
        let metric = unit == .kilometersPerHour
        let scale = metric ? 1000.0 : 1609.344
        let format = end - start < scale / 100 ? "%.3f – %.3f" : "%.2f – %.2f"
        return String(format: format, start / scale, end / scale) + (metric ? " km" : " mi")
    }

    func drivingSections(in route: PlannedRoute) -> [RouteTravelSection] {
        route.travelSections.filter { $0.mode == .drive && $0.startMetres < end && $0.endMetres > start }
    }
}

private struct MissingStretches: View {
    let route: PlannedRoute
    let profile: RoadSpeedProfile
    let stretches: [RoadSpeedProfile.Span]
    let target: Double
    let unit: SpeedUnit
    @State private var expanded = false

    var body: some View {
        Section {
            ForEach(stretches.indices.prefix(expanded ? stretches.count : 4), id: \.self) { index in
                let stretch = stretches[index]
                let mph = profile.stretchMPH(at: stretch.start)
                NavigationLink {
                    StretchEditor(routeID: route.id, stretches: stretches, index: index, mph: mph)
                } label: {
                    let speeds = stretch.drivingSections(in: route).map(\.speedMPH)
                    let fallback = speeds.first ?? target
                    let varies = mph == nil && speeds.contains { $0 != fallback }
                    LabeledContent {
                        Text(varies ? "Section speeds" : unit.formatted(mph: mph ?? fallback))
                            .fontWeight(mph == nil ? .regular : .semibold)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(stretch.distanceRange(unit))
                            Text(mph == nil ? "Default" : "Custom")
                                .elsepinSupportingText(.caption)
                        }
                    }
                    .font(.subheadline).monospacedDigit()
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("roadLimits.stretch.\(index)")
            }
            if stretches.count > 4 {
                Button(expanded ? "Show fewer stretches" : "Show all \(stretches.count) stretches") { expanded.toggle() }
            }
        } header: {
            Text("Stretches without limits")
        } footer: {
            Text("Distances are from the start. Tap a stretch to set its driving speed for this plan only.")
        }
        .elsepinSettingsRows()
    }
}

private struct StretchEditor: View {
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dismiss) private var dismiss
    let routeID: UUID
    let stretches: [RoadSpeedProfile.Span]
    @State var index: Int
    @State var mph: Double?

    var body: some View {
        ScrollView {
            if let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace,
               let profile = route.appliedRoadLimits, stretches.indices.contains(index) {
                let stretch = stretches[index]
                let unit = preferences.speedUnit
                let speeds = stretch.drivingSections(in: route).map(\.speedMPH)
                let fallback = speeds.first ?? planner.draftSpeedMPH
                let varies = speeds.contains { $0 != fallback }
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stretch \(index + 1) of \(stretches.count)").elsepinSupportingText(.subheadline)
                            .accessibilityIdentifier("roadLimits.stretchNumber")
                        Text("\(stretch.distanceRange(unit)) from start")
                            .elsepinTitle(.headline).monospacedDigit()
                    }
                    StretchMap(route: route, stretch: stretch)
                        .id(stretch.start)
                        .frame(height: 276)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("Selected stretch, \(stretch.distanceRange(unit)) from start")
                    ElsepinSettingsCard {
                        VStack(alignment: .leading, spacing: 6) {
                            TargetSpeedControl(mph: Binding(get: { mph ?? fallback }, set: { mph = $0 }), mode: .drive)
                            Divider()
                            Button { mph = nil } label: {
                                Label(varies ? "Use section speeds" : "Use default · \(unit.formatted(mph: fallback))",
                                      systemImage: "arrow.counterclockwise")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(ElsepinActionStyle(kind: .row))
                            .disabled(mph == nil)
                            .accessibilityIdentifier("roadLimits.stretchReset")
                        }.padding(.horizontal).padding(.vertical, 10)
                    }
                    Text(varies && mph == nil ? "The slider starts at the first section’s speed. Adjust it to set one driving speed for this stretch." :
                        "This speed applies only while driving on the highlighted stretch.")
                        .elsepinSupportingText(.footnote)
                    if index + 1 < stretches.count {
                        Button {
                            planner.setStretchMPH(mph, for: stretch, routeID: routeID, profileID: profile.id)
                            index += 1
                            mph = profile.stretchMPH(at: stretches[index].start)
                        } label: {
                            Text("Next").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ElsepinActionStyle())
                        .accessibilityIdentifier("roadLimits.stretchNext")
                    }
                }
                .padding()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            planner.setStretchMPH(mph, for: stretch, routeID: routeID, profileID: profile.id)
                            dismiss()
                        }
                    }
                }
            } else {
                Text("The plan changed. Return to Road limits to review it.").padding()
            }
        }
        .elsepinScreen().tint(ElsepinTheme.accent)
        .navigationTitle("Stretch speed").navigationBarTitleDisplayMode(.inline)
    }
}

private struct StretchMap: View {
    let route: PlannedRoute
    let stretch: RoadSpeedProfile.Span
    @State private var highlight: MKPolyline?

    var body: some View {
        Group {
            if let highlight {
                let bounds = highlight.boundingMapRect
                let padding = max(50 / MKMetersPerMapPointAtLatitude(highlight.coordinate.latitude),
                                  max(bounds.width, bounds.height) * 0.22)
                PreparedRouteMap(route: route) { line in
                    Map(initialPosition: .rect(bounds.insetBy(dx: -padding, dy: -padding)), interactionModes: [.pan, .zoom]) {
                        if let line { MapPolyline(line).stroke(Color.secondary, lineWidth: 4) }
                        MapPolyline(highlight).stroke(ElsepinTheme.onAccent, lineWidth: 10)
                        MapPolyline(highlight).stroke(ElsepinTheme.accent, lineWidth: 6)
                    }
                }
                .mapStyle(.standard(elevation: .flat)).mapControlVisibility(.hidden)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task {
            guard highlight == nil else { return }
            let track = route.track
            let points = await Task.detached(priority: .userInitiated) { [stretch] in
                let first = track.firstVertex(after: stretch.start)
                let last = track.firstVertex(after: stretch.end)
                var points = [track.point(at: stretch.start)]
                for i in first..<last where track.cumulative[i] < stretch.end { points.append(track.points[i]) }
                points.append(track.point(at: stretch.end))
                return points.map(\.coordinate)
            }.value
            guard !Task.isCancelled else { return }
            highlight = MKPolyline(coordinates: points, count: points.count)
        }
    }
}

private struct RoadLimitDistances: View {
    let profile: RoadSpeedProfile
    let length: Double
    let target: Double
    let unit: SpeedUnit
    let manual: Bool
    @State private var spans: [RoadSpeedProfile.Span] = []
    @State private var expanded = false

    var body: some View {
        Section {
            ForEach(spans.prefix(expanded ? spans.count : 5), id: \.start) { span in
                let stretch = profile.stretchMPH(at: span.start)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(span.distanceRange(unit))
                        if manual {
                            let mapped = span.metresPerSecond.map { unit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
                            Text(mapped.map { "Mapped limit · \($0)" } ?? "No limit data")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if span.metresPerSecond == nil {
                            Text(stretch == nil ? "No limit data · Your target" : "No limit data · Stretch speed")
                                .font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("roadLimits.gap")
                        }
                    }
                    Spacer()
                    Text(unit.formatted(mph: manual ? target : span.metresPerSecond.map { $0 / 0.44704 } ?? stretch ?? target))
                        .fontWeight(span.metresPerSecond == nil ? .semibold : .regular)
                }.font(.subheadline).monospacedDigit()
            }
            if spans.count > 5 {
                Button(expanded ? "Show fewer sections" : "Show all \(spans.count) sections") { expanded.toggle() }
            }
        } header: {
            Text(manual ? "Distance from start · Manual target" : "Distance from start")
        }.elsepinSettingsRows()
        .onChange(of: profile.id, initial: true) { _, _ in
            spans = profile.spans(length: length)
            expanded = false
        }
    }
}
