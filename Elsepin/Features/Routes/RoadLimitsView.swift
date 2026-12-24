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
    @State private var request: Request? = Request(.scan)
    @State private var selection: RouteRoadMaps.Selection?
    @State private var hasDownloads = false
    @State private var progress = "Checking available maps…"
    @State private var stretches: [RoadSpeedProfile.Span] = []
    @State private var turns: [Double: String] = [:]
    @State private var detach = false

    let routeID: UUID
    private let workspace = AppDataWorkspace.shared.context
    private var files: RoadLimitFiles { RoadLimitFiles(workspace: workspace) }

    private struct Request: Identifiable {
        enum Action {
            case scan, download, installed, manual([URL]?), remove
        }
        let id = UUID()
        let action: Action
        init(_ action: Action) { self.action = action }
    }

    var body: some View {
        List {
            if let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace {
                let length = route.track.length
                let profile = route.roadLimits
                let speeds = route.travelSections.filter { $0.mode == .drive }.map(\.speedMPH)
                let driveTarget = speeds.first ?? planner.draftSpeedMPH
                let varies = Set(speeds).count > 1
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
                            Label(statusTitle(route), systemImage: "road.lanes").font(.headline)
                                .accessibilityIdentifier("roadLimits.noData")
                            Text("Use your driving speed or set a speed for each stretch below.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                    VStack(alignment: .leading, spacing: 4) {
                        if !varies || route.manualDriveMPH != nil {
                            TargetSpeedControl(mph: Binding(
                                get: { route.manualDriveMPH ?? driveTarget },
                                set: { planner.setDriveTarget($0, routeID: routeID) }), mode: .drive, title: "Driving speed")
                        }
                        if profile?.zones.isEmpty == false {
                            Divider()
                            DriveSpeedPicker(followsLimits: Binding(
                                get: { planner.selectedRoute?.manualDriveMPH == nil },
                                set: { follow in
                                    planner.setManualDriveMPH(follow ? nil : driveTarget, routeID: routeID)
                                }))
                        }
                        if route.manualDriveMPH != nil {
                            Text("One speed for all driving legs. Your map and custom speeds stay saved.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if varies {
                            Text("Each driving leg has its own speed. Change it between stops.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if profile?.zones.isEmpty == false {
                            Text("Lower road limits slow you down. Higher ones never speed you up.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 3)
                }.elsepinSettingsRows()

                if let profile, !profile.zones.isEmpty || profile.hasCustomSpeeds {
                    Section {
                        NavigationLink("Speeds along route") {
                            List {
                                RoadLimitDistances(profile: profile, length: length, sections: route.travelSections,
                                    fallbackMPH: driveTarget, unit: preferences.speedUnit,
                                    manualMPH: route.manualDriveMPH, turns: turns)
                            }.elsepinSettingsScreen().navigationTitle("Speeds along route")
                        }
                    }.elsepinSettingsRows()
                }
                if profile?.zones.isEmpty != false { mapControls(route) }
                if route.manualDriveMPH == nil, !stretches.isEmpty {
                    MissingStretches(route: route, profile: profile ?? .unmapped, stretches: stretches,
                                    turns: turns, target: driveTarget, unit: preferences.speedUnit)
                        .disabled(request != nil)
                }
                if profile?.zones.isEmpty == false { mapControls(route) }
                mapSettings(profile)
            } else {
                Text("The route changed. Return to the planner to match the new route.")
            }
        }
        .elsepinSettingsScreen().navigationTitle("Road limits").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            cachedCount = files.savedCount
            hasDownloads = RouteRoadMaps.hasDownloads(in: workspace)
        }
        .onChange(of: planner.selectedRoute?.roadLimits?.id, initial: true) { _, _ in
            guard let route = planner.selectedRoute, route.id == routeID else { stretches = []; return }
            let profile = route.roadLimits ?? .unmapped
            var labels: [Double: String] = [:]
            var previous = 0.0
            for step in route.instructions {
                if let anchor = step.jumpAnchor(on: route.track, source: route.source, previousEnd: previous) {
                    labels[anchor.metres] = step.text
                }
                previous = step.endDistance
            }
            for stop in route.stops { labels[stop.metres] = "After " + stop.name }
            labels[0] = "From " + route.origin.name
            turns = labels
            let ranges = profile.roadSections(length: route.track.length, sections: route.travelSections,
                                              fallbackMPH: planner.draftSpeedMPH, boundaries: Array(labels.keys))
            stretches = ranges.compactMap { $0.span.metresPerSecond == nil ? $0.span : nil }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.data], allowsMultipleSelection: true) { selection in
            do {
                let urls = try selection.get()
                if !urls.isEmpty { request = Request(.manual(urls)) }
            } catch { notice = "Couldn’t open that file. Choose a downloaded road map." }
        }
        .task(id: request?.id) {
            guard let request, let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace else { return }
            await perform(request, route: route)
        }
    }

    private func statusTitle(_ route: PlannedRoute) -> String {
        if route.mapCheck == .off { return "Road limits off" }
        if route.mapCheck == .noMatch { return "No matching limits" }
        if let selection, selection.installed.isEmpty && selection.missing.isEmpty {
            return "No nearby state maps"
        }
        return "No mapped limits"
    }

    @ViewBuilder private func mapControls(_ route: PlannedRoute) -> some View {
        Section {
            if let request {
                HStack {
                    ProgressView()
                    Text(progress).font(.subheadline)
                    Spacer()
                    if case .download = request.action {
                        Button("Cancel") {
                            self.request = Request(.scan)
                            notice = "Download stopped. Completed maps are saved."
                        }.buttonStyle(.borderless)
                    }
                }.accessibilityIdentifier("roadLimits.progress")
            } else {
                if let notice {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("roadLimits.notice")
                }
                if cachedCount > 0, route.roadLimits?.zones.isEmpty != false {
                    Button {
                        request = Request(.manual(nil))
                    } label: {
                        Label(cachedCount == 1 ? "Use saved road map" : "Use \(cachedCount) saved road maps", systemImage: "map")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .primary))
                    .accessibilityIdentifier("roadLimits.useSaved")
                }
                if let selection, !selection.missing.isEmpty {
                    let bytes = ByteCountFormatter.string(fromByteCount: Int64(selection.bytes), countStyle: .file)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(selection.missing.map(\.name).joined(separator: ", ")).font(.subheadline.weight(.semibold))
                        Button {
                            request = Request(.download)
                        } label: {
                            Label("Download speed maps · \(bytes)", systemImage: "arrow.down.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ElsepinActionStyle(kind: cachedCount == 0 || route.roadLimits != nil ? .primary : .secondary))
                        .accessibilityIdentifier("roadLimits.download")
                        Text("State maps from GitHub. Matching stays on your iPhone. Coverage varies by road.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                if let selection, !selection.installed.isEmpty {
                    LabeledContent("On this iPhone", value: selection.installed.map(\.name).joined(separator: ", "))
                        .accessibilityIdentifier("roadLimits.downloaded")
                    if route.roadLimits?.zones.isEmpty != false {
                        Button("Use downloaded maps") { request = Request(.installed) }
                            .accessibilityIdentifier("roadLimits.useDownloaded")
                    }
                }
            }
        } header: { Text("Maps for this route") }
            .elsepinSettingsRows()
    }

    @ViewBuilder private func mapSettings(_ profile: RoadSpeedProfile?) -> some View {
        Section {
            DisclosureGroup("Map settings & credits", isExpanded: $showMapSettings) {
                Button("Import from Files") { showFiles = true }
                    .disabled(request != nil).accessibilityIdentifier("roadLimits.choose")
                if let profile, !profile.zones.isEmpty {
                    LabeledContent("Map date", value: profile.mapDate)
                    Button("Remove limits from this plan") { detach = true }
                        .disabled(request != nil)
                        .accessibilityIdentifier("roadLimits.turnOff")
                        .loggedAlert("Remove limits from this plan?", isPresented: $detach) {
                            Button("Remove limits", role: .destructive) { set(nil, check: .off) }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This clears the plan’s mapped limits and custom speeds. Your downloaded maps stay on this iPhone.")
                        }
                }
                Text("Downloaded maps are reused on new driving previews. You can also import .elspeeds files. A matching import replaces your previous Files selection.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("MotoSema road data", destination: URL(string: "https://motosema.com/documents-and-data")!)
                Link("Open Database License (ODbL)", destination: URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!)
                if hasDownloads || cachedCount > 0 {
                    Button("Remove saved maps", role: .destructive) { confirmRemoval = true }
                        .disabled(request != nil)
                        .accessibilityIdentifier("roadLimits.remove")
                        .confirmationDialog("Remove all downloaded and imported maps from this iPhone?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("Remove saved maps", role: .destructive) {
                                request = Request(.remove)
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
        } footer: {
            Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
        }.elsepinSettingsRows()
    }

    @MainActor private func perform(_ work: Request, route: PlannedRoute) async {
        func current() -> Bool {
            !Task.isCancelled && request?.id == work.id && library.isCurrentWorkspace && planner.selectedID == routeID
        }
        let maps = RouteRoadMaps.shared
        defer {
            if request?.id == work.id {
                request = nil
                cachedCount = files.savedCount
                hasDownloads = RouteRoadMaps.hasDownloads(in: workspace)
            }
        }
        do {
            if case .scan = work.action {
                progress = "Checking available maps…"
                let options = try await maps.selection(for: route.track, in: workspace)
                if current() { selection = options }
                return
            }
            notice = nil
            progress = "Matching roads…"
            let result: RoadSpeedProfile?
            switch work.action {
            case .scan: return
            case .remove:
                progress = "Removing maps…"
                try await maps.clear(in: workspace)
                guard current() else { return }
                try files.clear()
                set(nil, check: .off)
                selection = try await maps.selection(for: route.track, in: workspace)
                return
            case .manual(let urls):
                result = try await files.match(route.track, importing: urls)
            case .download, .installed:
                if case .download = work.action, let missing = selection?.missing {
                    for (index, region) in missing.enumerated() {
                        guard current() else { return }
                        progress = missing.count == 1 ? "Downloading \(region.name)…" :
                            "\(region.name) · \(index + 1) of \(missing.count)"
                        try await maps.download(region, in: workspace)
                    }
                }
                progress = "Matching roads…"
                let options = try await maps.selection(for: route.track, in: workspace)
                guard current() else { return }
                selection = options
                guard !options.installed.isEmpty else { throw RoadMapCatalog.Problem.badDownload }
                result = try await maps.match(route.track, maps: options.installed, in: workspace)
            }
            guard current() else { return }
            if let result {
                set(result.preservingTargets(from: route.roadLimits, length: route.track.length))
            } else if route.roadLimits == nil {
                set(nil, check: .noMatch)
                notice = "No limit matched this route in the selected maps."
            } else {
                notice = "No new matches. Your current limits are unchanged."
            }
        } catch {
            guard current() else { return }
            if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
                notice = "Free up storage and try again."
            } else if error is URLError {
                notice = "Download interrupted. Check your connection and try again. Completed maps are saved."
            } else {
                notice = (error as? LocalizedError)?.errorDescription ?? "Couldn’t read the maps. Try again."
            }
            if let options = try? await maps.selection(for: route.track, in: workspace), current() { selection = options }
        }
    }

    private func distance(_ metres: Double) -> String {
        let metric = preferences.speedUnit == .kilometersPerHour
        let value = metres / (metric ? 1000 : 1609.344)
        if value < 0.01 { return metric ? "<0.01 km" : "<0.01 mi" }
        return String(format: metric ? "%.2f km" : "%.2f mi", value)
    }

    private func set(_ limits: RoadSpeedProfile?, check: PlannedRoute.MapCheck = .matched) {
        guard library.isCurrentWorkspace else { return }
        planner.setRoadLimits(limits, routeID: routeID, check: check)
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
    let turns: [Double: String]
    let target: Double
    let unit: SpeedUnit
    @State private var expanded = false

    var body: some View {
        Section {
            ForEach(stretches.indices.prefix(expanded ? stretches.count : 4), id: \.self) { index in
                let stretch = stretches[index]
                let mph = profile.stretchMPH(at: stretch.start)
                NavigationLink {
                    StretchEditor(routeID: route.id, stretches: stretches, turns: turns, index: index, mph: mph)
                } label: {
                    let speeds = stretch.drivingSections(in: route).map(\.speedMPH)
                    let fallback = speeds.first ?? target
                    let varies = mph == nil && speeds.contains { $0 != fallback }
                    LabeledContent {
                        Text(varies ? "Section speeds" : unit.formatted(mph: mph ?? fallback))
                            .fontWeight(mph == nil ? .regular : .semibold)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            if let label = turns[stretch.start] { Text(label).lineLimit(2) }
                            Text(stretch.distanceRange(unit) + (mph == nil ? "" : " · Custom"))
                                .font(turns[stretch.start] == nil ? .subheadline : .caption)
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
            Text("Distances start at the beginning of your route. Tap a stretch to change only that part.")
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
    let turns: [Double: String]
    @State var index: Int
    @State var mph: Double?

    var body: some View {
        ScrollView {
            if let route = planner.selectedRoute, route.id == routeID, library.isCurrentWorkspace,
               route.manualDriveMPH == nil, stretches.indices.contains(index) {
                let profile = route.roadLimits ?? .unmapped
                let stretch = stretches[index]
                let unit = preferences.speedUnit
                let speeds = stretch.drivingSections(in: route).map(\.speedMPH)
                let fallback = speeds.first ?? planner.draftSpeedMPH
                let varies = speeds.contains { $0 != fallback }
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stretch \(index + 1) of \(stretches.count)").elsepinSupportingText(.subheadline)
                            .accessibilityIdentifier("roadLimits.stretchNumber")
                        if let label = turns[stretch.start] { Text(label).lineLimit(2) }
                        Text("\(stretch.distanceRange(unit)) from start")
                            .elsepinTitle(.headline).monospacedDigit()
                    }
                    StretchMap(route: route, stretch: stretch)
                        .id(stretch.start)
                        .frame(height: 276)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("Selected stretch, \(stretch.distanceRange(unit)) from start")
                    if let adjacent = profile.borderingLimits(for: stretch, length: route.track.length) {
                        let before = unit.formatted(mph: SpeedConversion.mph(metresPerSecond: adjacent.before))
                        let after = unit.formatted(mph: SpeedConversion.mph(metresPerSecond: adjacent.after))
                        Text("Mapped before · \(before)   After · \(after)")
                            .elsepinSupportingText(.footnote)
                            .accessibilityIdentifier("roadLimits.borders")
                    }
                    ElsepinSettingsCard {
                        VStack(alignment: .leading, spacing: 6) {
                            TargetSpeedControl(mph: Binding(get: { mph ?? fallback }, set: { mph = $0 }), mode: .drive, title: "Speed here")
                            Divider()
                            Button { mph = nil } label: {
                                Label(varies ? "Use section speeds" : "Use leg speed · \(unit.formatted(mph: fallback))",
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
                            planner.setStretchMPH(mph, for: stretch, routeID: routeID, profileID: route.roadLimits?.id)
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
                            planner.setStretchMPH(mph, for: stretch, routeID: routeID, profileID: route.roadLimits?.id)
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
    let sections: [RouteTravelSection]
    let fallbackMPH: Double
    let unit: SpeedUnit
    let manualMPH: Double?
    let turns: [Double: String]
    @State private var spans: [RoadSpeedProfile.DrivingRange] = []
    @State private var expanded = false

    var body: some View {
        Section {
            ForEach(spans.prefix(expanded ? spans.count : 5), id: \.span.start) { range in
                let span = range.span
                let stretch = profile.stretchMPH(at: span.start)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        if let label = turns[span.start] { Text(label).lineLimit(2) }
                        Text(span.distanceRange(unit))
                        if let limit = span.metresPerSecond {
                            let posted = unit.formatted(mph: SpeedConversion.mph(metresPerSecond: limit))
                            Text("Road limit · \(posted)").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(manualMPH == nil && stretch != nil ? "Custom speed" : "No mapped limit")
                                .font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("roadLimits.gap")
                        }
                    }
                    Spacer()
                    Text(unit.formatted(mph: range.plannedMPH(in: profile, manual: manualMPH)))
                        .fontWeight(span.metresPerSecond == nil ? .semibold : .regular)
                }.font(.subheadline).monospacedDigit()
            }
            if spans.count > 5 {
                Button(expanded ? "Show fewer sections" : "Show all \(spans.count) sections") { expanded.toggle() }
            }
        } header: {
            Text("From start")
        } footer: {
            Text("The speed on the right is planned. Traffic and turns can slow you down.")
        }.elsepinSettingsRows()
        .onChange(of: profile.id, initial: true) { _, _ in
            spans = profile.roadSections(length: length, sections: sections, fallbackMPH: fallbackMPH, boundaries: Array(turns.keys))
            expanded = false
        }
    }
}
