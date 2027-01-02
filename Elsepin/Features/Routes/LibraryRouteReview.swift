import SwiftUI
import MapKit

struct LibraryRouteReview: Identifiable {
    let context: RouteReviewContext
    let prepared: PreparedRoute
    let original: SavedTrip?
    let currentName: String
    let saveImport: ((PreparedRoute) -> String?)?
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
    @State private var saved = false
    @State private var saveError: String?
    @State private var options = false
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
    private var current: String { session.activeRoute?.name ?? review.currentName }
    private var stale: Bool {
        guard let original = review.original else { return false }
        return library.trips.first { $0.id == original.id } != original
    }
    private var unavailable: Bool {
        blocked || stale || review.context != now || session.journey == nil || session.journey?.state == .arrived
    }
    private var status: String {
        if session.journey?.state == .arrived { return "Arrived" }
        if session.routePaused { return "Paused" }
        if session.journey?.state == .waiting { return "Waiting" }
        return session.journey?.state.title ?? "Current route"
    }

    var body: some View {
        routeMap
            .safeAreaInset(edge: .top, spacing: 0) { liveHeader.padding(.horizontal, 16).padding(.top, 6) }
            .safeAreaInset(edge: .bottom, spacing: 0) { tray.padding(.horizontal, 15).padding(.bottom, 12) }
            .background { StopConfirmationHost(pendingStop: $pendingStop) }
            .sheet(isPresented: $options, onDismiss: {
                state.dismissChoices()
                defer { editAfterDismiss = false }
                if editAfterDismiss && !unavailable { edit() }
            }) {
                SwitchRouteChoices(title: route.name, live: current, status: status,
                    moving: session.journey?.state == .moving && !session.routePaused,
                    imported: review.original == nil, jumping: state.pane == .choices(.jump),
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
                    MapPolyline(line).stroke(inspectionInk, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                }
                Annotation("Route start", coordinate: route.origin.coordinate, anchor: .bottom) {
                    Image(systemName: "mappin.circle.fill").font(.system(size: 31))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, inspectionInk.opacity(0.7))
                        .background(.white, in: Circle()).clipShape(Circle())
                }
                Annotation("Finish", coordinate: route.destination.coordinate) {
                    Image(systemName: "flag.checkered").font(.headline).foregroundStyle(.white)
                        .padding(7).background(inspectionInk, in: Circle())
                }
            }
            .mapStyle(.standard(elevation: .flat))
        }
        .id(state.revision)
        .accessibilityLabel("Preview of " + route.name)
        .accessibilityIdentifier("library.review.map")
    }

    private var liveHeader: some View {
        HStack(spacing: 8) {
            Label(current, systemImage: session.routePaused ? "pause.fill" : "location.fill")
                .font(.subheadline.weight(.semibold)).lineLimit(2)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .modifier(InspectionSurface(radius: 24))
                .accessibilityValue(status).accessibilityIdentifier("library.review.current")
            Spacer(minLength: 0)
            StopSpoofingButton(pendingStop: $pendingStop) {
                Label("Stop", systemImage: "stop.fill").font(.subheadline.bold())
                    .foregroundStyle(.red).padding(.horizontal, 14).frame(minHeight: 44)
                    .modifier(InspectionSurface(radius: 24))
            }.accessibilityLabel("Stop current session").accessibilityIdentifier("library.review.stop")
        }
    }

    private var tray: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { details.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(route.name).font(.body.bold()).lineLimit(2)
                            Text("Preview · " + JourneyText.distance(route.track.length))
                                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(details ? 180 : 0))
                    }.contentShape(Rectangle()).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("library.review.steps")
                Button("Edit", action: edit)
                    .font(.subheadline.bold()).foregroundStyle(Color(uiColor: .link))
                    .frame(minWidth: 56, minHeight: 44).modifier(InspectionSurface(radius: 24))
                    .disabled(unavailable).accessibilityIdentifier("library.review.edit")
            }
            if stale { Text("Saved route changed. Reopen it in Library.").font(.footnote) }
            if let save = review.saveImport {
                if saved { Label("Saved to Library", systemImage: "checkmark") }
                else {
                    Button("Save to Library") {
                        guard !saved, !unavailable else { return }
                        saveError = save(state.draft)
                        saved = saveError == nil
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
                        .frame(width: 44, height: 44).modifier(InspectionSurface(radius: 22))
                }.buttonStyle(.plain).accessibilityLabel("Return to current route")
                    .accessibilityIdentifier("library.review.return")
                Button {
                    state.openChoices()
                    options = true
                } label: {
                    Label("Switch", systemImage: "play.fill").font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white).background(inspectionInk, in: RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.plain).disabled(unavailable).opacity(unavailable ? 0.5 : 1)
                    .accessibilityIdentifier("library.review.switch")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
        .modifier(InspectionSurface(radius: 21))
    }
}

private let inspectionInk = Color(red: 0.18, green: 0.23, blue: 0.25)

/// A route-local finish, independent of the map controls preference.
private struct InspectionSurface: ViewModifier {
    let radius: CGFloat
    var sheet = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            if opaque || contrast == .increased {
                shape.fill(Color(uiColor: .secondarySystemBackground))
            } else if #available(iOS 26, *) {
                shape.fill(Color(uiColor: .systemBackground).opacity(sheet ? 0.39 : 0.60))
                    .glassEffect(.clear, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
        .overlay { shape.stroke(.white.opacity(0.62), lineWidth: sheet ? 1.5 : 0.8).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
    }
}

private struct SwitchRouteChoices: View {
    let title: String
    let live: String
    let status: String
    let moving: Bool
    let imported: Bool
    let jumping: Bool
    let cancel: () -> Void
    let edit: () -> Void
    let select: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    headerButton("Cancel", action: cancel)
                    Spacer(minLength: 4)
                    Text("Switch route").font(.title3.bold()).multilineTextAlignment(.center)
                    Spacer(minLength: 4)
                    headerButton("Edit", action: edit).accessibilityIdentifier("library.review.choiceEdit")
                }
                VStack(alignment: .leading, spacing: 3) {
                    Label(imported ? "Imported route" : "Saved route", systemImage: "bookmark")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    Text(moving ? "\(live) keeps moving until you switch." : "\(live) · \(status)")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }.padding(.horizontal, 4)
                VStack(spacing: 0) {
                    choice(false, "Travel to start", "Choose the path, stops and speeds.", "point.topleft.down.curvedto.point.bottomright.up")
                    Divider().padding(.leading, 50)
                    choice(true, "Jump to start", "Move instantly, then follow the route.", "location")
                }.modifier(InspectionSurface(radius: 21))
                // This review stops at Edit. No authority to dispatch a location.
                Button(action: {}) {
                    Text(jumping ? "Switch and travel" : "Plan travel route").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white).background(inspectionInk.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain).disabled(true)
                    .accessibilityHint("Unavailable during route inspection review")
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .modifier(InspectionSurface(radius: 38, sheet: true))
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(374), .large])
        .presentationCornerRadius(38).presentationDragIndicator(.visible)
        .presentationBackground(.clear)
    }

    private func headerButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(text, action: action).font(.body.weight(.medium)).foregroundStyle(Color(uiColor: .link))
            .padding(.horizontal, 14).frame(minWidth: 66, minHeight: 44)
            .modifier(InspectionSurface(radius: 23))
    }

    private func choice(_ jump: Bool, _ name: String, _ subtitle: String, _ icon: String) -> some View {
        Button { select(jump) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.headline)
                    Text(subtitle).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: jumping == jump ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(jumping == jump ? Color.blue : Color.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(minHeight: 70).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(jumping == jump ? .isSelected : [])
        .accessibilityIdentifier(jump ? "library.review.jump" : "library.review.travel")
    }
}
