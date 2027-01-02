import CoreLocation
import MapKit
import SwiftUI
import UniformTypeIdentifiers

private extension View {
    /// Two adjacent rows contribute four points each. Leave the outside of
    /// the group, the 56 pt row minimum and all button bounds alone.
    @ViewBuilder func draftStopInsets(_ edges: Edge.Set, compact: Bool) -> some View {
        if #available(iOS 26, *) {
            listRowInsets(edges, compact ? 4 : nil)
        } else {
            listRowInsets(compact ? EdgeInsets(top: edges.contains(.top) ? 4 : 15, leading: 20,
                                               bottom: edges.contains(.bottom) ? 4 : 15, trailing: 20) : nil)
        }
    }
}

struct RoutePlannerSheet: View {
    var nextRouteMode = false
    var inspecting = false
    @State private var inspectionStop: StopRequest?
    private var independentDraft: Bool { nextRouteMode || inspecting }
    var onPrepared: ((PreparedRoute) -> Void)? = nil
    @State private var checkingMapID: UUID?
    @State private var showNextRoute = false
    @State private var showRecalculateRoute = false
    @State private var pendingRecalculation: RouteLegChoice?
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var searchEndpoint: Endpoint?
    @State private var stopSearchRoute: PlannedRoute?
    @State private var replacingStopID: UUID?
    @State private var pendingSearchChoice: (endpoint: Endpoint, place: RoutePlace, matchedMetres: Double?, routeID: UUID?)?
    @State private var pendingPathChange: PlaceChange?
    @State private var confirmPathChange = false
    @State private var pendingLiveAddStop = false
    @State private var showImporter = false
    @State private var reopenGPXImporter = false
    @StateObject private var gpxImport = GPXImportReviewModel()
    @State private var pendingGPX: GPXSelection?
    @State private var showExporter = false
    @State private var exportDocument: GPXRouteDocument?
    private struct PathStopTarget: Hashable {
        let id: UUID
        let live: Bool
    }
    @State private var pathStop: PathStopTarget?
    @State private var showSaveTrip = false
    @State private var tripName = RouteNameDraft(origin: "", destination: "")
    @State private var naming: NameTarget?
    @State private var showAfterSave = false
    private struct NameTarget: Equatable {
        let routeID: UUID
        let savedID: UUID?
        let live: Bool
    }
    @State private var savedNoticeID: UUID?
    @State private var showPractice = false
    @State private var showStopOrder = false
    @State private var pendingOrder: (ids: [UUID], routeID: UUID, generation: UUID)?
    @State private var showMapEditor = false
    @State private var renamePlaceID: UUID?
    @State private var placeName = ""
    @State private var renamePlaceOriginalName = ""
    @State private var showRenamePlace = false
    @State private var confirmLiveEdit = false
    @State private var showSmoothInfo = false
    @State private var pendingEdit: PreparedRoute?
    @State private var editingSection: SectionEdit?
    @State private var pendingSectionChoice: (leg: SectionEdit, choice: RouteLegChoice, path: RouteLegPathChoice)?
    @State private var pendingLiveSection: TimelinePlace?
    @State private var pendingLivePlace: TimelinePlace?
    @State private var editingStop: StopEdit?
    @State private var advancedExpanded = false
    @State private var previewLine: (id: UUID, line: MKPolyline)?
    @State private var previewPosition: MapCameraPosition = .automatic
    @State private var previewFocus: Int?
    @State private var confirmStoredRecalculation = false
    @State private var swapBeforeRecalculation = false
    private struct SectionEdit: Identifiable, Hashable {
        let id: UUID
        let routeID: UUID?
        let generation: UUID
        let title: String
        let choice: RouteLegChoice
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }
    private struct StopEdit: Identifiable {
        let id: UUID
        let name: String
        let seconds: Double
        var liveRouteID: UUID? = nil
    }
    private struct TimelinePlace: Identifiable {
        let id: UUID
        let name: String
        let wait: Double?
        let metres: Double?
    }

    private enum Endpoint: String, Identifiable, Hashable {
        case origin, destination, stop
        var id: String { rawValue }
    }
    private struct PlaceChange {
        let endpoint: Endpoint
        let place: RoutePlace
        let matchedMetres: Double?
        let replacement: UUID?
        let routeID: UUID?
    }
    private var hasJourney: Bool { !independentDraft && session.journey != nil }
    private var route: PlannedRoute? { hasJourney ? session.activeRoute : planner.selectedRoute }
    private var displayMode: TravelMode { hasJourney ? session.travelMode : planner.draftMode }
    private var displaySpeed: Double { hasJourney ? session.speedMPH(for: session.travelMode) : planner.draftSpeedMPH }
    private var displaySmooth: Bool { hasJourney ? session.currentSmoothMovement : planner.draftSmoothMovement }
    private var readiness: RoutePlanningReadiness {
        .resolve(hasOrigin: planner.origin != nil, hasDestination: planner.destination != nil,
                 hasRoute: route != nil, isLoading: planner.isLoading, hasError: planner.error != nil)
    }
    private var directionsError: String? {
        !hasJourney && readiness == .failed ? planner.error : nil
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                List {
                    routePreview(route)
                    routeTimeline.elsepinSettingsRows()
                    if !hasJourney && !independentDraft {
                        Section {
                            NavigationLink {
                                MapsRouteImportView()
                            } label: {
                                Label("Import from Maps", systemImage: "link").frame(minHeight: 44)
                            }
                            .disabled(planner.isLoading)
                            .accessibilityIdentifier("route.importMaps")
                        }.elsepinSettingsRows()
                    }
                    if planner.isLoading {
                        Section { ProgressView("Finding route…").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                            .listRowBackground(Color.clear)
                    }
                    if !hasJourney && planner.alternatives.count > 1 { alternatives.elsepinSettingsRows() }
                    if let route { routeSummary(route).elsepinSettingsRows() }
                    if !independentDraft, !hasJourney, route != nil {
                        Section("After arrival") {
                            Button { showNextRoute = true } label: {
                                LabeledContent("Next route") {
                                    HStack(spacing: 6) {
                                        Text(planner.draftNextRoute?.summary ?? "None")
                                            .multilineTextAlignment(.trailing)
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                    }
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ElsepinTheme.accent)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(ElsepinTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Next route")
                            .accessibilityValue(planner.draftNextRoute?.summary ?? "None")
                            .accessibilityIdentifier("route.next")
                            if planner.draftNextRoute != nil {
                                Button("Remove next route", role: .destructive) { planner.draftNextRoute = nil }
                            }
                        }.elsepinSettingsRows()
                    }
                    routeOptions
                }
                .onChange(of: savedNoticeID) { _, notice in
                    // Only scroll far enough to clear the fixed route actions.
                    if let notice { reader.scrollTo(notice) }
                }
                .onChange(of: directionsError, initial: true) { _, message in
                    if message != nil { reader.scrollTo("planner.directionsError", anchor: .top) }
                }
            }
            .elsepinSettingsScreen().textCase(nil)
            .loggedNavigationTitle(hasJourney ? "Your route" : nextRouteMode ? "Plan next route" : "Plan a route")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showNextRoute) {
                if let route {
                    NextRouteEditor(source: route, existing: planner.draftNextRoute) { planner.draftNextRoute = $0 }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(hasJourney ? "Done" : "Cancel") {
                if !hasJourney && !independentDraft { planner.rememberDraft(in: session) }
                dismiss()
            } }
                if inspecting {
                    ToolbarItem(placement: .primaryAction) {
                        StopSpoofingButton(pendingStop: $inspectionStop) {
                            Label("Stop current session", systemImage: "stop.circle")
                        }.accessibilityIdentifier("library.review.editorStop")
                    }
                }
            }
            .background { if inspecting { StopConfirmationHost(pendingStop: $inspectionStop) } }
            .safeAreaInset(edge: .bottom, spacing: 0) { routeActions }
            .onAppear {
                applyPendingSearchChoice()
                applyPendingSectionChoice()
                if !hasJourney {
                    planner.initializeNewRouteIfNeeded(session: session, smooth: session.smoothMovement)
                }
                if !hasJourney, planner.origin == nil, let current = session.defaultRouteOrigin {
                    planner.setOrigin(current, mode: displayMode)
                }
                if !hasJourney && !independentDraft { planner.rememberDraft(in: session) }
            }
            .onChange(of: planner.selectedID) { _, _ in
                if !hasJourney && !independentDraft { planner.rememberDraft(in: session) }
            }
            .task(id: driveMapID) {
                await checkDownloadedMaps()
            }
            .task(id: route?.id) {
                if let route { _ = await route.prepareSnapIndex() }
            }
            .task(id: route?.id) {
                guard let requested = route, previewLine?.id != requested.id else { return }
                guard let line = await requested.prepareMapPolyline(), !Task.isCancelled,
                      route?.id == requested.id else { return }
                previewLine = (requested.id, line)
                if previewFocus == nil, !previewPosition.positionedByUser { fitPreview(requested) }
            }
            .loggedAlert("Replace this saved path with new directions?", isPresented: $confirmStoredRecalculation) {
                Button("Recalculate directions") {
                    if swapBeforeRecalculation { planner.swap(mode: displayMode) }
                    else { planner.rebuild(mode: displayMode) }
                }
                Button("Keep current path", role: .cancel) { }
            } message: { Text("Saved and demo paths can differ from Apple's available directions. Your Library copy stays unchanged until you save changes.") }
            .navigationDestination(item: $searchEndpoint) { endpoint in
                // Freeze the route for this navigation visit. Rebuilding the
                // parent must not replace a mounted search screen's identity.
                if endpoint == .stop, let route = stopSearchRoute {
                    RouteStopSearchSheet(route: route) { place, matchedMetres in
                        pendingSearchChoice = (endpoint, place, matchedMetres, route.id)
                    }
                    .dynamicTypeSize(typeSize)
                } else {
                    let replacement = endpoint == .stop ? timelineStops.first { $0.id == replacingStopID } : nil
                    let title = switch endpoint {
                    case .origin: "Starting point"
                    case .destination: "Destination"
                    case .stop: replacement == nil ? "Add stop" : "Change stop"
                    }
                    RoutePlaceSearchSheet(title: title,
                                          allowsDeviceOrigin: endpoint == .origin,
                                          originPinCenter: replacement?.point.coordinate ?? planner.origin?.coordinate,
                                          hasPreparedRoute: planner.preparedRoute != nil) { place in
                        pendingSearchChoice = (endpoint, place, nil, planner.selectedID)
                    }
                    .dynamicTypeSize(typeSize)
                }
            }
            .onChange(of: searchEndpoint) { _, endpoint in
                if endpoint == nil { applyPendingSearchChoice() }
            }
            .navigationDestination(isPresented: $showPractice) {
                if let route {
                    RoutePracticeSheet(route: route, mode: displayMode,
                        speed: SpeedConversion.metresPerSecond(mph: displaySpeed), smooth: displaySmooth)
                }
            }
            .navigationDestination(isPresented: $showStopOrder) {
                if let route { stopOrderEditor(for: route) }
            }
            .onChange(of: showStopOrder) { _, showing in
                guard !showing, let pending = pendingOrder else { return }
                pendingOrder = nil
                guard !hasJourney, library.isCurrentWorkspace else { return }
                planner.reorderWaypoints(pending.ids, routeID: pending.routeID, generation: pending.generation)
            }
            .sheet(item: $editingStop) { item in
                StopDurationSheet(name: item.name, seconds: item.seconds,
                                  stopCount: item.liveRouteID == nil ? timelineStops.count : 1) { seconds, all in
                    if let liveID = item.liveRouteID {
                        return session.changeUpcomingWait(routeID: liveID, stopID: item.id, seconds: seconds)
                    }
                    guard !hasJourney, !planner.isLoading, timelineStops.contains(where: { $0.id == item.id }) else {
                        return "The route changed. Reopen the stop to edit it."
                    }
                    if all { planner.setAllWaits(seconds: seconds) }
                    else { planner.setWait(item.id, seconds: seconds) }
                    return nil
                }
            }
            .loggedAlert("Edit this route?", isPresented: $confirmLiveEdit) {
                Button("Hold location and edit") {
                    guard let route = session.activeRoute, !session.isBusy else { return }
                    pendingEdit = route.draftForEditing(in: session)
                    session.stopRoute()
                    finishLiveEditIfReady()
                }
                Button("Cancel", role: .cancel) {
                    pendingLiveSection = nil; pendingLivePlace = nil; pendingLiveAddStop = false
                }
            } message: {
                Text("Editing ends this trip and holds your last location. Check the start before restarting. For speed, use ••• → Mode & speed on the map.")
            }
            .onChange(of: hasJourney) { _, active in if !active { finishLiveEditIfReady() } }
            // A popover can hide the cancel action. Both choices need a visible button.
            .loggedAlert("Recalculate this path?", isPresented: $confirmPathChange) {
                Button("Recalculate route") {
                    guard let change = pendingPathChange else { return }
                    pendingPathChange = nil
                    applyPlaceChange(change)
                }
                Button("Keep current path", role: .cancel) { pendingPathChange = nil }
            } message: {
                Text("New directions will replace this path. Keep the current path to discard the new place.")
            }
            .alert("Label in this route", isPresented: $showRenamePlace) {
                TextField("Name", text: $placeName)
                Button("Save") { renamePlace() }
                    .disabled(!NameLimit.stop.acceptsSave(placeName, replacing: renamePlaceOriginalName))
                Button("Cancel", role: .cancel) { renamePlaceID = nil }
            } message: {
                Text(NameLimit.stop.blockingFeedback(placeName, replacing: renamePlaceOriginalName) ?? NameLimit.stop.countHint(placeName) ?? "Kept if you save this route. No saved map pin is added.")
            }
            .navigationDestination(isPresented: $showMapEditor) {
                if let route {
                    RouteWaypointEditor(route: route, stops: planner.editableWaypoints) { start, end, stops in
                        planner.applyMapEdit(origin: start, destination: end, stops: stops, mode: displayMode, speedMPH: displaySpeed)
                    }
                }
            }
            .navigationDestination(item: $editingSection) { item in
                RouteSectionChoiceSheet(title: item.title, choice: item.choice,
                                        manualDriveMPH: route?.manualDriveMPH,
                                        keepsExactPath: route?.source.isAutomatic == false,
                                        hasPath: item.routeID != nil,
                                        pathFamily: planner.selectedRoute?.pathFamily(to: item.id),
                                        currentNetwork: planner.selectedRoute?.network(to: item.id),
                                        exceedsDirectionsStopLimit: planner.exceedsDirectionsStopLimit) { choice, path in
                    pendingSectionChoice = (item, choice, path)
                }
            }
            .onChange(of: editingSection) { _, item in
                if item == nil { applyPendingSectionChoice() }
            }
            .navigationDestination(isPresented: $showRecalculateRoute) {
                RouteRecalculationSheet(mode: displayMode) { pendingRecalculation = $0 }
            }
            .onChange(of: showRecalculateRoute) { _, showing in
                guard !showing, let choice = pendingRecalculation else { return }
                pendingRecalculation = nil
                Task { @MainActor in
                    await Task.yield()
                    guard planner.isPresented, !hasJourney else { return }
                    planner.recalculateAllLegs(using: choice)
                }
            }
            .navigationDestination(item: $pathStop) { target in
                if let route, route.id == target.id, hasJourney == target.live {
                    AddPathStopSheet(route: route, liveRoute: target.live) { name, fraction, wait in
                        if target.live {
                            return session.addRouteStop(routeID: target.id, name: name, fraction: fraction, wait: wait)
                        }
                        guard !hasJourney, planner.selectedID == target.id else { return "The route changed. Reopen the stop." }
                        planner.addPathStop(name: name, fraction: fraction, wait: wait)
                        return nil
                    }
                } else {
                    ContentUnavailableView("Route changed", systemImage: "map",
                        description: Text("Go back to review the current route."))
                }
            }
            .routeNameAlert(isPresented: $showSaveTrip, draft: $tripName,
                            canSubmit: library.isReady && naming == nameTarget,
                            note: route?.manualDriveMPH == nil ? nil :
                                "Saves the route, stops, travel modes and planned speeds. Manual speed is for this trip only.",
                            onCancel: { naming = nil }, onSave: saveTrip)
            .modifier(GPXFilePicker(presented: $showImporter) { url in
                guard library.isCurrentWorkspace, session.journey == nil, !session.isBusy else { return }
                gpxImport.start(url)
            })
            .sheet(isPresented: $gpxImport.isPresented, onDismiss: {
                gpxImport.cancel()
                if reopenGPXImporter {
                    reopenGPXImporter = false
                    if library.isCurrentWorkspace && session.journey == nil && !session.isBusy {
                        showImporter = true
                    }
                    return
                }
                guard let selection = pendingGPX else { return }
                pendingGPX = nil
                guard library.isCurrentWorkspace, session.journey == nil, !session.isBusy else { return }
                planner.useGPX(selection)
            }) {
                GPXImportReviewView(model: gpxImport, onChooseAnother: {
                    pendingGPX = nil
                    reopenGPXImporter = true
                    gpxImport.cancel()
                }) { pendingGPX = $0 }
            }
            .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: ImportFileTypes.gpx,
                          defaultFilename: "Elsepin-Route.gpx") { result in
                if case .failure(let error) = result { planner.error = error.localizedDescription }
            }
            .onDisappear { gpxImport.cancel(); pendingGPX = nil; reopenGPXImporter = false }
        }
    }

    private func finishLiveEditIfReady() {
        guard !hasJourney, let draft = pendingEdit else { return }
        pendingEdit = nil
        planner.edit(draft)
        if let place = pendingLiveSection {
            pendingLiveSection = nil
            editTimelineLeg(to: place)
        } else if let place = pendingLivePlace {
            pendingLivePlace = nil
            editTimelinePlace(place)
        } else if pendingLiveAddStop {
            pendingLiveAddStop = false
            openStopSearch()
        }
    }

    private var timelineStops: [TripWaypoint] {
        if hasJourney, let route {
            return route.stops.map { TripWaypoint(id: $0.id, name: $0.name, point: route.track.point(at: $0.metres), waitSeconds: $0.waitSeconds) }
        }
        return planner.editableWaypoints
    }

    private var timelinePlaces: [TimelinePlace] {
        [TimelinePlace(id: RoutePlacesEditor.startID,
            name: (hasJourney ? route?.origin.name : planner.origin?.name) ?? "Choose starting point", wait: nil, metres: 0)] +
        timelineStops.map { stop in
            TimelinePlace(id: stop.id, name: stop.name, wait: stop.waitSeconds,
                metres: route?.stops.first(where: { $0.id == stop.id })?.metres)
        } +
        [TimelinePlace(id: RouteLegChoice.destinationID,
            name: (hasJourney ? route?.destination.name : planner.destination?.name) ?? "Choose destination", wait: nil, metres: route?.track.length)]
    }

    private var routeTimeline: some View {
        // Every row and its previous leg use the SAME immutable collection.
        // Lazy rows can outlive a later stop edit; never index a newly read list.
        let places = timelinePlaces
        let compact = !hasJourney && !nextRouteMode && readiness == .ready && planner.error == nil
        return Section {
            if let directionsError {
                Label(directionsError, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(ElsepinTheme.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(directionsError))
                    .accessibilityIdentifier("planner.directionsError")
                    .id("planner.directionsError")
            }
            ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                VStack(alignment: .leading, spacing: 4) {
                    if index > 0 { timelineLeg(to: place, previousMetres: places[index - 1].metres) }
                    HStack(alignment: .top, spacing: 12) {
                        Text(index == 0 ? "S" : place.wait == nil ? "F" : String(index))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(ElsepinTheme.onAccent)
                            .frame(width: 28, height: 28).background(ElsepinTheme.accent, in: Circle())
                            .padding(.top, 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Button { editTimelinePlace(place) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    let role = index == 0 ? "Start" : place.wait == nil ? "Destination" : "Stop \(index)"
                                    if place.name != role {
                                        Text(role).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Text(place.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(hasJourney && (session.isBusy || session.routeStopping))
                            if place.id == RouteLegChoice.destinationID {
                                arrivalPicker.font(.subheadline)
                            }
                            if let seconds = place.wait {
                                if hasJourney && !session.canEditUpcomingWait(place.id) {
                                    Label(StopDuration.label(seconds), systemImage: "clock")
                                        .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 6)
                                } else {
                                    Button {
                                        editingStop = StopEdit(id: place.id, name: place.name, seconds: seconds,
                                                               liveRouteID: hasJourney ? route?.id : nil)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "clock")
                                            Text(seconds == 0 ? "Pass through" : "Wait \(StopDuration.label(seconds))")
                                            Image(systemName: "chevron.right").font(.caption2)
                                        }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                                    }.accessibilityLabel("Wait at \(place.name), \(StopDuration.label(seconds))")
                                }
                            }
                        }
                        if !hasJourney { timelinePlaceMenu(place) }
                    }
                }
                .draftStopInsets(index == 0 ? .bottom : .vertical, compact: compact)
                .listRowSeparator(.hidden)
            }
            HStack {
                Button {
                    if hasJourney {
                        if let route { pathStop = PathStopTarget(id: route.id, live: true) }
                    } else { openStopSearch() }
                } label: {
                    Label(hasJourney ? "Add stop ahead" : "Add stop", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(hasJourney ? (!session.canAddRouteStop || timelineStops.count >= 20) : timelineStops.count >= 8)
                Menu {
                    if hasJourney {
                        Button("Add stop off route…", systemImage: "arrow.triangle.branch") {
                            pendingLiveAddStop = true
                            confirmLiveEdit = true
                        }.disabled(timelineStops.count >= 8 || !session.canAddRouteStop)
                    } else {
                        Button("Pause on this path", systemImage: "pause.circle") {
                            if let route { pathStop = PathStopTarget(id: route.id, live: false) }
                        }.disabled(route == nil || timelineStops.count >= 20)
                        Button("Recalculate with another mode", systemImage: "arrow.triangle.branch") {
                            if planner.checkDirectionsLimit() { showRecalculateRoute = true }
                        }
                        .disabled(planner.origin == nil || planner.destination == nil)
                        Button("Swap start and destination", systemImage: "arrow.up.arrow.down") { requestRecalculation(swap: true) }
                            .disabled(planner.origin == nil || planner.destination == nil)
                        Button("Refresh directions", systemImage: "arrow.clockwise") { requestRecalculation(swap: false) }
                            .disabled(planner.origin == nil || planner.destination == nil)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Stop and route options")
            }
            .draftStopInsets(.top, compact: compact)
            if !hasJourney, let route, planner.hasDrivingLeg {
                roadSpeedLink(route)
            }
        } header: {
            HStack {
                Text("Stops")
                Spacer()
                if !hasJourney, route != nil, (4...10).contains(places.count) {
                    Button { showStopOrder = true } label: {
                        Text("Reorder")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ElsepinTheme.accent)
                    .accessibilityLabel("Reorder stops")
                    .accessibilityIdentifier("route.reorder")
                }
            }
        }
        .buttonStyle(.borderless)
        .disabled(!hasJourney && planner.isLoading)
    }

    private func movementLabel(_ choice: RouteLegChoice) -> String {
        let mph = choice.displayedMPH(manualDrive: route?.manualDrive)
        return "\(choice.mode.title) · \(preferences.speedUnit.formatted(mph: mph))"
    }

    private func stopOrderEditor(for route: PlannedRoute) -> some View {
        let stops = planner.editableWaypoints
        let generation = planner.generation
        let details = stops.reduce(into: [UUID: String]()) { result, stop in
            let choice = planner.sectionChoice(for: stop.id, defaultMode: displayMode)
            result[stop.id] = movementLabel(choice)
        }
        return RoutePlacesEditor(route: route, stops: stops, legDetails: details,
                                 storedPath: planner.usesStoredPath) { ids in
            pendingOrder = (ids, route.id, generation)
        }
    }

    private func openStopSearch() {
        guard !hasJourney, !planner.isLoading, timelineStops.count < 8 else { return }
        replacingStopID = nil
        stopSearchRoute = planner.selectedRoute
        searchEndpoint = .stop
    }

    private func requestRecalculation(swap: Bool) {
        guard planner.checkDirectionsLimit() else { return }
        if planner.usesStoredPath {
            swapBeforeRecalculation = swap; confirmStoredRecalculation = true
        } else if swap { planner.swap(mode: displayMode) }
        else { planner.rebuild(mode: displayMode) }
    }

    private func editTimelinePlace(_ place: TimelinePlace) {
        if hasJourney { pendingLivePlace = place; confirmLiveEdit = true }
        else if place.id == RoutePlacesEditor.startID { searchEndpoint = .origin }
        else if place.id == RouteLegChoice.destinationID { searchEndpoint = .destination }
        else if place.wait != nil {
            // A failed directions request has no route to search along. Let the
            // user move this same stop using the ordinary place picker instead.
            stopSearchRoute = route
            replacingStopID = place.id
            searchEndpoint = .stop
        }
    }

    private func timelinePlaceMenu(_ place: TimelinePlace) -> some View {
        Menu {
            Button("Label in this route", systemImage: "pencil") {
                renamePlaceID = place.id; placeName = place.name; renamePlaceOriginalName = place.name; showRenamePlace = true
            }.disabled(route == nil)
            if !inspecting, place.id == RoutePlacesEditor.startID {
                Button("Name route", systemImage: "point.topleft.down.curvedto.point.bottomright.up") {
                    beginSaveTrip()
                }.disabled(route == nil || !library.isReady)
            }
            if place.wait != nil {
            if !planner.usesStoredPath {
                Button("Move earlier") { planner.moveWaypoint(place.id, offset: -1, mode: displayMode) }
                    .disabled(planner.waypoints.first?.id == place.id)
                Button("Move later") { planner.moveWaypoint(place.id, offset: 1, mode: displayMode) }
                    .disabled(planner.waypoints.last?.id == place.id)
            }
            Button("Remove stop", role: .destructive) {
                if planner.usesStoredPath { planner.removePathStop(place.id) }
                else { planner.removeWaypoint(place.id, mode: displayMode) }
            }
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel("Options for \(place.name)")
    }

    private func timelineLeg(to place: TimelinePlace, previousMetres: Double?) -> some View {
        let choices = timelineLegChoices(to: place, previousMetres: previousMetres)
        let pathNote: String? = {
            guard choices.count == 1, let choice = choices.first, let route,
                  let start = previousMetres, let end = place.metres else { return nil }
            return RoutePathSpan.pathNote(in: route.pathSpans, from: start, to: end,
                                          fallback: route.source, mode: choice.mode)
        }()
        let movement: String
        if choices.count == 1, let choice = choices.first {
            movement = movementLabel(choice)
        } else {
            movement = "Mixed travel · \(choices.count) sections"
        }
        let spokenValue = pathNote.map { "\(movement), \($0)" } ?? movement
        return HStack(spacing: 12) {
            Rectangle().fill(ElsepinTheme.accent.opacity(0.3)).frame(width: 2).frame(width: 28)
            Button {
                if hasJourney {
                    pendingLiveSection = place
                    confirmLiveEdit = true
                } else {
                    editTimelineLeg(to: place)
                }
            } label: {
                HStack(spacing: 8) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(movement)
                            if let pathNote { Text(pathNote).font(.caption) }
                        }
                    } icon: {
                        Image(systemName: choices.count == 1 ? choices[0].mode.icon :
                              "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .elsepinSupportingText()
                    Spacer(minLength: 0)
                    Text(hasJourney ? "Edit leg" : (readiness.offersDirections ? "Mode & speed" : "Edit speed")).font(.caption.weight(.medium)).foregroundStyle(ElsepinTheme.accent)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.disabled(!hasJourney && route == nil && !readiness.offersDirections)
                .accessibilityLabel("Movement to \(place.name)")
                .accessibilityValue(spokenValue)
                .accessibilityHint(hasJourney ? "Hold the current location before editing this leg" : "Change only this leg's mode and speed")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func editTimelineLeg(to place: TimelinePlace) {
        guard !planner.isLoading, planner.selectedID != nil || readiness.offersDirections else { return }
        let choice = planner.sectionChoice(for: place.id, defaultMode: planner.draftMode)
        editingSection = SectionEdit(id: place.id, routeID: planner.selectedID, generation: planner.generation,
                                     title: "To \(place.name)", choice: choice)
    }

    private func timelineLegChoices(to place: TimelinePlace, previousMetres: Double?) -> [RouteLegChoice] {
        if !hasJourney, !planner.usesStoredPath, let choice = planner.sectionChoices[place.id] { return [choice] }
        if !hasJourney, place.metres == previousMetres, let choice = planner.sectionChoices[place.id] { return [choice] }
        if let route, let end = place.metres, let start = previousMetres {
            // The running trip can have one temporary target. Show the same
            // targets as Mode & speed, while editing and saving keep the plan.
            let targets = hasJourney ? route.movementSections : route.travelSections
            let sections = targets.filter { $0.endMetres > start && $0.startMetres < end }
            if !sections.isEmpty {
                return sections.map { RouteLegChoice(mode: $0.mode, speedMPH: $0.speedMPH) }
            }
        }
        return [RouteLegChoice(mode: displayMode, speedMPH: displaySpeed)]
    }

    private var nameTarget: NameTarget? {
        guard let route, !inspecting else { return nil }
        return NameTarget(routeID: route.id, savedID: hasJourney ? session.activeSavedTripID : planner.editingTripID,
                          live: hasJourney)
    }

    private func beginSaveTrip(andShow: Bool = false) {
        guard let route, let target = nameTarget, library.isReady else { return }
        let saved = library.trips.first { $0.id == target.savedID }
        var draft = route.saveNameDraft(saved: saved?.name)
        // A failed write may be retried after reloading this same item.
        if naming == target { draft.input = tripName.input }
        tripName = draft
        naming = target
        showAfterSave = andShow
        showSaveTrip = true
    }

    private func saveTrip(_ name: String) {
        guard let target = naming, target == nameTarget, let route, library.isReady else { return }
        if showAfterSave {
            // Validate the named plan before writing the Library entry. In
            // particular a long GPX title must be editable before preparation.
            guard planner.savesToLibraryOnCompletion, canShowRoute else { return }
            planner.renameRoute(name)
            guard planner.prepareSelectedRoute(mode: displayMode, speedMPH: displaySpeed, smoothMovement: displaySmooth) else { return }
        }
        let start = hasJourney ? route.plannedStart(in: session) : RouteLegChoice(mode: displayMode, speedMPH: displaySpeed)
        guard library.save(route: route, name: name, mode: start.mode, speed: start.speedMPH,
                           smooth: displaySmooth, arrival: hasJourney ? session.arrivalChoice : planner.draftArrival,
                           favorite: target.savedID == nil ? true : nil, replacingID: target.savedID),
              let id = library.lastSavedID else {
            savedNoticeID = nil
            if showAfterSave {
                planner.error = library.recoveringEdit ? nil : library.error
                planner.discardPreparedRoute()
            }
            return
        }
        naming = nil
        if showAfterSave {
            planner.rememberSavedTrip(id, routeID: route.id)
            planner.savesToLibraryOnCompletion = false
            finishShowingRoute()
            return
        }
        if hasJourney { session.rememberSavedTrip(id, routeID: route.id) }
        else { planner.editingTripID = id; planner.renameRoute(name) }
        savedNoticeID = UUID()
    }

    private func renamePlace() {
        guard let id = renamePlaceID, let route, !hasJourney else { return }
        var places = [TripWaypoint(id: RoutePlacesEditor.startID, name: route.origin.name,
            point: RoutePoint(route.origin.coordinate))] + planner.editableWaypoints +
            [TripWaypoint(id: RouteLegChoice.destinationID, name: route.destination.name,
                point: RoutePoint(route.destination.coordinate))]
        guard let index = places.firstIndex(where: { $0.id == id }) else { return }
        let name = NameLimit.normalized(placeName)
        guard !name.isEmpty, NameLimit.stop.acceptsSave(name, replacing: places[index].name) else { return }
        places[index].name = name
        planner.applyPlaceEdits(places, mode: displayMode)
        if !independentDraft { planner.rememberDraft(in: session) }
        renamePlaceID = nil
    }

    private var planningCycling: Bool {
        planner.hasSectionSettings ? planner.sectionChoices.values.contains { $0.mode.routeNetwork == .cycling }
            : displayMode.routeNetwork == .cycling
    }

    private var arrivalPicker: some View {
        let choice = hasJourney ? session.arrivalChoice : planner.draftArrival
        // A compact system picker inside a List can overlap the destination
        // above it. Give the menu its own full-row label and touch area.
        return Menu {
            Picker("At destination", selection: Binding(get: { hasJourney ? session.arrivalChoice : planner.draftArrival },
                set: { if hasJourney { planner.setArrivalChoice($0, session: session) } else { planner.draftArrival = $0 } })) {
                ForEach(ArrivalChoice.allCases) { choice in Text(choice.title).tag(choice) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text("At destination")
                Spacer(minLength: 0)
                Text(choice.title).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("At destination, \(choice.title)")
        .accessibilityIdentifier(nextRouteMode ? "nextRoute.arrival" : "route.arrival")
        .disabled(hasJourney && (session.isBusy || session.routeStopping))
    }
    private var routeOptions: some View {
        Section {
            VStack(spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { advancedExpanded.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3").frame(width: 22)
                        Text("Options").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: advancedExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityValue(advancedExpanded ? "Expanded" : "Collapsed")
                if advancedExpanded {
                    if !hasJourney {
                        Divider()
                        movementOptions
                        Divider()
                        Button { showMapEditor = true } label: {
                            optionLabel("Move places on map", "hand.draw")
                        }.disabled(route == nil)
                        if !inspecting {
                            Divider()
                            Button { showImporter = true } label: {
                                optionLabel("Import GPX", "square.and.arrow.down")
                            }
                        }
                    }
                    Divider()
                    Button {
                        guard let route else { return }
                        exportDocument = .route(route.coordinates, name: route.name)
                        showExporter = true
                    } label: { optionLabel("Export route", "square.and.arrow.up") }
                    .disabled(route == nil)
                }
            }
            .buttonStyle(.borderless)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
        .elsepinSettingsRows().disabled(planner.isLoading)
    }

    @ViewBuilder private var movementOptions: some View {
        if route?.traffic != nil {
            Label("Simulated traffic includes smooth turns and braking.", systemImage: "car")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .padding(.leading, 30).padding(.trailing, 16)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "speedometer").frame(width: 22).padding(.trailing, 8).accessibilityHidden(true)
                Text("Smooth route movement")
                    .fixedSize(horizontal: false, vertical: true)
                Button { showSmoothInfo = true } label: {
                    Image(systemName: "info.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("About smooth route movement")
                .loggedAlert("Smooth route movement", isPresented: $showSmoothInfo) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Slows down before turns and stops, then speeds up gradually. This doesn’t change speed limits.")
                }
                Spacer(minLength: 0)
                Toggle("Smooth route movement", isOn: $planner.draftSmoothMovement)
                    .labelsHidden().fixedSize()
            }
            .padding(.leading, 30).padding(.trailing, 16).padding(.vertical, 4)
        }
        if !planner.usesStoredPath && planningCycling {
            Divider()
            Toggle("Always use walking paths for bikes", isOn: Binding(get: { planner.preferWalkingPaths }, set: {
                planner.preferWalkingPaths = $0
                planner.rebuild(mode: displayMode)
            })).frame(minHeight: 50).padding(.leading, 30).padding(.trailing, 16)
        }
    }

    private var alternatives: some View {
        Section("Route choices") {
            ForEach(planner.alternatives) { option in
                Button { planner.choose(option) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: option.id == planner.selectedID ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ElsepinTheme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("\(JourneyText.distance(option.distance)) · \(JourneyText.duration(option.estimate(mode: displayMode, speed: SpeedConversion.metresPerSecond(mph: displaySpeed), smooth: displaySmooth))) simulated")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4).frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
    }

    @ViewBuilder private func previewControls(_ route: PlannedRoute?) -> some View {
        previewStopButton(route)
        if route != nil { practicePreviewButton }
    }

    private func routePreview(_ route: PlannedRoute?) -> some View {
        let heading = Text(route == nil ? "Map" : "Route preview")
            .font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
        // Measure the full captions before choosing a row. Let the controls
        // move below the heading before either title breaks mid-word.
        let controls = HStack(spacing: 8) { previewControls(route) }
            .fixedSize(horizontal: true, vertical: false)
        return Section {
            // Keep both controls outside the map. GPX tracks can finish in any corner.
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 8) {
                        heading.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        controls
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    heading
                    ViewThatFits(in: .horizontal) {
                        controls
                        VStack(alignment: .leading, spacing: 6) { previewControls(route) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            Map(position: $previewPosition, interactionModes: [.pan, .zoom]) {
                if let route, let previewLine, previewLine.id == route.id {
                    MapPolyline(previewLine.line).stroke(ElsepinTheme.accent, lineWidth: 5)
                }
                if let route {
                ForEach(Array(route.stops.enumerated()), id: \.element.id) { index, stop in
                    Annotation(stop.name, coordinate: route.track.point(at: stop.metres).coordinate) {
                        Text("\(index + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(ElsepinTheme.onAccent)
                            .frame(width: 28, height: 28).background(ElsepinTheme.accent, in: Circle())
                            .overlay(Circle().stroke(.background, lineWidth: 2))
                            .accessibilityLabel("Stop \(index + 1), \(stop.name)")
                    }
                }
                Marker("Start", systemImage: "circle.fill", coordinate: route.origin.coordinate).tint(.secondary)
                Marker("Finish", systemImage: "flag.checkered", coordinate: route.destination.coordinate).tint(ElsepinTheme.accent)
                } else {
                    if let origin = planner.origin { Marker("Start", systemImage: "circle.fill", coordinate: origin.coordinate).tint(.secondary) }
                    if let destination = planner.destination { Marker("Finish", systemImage: "flag.checkered", coordinate: destination.coordinate).tint(ElsepinTheme.accent) }
                    ForEach(planner.editableWaypoints) { stop in Marker(stop.name, coordinate: stop.point.coordinate) }
                }
                if hasJourney, let coordinate = session.simulated {
                    Marker("Spoofed location", systemImage: displayMode.icon, coordinate: coordinate).tint(ElsepinTheme.accentSecondary)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .mapControlVisibility(.hidden)
            .frame(height: 220)
            .accessibilityLabel("Simulated route preview")
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .onChange(of: route?.id, initial: true) { _, _ in resetPreviewFit(route) }
        .onChange(of: route == nil ? previewPlaces(nil) : []) { _, _ in
            if route == nil { resetPreviewFit(nil) }
        }
    }

    private struct PreviewPlace: Equatable {
        let title: String
        let point: RoutePoint
    }

    private func previewPlaces(_ route: PlannedRoute?) -> [PreviewPlace] {
        var places: [PreviewPlace] = []
        if let start = route?.origin ?? planner.origin {
            places.append(.init(title: "Start", point: RoutePoint(start.coordinate)))
        }
        for (index, stop) in timelineStops.enumerated() {
            places.append(.init(title: "Stop \(index + 1)", point: stop.point))
        }
        if let finish = route?.destination ?? planner.destination {
            places.append(.init(title: "Finish", point: RoutePoint(finish.coordinate)))
        }
        return places
    }

    @ViewBuilder
    private func previewStopButton(_ route: PlannedRoute?) -> some View {
        let places = previewPlaces(route)
        if places.count > 1 {
            let next = (previewFocus ?? -1) + 1
            let overview = previewPosition.positionedByUser || !places.indices.contains(next)
            let title = overview ? "Overview" : places[next].title
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
                    if overview {
                        previewFocus = nil
                        fitPreview(route)
                    } else {
                        previewFocus = next
                        let point = places[next].point
                        let span = PlannerPreviewScale.focusMetres(around: point, places: places.map(\.point))
                        previewPosition = .region(MKCoordinateRegion(center: point.coordinate,
                            latitudinalMeters: span, longitudinalMeters: span))
                    }
                }
            } label: {
                previewCaption(overview ? title : "Show " + title.lowercased(),
                               symbol: overview ? "map" : "scope")
            }.buttonStyle(PlannerMapControlStyle())
                .accessibilityLabel("Show \(title)")
                .accessibilityHint("Moves the preview map only")
                .accessibilityIdentifier("planner.cycleStops")
        }
    }

    // A list can collapse an adaptive Label to its symbol. Give both
    // controls a measurable text width before ViewThatFits chooses a row.
    private func previewCaption(_ title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title)
        }
        .font(.caption.weight(.semibold))
    }

    private var practicePreviewButton: some View {
        Button { showPractice = true } label: {
            previewCaption("Preview", symbol: "play.fill")
        }.buttonStyle(PlannerMapControlStyle())
            .accessibilityLabel("Preview without changing location")
    }

    private func resetPreviewFit(_ route: PlannedRoute?) {
        previewFocus = nil
        if previewLine?.id != route?.id { previewLine = nil }
        if let route, previewLine == nil, let line = route.preparedMapPolyline {
            previewLine = (route.id, line)
        }
        fitPreview(route)
    }

    private func fitPreview(_ route: PlannedRoute?) {
        if let route, let previewLine, previewLine.id == route.id {
            fitPreviewRect(previewLine.line.boundingMapRect)
            return
        }
        let points = previewPlaces(route).map { $0.point.coordinate }
        if points.count > 1 {
            fitPreviewRect(MKPolyline(coordinates: points, count: points.count).boundingMapRect)
        } else if let center = points.first ?? session.pin ?? session.defaultRouteOrigin?.coordinate ?? session.realCoordinate {
            previewPosition = .region(MKCoordinateRegion(center: center, latitudinalMeters: 2000, longitudinalMeters: 2000))
        } else {
            previewPosition = .automatic
        }
    }

    private func fitPreviewRect(_ rect: MKMapRect) {
        guard !rect.isNull, rect.size.width.isFinite, rect.size.height.isFinite else { return }
        // A marker extends above its coordinate. Leave about 48 points
        // at the top of the 220-point preview when height limits the fit.
        let padding = PlannerPreviewScale.padding(width: rect.size.width, height: rect.size.height)
        let fitted = rect.insetBy(dx: -padding.x, dy: -padding.y)
        previewPosition = .rect(fitted)
    }

    // Outside the scrolling list so choosing a mode never hides Show route.
    private var routeActions: some View {
        let guidance = readiness.guidance(nextRoute: nextRouteMode, cyclingUnavailable: planner.cyclingUnavailable)
        let routeNote = hasJourney ? nil : route.flatMap { route in
            route.cyclingWarning ?? route.source.plannerNote(
                modes: route.travelSections.map(\.mode), defaultMode: displayMode
            )
        }
        return VStack(spacing: 6) {
            if hasJourney {
                RoutePlaybackControls(onStop: { dismiss() })
            } else {
                if let error = planner.error {
                    if directionsError == nil {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(ElsepinTheme.statusWarn)
                            .frame(maxWidth: .infinity)
                            .lineLimit(4)
                    }
                    if planner.canRestorePreviousRoute {
                        Button("Restore previous route") { planner.restorePreviousRoute() }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                }
                if readiness.offersDirections {
                    Button(planner.error == nil ? "Find directions" : "Retry directions", systemImage: "arrow.clockwise") {
                        guard readiness.offersDirections else { return }
                        planner.rebuild(mode: displayMode)
                    }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Keeps your chosen places and requests a new preview. Does not start movement.")
                }
                if let routeNote {
                    Text(routeNote).font(.caption.weight(.medium)).foregroundStyle(ElsepinTheme.statusWarn)
                }
                if planningCycling, planner.preferWalkingPaths, !planner.usesStoredPath,
                   !planner.isLoading, route != nil || readiness.offersDirections {
                    Button("Use cycling directions", systemImage: "bicycle") {
                        planner.preferWalkingPaths = false
                        planner.rebuild(mode: displayMode)
                    }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Turns off the walking path preference for this and future bike trips.")
                    .accessibilityIdentifier("route.useCycling")
                } else if displayMode.routeNetwork == .cycling, !planner.isLoading, !planner.usesStoredPath,
                          planner.editableWaypoints.isEmpty, !planner.hasSectionSettings, planner.draftNextRoute == nil,
                          planner.cyclingUnavailable || route?.source == .walkingForCycling(fallback: true) {
                    Button("Import bike GPX", systemImage: "square.and.arrow.down") { showImporter = true }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        .buttonStyle(.bordered)
                        .accessibilityHint("Review a saved bike track before replacing this preview. Keeps your riding speed.")
                        .accessibilityIdentifier("route.importBikeGPX")
                }
                if !readiness.offersDirections {
                    Button(action: showRoute) {
                        Label(planner.isLoading ? "Finding route…" : nextRouteMode ? "Use this route" : planner.savesToLibraryOnCompletion ? "Save route & show" : "Show route", systemImage: "map")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(ElsepinActionStyle(compact: true))
                    .disabled(!canShowRoute || (planner.savesToLibraryOnCompletion && !library.isReady))
                }
                if let guidance {
                    Text(guidance).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity)
        .elsepinGlass(.regular, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background {
            // The disabled fill is translucent. Keep scrolling labels such as
            // Import from Maps from showing through while picking endpoints.
            if hasJourney || !canShowRoute || directionsError != nil || routeNote != nil || guidance != nil {
                ElsepinSettingsCanvas()
            }
        }
    }

    private var canShowRoute: Bool {
        guard let route else { return false }
        return !hasJourney && !planner.isLoading && route.supports(displayMode)
    }

    private func applyPendingSearchChoice() {
        guard let choice = pendingSearchChoice else { return }
        pendingSearchChoice = nil
        searchEndpoint = nil
        stopSearchRoute = nil
        let replacement = replacingStopID
        replacingStopID = nil
        DeveloperLogStore.shared.record("route_search_choice_applied", ["endpoint": choice.endpoint.rawValue])
        // Run after the navigation update that removed the search destination.
        Task { @MainActor in
            await Task.yield()
            guard planner.isPresented, !hasJourney, planner.selectedID == choice.routeID else { return }
            let change = PlaceChange(endpoint: choice.endpoint, place: choice.place, matchedMetres: choice.matchedMetres,
                replacement: replacement, routeID: choice.routeID)
            if planner.usesStoredPath {
                guard planner.checkDirectionsLimit() else { return }
                pendingPathChange = change
                confirmPathChange = true
            } else {
                applyPlaceChange(change)
            }
        }
    }

    private func applyPlaceChange(_ change: PlaceChange) {
        guard planner.isPresented, !hasJourney, !planner.isLoading,
              planner.selectedRoute?.id == change.routeID else { return }
        switch change.endpoint {
        case .origin: planner.setOrigin(change.place, mode: displayMode)
        case .stop:
            if let replacement = change.replacement { planner.replaceWaypoint(replacement, with: change.place, mode: displayMode) }
            else { planner.addWaypoint(change.place, mode: displayMode, speedMPH: displaySpeed, matchedMetres: change.matchedMetres) }
        case .destination: planner.setDestination(change.place, defaultOrigin: session.defaultRouteOrigin, mode: displayMode)
        }
    }

    private func showRoute() {
        guard canShowRoute else { return }
        if planner.savesToLibraryOnCompletion {
            beginSaveTrip(andShow: true)
            return
        }
        guard planner.prepareSelectedRoute(mode: displayMode, speedMPH: displaySpeed, smoothMovement: displaySmooth) else { return }
        finishShowingRoute()
    }

    private func finishShowingRoute() {
        if let onPrepared, let prepared = planner.preparedRoute {
            onPrepared(prepared); dismiss(); return
        }
        if !independentDraft { planner.rememberDraft(in: session) }
        dismiss()
    }

    private func applyPendingSectionChoice() {
        guard let pending = pendingSectionChoice else { return }
        pendingSectionChoice = nil
        editingSection = nil
        Task { @MainActor in
            await Task.yield()
            guard planner.isPresented, !hasJourney, !planner.isLoading,
                  pending.leg.routeID == planner.selectedID, pending.leg.generation == planner.generation else { return }
            if pending.leg.routeID == nil {
                guard readiness.offersDirections else { return }
                // With no path to keep, re-request directions. A single leg
                // also supplies the draft’s default mode for later edits.
                if planner.editableWaypoints.isEmpty {
                    guard pending.leg.id == RouteLegChoice.destinationID else { return }
                    planner.recalculateAllLegs(using: pending.choice)
                } else {
                    planner.setSectionChoice(pending.choice, for: pending.leg.id, defaultMode: displayMode)
                }
            } else {
                planner.setSectionChoice(pending.choice, for: pending.leg.id, defaultMode: displayMode, pathChoice: pending.path)
            }
            if !independentDraft { planner.rememberDraft(in: session) }
        }
    }

    private var driveMapID: UUID? {
        guard !hasJourney, planner.hasDrivingLeg, !planner.isLoading else { return nil }
        return route?.id
    }

    /// Reuse downloaded state files on each new driving preview. A user's
    /// explicit Off, manual selection or live journey always wins a race.
    @MainActor private func checkDownloadedMaps() async {
        guard let draft = route, driveMapID == draft.id, draft.mapCheck == .unchecked,
              draft.roadLimits == nil, library.isCurrentWorkspace else { return }
        let workspace = AppDataWorkspace.shared.context
        guard RouteRoadMaps.hasDownloads(in: workspace) else { return }
        checkingMapID = draft.id
        defer { if checkingMapID == draft.id { checkingMapID = nil } }
        func stillCurrent() -> Bool {
            !Task.isCancelled && library.isCurrentWorkspace && driveMapID == draft.id
                && route?.mapCheck == .unchecked && route?.roadLimits == nil
        }
        do {
            let maps = RouteRoadMaps.shared
            let options = try await maps.selection(for: draft.track, in: workspace)
            guard !options.installed.isEmpty, stillCurrent() else { return }
            let result = try await maps.match(draft.track, maps: options.installed, in: workspace)
            guard stillCurrent() else { return }
            let state: PlannedRoute.MapCheck = !options.missing.isEmpty ? .partial : result == nil ? .noMatch : .matched
            planner.setRoadLimits(result, routeID: draft.id, check: state)
        } catch {
            if stillCurrent() { planner.setRoadLimits(nil, routeID: draft.id, check: .retry) }
        }
    }

    private func roadSpeedLink(_ route: PlannedRoute) -> some View {
        NavigationLink {
            RoadLimitsView(routeID: route.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "road.lanes").frame(width: 28).foregroundStyle(ElsepinTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Road speed limits").font(.body.weight(.medium))
                    if route.roadLimits?.zones.isEmpty != false {
                        Text(checkingMapID == route.id ? "Checking saved maps…" : "Download speed maps for this route")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text(roadLimitSummary(route) + " · View speeds along route")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .disabled(planner.isLoading || checkingMapID == route.id)
        .accessibilityIdentifier("route.roadLimits")
    }

    private func roadLimitSummary(_ route: PlannedRoute) -> String {
        if checkingMapID == route.id { return "Checking…" }
        let coverage = route.roadLimits?.summary(length: route.track.length) ?? (hasJourney ? "Using driving speed" : route.mapCheck.rawValue)
        return route.manualDriveMPH == nil ? coverage : coverage + " · Manual"
    }

    private func routeSummary(_ route: PlannedRoute) -> some View {
        Section {
            let savedID = hasJourney ? session.activeSavedTripID : planner.editingTripID
            let savedTitle = savedID.flatMap { id in library.trips.first { $0.id == id }?.name }
            if let name = savedTitle ?? (route.hasExplicitName ? route.name : nil) {
                LabeledContent("Route name", value: name)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("route.summaryName")
            }
            if hasJourney, let warning = route.cyclingWarning {
                Text(warning).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Distance").font(.caption).foregroundStyle(.secondary)
                    Text(JourneyText.distance(route.distance)).font(.title3.weight(.semibold))
                }.frame(maxWidth: .infinity, alignment: .leading)
                Divider().frame(height: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Elsepin time").font(.caption).foregroundStyle(.secondary)
                    Text(JourneyText.duration(route.estimate(mode: displayMode, speed: SpeedConversion.metresPerSecond(mph: displaySpeed), smooth: displaySmooth))).font(.title3.weight(.semibold))
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 5)
            if !hasJourney, !independentDraft,
               DriveTraffic.supports(mode: displayMode, sections: route.travelSections) {
                Picker("Simulated traffic", selection: Binding<DriveTraffic.Level?>(
                    get: { route.traffic?.pace.level },
                    set: { planner.setTraffic($0, routeID: route.id) })) {
                    Text("Off").tag(DriveTraffic.Level?.none)
                    ForEach(DriveTraffic.Level.allCases, id: \.self) { level in
                        Text(level.title).tag(Optional(level))
                    }
                }
                .pickerStyle(.menu)
                .disabled(planner.isLoading)
                .accessibilityIdentifier("route.simulatedTraffic")
                if let traffic = route.traffic {
                    let count = traffic.delays.count
                    Text(count == 0 ? "Speed varies. No simulated stops on this drive."
                         : "Speed varies · \(count) simulated \(count == 1 ? "stop" : "stops") on this drive.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if hasJourney, RouteTravelSection.hasDrivingLeg(route.travelSections, fallback: displayMode) {
                LabeledContent("Road speed limits", value: roadLimitSummary(route))
            }
            if !inspecting {
                Button {
                    beginSaveTrip()
                } label: {
                    Label((hasJourney ? session.activeSavedTripID : planner.editingTripID) != nil ? "Save changes" : "Save route", systemImage: "star")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.borderless).disabled(!library.isReady)
            }
            if let savedNoticeID {
                Text("Trip saved with its place names and stops.")
                    .font(.caption).foregroundStyle(.secondary)
                    .id(savedNoticeID)
            }
            if library.recoveringEdit { TripLibraryLoadStatus() }
            else if let error = library.error { Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn) }
        } header: { Text("Summary") }
    }

    private func optionLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).accessibilityHidden(true)
            Text(title)
        }
        .padding(.leading, 30).padding(.trailing, 16)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .contentShape(Rectangle())
    }

}

private struct PlannerMapControlStyle: ButtonStyle {
    @Environment(\.elsepinVisualStyle) private var style
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .padding(.horizontal, 10).frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(ElsepinTheme.accent)
            .background(ElsepinPalette.color(.surface, style: style), in: Capsule())
            .overlay(Capsule().strokeBorder(ElsepinTheme.accent.opacity(0.65), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

private enum GPXRouteDocument: FileDocument {
    static var readableContentTypes: [UTType] { [ImportFileTypes.gpx] }
    // Snapshot only the export values on tap. Encode when Files requests the document.
    case route([CLLocationCoordinate2D], name: String)
    case loaded(String)

    init(configuration: ReadConfiguration) throws {
        self = .loaded(String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self))
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let text: String
        switch self {
        case .route(let coordinates, let name): text = GPXDocument.export(coordinates.map(RoutePoint.init), name: name)
        case .loaded(let content): text = content
        }
        return FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
