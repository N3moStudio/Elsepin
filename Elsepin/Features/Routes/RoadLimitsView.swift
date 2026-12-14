import SwiftUI
import UniformTypeIdentifiers

struct RoadLimitsView: View {
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var showFiles = false
    @State private var cachedCount = 0
    @State private var notice: String?
    @State private var request: Request?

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
                            Text(missing > 0.001 ? "\(distance(missing)) without speed limit data" : "Mapped for the entire route")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Label("No speed limit data", systemImage: "speedometer").font(.headline)
                                .accessibilityIdentifier("roadLimits.noData")
                            Text("Set your target speed for this drive.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                }.elsepinSettingsRows()

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        if profile?.zones.isEmpty == false {
                            DriveSpeedPicker(manual: Binding(get: { route.manualDriveMPH != nil }, set: { enabled in
                                planner.setManualDriveMPH(enabled ? planner.draftSpeedMPH : nil, routeID: routeID)
                            }))
                            .padding(.bottom, 8)
                        }
                        TargetSpeedControl(mph: Binding(
                            get: { route.manualDriveMPH ?? planner.draftSpeedMPH },
                            set: { target in
                                if route.manualDriveMPH != nil {
                                    planner.setManualDriveMPH(target, routeID: routeID)
                                } else { planner.draftSpeedMPH = target }
                            }), mode: .drive)
                        Text(route.manualDriveMPH != nil
                             ? "This target replaces road limits on all driving sections until you switch back."
                             : !route.travelSections.isEmpty
                             ? "Custom sections keep their own speeds. Lower mapped limits still apply."
                             : profile == nil ? "You can also change this while driving."
                             : "Used where limits are missing. Lower mapped limits still apply.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical, 3)
                }.elsepinSettingsRows()

                if let profile {
                    RoadLimitDistances(profile: profile, length: length, target: route.manualDriveMPH ?? planner.draftSpeedMPH,
                                       unit: preferences.speedUnit, manual: route.manualDriveMPH != nil)
                }
                Section {
                    if let profile {
                        LabeledContent(cachedCount > 1 ? "Oldest map date" : "Map date", value: profile.mapDate)
                        Button("Turn off for this route") { set(nil) }
                            .disabled(request != nil)
                            .accessibilityIdentifier("roadLimits.turnOff")
                    }
                    if request != nil {
                        ProgressView("Matching roads…")
                    } else {
                        if cachedCount > 0, profile == nil {
                            Button(cachedCount == 1 ? "Use saved road map" : "Use \(cachedCount) saved road maps") {
                                request = Request(sources: nil)
                            }.accessibilityIdentifier("roadLimits.useSaved")
                        }
                        Button(cachedCount > 0 ? "Choose another map" : "Choose road map") { showFiles = true }
                            .accessibilityIdentifier("roadLimits.choose")
                        if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                    }
                } header: {
                    Text("Road maps")
                } footer: {
                    Text("Select .elspeeds files for the states you need. Matching stays on this iPhone. Reapply saved maps when you reopen or rebuild a route.")
                }.elsepinSettingsRows()

                Section {
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Link("MotoSema road data", destination: URL(string: "https://motosema.com/documents-and-data")!)
                    Link("Open Database License (ODbL)", destination: URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!)
                    if cachedCount > 0 {
                        Button(cachedCount == 1 ? "Remove saved road map" : "Remove saved road maps", role: .destructive) {
                            do {
                                try files.clear()
                                cachedCount = 0
                                set(nil)
                            } catch {
                                cachedCount = files.savedCount
                                notice = "Couldn’t remove the saved maps. Try again."
                            }
                        }
                        .disabled(request != nil)
                        .accessibilityIdentifier("roadLimits.remove")
                    }
                } footer: {
                    Text("Maps can miss directional or timed limits. Choose up to 128 files totaling 4 GB. A successful match replaces saved maps. Keep the originals in Files.")
                }.elsepinSettingsRows()
            } else {
                Text("The route changed. Return to the planner to match the new route.")
            }
        }
        .elsepinSettingsScreen().navigationTitle("Road limits").navigationBarTitleDisplayMode(.inline)
        .onAppear { cachedCount = files.savedCount }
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
                let metric = unit == .kilometersPerHour
                let scale = metric ? 1000.0 : 1609.344
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(format: metric ? "%.2f – %.2f km" : "%.2f – %.2f mi", span.start / scale, span.end / scale))
                        if manual {
                            let mapped = span.metresPerSecond.map { unit.formatted(mph: SpeedConversion.mph(metresPerSecond: $0)) }
                            Text(mapped.map { "Mapped limit · \($0)" } ?? "No limit data")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if span.metresPerSecond == nil {
                            Text("No limit data · Your target").font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("roadLimits.gap")
                        }
                    }
                    Spacer()
                    Text(unit.formatted(mph: manual ? target : span.metresPerSecond.map { $0 / 0.44704 } ?? target))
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
