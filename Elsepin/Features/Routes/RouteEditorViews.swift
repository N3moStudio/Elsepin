import Foundation
import MapKit
import SwiftUI
import UIKit

/// The markers and controls can render immediately while a cold route prepares
/// its line. A warm route shares the planner's exact MapKit polyline.
struct PreparedRouteMap<Content: View>: View {
    let route: PlannedRoute
    let onReady: ((MKPolyline) -> Void)?
    let content: (MKPolyline?) -> Content
    @State private var loaded: (id: UUID, line: MKPolyline)?

    init(route: PlannedRoute, onReady: ((MKPolyline) -> Void)? = nil, @ViewBuilder content: @escaping (MKPolyline?) -> Content) {
        self.route = route
        self.onReady = onReady
        self.content = content
    }

    var body: some View {
        content(loaded?.id == route.id ? loaded?.line : route.preparedMapPolyline)
            .task(id: route.id) {
                guard let line = await route.prepareMapPolyline(), !Task.isCancelled else { return }
                loaded = (route.id, line)
                onReady?(line)
            }
    }
}

/// Receives an immutable route and local playback settings only. No session,
/// pairing store, location service, or location-write callback is available here.
struct RoutePracticeSheet: View {
    let route: PlannedRoute
    let mode: TravelMode
    let speed: Double
    let smooth: Bool
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var preview = RouteRehearsal()
    @State private var curve: PracticeCurve?
    @State private var showDetails = false
    private var shouldPlay: Bool { scenePhase == .active && preview.isPlaying }

    var body: some View {
        ElsepinEditorContainer {
            ScrollView {
            VStack(spacing: 16) {
                PreparedRouteMap(route: route) { line in
                    Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
                        if let line { MapPolyline(line).stroke(ElsepinTheme.accent, lineWidth: 5) }
                        Marker("Start", systemImage: "circle", coordinate: route.origin.coordinate).tint(.secondary)
                        Marker("Finish", systemImage: "flag.checkered", coordinate: route.destination.coordinate).tint(.secondary)
                        ForEach(route.stops) { stop in
                            Marker(stop.name, systemImage: "pause.circle", coordinate: route.track.point(at: stop.metres).coordinate).tint(.orange)
                        }
                        Annotation("Preview dot", coordinate: route.track.point(at: preview.metres).coordinate) {
                            Image(systemName: currentMode.icon).font(.headline).foregroundStyle(.white)
                                .frame(width: 36, height: 36).background(.orange, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 3))
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat)).mapControlVisibility(.hidden)
                .frame(height: typeSize.isAccessibilitySize ? 220 : 356)
                .clipShape(RoundedRectangle(cornerRadius: 18)).padding(.horizontal)
                .accessibilityLabel("Route preview with an orange dot")
                if let curve { controls(curve).padding(.horizontal) }
                else { ProgressView("Preparing preview…") }
            }
            .padding(.bottom)
            }
            .elsepinScreen().loggedNavigationTitle("Route preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: route.id) {
                let profile = route.timingCache.profile(routeID: route.id, track: route.track, mode: mode,
                    speed: route.driveSpeed(fallback: speed, mode: mode), smooth: smooth,
                    stops: route.playbackStops, sections: route.movementSections, limits: route.appliedRoadLimits,
                    pace: route.traffic?.pace)
                curve = PracticeCurve(timing: profile, length: route.track.length)
            }
            .task(id: shouldPlay) {
                guard shouldPlay, let curve else { return }
                var last = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    if shouldPlay {
                        preview.advance(seconds: now - last, length: route.track.length, speed: speed,
                                        sections: route.movementSections, stops: route.playbackStops,
                                        mode: mode, limits: route.appliedRoadLimits, timing: curve.timing)
                    }
                    last = now
                }
            }
            .onChange(of: scenePhase) { _, value in if value != .active { preview.isPlaying = false } }
            .onDisappear { preview.isPlaying = false }
        }
    }
    private var currentMode: TravelMode {
        RouteTravelSection.current(in: route.travelSections, at: preview.metres)?.mode ?? mode
    }
    private func controls(_ curve: PracticeCurve) -> some View {
        VStack(spacing: 10) {
            let pace = curve.timing.previewPace(at: preview.metres)
            let waiting = route.playbackStops.first { $0.id == preview.waitingID }
            let mph = waiting == nil ? SpeedConversion.mph(metresPerSecond: pace.speed) : 0
            HStack {
                Text(preferences.speedUnit.formatted(mph: mph))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .accessibilityIdentifier("route.preview.speed")
                Spacer()
                Text(waiting?.name ?? (preview.metres == 0 && !preview.isPlaying ? "Ready" : curve.label(for: pace.state)))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("route.preview.phase")
            }
            Slider(value: Binding(get: { preview.metres }, set: {
                preview.seek(to: $0, length: route.track.length, stops: route.playbackStops)
            }), in: 0...max(1, route.track.length))
                .tint(.orange)
                .accessibilityLabel("Preview position")
                .accessibilityValue(JourneyText.distance(preview.metres) + " from start")
            HStack {
                if let traffic = route.traffic {
                    Text("\(traffic.pace.level.title) · Simulated traffic")
                } else {
                    Text(currentMode.title)
                }
                Spacer()
                Text("\(JourneyText.distance(preview.metres)) of \(JourneyText.distance(route.track.length))")
            }.font(.caption).foregroundStyle(.secondary)
            if preview.waitingID != nil {
                HStack {
                    Text("\(StopDuration.formatted(ceil(preview.waitingSeconds))) remaining").font(.caption)
                    Spacer()
                    Button { preview.skipWait() } label: {
                        Text("Skip wait").padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 12) {
                Button {
                    if preview.metres >= route.track.length && preview.waitingID == nil {
                        let rate = preview.rate
                        preview.reset()
                        preview.rate = rate
                    }
                    preview.isPlaying.toggle()
                } label: {
                    Label(preview.isPlaying ? "Pause preview" : "Play preview",
                          systemImage: preview.isPlaying ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(ElsepinActionStyle(kind: .primary))
                Menu {
                    Picker("Preview speed", selection: $preview.rate) {
                        ForEach([1.0, 10.0, 50.0, 100.0], id: \.self) { rate in
                            Text("\(Int(rate))×").tag(rate)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(Int(preview.rate))×").monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption)
                    }.frame(minWidth: 50, minHeight: 44)
                }
                .accessibilityLabel("Preview speed")
                .accessibilityValue("\(Int(preview.rate)) times")
                Menu {
                    Button("Reset", systemImage: "arrow.counterclockwise") {
                        let rate = preview.rate
                        preview.reset()
                        preview.rate = rate
                    }
                    if !route.stops.isEmpty {
                        Section("Jump to a stop") {
                            ForEach(route.stops) { stop in
                                Button("\(stop.name) · \(StopDuration.label(stop.waitSeconds))") {
                                    preview.seek(to: stop.metres, length: route.track.length, stops: route.playbackStops)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }.accessibilityLabel("Preview options")
            }
            Label("Preview only. Your location stays unchanged.", systemImage: "eye")
                .elsepinSupportingText(.footnote)
            Divider()
            DisclosureGroup("Speed details", isExpanded: $showDetails) {
                if showDetails { speedDetails(curve).padding(.top, 8) }
            }
            .frame(minHeight: 44)

        }
    }

    private func speedDetails(_ curve: PracticeCurve) -> some View {
        let length = route.track.length
        let fraction = preview.metres / length
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 5) {
                PracticeGraph(values: curve.values).equatable().frame(height: 54)
                if let limits = route.roadLimits, !limits.zones.isEmpty {
                    CoverageBar(profile: limits, length: length).equatable().frame(height: 5)
                }
            }
            .overlay {
                GeometryReader { frame in
                    Rectangle().fill(.orange).frame(width: 2)
                        .offset(x: max(0, (frame.size.width - 2) * fraction))
                }
            }
            .accessibilityHidden(true)
            Text("The line shows speed by distance. Orange marks your position.")
                .elsepinSupportingText(.footnote)
            if currentMode == .drive || route.roadLimits != nil {
                HStack {
                    Text(route.roadLimits?.summary(length: length) ?? "Using driving speed")
                    Spacer()
                    Text(limitText)
                }.font(.caption).foregroundStyle(.secondary)
            }
            if let traffic = route.traffic {
                Text("Simulated delays are estimates for this drive. No live traffic or signal data.")
                    .elsepinSupportingText(.footnote)
                if !traffic.delays.isEmpty {
                    Menu("Jump to a simulated stop") {
                        ForEach(traffic.delays) { stop in
                            Button("\(stop.name) · \(JourneyText.distance(stop.metres))") {
                                preview.seek(to: stop.metres, length: length, stops: route.playbackStops)
                            }
                        }
                    }.frame(minHeight: 44)
                }
            }
            if curve.timing.approximatedTail {
                Text("The final stretch is an estimate.").elsepinSupportingText(.footnote)
            }
        }
    }

    private var limitText: String {
        guard currentMode == .drive else { return currentMode.title }
        if route.manualDriveMPH != nil { return "Manual speed" }
        if let mph = route.appliedRoadLimits?.stretchMPH(at: preview.metres) {
            return "Custom speed · \(preferences.speedUnit.formatted(mph: mph))"
        }
        guard let limit = route.appliedRoadLimits?.limit(at: preview.metres) else {
            return "No mapped limit here"
        }
        let mph = SpeedConversion.mph(metresPerSecond: limit)
        return "Limit \(preferences.speedUnit.formatted(mph: mph))"
    }
}

/// Keep graph work fixed even for a large imported route. Only the playhead
/// and readouts change during playback. The profile is shared with the ETA.
private struct PracticeCurve {
    let timing: RouteTimingProfile
    let values: [Double]

    init(timing: RouteTimingProfile, length: Double) {
        self.timing = timing
        let samples = (0...180).map { timing.previewPace(at: Double($0) / 180 * length).speed }
        let maximum = max(samples.max() ?? 0, 0.001)
        values = samples.map { $0 / maximum }
    }

    func label(for pace: RouteTimingProfile.Pace) -> String {
        switch pace {
        case .accelerating: return "Accelerating"
        case .steady: return "Steady speed"
        case .braking: return "Braking"
        case .finished: return "Arrived"
        }
    }
}

private struct PracticeGraph: View, Equatable {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard let first = values.first, values.count > 1 else { return }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: (1 - first) * (size.height - 2) + 1))
            for i in 1..<values.count {
                line.addLine(to: CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1),
                                         y: (1 - values[i]) * (size.height - 2) + 1))
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.opacity = 0.12
            context.fill(area, with: .foreground)
            context.opacity = 1
            context.stroke(line, with: .foreground, lineWidth: 2)
        }
        .foregroundStyle(ElsepinTheme.accent)
    }
}

struct RouteWaypointEditor: View {
    let route: PlannedRoute
    let onSave: (RoutePoint, RoutePoint, [TripWaypoint]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinEditorEmbedded) private var embedded
    @State private var start: RoutePoint
    @State private var finish: RoutePoint
    @State private var stops: [TripWaypoint]
    @State private var addingStop = false
    @State private var draggingID: UUID?
    @State private var undoFrames: [Frame] = []
    private static let startID = UUID(uuidString: "A6000000-0000-0000-0000-000000000002")!
    private static let endID = RouteLegChoice.destinationID
    private struct Frame { let start: RoutePoint; let finish: RoutePoint; let stops: [TripWaypoint] }
    private struct Handle: Identifiable { let id: UUID; let label: String; let point: RoutePoint }

    init(route: PlannedRoute, stops: [TripWaypoint], onSave: @escaping (RoutePoint, RoutePoint, [TripWaypoint]) -> Void) {
        self.route = route
        self.onSave = onSave
        _start = State(initialValue: RoutePoint(route.origin.coordinate))
        _finish = State(initialValue: RoutePoint(route.destination.coordinate))
        _stops = State(initialValue: stops)
    }
    private var handles: [Handle] {
        [Handle(id: Self.startID, label: "S", point: start)]
        + stops.enumerated().map { Handle(id: $0.element.id, label: "\($0.offset + 1)", point: $0.element.point) }
        + [Handle(id: Self.endID, label: "F", point: finish)]
    }
    var body: some View {
        ElsepinEditorContainer {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(addingStop ? "Tap the map to add a stop" : "Drag the start, finish, or a numbered stop")
                        .font(.subheadline.weight(.semibold))
                    if !addingStop {
                        Text("Tap Done to update the directions.").elsepinSupportingText(.footnote)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                PreparedRouteMap(route: route) { line in
                    WaypointMap(line: line, handles: handles, adding: addingStop, onAdd: { coordinate in
                        guard addingStop, stops.count < 8, draggingID == nil else { return }
                        remember()
                        stops.append(TripWaypoint(name: "Map stop \(stops.count + 1)", point: RoutePoint(coordinate), waitSeconds: 0))
                        addingStop = false
                    }, onDrag: { id in
                        draggingID = id
                        if id != nil { addingStop = false }
                    }, onMove: move)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16)).padding(.horizontal)
                HStack {
                    Button { addingStop.toggle() } label: {
                        Label(addingStop ? "Cancel add" : "Add stop", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.disabled(stops.count >= 8 || draggingID != nil)
                    Button { undo() } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.disabled(undoFrames.isEmpty || draggingID != nil)
                }.buttonStyle(.borderless).padding(.horizontal)
                Text("The orange line shows stop order. Reorder or remove stops in the planner.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }.padding(.bottom)
            .elsepinScreen().loggedNavigationTitle("Edit route on map").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onSave(start, finish, stops); dismiss() }
                        .disabled(draggingID != nil)
                }
            }
        }
    }
    private func remember() {
        undoFrames.append(Frame(start: start, finish: finish, stops: stops))
        if undoFrames.count > 40 { undoFrames.removeFirst() }
    }
    private func undo() {
        guard let frame = undoFrames.popLast() else { return }
        start = frame.start; finish = frame.finish; stops = frame.stops
    }
    private func move(_ id: UUID, to point: RoutePoint) {
        guard point.isValid, let old = handles.first(where: { $0.id == id }), old.point != point else { return }
        remember()
        if id == Self.startID { start = point }
        else if id == Self.endID { finish = point }
        else if let index = stops.firstIndex(where: { $0.id == id }) { stops[index].point = point }
    }

    /// A handle is a sibling of the map, so dragging it cannot pan the map
    /// underneath the finger. The dashed guide and handle move locally; only
    /// a completed drag changes the draft, and it produces a single Undo.
    private struct WaypointMap: UIViewRepresentable {
        let line: MKPolyline?
        let handles: [Handle]
        let adding: Bool
        let onAdd: (CLLocationCoordinate2D) -> Void
        let onDrag: (UUID?) -> Void
        let onMove: (UUID, RoutePoint) -> Void

        func makeUIView(context: Context) -> Canvas { Canvas(frame: .zero) }
        func updateUIView(_ canvas: Canvas, context: Context) { canvas.update(self) }

        final class Canvas: UIView, MKMapViewDelegate, UIGestureRecognizerDelegate {
            private final class HandlePan: UIPanGestureRecognizer {
                var fingerOffset = CGPoint.zero
            }

            private let map = MKMapView()
            private let guide = CAShapeLayer()
            private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(addStop(_:)))
            private var handles: [UUID: UILabel] = [:]
            private var content: WaypointMap?
            private var draggedID: UUID?
            private var didFit = false

            override init(frame: CGRect) {
                super.init(frame: frame)
                clipsToBounds = true
                map.delegate = self
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
                map.isPitchEnabled = false
                map.isRotateEnabled = false
                map.showsCompass = false
                map.showsScale = false
                addSubview(map)
                tap.cancelsTouchesInView = false
                map.addGestureRecognizer(tap)
                guide.strokeColor = UIColor.systemOrange.withAlphaComponent(0.8).cgColor
                guide.fillColor = nil
                guide.lineWidth = 2
                guide.lineDashPattern = [5, 5]
                layer.addSublayer(guide)
            }

            required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

            func update(_ value: WaypointMap) {
                let previous = content
                content = value
                tap.isEnabled = value.adding
                if previous?.line !== value.line {
                    if let old = previous?.line { map.removeOverlay(old) }
                    if let line = value.line { map.addOverlay(line) }
                }
                for id in Array(handles.keys) where !value.handles.contains(where: { $0.id == id }) {
                    handles.removeValue(forKey: id)?.removeFromSuperview()
                }
                for handle in value.handles where handles[handle.id] == nil {
                    let label = UILabel(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
                    label.textAlignment = .center
                    label.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
                    label.backgroundColor = UIColor(ElsepinTheme.accent)
                    label.textColor = UIColor(ElsepinTheme.onAccent)
                    label.layer.cornerRadius = 22
                    label.layer.masksToBounds = true
                    label.layer.borderColor = UIColor.white.cgColor
                    label.layer.borderWidth = 2
                    label.text = handle.label
                    label.isAccessibilityElement = true
                    let name = handle.id == RouteWaypointEditor.startID ? "start"
                        : handle.id == RouteWaypointEditor.endID ? "finish" : "stop \(handle.label)"
                    label.accessibilityLabel = "Drag \(name)"
                    label.accessibilityIdentifier = "waypoint.\(name)"
                    label.isUserInteractionEnabled = true
                    let pan = HandlePan(target: self, action: #selector(moveHandle(_:)))
                    pan.delegate = self
                    pan.maximumNumberOfTouches = 1
                    label.addGestureRecognizer(pan)
                    handles[handle.id] = label
                    addSubview(label)
                }
                setNeedsLayout()
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                guard !bounds.isEmpty else { return }
                map.frame = bounds
                guide.frame = bounds
                if !didFit, bounds.width > 80, bounds.height > 80, let line = content?.line {
                    didFit = true
                    map.layoutIfNeeded()
                    let padding = UIEdgeInsets(top: 40, left: 40, bottom: 40, right: 40)
                    // North-south and east-west routes can have a zero-width or
                    // zero-height bounding rect. MapKit needs a nonempty fit.
                    let rect = line.boundingMapRect.insetBy(dx: -100, dy: -100)
                    map.setVisibleMapRect(rect, edgePadding: padding, animated: false)
                }
                projectHandles()
            }

            func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
                guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = UIColor.gray.withAlphaComponent(0.6)
                renderer.lineWidth = 4
                return renderer
            }

            func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { projectHandles() }

            private func projectHandles() {
                guard let content, !map.bounds.isEmpty else { return }
                let path = CGMutablePath()
                for handle in content.handles {
                    guard let label = handles[handle.id] else { continue }
                    if draggedID != handle.id {
                        let point = map.convert(handle.point.coordinate, toPointTo: self)
                        guard point.x.isFinite, point.y.isFinite else { continue }
                        label.center = point
                    }
                    if path.isEmpty { path.move(to: label.center) } else { path.addLine(to: label.center) }
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                guide.path = path
                CATransaction.commit()
            }

            @objc private func addStop(_ recognizer: UITapGestureRecognizer) {
                let point = recognizer.location(in: map)
                guard recognizer.state == .ended, content?.adding == true, map.bounds.contains(point),
                      let coordinate = NativeRouteTouch(map: map, point: point).coordinate else { return }
                didFit = true
                content?.onAdd(coordinate)
            }

            func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
                guard let pan = gestureRecognizer as? HandlePan, let label = pan.view, draggedID == nil else { return false }
                // UIKit can consume the first part of a drag before .began.
                // Preserve the original grip even when the finger lands off center.
                let finger = touch.location(in: self)
                pan.fingerOffset = CGPoint(x: label.center.x - finger.x, y: label.center.y - finger.y)
                return true
            }

            @objc private func moveHandle(_ recognizer: UIPanGestureRecognizer) {
                guard let pan = recognizer as? HandlePan, let label = pan.view,
                      let id = handles.first(where: { $0.value === label })?.key else { return }
                if pan.state == .began, draggedID == nil {
                    didFit = true
                    draggedID = id
                    bringSubviewToFront(label)
                    content?.onDrag(id)
                }
                guard draggedID == id else { return }
                let finger = pan.location(in: self)
                let point = CGPoint(x: min(bounds.maxX, max(bounds.minX, finger.x + pan.fingerOffset.x)),
                                    y: min(bounds.maxY, max(bounds.minY, finger.y + pan.fingerOffset.y)))
                if pan.state == .began || pan.state == .changed {
                    label.center = point
                    projectHandles()
                    return
                }
                draggedID = nil
                content?.onDrag(nil)
                if pan.state == .ended,
                   let coordinate = NativeRouteTouch(map: map, point: convert(point, to: map)).coordinate {
                    label.center = point
                    content?.onMove(id, RoutePoint(coordinate))
                } else {
                    projectHandles()
                }
            }
        }
    }
}

struct RouteSectionChoiceSheet: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.elsepinEditorEmbedded) private var embedded
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let original: RouteLegChoice
    let manualDriveMPH: Double?
    let onSave: (RouteLegChoice, RouteLegPathChoice) -> Void
    let keepsExactPath: Bool
    let hasPath: Bool
    let pathFamily: String?
    let currentNetwork: RouteNetwork?
    let exceedsDirectionsStopLimit: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var mode: TravelMode
    @State private var speed: Double
    @State private var pathChoice = RouteLegPathChoice.keepCurrent
    @State private var didSave = false

    private var needsPathChoice: Bool {
        hasPath && RouteLegPathPolicy.needsChoice(from: original.mode, to: mode, exactPath: keepsExactPath, currentNetwork: currentNetwork)
    }

    private var blockedByStopLimit: Bool {
        needsPathChoice && pathChoice == .recalculate && exceedsDirectionsStopLimit
    }

    private var manualTarget: Double? {
        guard mode == .drive, hasPath, !needsPathChoice || pathChoice == .keepCurrent else { return nil }
        return manualDriveMPH
    }

    init(title: String, choice: RouteLegChoice, manualDriveMPH: Double? = nil,
         keepsExactPath: Bool = false, hasPath: Bool = true,
         pathFamily: String? = nil, currentNetwork: RouteNetwork? = nil, exceedsDirectionsStopLimit: Bool = false,
         onSave: @escaping (RouteLegChoice, RouteLegPathChoice) -> Void) {
        self.title = title; original = choice; self.onSave = onSave
        self.manualDriveMPH = manualDriveMPH
        self.keepsExactPath = keepsExactPath
        self.hasPath = hasPath
        self.pathFamily = pathFamily
        self.currentNetwork = currentNetwork
        self.exceedsDirectionsStopLimit = exceedsDirectionsStopLimit
        _mode = State(initialValue: choice.mode); _speed = State(initialValue: choice.speedMPH)
    }
    var body: some View {
        ElsepinEditorContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(title).font(.subheadline).foregroundStyle(.secondary)
                        .padding(.leading, 12)
                    VStack(spacing: 0) {
                        ForEach(TravelMode.allCases) { item in
                            Button { selectMode(item) } label: {
                                HStack(spacing: 12) {
                                    Label(item.title, systemImage: item.icon)
                                    Spacer()
                                    if mode == item { Image(systemName: "checkmark").foregroundStyle(ElsepinTheme.accent) }
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(mode == item ? .isSelected : [])
                        }
                    }
                    Divider()
                    pathOptions
                    Divider()
                    HStack {
                        Text(manualTarget != nil ? "Planned speed" : "Speed")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(preferences.speedUnit.formatted(mph: speed)).monospacedDigit()
                    }
                    SpeedSlider(mph: $speed, mode: mode)
                    if let manualTarget {
                        Text("Driving stays at \(preferences.speedUnit.formatted(mph: manualTarget)) until you turn on Follow mapped limits.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(20).frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
            .elsepinScreen().loggedNavigationTitle("Leg movement").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save).disabled(didSave || blockedByStopLimit)
                }
            }
        }
    }

    private var pathOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            let headingLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            headingLayout {
                Text("Route path").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                Text(pathFamily ?? "No directions yet")
                    .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("leg.currentPath")
            }
            if needsPathChoice {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 0) {
                        pathOption("Keep path", choice: .keepCurrent)
                        pathOption("New directions", choice: .recalculate)
                    }
                } else {
                    Picker("Route path", selection: $pathChoice) {
                        Text("Keep path").tag(RouteLegPathChoice.keepCurrent)
                        Text("New directions").tag(RouteLegPathChoice.recalculate)
                    }.pickerStyle(.segmented)
                }
                if blockedByStopLimit {
                    Text("New directions support up to eight stops. Choose Keep path to change movement here.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if pathChoice == .recalculate {
                    Text("Tap Done to get new directions for this leg and keep your stops.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Only the movement and speed change.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func pathOption(_ title: String, choice: RouteLegPathChoice) -> some View {
        Button { pathChoice = choice } label: {
            HStack(spacing: 12) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                if pathChoice == choice {
                    Image(systemName: "checkmark").foregroundStyle(ElsepinTheme.accent).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(pathChoice == choice ? .isSelected : [])
    }

    private func selectMode(_ newMode: TravelMode) {
        guard mode != newMode else { return }
        mode = newMode
        speed = newMode == original.mode ? original.speedMPH : session.usualSpeedMPH(for: newMode)
        pathChoice = .keepCurrent
    }

    private func save() {
        guard !didSave, !blockedByStopLimit else { return }
        didSave = true
        let choice = RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(speed))
        let recalculate = !hasPath || (needsPathChoice && pathChoice == .recalculate)
        if choice != original || recalculate {
            onSave(choice, recalculate ? .recalculate : .keepCurrent)
        }
        dismiss()
    }
}
