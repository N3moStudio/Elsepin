import SwiftUI
import MapKit

struct LibraryRouteReview: Identifiable {
    let context: RouteReviewContext
    let prepared: PreparedRoute
    let original: SavedTrip?
    let currentName: String
    let saveImport: ((PreparedRoute, String) -> String?)?
    let id = UUID()
}

/// The review owns a private editor. Only Show route can replace the inspection,
/// and only an explicit import save can write to the Library.
struct LibraryRouteReviewSheet: View {
    let review: LibraryRouteReview
    let now: RouteReviewContext
    let blocked: Bool
    let returnToMap: () -> Void
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var editor = RoutePlanner()
    @State private var state: RouteInspection<PreparedRoute>
    @State private var pendingStop: StopRequest?
    @State private var details = false
    @State private var savedImport: SavedTrip?
    @State private var showImportName = false
    @State private var importName = RouteNameDraft(origin: "", destination: "")
    @State private var namingRevision: UUID?
    @State private var saveError: String?
    @State private var options = false
    @State private var pendingTravel: TravelEntry?
    @State private var travel: TravelEntry?
    @State private var suggestedJoin: TravelEntry?
    @State private var editAfterDismiss = false
    @State private var editTicket: UUID?

    init(review: LibraryRouteReview, now: RouteReviewContext, blocked: Bool,
         returnToMap: @escaping () -> Void) {
        self.review = review
        self.now = now
        self.blocked = blocked
        self.returnToMap = returnToMap
        _state = State(initialValue: RouteInspection(context: review.context,
            savedID: review.original?.id, draft: review.prepared))
    }

    private var route: PlannedRoute { state.draft.route }
    private var current: String {
        if let id = session.activeSavedTripID, let trip = library.trips.first(where: { $0.id == id }) {
            return trip.name
        }
        return session.activeRoute?.name ?? review.currentName
    }
    private var stale: Bool {
        guard let original = review.original ?? savedImport else { return false }
        return library.trips.first { $0.id == original.id } != original
    }
    private var unavailable: Bool {
        blocked || stale || review.context != now || session.journey == nil || session.journey?.state == .arrived
    }
    private var status: String {
        if session.journey?.state == .arrived { return "Arrived" }
        if session.routePaused { return "Paused" }
        if session.journey?.state == .waiting { return "Waiting" }
        if session.journey?.state == .moving { return "Active" }
        return session.journey?.state.title ?? "Current route"
    }

    var body: some View {
        Group {
            if let travel {
                TravelInspection(entry: travel, blocked: unavailable, exit: { self.travel = nil },
                                 returnToMap: returnToMap)
            } else {
                routeMap
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        tray.padding(.horizontal, 15).padding(.bottom, 24).opacity(options ? 0 : 1)
                    }
            }
        }
            .safeAreaInset(edge: .top, spacing: 0) { liveHeader.padding(.horizontal, 16).padding(.top, 6) }
            .fontDesign(.default)
            .onChange(of: unavailable) { _, lost in
                if lost { pendingTravel = nil; options = false }
            }
            .background { StopConfirmationHost(pendingStop: $pendingStop) }
            .sheet(isPresented: $options, onDismiss: {
                state.dismissChoices()
                defer { editAfterDismiss = false; pendingTravel = nil; suggestedJoin = nil }
                guard !unavailable else { return }
                if editAfterDismiss { edit() }
                else if let pendingTravel { travel = pendingTravel }
            }) {
                SwitchRouteChoices(title: route.name, live: current, status: status,
                    moving: session.journey?.state == .moving && !session.routePaused,
                    imported: review.original == nil, jumping: state.pane == .choices(.jump),
                    canJoin: suggestedJoin != nil,
                    canPlan: !unavailable && state.draft.nextRoute == nil && session.nextRoutePlan == nil,
                    plan: { joining in
                        guard !unavailable, state.draft.nextRoute == nil, session.nextRoutePlan == nil else { return }
                        pendingTravel = joining ? suggestedJoin : TravelEntry(startOf: state.draft)
                        options = false
                    },
                    cancel: { options = false },
                    edit: { editAfterDismiss = true; options = false },
                    select: { state.choose($0 ? .jump : .travel) })
            }
            .fullScreenCover(isPresented: $editor.isPresented, onDismiss: {
                state.cancelEdit()
                editTicket = nil
                editor.discardDraft()
            }) {
                if let ticket = editTicket {
                    RoutePlannerSheet(inspecting: true) { prepared in
                        guard state.show(prepared, ticket: ticket, now: now, blocked: unavailable) else { return }
                        details = false
                        saveError = nil
                    }
                    .environmentObject(editor).environmentObject(library)
                    .environment(\.elsepinEditorEmbedded, true)
                }
            }
            .routeNameAlert(isPresented: $showImportName, draft: $importName,
                            canSubmit: !unavailable && namingRevision == state.revision,
                            onCancel: { namingRevision = nil }, onSave: saveImportedRoute)
    }

    private func saveImportedRoute(_ name: String) {
        guard let save = review.saveImport, savedImport == nil, !unavailable,
              namingRevision == state.revision, state.pane == .preview else { return }
        let draft = state.draft
        saveError = save(draft, name)
        guard saveError == nil, let id = library.lastSavedID,
              let trip = library.trips.first(where: { $0.id == id }) else { return }
        // Keep the inspected geometry and editor choices. A newly saved GPX
        // gets its own Library identity and a fresh inspection revision.
        var named = draft.route
        named.name = trip.name
        named.hasExplicitName = true
        let linked = PreparedRoute(directions: draft.directions, route: named, mode: draft.mode,
            speedMPH: draft.speedMPH, smoothMovement: draft.smoothMovement, arrival: draft.arrival,
            editingTripID: trip.id, continuationNote: draft.continuationNote, historyID: draft.historyID,
            nextRoute: draft.nextRoute, waypoints: draft.waypoints, usesStoredPath: draft.usesStoredPath,
            sectionChoices: draft.sectionChoices, pathAlternative: draft.pathAlternative)
        savedImport = trip
        state = RouteInspection(context: review.context, savedID: trip.id, draft: linked)
        namingRevision = nil
    }

    private func edit() {
        guard !unavailable, let ticket = state.beginEdit() else { return }
        editTicket = ticket
        editor.edit(state.draft)
    }

    private var routeMap: some View {
        PreparedRouteMap(route: route) { line in
            Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
                if let line {
                    MapPolyline(line).stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    MapPolyline(line).stroke(inspectionInk, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                }
                Marker("Route start", systemImage: "circle", coordinate: route.origin.coordinate)
                    .tint(.secondary).annotationTitles(.hidden)
                Annotation("Finish", coordinate: route.destination.coordinate) {
                    Image(systemName: "flag.checkered").font(.headline).foregroundStyle(.white)
                        .padding(7).background(inspectionInk, in: Circle())
                        .overlay { Circle().stroke(.white, lineWidth: 2) }
                }.annotationTitles(.hidden)
            }
            .mapStyle(.standard(elevation: .flat))
        }
        .id(state.revision)
        .accessibilityLabel("Preview of " + route.name)
        .accessibilityIdentifier("library.review.map")
    }

    private var liveHeader: some View {
        HStack(spacing: 8) {
            Button(action: returnToMap) {
                HStack(spacing: 6) {
                    Image(systemName: session.routePaused ? "pause.fill" : "figure.walk.motion")
                    Text(current).fontWeight(.semibold).lineLimit(2)
                    Text("· " + status).foregroundStyle(inspectionDetail).lineLimit(1)
                }.font(.subheadline).padding(.horizontal, 14).frame(minHeight: 44)
                    .modifier(InspectionSurface(radius: 24))
            }.buttonStyle(.plain).accessibilityHint("Return to current route")
                .accessibilityIdentifier("library.review.current")
            Spacer(minLength: 0)
            StopSpoofingButton(pendingStop: $pendingStop) {
                Label("Stop", systemImage: "stop.fill").font(.subheadline.bold())
                    .foregroundStyle(.red).padding(.horizontal, 14).frame(minHeight: 44)
                    .modifier(InspectionSurface(radius: 24))
            }.accessibilityLabel("Stop current session").accessibilityIdentifier("library.review.stop")
        }
    }

    private var tray: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { details.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(route.name).font(.body.weight(.heavy)).lineLimit(2)
                            Text("Preview · " + JourneyText.distance(route.track.length))
                                .font(.footnote.weight(.medium)).foregroundStyle(inspectionDetail)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(details ? 180 : 0))
                    }.contentShape(Rectangle()).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("library.review.steps")
                Button(action: edit) {
                    Text("Edit").font(.body.bold()).foregroundStyle(Color(uiColor: .link))
                        .frame(minWidth: 54, minHeight: 36).modifier(InspectionSurface(radius: 19, inset: true))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(unavailable).opacity(unavailable ? 0.5 : 1)
                    .accessibilityIdentifier("library.review.edit")
            }
            if stale { Text("Saved route changed. Reopen it in Library.").font(.footnote) }
            if review.saveImport != nil {
                if savedImport != nil { Label("Saved to Library", systemImage: "checkmark") }
                else {
                    Button("Save to Library") {
                        guard savedImport == nil, !unavailable else { return }
                        if namingRevision != state.revision { importName = route.saveNameDraft() }
                        namingRevision = state.revision
                        showImportName = true
                    }.frame(minHeight: 44).disabled(unavailable).accessibilityIdentifier("library.review.save")
                    if let saveError { Text(saveError).font(.footnote) }
                }
            }
            if details {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if route.instructions.isEmpty { Text("No directions supplied.") }
                        ForEach(route.instructions) { step in Text(step.text).fixedSize(horizontal: false, vertical: true) }
                    }.frame(maxWidth: .infinity, alignment: .leading).font(.subheadline)
                }.frame(maxHeight: 155)
            }
            HStack(spacing: 10) {
                Button(action: returnToMap) {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(.primary)
                        .frame(width: 36, height: 36).modifier(InspectionSurface(radius: 18, inset: true))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Return to current route")
                    .accessibilityIdentifier("library.review.return")
                Button {
                    suggestedJoin = session.nextRoutePlan == nil ? TravelEntry.suggestion(for: state.draft) : nil
                    state.openChoices()
                    options = true
                } label: {
                    Label("Switch", systemImage: "play.fill").font(.body.bold())
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(.white).background(inspectionInk, in: RoundedRectangle(cornerRadius: 11))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(unavailable).opacity(unavailable ? 0.5 : 1)
                    .accessibilityIdentifier("library.review.switch")
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 1)
        .modifier(InspectionSurface(radius: 18))
    }
}

let inspectionInk = Color(red: 0.18, green: 0.23, blue: 0.25)

let inspectionDetail = Color(uiColor: .label).opacity(0.83)

// A single specular edge belongs to the outer surface. Inset controls
// only tint the existing material so the map is sampled once.
private let inspectionEdge = LinearGradient(
    colors: [.white.opacity(0.98), .white.opacity(0.23), .white.opacity(0.82),
             .white.opacity(0.26), .white.opacity(0.94)],
    startPoint: .topLeading, endPoint: .bottomTrailing)

/// A route-local finish, independent of the map controls preference.
struct InspectionSurface: ViewModifier {
    let radius: CGFloat
    var inset = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            if opaque || contrast == .increased {
                shape.fill(Color(uiColor: .secondarySystemBackground))
            } else if inset {
                shape.fill(Color(uiColor: .systemBackground).opacity(0.66))
            } else if #available(iOS 26, *) {
                shape.fill(Color(uiColor: .systemBackground).opacity(0.47))
                    .glassEffect(.clear, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
        .overlay { shape.strokeBorder(inspectionEdge, lineWidth: inset ? 0.9 : 1.4).allowsHitTesting(false) }
        .shadow(color: .black.opacity(inset ? 0.05 : 0.10), radius: inset ? 2 : 5, y: inset ? 1 : 2)
    }
}

private struct SwitchRouteChoices: View {
    let title: String
    let live: String
    let status: String
    let moving: Bool
    let imported: Bool
    let jumping: Bool
    let canJoin: Bool
    let canPlan: Bool
    let plan: (Bool) -> Void
    let cancel: () -> Void
    let edit: () -> Void
    let select: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var joining = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .footnote) private var detailSize: CGFloat = 13

    var body: some View {
        VStack(spacing: 12) {
            // The native sheet owns a drag on its fixed header, even if the
            // option list has scrolled to accommodate a long imported name.
            HStack {
                headerButton("Cancel", action: cancel)
                    .frame(minWidth: 78, alignment: .leading)
                Spacer(minLength: 4)
                Text("Switch route").font(.headline.weight(.heavy)).multilineTextAlignment(.center)
                Spacer(minLength: 4)
                headerButton("Edit", action: edit)
                    .frame(minWidth: 78, alignment: .trailing)
                    .accessibilityIdentifier("library.review.choiceEdit")
            }
            .padding(.horizontal, 18).padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: "bookmark").accessibilityHidden(true)
                            Text(imported ? "Imported route" : "Saved route")
                        }.font(.footnote.weight(.semibold)).foregroundStyle(inspectionDetail)
                        Text(title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                        Text(moving ? "\(live) keeps moving until you switch." : "\(live) · \(status)")
                            .font(.system(size: detailSize)).fixedSize(horizontal: false, vertical: true)
                    }.padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        choice(false, "Travel to start", "Choose the path, stops and speeds.")
                        Divider().padding(.leading, 50)
                        choice(true, "Jump to start", "Move instantly, then follow the route.")
                        if canJoin {
                            Divider().padding(.leading, 50)
                            choice(false, "Join partway", "Travel to a point along the route.", join: true)
                        }
                    }.modifier(InspectionSurface(radius: 21, inset: true))
                    if !canPlan {
                        Text("Check the current trip and its next route before planning a switch.")
                            .font(.footnote).fixedSize(horizontal: false, vertical: true)
                    }
                    // Only navigation into a draft is enabled. No dispatch from this sheet.
                    Button {
                        guard canPlan, !jumping else { return }
                        plan(joining)
                    } label: {
                        Text(jumping ? "Switch and travel" : joining ? "Choose join point" : "Plan travel route").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                    }
                        .buttonStyle(TravelActionStyle(radius: 16)).disabled(jumping || !canPlan)
                        .accessibilityIdentifier("library.review.action")
                        .accessibilityHint(jumping ? "Movement is unavailable during review" : "Create a separate travel plan")
                }
                .padding(.horizontal, 18).padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationContentInteraction(.resizes)
        .ignoresSafeArea(.container, edges: .bottom)
        .fontDesign(.rounded)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(canJoin ? 416 : 349), .large])
        .presentationCornerRadius(40).presentationDragIndicator(.visible)
        .presentationBackground(.clear)
        .background {
            // The sheet owns the entire background, including the bottom safe area.
            // Putting a second glass panel behind the scroll view creates a false edge.
            let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)
            Group {
                if opaque || contrast == .increased {
                    shape.fill(Color(uiColor: .secondarySystemBackground))
                } else {
                    // Keep the route visible under the sheet. A second glass
                    // effect here compounds the blur of the iOS presentation.
                    let tint = Color(uiColor: .systemBackground)
                    shape.fill(.ultraThinMaterial).opacity(0.56)
                        .overlay {
                            shape.fill(LinearGradient(
                                colors: [tint.opacity(0.48), tint.opacity(0.27), tint.opacity(0.38)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                }
            }
            .overlay { shape.strokeBorder(inspectionEdge, lineWidth: 2) }
            .ignoresSafeArea()
        }
    }

    private func headerButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(text, action: action).font(.body.weight(.medium)).foregroundStyle(Color(uiColor: .link))
            .padding(.horizontal, 12).frame(minWidth: 61, minHeight: 44)
            .modifier(InspectionSurface(radius: 23, inset: true))
    }

    private func choice(_ jump: Bool, _ name: String, _ subtitle: String, join: Bool = false) -> some View {
        let selected = join ? joining : !joining && jumping == jump
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0.08)) {
                joining = join
                select(jump)
            }
        } label: {
            HStack(spacing: 12) {
                Group {
                    if join { Image(systemName: "arrow.turn.up.right").rotationEffect(.degrees(-90)).font(.title3.weight(.medium)) }
                    else if jump { Image(systemName: "location").font(.title3.weight(.medium)) }
                    else { TravelLine().stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round)).frame(width: 20, height: 18) }
                }
                .foregroundStyle(inspectionDetail).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.callout.weight(.semibold))
                    Text(subtitle).font(.system(size: detailSize)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Group {
                    if selected {
                        Circle().fill(Color.blue)
                            .overlay { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                    } else {
                        Circle().strokeBorder(.secondary, lineWidth: 1.5)
                    }
                }.frame(width: 20, height: 20).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(minHeight: 67).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(join ? "library.review.join" : jump ? "library.review.jump" : "library.review.travel")
    }
}

/// Two turns distinguish planning an approach from a direct jump.
private struct TravelLine: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = h / 6
        var path = Path()
        path.addEllipse(in: CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r))
        path.move(to: CGPoint(x: 2 * r, y: r))
        path.addArc(center: CGPoint(x: w - 2 * r, y: 2 * r), radius: r,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addArc(center: CGPoint(x: 2 * r, y: 4 * r), radius: r,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: w - 2 * r, y: 5 * r))
        path.addEllipse(in: CGRect(x: w - 2 * r, y: 4 * r, width: 2 * r, height: 2 * r))
        return path
    }
}
