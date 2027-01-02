import SwiftUI
import MapKit

/// The whole inspection and the retained part are separate immutable values.
/// Moving the live pin must never slide the selected point along this route.
struct TravelEntry {
    let whole: PreparedRoute
    let target: PreparedRoute
    let matcher: RouteJoinMatcher?
    let point: RouteJoinPoint?
    let skipped: [CLLocationCoordinate2D]

    init(startOf route: PreparedRoute) {
        whole = route
        target = route
        matcher = nil
        point = nil
        skipped = []
    }

    init?(whole: PreparedRoute, matcher: RouteJoinMatcher, point: RouteJoinPoint) {
        guard let suffix = whole.joined(at: point) else { return nil }
        self.whole = whole
        self.target = suffix
        self.matcher = matcher
        self.point = point
        let count = whole.route.track.firstVertex(after: point.metres)
        skipped = whole.route.track.points.prefix(count).map(\.coordinate) + [point.point.coordinate]
    }

    /// A sample must be unambiguous and have a valid suffix. Prefer an entry
    /// before the first scheduled wait. Nothing here selects a live destination.
    @MainActor static func suggestion(for route: PreparedRoute) -> Self? {
        guard route.nextRoute == nil, route.route.track.length > 10 else { return nil }
        let matcher = route.route.joinMatcher()
        let length = matcher.track.length
        let first = route.route.stops.first?.metres ?? length
        let candidates = [min(length * 0.4, first * 0.8), length * 0.25, length * 0.6, length * 0.8, length / 2]
        for metres in candidates {
            guard let point = matcher.point(near: matcher.track.point(at: metres), tolerance: 2),
                  let entry = Self(whole: route, matcher: matcher, point: point) else { continue }
            return entry
        }
        return nil
    }

    func stopText(_ stop: RouteStop, approach: Double?) -> String {
        switch target.joinVisit(for: stop, approachSeconds: approach) {
        case .skipped: return "Skipped · No wait"
        case let .upcoming(seconds, wait):
            let waiting = wait == 0 ? "Pass through" : StopDuration.label(wait) + " wait"
            guard let seconds else { return waiting }
            let away = seconds < 60 ? "<1 min" : "\(Int(ceil(seconds / 60))) min"
            return away + " away · " + waiting
        case nil: return "Time unavailable"
        }
    }
}

struct TravelInspection: View {
    @EnvironmentObject private var session: SpoofSession
    @State var entry: TravelEntry
    let blocked: Bool
    let exit: () -> Void
    let returnToMap: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var planner = false
    @State private var approach: PreparedRoute?
    @State private var draft: TravelRouteDraft?
    @State private var checkpoint: TravelStopEditor<PlannedRoute>?
    @State private var previousDeparture = true
    @State private var proposedJoin: TravelEntry?
    @State private var input = TravelMapInput()
    @State private var notice: String?
    @State private var planningStart = false

    private var picking: Bool { approach == nil && entry.point != nil }
    private var step: Double { min(80, max(5, entry.whole.route.track.length / 20)) }

    var body: some View {
        MapReader { proxy in
            TravelOverviewMap(entry: entry, approach: approach, candidate: input.candidate, compact: false,
                              currentPosition: picking ? session.simulated : nil)
                .gesture(JoinHold(enabled: picking && !blocked && !planner) { event, location in
                    hold(event, at: location, proxy: proxy)
                })
                .accessibilityIdentifier("travel.map")
        }
        .safeAreaInset(edge: .top, spacing: 4) {
            if picking || notice != nil || blocked {
                Text(blocked ? "This route has changed. Return to the map." :
                    notice ?? "Hold the route to move the marker")
                    .font(.footnote.weight(.medium)).multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .modifier(InspectionSurface(radius: 20)).padding(.top, 8)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            controls.padding(.horizontal, 15).padding(.bottom, 24)
        }
        .onAppear {
            if entry.point != nil { input.enter(.join) }
            else if approach == nil { planningStart = true; planner = true }
        }
        .onDisappear { input.leave() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { input.cameraGesture(); _ = input.end() }
        }
        .onChange(of: blocked) { _, value in
            if value { planner = false; input.leave() }
        }
        .alert("Change join point?", isPresented: Binding(get: { proposedJoin != nil }, set: { _ in })) {
            Button("Keep plan", role: .cancel) { proposedJoin = nil }
            Button("Change point", role: .destructive) {
                if let proposedJoin { apply(proposedJoin) }
                proposedJoin = nil
            }
        } message: {
            Text("The travel path and its stops will be replaced. The saved route stays the same.")
        }
        .sheet(isPresented: $planner, onDismiss: {
            if let checkpoint {
                draft?.editor = checkpoint
                draft?.automatically = previousDeparture
                self.checkpoint = nil
            }
            if planningStart && approach == nil { exit() }
            if picking { input.enter(.join) }
        }) {
            TravelPlanner(entry: entry, existing: draft, blocked: blocked, changePoint: {
                approach = nil
                planner = false
            }, show: { draft, preview in
                guard !blocked else { return }
                checkpoint = nil
                self.draft = draft
                self.approach = preview
                notice = nil
                input.leave()
                planner = false
            })
            .presentationDetents([.large]).presentationCornerRadius(36)
        }
    }

    private func hold(_ event: UIGestureRecognizer.State, at location: CGPoint, proxy: MapProxy) {
        guard picking, !blocked, let matcher = entry.matcher else { return }
        switch event {
        case .began: input.begin(); input.hold()
        case .changed, .ended: break
        default: input.cameraGesture(); _ = input.end(); return
        }
        if let coordinate = proxy.convert(location, from: .local),
           let edge = proxy.convert(CGPoint(x: location.x + 24, y: location.y), from: .local) {
            let query = RoutePoint(coordinate)
            input.refine(query, on: matcher, tolerance: query.distance(to: RoutePoint(edge)))
        } else { input.cameraGesture() }
        if event == .ended {
            if case .setJoin(let point) = input.end() { set(point) }
            else { notice = "Hold closer to a single section of the route." }
        }
    }

    private func set(_ point: RouteJoinPoint) {
        guard let matcher = entry.matcher, let updated = TravelEntry(whole: entry.whole, matcher: matcher, point: point)
        else { notice = "Choose a different point on this route."; return }
        guard entry.point != point else { notice = nil; return }
        if let draft, !draft.editor.reviewed.path.stops.isEmpty {
            proposedJoin = updated
        } else { apply(updated) }
    }

    private func apply(_ updated: TravelEntry) {
        entry = updated
        draft = nil
        notice = nil
    }

    private func arrow(_ direction: Double) -> some View {
        let point = entry.point.flatMap { entry.matcher?.adjusting($0, by: direction * step) }
        return Button { if let point { set(point) } } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.body.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .foregroundStyle(Color(uiColor: .link)).disabled(point == nil || blocked)
        .opacity(point == nil ? 0.35 : 1)
        .accessibilityLabel(direction < 0 ? "Join earlier" : "Join later")
        .accessibilityIdentifier(direction < 0 ? "travel.earlier" : "travel.later")
    }

    private var controls: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(picking ? "Choose join point" : entry.target.route.name)
                        .font(.body.bold()).lineLimit(2)
                    Text(summary).font(.footnote.weight(.medium)).foregroundStyle(inspectionDetail)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if picking {
                    HStack(spacing: 0) { arrow(-1); arrow(1) }
                        .modifier(InspectionSurface(radius: 24, inset: true))
                } else {
                    Button("Edit") {
                        checkpoint = draft?.editor
                        previousDeparture = draft?.automatically ?? true
                        planner = true
                    }
                        .font(.body.bold()).foregroundStyle(Color(uiColor: .link))
                        .frame(minWidth: 60, minHeight: 44)
                        .modifier(InspectionSurface(radius: 22, inset: true))
                        .accessibilityIdentifier("travel.edit").disabled(blocked)
                }
            }.frame(minHeight: 46)
            HStack(spacing: 9) {
                Button {
                    if blocked || approach != nil { returnToMap() } else { exit() }
                } label: {
                    Image(systemName: approach == nil ? "chevron.left" : "xmark")
                        .frame(width: 36, height: 36).modifier(InspectionSurface(radius: 18, inset: true))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(approach == nil ? "Back to route preview" : "Return to current route")
                    .accessibilityIdentifier("travel.close")
                // A presentation-only preview must never acquire a live switch ticket.
                Button {
                    if approach == nil && !blocked { planner = true }
                } label: {
                    Label(approach == nil ? "Plan travel route" : "Start travel route",
                          systemImage: approach == nil ? "map" : "play.fill")
                        .font(.body.bold()).frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(.white)
                }.buttonStyle(TravelActionStyle(radius: 11))
                    .disabled(approach != nil || blocked)
                    .accessibilityHint(approach != nil ? "Movement is unavailable during review" : "")
                    .accessibilityIdentifier(approach == nil ? "travel.plan" : "travel.start")
            }
        }.buttonStyle(.plain).padding(.horizontal, 14).padding(.bottom, 1)
            .modifier(InspectionSurface(radius: 18))
    }

    private var summary: String {
        let length = JourneyText.distance(entry.target.route.track.length)
        if let approach {
            return (approach.nextRoute?.automatically == true ? "Starts on arrival" : "Start manually") + " · " + length + " left"
        }
        guard let point = entry.point else { return "Travel to start" }
        return "Skip " + JourneyText.distance(point.metres) + " · Follow " + length
    }
}

private struct JoinHold: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let update: (UIGestureRecognizer.State, CGPoint) -> Void
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let gesture = UILongPressGestureRecognizer()
        gesture.minimumPressDuration = 0.35
        gesture.allowableMovement = 12
        gesture.numberOfTouchesRequired = 1
        gesture.isEnabled = enabled
        return gesture
    }
    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
    }
    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        update(recognizer.numberOfTouches > 1 ? .cancelled : recognizer.state, context.converter.location(in: .local))
    }
}

/// Keep a disabled preview action legible against a busy map.
struct TravelActionStyle: ButtonStyle {
    let radius: CGFloat
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(inspectionInk, in: RoundedRectangle(cornerRadius: radius))
            .opacity(!enabled ? 0.78 : configuration.isPressed ? 0.82 : 1)
            .frame(minHeight: 44)
    }
}
