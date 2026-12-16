import SwiftUI
import MapKit

struct ArrivalControls: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var pairing: PairingStore
    var body: some View {
        if let next = session.nextRoutePlan {
            VStack(alignment: .leading, spacing: 6) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Label("Next: \(next.route.destination.name)", systemImage: "arrow.turn.down.right")
                        .font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel next route") { session.cancelNextRoute() }.font(.caption).frame(minHeight: 44)
                }
                if let due = session.nextRouteDueAt, due > Date() {
                    HStack(spacing: 4) {
                        Text("Starts in")
                        Text(timerInterval: Date()...due, countsDown: true).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                } else if session.journey?.state == .arrived, !next.automatically {
                    Button("Start next route", systemImage: "play.fill") { _ = session.startNextRoute(pairing: pairing) }
                        .disabled(session.isBusy || session.effectivePhase != .active).frame(minHeight: 44)
                } else {
                    Text(next.automatically ? "Continues automatically · \(next.summary)" : "Waits for your Start after arrival")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if session.journey?.state == .arrived {
            VStack(spacing: 8) {
                Picker("Next", selection: $session.arrivalChoice) {
                    ForEach(ArrivalChoice.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.menu)
                if planner.continuationLoading {
                    HStack {
                        ProgressView("Finding connecting path…")
                        Spacer()
                        Button("Cancel") { planner.cancel() }.frame(minHeight: 44)
                    }.font(.caption)
                } else if session.arrivalChoice != .stay {
                    Button { planner.previewContinuation(choice: session.arrivalChoice, session: session) } label: {
                        Label(session.arrivalChoice.actionTitle, systemImage: "map")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.bordered).disabled(session.isBusy)
                }
                if let error = planner.error { Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn) }
            }
        }
    }
}

struct SavedTripsSection: View {
    @Environment(\.interfaceScale) private var scale
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var session: SpoofSession
    let onChoose: (SavedTrip, PlannedRoute) -> Void
    let favoritesOnly: Bool
    var onlyTrip: SavedTrip? = nil
    @State private var editingPath: SavedTrip?
    @ObservedObject private var reminders = RouteReminderStore.shared
    @State private var reminding: SavedTrip?
    @State private var historyTrip: SavedTrip?
    @State private var renaming: SavedTrip?
    @State private var deletingTrip: SavedTrip?
    @State private var name = ""
    @State private var copyNotice: String?

    var body: some View {
        sections
            .sheet(item: $historyTrip) { trip in TripEditHistoryView(tripID: trip.id) }
            .sheet(item: $editingPath) { trip in
                PathEditorSheet(title: "Edit path", points: trip.points, hasStops: !trip.stops.isEmpty || !(trip.travelSections ?? []).isEmpty) { points in
                    library.replaceDrawnPath(trip, points: points) ? nil : library.error ?? "Couldn't save this path."
                }
            }
            .loggedAlert("Rename trip", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Trip name", text: $name)
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Save") { if let renaming { library.rename(renaming, to: name) }; renaming = nil }
                    .disabled(!NameLimit.route.acceptsSave(name, replacing: renaming?.name))
            } message: {
                if let hint = NameLimit.route.blockingFeedback(name, replacing: renaming?.name) ?? NameLimit.route.countHint(name) {
                    Text(hint)
                }
            }
            .loggedAlert("Delete route?", isPresented: Binding(get: { deletingTrip != nil }, set: { if !$0 { deletingTrip = nil } })) {
                Button("Cancel", role: .cancel) { deletingTrip = nil }
                if let trip = deletingTrip {
                    Button("Delete route", role: .destructive) {
                        if session.activeSavedTripID != trip.id { library.remove(trip) }
                        deletingTrip = nil
                    }
                    .disabled(session.activeSavedTripID == trip.id)
                }
            } message: {
                Text("\(deletingTrip?.name ?? "This route") will move to Recently Deleted.")
            }
            .task(id: copyNotice) {
                guard copyNotice != nil else { return }
                do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
                copyNotice = nil
            }
    }

    @ViewBuilder private var sections: some View {
        if !favoritesOnly {
            NavigationLink {
                CompletedTripHistoryView()
            } label: {
                Label("Trip history", systemImage: "clock.arrow.circlepath").frame(minHeight: 44)
            }
            .accessibilityIdentifier("library.tripHistory")
            if library.isReady && !AppDataWorkspace.shared.isDemo {
                NavigationLink {
                    RouteReminderList(trip: nil)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("All reminders")
                            if reminders.denied {
                                Text("Notifications off").elsepinSupportingText(.caption)
                            } else if let next = nextReminder {
                                Text("\(next.date.formatted(date: .abbreviated, time: .shortened)) · \(next.name)")
                                    .elsepinSupportingText(.caption).lineLimit(1)
                            }
                        }
                    } icon: { Image(systemName: "bell") }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("library.reminders")
            }
        }
        if !library.isReady {
            TripLibraryLoadStatus()
        } else {
            let trips = onlyTrip.map { [$0] } ?? (favoritesOnly ? library.trips.filter(\.isFavorite) : library.trips)
            if !favoritesOnly && trips.isEmpty { Text("No routes").elsepinSupportingText() }
            ForEach(trips) { tripRow($0) }
            if copyNotice != nil || (onlyTrip == nil && (library.error != nil || session.journey != nil)) {
                Group {
                    if let copyNotice {
                        Label(copyNotice, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
                    }
                    if onlyTrip == nil, let error = library.error {
                        Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn)
                    }
                    if onlyTrip == nil, session.journey != nil {
                        Text("Stop your current route before opening another.").elsepinSupportingText()
                    }
                }.elsepinSettingsRows()
            }
        }
    }

    private var nextReminder: (date: Date, name: String)? {
        let now = Date()
        return library.trips.compactMap { trip in
            reminders.date(for: trip.id, after: now).map { (date: $0, name: trip.name) }
        }.min { $0.date < $1.date }
    }

    private func tripRow(_ trip: SavedTrip) -> some View {
        let detail = trip.travelSections?.last.map { JourneyText.distance($0.endMetres) } ?? trip.destinationName
        let preparing = library.preparingTripID == trip.id
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Button { open(trip) } label: {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        LibraryItemIcon(kind: .route)
                            .opacity(preparing ? 0 : 1)
                            .overlay { if preparing { ProgressView().accessibilityHidden(true) } }
                    }
                    VStack(alignment: .leading, spacing: 4 + scale.extraTextSpacing) {
                        Text(trip.name).elsepinTitle(.body, fallbackWeight: .semibold).foregroundStyle(.primary)
                        Text("\(trip.mode.title) route · \(detail)")
                            .elsepinSupportingText(.subheadline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        if let date = reminders.date(for: trip.id) {
                            Label(reminders.denied ? "Notifications off" : date.formatted(date: .abbreviated, time: .shortened),
                                  systemImage: reminders.denied ? "bell.slash" : "bell")
                                .font(.caption.weight(.medium)).foregroundStyle(ElsepinTheme.accent)
                                .accessibilityIdentifier("routeReminder.date")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless).disabled(session.journey != nil || session.isBusy)
            .accessibilityValue(preparing ? "Preparing route" : "")
            .onDisappear { library.cancelSelection(for: trip.id) }
            Menu { tripActions(trip) } label: {
                Image(systemName: "ellipsis").font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityLabel("Options for \(trip.name)")
                .overlay(alignment: .leading) {
                    if typeSize.isAccessibilitySize && preparing {
                        ProgressView().controlSize(.small).offset(x: 48).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
        .contextMenu { tripActions(trip) }
        // Only the selected row should present the sheet. The outer builder
        // also contains the history and reminders links in the Routes tab.
        .sheet(isPresented: Binding(
            get: { reminding?.id == trip.id },
            set: { shown in if !shown && reminding?.id == trip.id { reminding = nil } }
        )) {
            NavigationStack { RouteReminderList(trip: trip) }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button { duplicate(trip, edit: false) } label: { Label("Duplicate", systemImage: "doc.on.doc") }.tint(ElsepinTheme.accent)
            Button("Edit history") { historyTrip = trip }.tint(.indigo)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") { deletingTrip = trip }
                .tint(.red).disabled(session.activeSavedTripID == trip.id)
            Button(trip.isFavorite ? "Unfavorite" : "Favorite", systemImage: trip.isFavorite ? "star.slash" : "star") {
                library.toggleFavorite(trip)
            }.tint(.orange)
            Button("Rename", systemImage: "pencil") { renaming = trip; name = trip.name }.tint(.gray)
        }
    }
    private func open(_ trip: SavedTrip) {
        guard session.journey == nil, !session.isBusy else { return }
        let generation = session.commandGeneration
        library.prepareTrip(trip.id) { saved, route in
            guard session.commandGeneration == generation, session.journey == nil, !session.isBusy else { return }
            onChoose(saved, route)
        }
    }

    @ViewBuilder private func tripActions(_ trip: SavedTrip) -> some View {
        if !AppDataWorkspace.shared.isDemo {
            Button("Manage reminders", systemImage: "bell.badge") { reminding = trip }
        }
        Button(trip.isFavorite ? "Remove favorite" : "Favorite route", systemImage: trip.isFavorite ? "star.slash" : "star") { library.toggleFavorite(trip) }
        Button("Duplicate", systemImage: "doc.on.doc") { duplicate(trip, edit: false) }
        Button("Duplicate and edit", systemImage: "square.and.pencil") { duplicate(trip, edit: true) }
            .disabled(session.journey != nil || session.isBusy)
        Divider()
        if trip.source == .drawn {
            Button("Edit path", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { editingPath = trip }
                .disabled(session.journey != nil || session.isBusy)
        }
        Button("Rename", systemImage: "pencil") { renaming = trip; name = trip.name }
        Button("Edit history", systemImage: "clock.arrow.circlepath") { historyTrip = trip }
        Divider()
        Button("Delete route", systemImage: "trash", role: .destructive) { deletingTrip = trip }
            .disabled(session.activeSavedTripID == trip.id)
    }
    private func duplicate(_ trip: SavedTrip, edit: Bool) {
        guard !edit || (session.journey == nil && !session.isBusy) else { return }
        copyNotice = nil
        guard let copy = library.duplicate(trip) else { return }
        copyNotice = "Saved \(copy.name)"
        if edit { open(copy) }
    }
}

private struct CompletedTripHistoryView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var workspace = AppDataWorkspace.shared.context.generation
    @State private var deleting = Set<UUID>()

    var body: some View {
        List {
            if !preferences.saveRecentLocations || session.completedTrips.isEmpty {
                ContentUnavailableView("No completed trips", systemImage: "clock",
                    description: Text(preferences.saveRecentLocations
                        ? "Trips appear here when you reach the end of a route."
                        : "Saving recent pins and routes is turned off in Privacy & history."))
                    .accessibilityIdentifier("tripHistory.empty")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(session.completedTrips) { trip in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(trip.name).elsepinTitle(.body, fallbackWeight: .semibold)
                            Text("Finished \(trip.completedAt.formatted(date: .abbreviated, time: .standard))")
                                .elsepinSupportingText(.subheadline)
                            LabeledContent("Distance", value: JourneyText.distance(trip.metres))
                            LabeledContent("Elapsed", value: StopDuration.formatted(trip.elapsed))
                            LabeledContent("Overall average", value: preferences.speedUnit.formatted(mph: trip.overallMPH))
                        }
                        .font(.subheadline).padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = [trip.id] }
                        }
                        .contextMenu {
                            Button("Delete summary", systemImage: "trash", role: .destructive) { deleting = [trip.id] }
                        }
                    }
                } footer: {
                    Text("Elapsed time and overall average include pauses and waits. Distance excludes jumps. Trip history keeps up to \(CompletedTrip.limit) summaries on this iPhone and follows your recent history settings.")
                }.elsepinSettingsRows()
                Section {
                    Button("Clear trip history", role: .destructive) { deleting = Set(session.completedTrips.map(\.id)) }
                }.elsepinSettingsRows()
            }
        }
        .elsepinSettingsScreen()
        .loggedNavigationTitle("Trip history")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { session.refreshCompletedTrips() }
        .loggedAlert(deleting.count > 1 ? "Clear trip history?" : "Delete trip summary?", isPresented: Binding(
            get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }
        )) {
            Button("Delete", role: .destructive) {
                session.deleteCompletedTrips(deleting, workspace: workspace)
                deleting = []
            }
            Button("Cancel", role: .cancel) { deleting = [] }
        } message: {
            Text("This permanently deletes the selected summaries. Saved routes and recent routes are kept.")
        }
    }
}

struct AddPathStopSheet: View {
    let route: PlannedRoute
    var liveRoute = false
    let onAdd: (String, Double, Double) -> String?
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinEditorEmbedded) private var embedded
    @State private var fraction = 0.5
    @State private var name = ""
    @State private var waitSeconds = 60.0
    @State private var error: String?
    @State private var fullMap = false
    @State private var initialized = false
    var body: some View {
        ElsepinEditorContainer {
            Form {
                Section {
                    PreparedRouteMap(route: route) { line in
                        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
                            if let line { MapPolyline(line).stroke(ElsepinTheme.accent, lineWidth: 4) }
                            Marker("Stop", coordinate: route.track.point(at: fraction * route.track.length).coordinate).tint(.orange)
                            if liveRoute, session.activeRoute?.id == route.id, let progress = session.journey {
                                Marker("Current route position", systemImage: "location.fill", coordinate: route.track.point(at: progress.travelledMetres).coordinate).tint(ElsepinTheme.accentSecondary)
                            }
                        }
                    }.frame(height: 190)
                    .overlay(alignment: .bottomTrailing) {
                        Button { fullMap = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .frame(width: 44, height: 44).elsepinGlass(.regular, in: Circle())
                        }.buttonStyle(.plain).padding(8).accessibilityLabel("Choose pause on full-screen map")
                    }
                    Text("\(JourneyText.distance(fraction * route.track.length)) from start")
                    Slider(value: $fraction, in: 0...1).accessibilityLabel("Stop position along route")
                        .onChange(of: fraction) { _, _ in error = nil }
                    if liveRoute, let progress = session.journey {
                        Text("Current progress: \(JourneyText.distance(progress.travelledMetres)) from start")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    TextField("Stop name", text: $name)
                    NameLimitCaption(text: name, limit: .stop)
                    StopDurationControl(seconds: $waitSeconds)
                    if let error { Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn) }
                } footer: { Text(liveRoute
                    ? "The route keeps moving. Choose a point ahead; if you pass it before tapping Add, choose a later point. Your current pause and progress stay intact."
                    : "Adds a pause on this exact path. Use the slider to choose its position.") }
            }
            .elsepinScreen().loggedNavigationTitle("Pause along path").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $fullMap) {
                RouteStopMapSelection(route: route, fromMetres: liveRoute ? session.journey?.travelledMetres ?? 0 : 0) { place, metres in
                    fraction = min(1, max(0, metres / route.track.length))
                    let distance = route.track.point(at: metres).distance(to: RoutePoint(place.coordinate))
                    name = distance > 25 ? "Near \(place.name)" : place.name
                    error = nil
                }
            }
            .onAppear {
                if !initialized, liveRoute, let progress = session.journey {
                    fraction = min(1, progress.fraction + (1 - progress.fraction) / 2)
                }
                initialized = true
            }
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        error = onAdd(name, fraction, waitSeconds)
                        if error == nil { dismiss() }
                    }.disabled(NameLimit.stop.check(name).isTooLong)
                }
            }
        }
    }
}

struct RouteExtrasControls: View {
    @EnvironmentObject private var session: SpoofSession
    var showStopSummary = true
    var body: some View {
        if let stop = session.currentStop {
            HStack {
                if showStopSummary {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stop.name).lineLimit(1)
                        Text("\(session.routePaused ? "Paused · " : "")\(StopDuration.formatted(ceil(session.stopProgress.remainingSeconds))) left")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { session.continueFromStop() } label: {
                    Text("Continue now").padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!session.canEditRouteMovement || !session.isSpoofing)
            }.font(.caption.weight(.semibold))
        }
    }
}
