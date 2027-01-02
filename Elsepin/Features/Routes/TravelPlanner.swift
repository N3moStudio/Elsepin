import SwiftUI
import MapKit

/// This sheet builds only the approach. Its copied target has no access to
/// the live planner, saved trip or the session's movement authorization.
struct TravelPlanner: View {
    let entry: TravelEntry
    let existing: TravelRouteDraft?
    let blocked: Bool
    let changePoint: () -> Void
    let show: (TravelRouteDraft, PreparedRoute) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @State private var draft: TravelRouteDraft?
    @State private var attempt = 0
    @State private var failure: String?
    @State private var pendingStop: StopRequest?

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    TravelPlanEditor(entry: entry, draft: draft, changePoint: changePoint, show: show)
                } else if let failure {
                    ContentUnavailableView {
                        Label("Can’t plan this route", systemImage: "map")
                    } description: { Text(failure) } actions: {
                        Button("Try again") { attempt += 1 }.buttonStyle(.bordered)
                        if entry.point != nil { Button("Change point", action: changePoint) }
                    }
                } else { ProgressView("Planning travel route…") }
            }
            .navigationTitle("Plan travel route").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Back").accessibilityIdentifier("travel.plan.back")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    StopSpoofingButton(pendingStop: $pendingStop) {
                        Image(systemName: "stop.fill").foregroundStyle(.red)
                    }.accessibilityLabel("Stop current session").accessibilityIdentifier("travel.plan.stop")
                }
            }
        }
        .background { StopConfirmationHost(pendingStop: $pendingStop) }
        .task(id: attempt) { await plan() }
        .fontDesign(.default)
    }

    private func plan() async {
        guard !blocked else { return }
        if let existing { draft = existing; return }
        failure = nil
        guard session.lastConfirmedAt != nil, let position = session.simulated else {
            failure = "Wait for a confirmed position, then try again."
            return
        }
        let movement = RouteLegChoice(mode: session.travelMode, speedMPH: session.plannedSpeedMPH(for: session.travelMode))
        let walking = AppDataWorkspace.defaults.bool(forKey: "locus.preferWalkingPaths")
        do {
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if ValidationFixture.enabled && ValidationFixture.scenario == "route-identity-travel" {
                draft = try await TravelRouteDraft.plan(from: RoutePoint(position), to: entry.target,
                    movement: movement, automatically: true, smoothMovement: false,
                    preferWalkingPaths: walking, build: ValidationFixture.travelDirections)
                return
            }
            #endif
            let result = try await TravelRouteDraft.plan(from: RoutePoint(position), to: entry.target,
                movement: movement, automatically: true, smoothMovement: session.smoothMovement,
                preferWalkingPaths: walking)
            try Task.checkCancellation()
            draft = result
        } catch is CancellationError { }
        catch {
            failure = "No usable path from your current position. Your current route is unchanged."
        }
    }
}

private struct TravelPlanEditor: View {
    let entry: TravelEntry
    let draft: TravelRouteDraft
    let changePoint: () -> Void
    let show: (TravelRouteDraft, PreparedRoute) -> Void
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @State private var snapshot: TravelDraft<PlannedRoute>
    @State private var automatic: Bool
    @State private var preview: PreparedRoute?
    @StateObject private var waitEditor: TravelStopWorkspace
    @State private var add = false
    @State private var leg: Leg?
    @State private var order: [RouteStop]?
    @State private var failure: String?
    @State private var proposed: UUID?
    @State private var routing: UUID?

    private struct Leg: Identifiable {
        let id: UUID
        let title: String
        let choice: RouteLegChoice
    }

    init(entry: TravelEntry, draft: TravelRouteDraft, changePoint: @escaping () -> Void,
         show: @escaping (TravelRouteDraft, PreparedRoute) -> Void) {
        self.entry = entry
        self.draft = draft
        self.changePoint = changePoint
        self.show = show
        _waitEditor = StateObject(wrappedValue: TravelStopWorkspace(draft, skipped: entry.skipped))
        _snapshot = State(initialValue: draft.editor.reviewed)
        _automatic = State(initialValue: draft.automatically)
        _preview = State(initialValue: try? draft.preview())
    }

    private var stops: [RouteStop] { snapshot.path.stops }
    private var endpoint: String { entry.point == nil ? "Route start" : "Join point" }
    private var stale: Bool {
        guard let position = session.simulated else { return true }
        return snapshot.origin.distance(to: RoutePoint(position)) > 5
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if stops.isEmpty { overview }
                    destinations
                    arrival
                    if stale, let coordinate = session.simulated {
                        Button {
                            modify { try $0.proposeRefresh(from: RoutePoint(coordinate)) }
                        } label: { Label("Refresh from current position", systemImage: "arrow.clockwise") }
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                            .accessibilityIdentifier("travel.plan.refresh")
                    }
                }.frame(maxWidth: 600).padding(.horizontal, 18).padding(.vertical, 12)
            }
            Button {
                do { show(draft, try draft.preview()) }
                catch { failure = "Review your stops before showing the route." }
            } label: {
                Label("Show route", systemImage: "map").font(.body.bold())
                    .frame(maxWidth: 560, minHeight: 44)
                    .foregroundStyle(.white).background(inspectionInk, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).padding(10).modifier(InspectionSurface(radius: 21))
                .padding(.horizontal, 16).padding(.bottom, 8).accessibilityIdentifier("travel.plan.show")
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .disabled(routing != nil)
        .overlay {
            if let routing {
                VStack {
                    ProgressView("Updating route…")
                    Button("Cancel") { draft.editor.cancel(routing); self.routing = nil }
                }.padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            }
        }
        .fullScreenCover(isPresented: $add) {
            TravelStopPicker(draft: draft, currentPosition: session.simulated ?? snapshot.origin.coordinate,
                             skipped: entry.skipped, onReview: sync)
        }
        .sheet(isPresented: $waitEditor.showsWait, onDismiss: {
            draft.editor.cancelWait()
            do { try draft.editor.reviewStops(); sync() } catch { report(error) }
        }) {
            TravelStopWait(workspace: waitEditor)
        }
        .sheet(item: $leg) { leg in
            RouteSectionChoiceSheet(title: "To " + leg.title, choice: leg.choice, keepsExactPath: true,
                                    pathFamily: "Current path", exceedsDirectionsStopLimit: stops.count > 8) { choice, path in
                modify { try $0.setLeg(choice, to: leg.id, path: path) }
            }.environment(\.elsepinEditorEmbedded, false)
        }
        .sheet(isPresented: Binding(get: { order != nil }, set: { if !$0 { order = nil } })) {
            reorder
        }
        .alert("Update directions?", isPresented: Binding(get: { proposed != nil }, set: { _ in })) {
            Button("Cancel", role: .cancel) {
                if let proposed { draft.editor.cancel(proposed) }
                proposed = nil
            }
            Button("Update route") { routing = proposed; proposed = nil }
        } message: { Text("Recalculate the travel path. Your current route will keep its place.") }
        .alert("Couldn’t update route", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .task(id: routing) {
            guard let routing else { return }
            defer { if self.routing == routing { self.routing = nil } }
            do {
                try await draft.confirmDirections(routing)
                try Task.checkCancellation()
                try draft.editor.reviewStops()
                sync()
            } catch is CancellationError { draft.editor.cancel(routing) }
            catch { if self.routing == routing { report(error) } }
        }
        .onDisappear {
            if let proposed { draft.editor.cancel(proposed) }
            if let routing { draft.editor.cancel(routing) }
        }
    }

    @ViewBuilder private var overview: some View {
        HStack {
            Text("Route preview").font(.subheadline.bold()).padding(.leading, 12)
            Spacer()
            if entry.point != nil {
                Button(action: changePoint) { Label("Change point", systemImage: "scope") }
                    .font(.footnote.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .accessibilityIdentifier("travel.plan.change")
            }
        }
        TravelOverviewMap(entry: entry, approach: preview, compact: true)
            .frame(height: 161).clipShape(RoundedRectangle(cornerRadius: 22))
            .accessibilityLabel("Travel route to " + entry.target.route.name)
    }

    @ViewBuilder private var destinations: some View {
        HStack {
            Text("Stops").font(.subheadline.bold())
            Spacer()
            if stops.count > 1 {
                Button("Reorder") { order = stops }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }.padding(.horizontal, 12)
        VStack(alignment: .leading, spacing: 0) {
            waypoint("S", "Start", "Current position")
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                let label = stop.name.isEmpty ? "Stop \(index + 1)" : stop.name
                movement(stop.id, label)
                HStack {
                    waypoint("\(index + 1)", "Stop \(index + 1)", label)
                    Spacer()
                    Menu {
                        Button("Remove stop", role: .destructive) { modify { try $0.remove(stop.id) } }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel("Options for " + label)
                }
                Button {
                    do {
                        try draft.editor.select(stop.id)
                        try draft.editor.beginWait()
                        waitEditor.showsWait = true
                    } catch { report(error) }
                } label: {
                    Label(stop.waitSeconds > 0 ? "Wait " + StopDuration.label(stop.waitSeconds) : "Pass through",
                          systemImage: "clock")
                    Image(systemName: "chevron.right").font(.caption)
                }.font(.subheadline).padding(.leading, 38).frame(minHeight: 44)
                    .accessibilityIdentifier("travel.plan.wait.\(index + 1)")
            }
            movement(RouteLegChoice.destinationID, endpoint)
            if let point = entry.point {
                waypoint("F", "Join " + entry.target.route.name, JourneyText.distance(point.metres) + " from the start")
            } else {
                waypoint("F", "Route start", entry.target.route.origin.name)
            }
            Divider().padding(.vertical, 3)
            Button { add = true } label: {
                Label("Add stop", systemImage: "plus.circle").font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.accessibilityIdentifier("travel.plan.add")
        }.buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 5)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
    }

    private func waypoint(_ mark: String, _ subtitle: String, _ title: String) -> some View {
        HStack(spacing: 10) {
            Text(mark).font(.caption.bold()).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(inspectionInk, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                Text(title).font(.body.bold()).lineLimit(2)
            }
        }.frame(minHeight: 40)
    }

    private func movement(_ id: UUID, _ title: String) -> some View {
        let choice = snapshot.choices[id] ?? snapshot.fallback
        return Button { leg = Leg(id: id, title: title, choice: choice) } label: {
            HStack(spacing: 6) {
                Rectangle().fill(.tertiary).frame(width: 2, height: 32).padding(.horizontal, 12)
                Label(choice.mode.title + " · " + preferences.speedUnit.formatted(mph: choice.speedMPH),
                      systemImage: choice.mode.icon).foregroundStyle(Color.primary.opacity(0.78))
                Spacer(minLength: 2)
                Text("Mode & speed").fontWeight(.semibold)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.secondary)
            }.font(.footnote).frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityIdentifier("travel.plan.leg")
    }

    @ViewBuilder private var arrival: some View {
        Text("After arrival").font(.subheadline.bold()).padding(.leading, 12)
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Next route · " + JourneyText.distance(entry.target.route.track.length) + " left")
                    .font(.caption).foregroundStyle(.secondary)
                Text(entry.target.route.name).font(.body.bold()).lineLimit(2)
            }
            Spacer()
            Picker("Next route", selection: $automatic) {
                Text("On arrival").tag(true)
                Text("Manually").tag(false)
            }.labelsHidden().pickerStyle(.menu).tint(.primary).font(.subheadline.bold())
                .background(Color.secondary.opacity(0.09), in: Capsule())
                .accessibilityIdentifier("travel.plan.departure")
                .onChange(of: automatic) { _, value in draft.automatically = value; sync() }
        }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground),
                                  in: RoundedRectangle(cornerRadius: 24))
        ForEach(entry.whole.route.stops) { stop in
            Text((stop.name.isEmpty ? "Stop" : stop.name) + " · " + entry.stopText(stop, approach: nil))
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 14)
        }
    }

    private var reorder: some View {
        NavigationStack {
            List {
                ForEach(order ?? []) { stop in
                    Text(stop.name.isEmpty ? "Stop " + String((stops.firstIndex(of: stop) ?? 0) + 1) : stop.name)
                }.onMove { from, to in order?.move(fromOffsets: from, toOffset: to) }
            }.environment(\.editMode, .constant(.active))
                .navigationTitle("Reorder stops").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { order = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let ids = (order ?? []).map(\.id)
                            order = nil
                            if ids != stops.map(\.id) { modify { try $0.proposeOrder(ids) } }
                        }
                    }
                }
        }.presentationDetents([.medium, .large])
    }

    private func sync() {
        snapshot = draft.editor.reviewed
        preview = try? draft.preview()
    }
    private func modify(_ action: (inout TravelStopEditor<PlannedRoute>) throws -> Void) {
        do {
            try action(&draft.editor)
            if let request = draft.editor.proposal { proposed = request.id }
            else { try draft.editor.reviewStops(); sync() }
        } catch { report(error) }
    }
    private func report(_ error: Error) {
        draft.editor.discardMapEdits()
        failure = error as? TravelEditError == .directionsLimit
            ? "New directions support up to 8 stops. Keep this path or remove a stop."
            : "Your previous plan is unchanged. Try again or choose another path."
    }
}
