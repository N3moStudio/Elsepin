import SwiftUI

/// Uses an independent planner so editing a continuation never replaces the
/// first route's draft. The normal Start remains the permission boundary.
struct NextRouteEditor: View {
    let source: PlannedRoute
    let existing: NextRoutePlan?
    let onSave: (NextRoutePlan) -> Void
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @StateObject private var nextPlanner = ValidationFixture.nextRoutePlanner()
#else
    @StateObject private var nextPlanner = RoutePlanner()
#endif
    @State private var showSearch = false
    @State private var pendingDestination: RoutePlace?
    @State private var showPlanner = false
    @State private var chosen: PreparedRoute?
    @State private var waitSeconds = 0.0
    private enum Start: Hashable { case manually, arrival, delayed }
    @State private var start = Start.manually
    @State private var error: String?
    private var startingPlace: RoutePlace {
        RoutePlace(name: source.destination.name, coordinate: source.track.point(at: source.track.length).coordinate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("From", value: source.destination.name)
                    Button("Return to start", systemImage: "arrow.uturn.backward") { plan(to: source.origin) }
                    Button("Choose another destination", systemImage: "magnifyingglass") { showSearch = true }
                    if let chosen {
                        Button { nextPlanner.edit(chosen); showPlanner = true } label: {
                            LabeledContent("Edit next route", value: chosen.route.name)
                        }
                        .accessibilityIdentifier("nextRoute.edit")
                    }
                }
                Section {
                    Picker("Start next route", selection: $start) {
                        Text("Manually").tag(Start.manually)
                        Text("On arrival").tag(Start.arrival)
                        Text("After a delay").tag(Start.delayed)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("nextRoute.start")
                } footer: {
                    switch start {
                    case .manually: Text("When you arrive, tap Start next route to leave.")
                    case .arrival: Text("Starts automatically when you arrive.")
                    case .delayed: Text("Starts automatically after the wait.")
                    }
                }
                if start == .delayed {
                    Section("Wait at destination") {
                        StopDurationControl(seconds: Binding(get: { waitSeconds }, set: { value in
                            waitSeconds = value
                            if value == 0 { start = .arrival }
                        }))
                    }
                }
                if start != .manually {
                    Text("Stopping or losing connection cancels the next route.")
                        .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
                if let error { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }
            }
            .elsepinSettingsScreen().navigationTitle("Next route").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(chosen == nil)
                        .opacity(chosen == nil ? 0.45 : 1)
                }
            }
            .onAppear {
                guard chosen == nil else { return }
                if let existing {
                    chosen = existing.prepared
                    waitSeconds = existing.waitSeconds
                    start = !existing.automatically ? .manually : (existing.waitSeconds > 0 ? .delayed : .arrival)
                } else {
                    nextPlanner.initializeNewRouteIfNeeded(session: session, smooth: session.currentSmoothMovement)
                }
            }
            .onChange(of: start) { _, value in
                if value == .delayed && waitSeconds == 0 { waitSeconds = 60 }
            }
            .sheet(isPresented: $showSearch, onDismiss: {
                if let place = pendingDestination {
                    pendingDestination = nil
                    plan(to: place)
                }
            }) {
                RoutePlaceSearchSheet(title: "Next destination") { place in
                    pendingDestination = place
                    showSearch = false
                }
                .dynamicTypeSize(typeSize)
            }
            .sheet(isPresented: $showPlanner, onDismiss: { nextPlanner.cancel() }) {
                RoutePlannerSheet(nextRouteMode: true, onPrepared: { prepared in
                    chosen = prepared; showPlanner = false
                }).environmentObject(nextPlanner)
            }
        }
    }
    private func plan(to place: RoutePlace) {
        error = nil
        if let chosen { nextPlanner.edit(chosen) }
        // plan sets both endpoints atomically; setOrigin first would start a
        // directions request to the old destination only to cancel it here.
        nextPlanner.plan(to: place, defaultOrigin: startingPlace, mode: nextPlanner.draftMode)
        showPlanner = true
    }
    private func save() {
        guard let chosen else { return }
        let plan = NextRoutePlan(prepared: chosen,
            waitSeconds: start == .delayed ? StopDuration.normalized(waitSeconds) : 0,
            automatically: start != .manually)
        guard plan.begins(at: source) else {
            error = "The next path must begin within 5 metres of this route’s end. Edit its start or choose a matching travel mode."
            return
        }
        onSave(plan); dismiss()
    }
}
