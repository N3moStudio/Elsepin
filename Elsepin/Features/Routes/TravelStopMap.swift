import SwiftUI
import MapKit

struct TravelStopMap: View {
    @ObservedObject var workspace: TravelStopWorkspace
    let currentPosition: CLLocationCoordinate2D
    let back: () -> Void
    let review: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var presets = false
    @State private var centered = false
    @State private var geometry: TravelStopCanvas.Geometry?
    @State private var hint: String?
    private var route: PlannedRoute { workspace.editor.draft.path }
    private var stops: [RouteStop] { route.stops }
    private var selectedIndex: Int? { stops.firstIndex { $0.id == workspace.editor.selectedID } }

    private var waitCover: CGFloat? {
        guard workspace.showsWait, !textSize.isAccessibilitySize else { return nil }
        return TravelStopWait.preferredHeight(textSize, multiple: workspace.editor.canApplyToAll)
    }

    private var compactPresets: Bool { textSize <= .large && verticalSize != .compact }

    var body: some View {
        ZStack {
            if let geometry, geometry.id == route.id {
                TravelStopCanvas(geometry: geometry, stops: stops, selected: workspace.editor.selectedID,
                                 current: currentPosition, centered: centered, reduceMotion: reduceMotion,
                                 waitCover: waitCover, enabled: scenePhase == .active && !workspace.showsWait &&
                                    workspace.routing == nil && workspace.notice == nil,
                                 action: perform, detour: detour, missed: showHint)
                    .ignoresSafeArea()
                    .accessibilityHidden(presets)
            } else { ProgressView("Preparing map…") }
            if presets {
                Color.clear.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { setPresets(false) }
                    .accessibilityHidden(true)
            }
            VStack(spacing: 10) {
                HStack {
                    Button(action: back) { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .buttonStyle(.plain).elsepinGlass(.interactive, in: Circle())
                        .accessibilityLabel("Back to Add stop")
                        .accessibilityHint("Discards changes since you opened the map")
                        .accessibilityIdentifier("travel.stops.back")
                    Spacer()
                    Text("Choose stops").font(.headline).padding(.horizontal, 18).frame(minHeight: 44)
                        .elsepinGlass(.mapLabel, in: Capsule())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityAction(named: "Add stop halfway along route") { perform(.add(route.track.length / 2)) }
                    Spacer()
                    Button { centered.toggle() } label: {
                        Image(systemName: centered ? "arrow.up.left.and.arrow.down.right" : "scope")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).elsepinGlass(.interactive, in: Circle())
                    .accessibilityLabel(centered ? "Show route overview" : "Show current position")
                    .accessibilityIdentifier("travel.stops.camera")
                }
                .allowsHitTesting(!presets)
                .accessibilityHidden(presets)
                if !workspace.showsWait && !presets {
                    Text(hint ?? "Tap to add · Hold a number to move")
                        .font(.caption.weight(.medium)).multilineTextAlignment(.center)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .elsepinGlass(.mapLabel, in: Capsule()).allowsHitTesting(false)
                }
                Spacer(minLength: 0)
                if presets, let index = selectedIndex {
                    presetList(stops[index])
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .bottomTrailing)))
                }
                if !stops.isEmpty || !workspace.editor.reviewed.path.stops.isEmpty {
                    controls.opacity(workspace.showsWait ? 0 : 1)
                        .allowsHitTesting(!presets && !workspace.showsWait)
                        .accessibilityHidden(presets || workspace.showsWait)
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
        }
        .onChange(of: compactPresets) { _, compact in if !compact { presets = false } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { presets = false } }
        .task(id: route.id) {
            let path = route
            guard let index = await path.prepareSnapIndex(), let line = await path.prepareMapPolyline() else {
                if !Task.isCancelled { hint = "Map unavailable. Go back and try again." }
                return
            }
            guard !Task.isCancelled else { return }
            geometry = TravelStopCanvas.Geometry(id: path.id, index: index, line: line,
                continuation: workspace.continuation, skipped: workspace.skipped,
                matcher: path.joinMatcher(policy: RouteJoinPolicy(minimumSkipped: 0, minimumRemaining: 0)))
        }
        .sheet(isPresented: $workspace.showsWait, onDismiss: { workspace.editor.cancelWait() }) {
            TravelStopWait(workspace: workspace)
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if let index = selectedIndex {
                let stop = stops[index]
                if textSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        stopTitle(index)
                        HStack { removeButton(stop.id); Spacer(); waitMenu(stop) }
                    }
                } else {
                    HStack(spacing: 8) {
                        removeButton(stop.id)
                        stopTitle(index)
                        Spacer(minLength: 0)
                        waitMenu(stop)
                    }
                }
            }
            Button(action: review) {
                Text("Review stops · \(stops.count)").font(.body.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(inspectionInk, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("travel.stops.review")
        }
        .padding(12)
        .background(traySurface(radius: 26))
    }

    private func traySurface(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(.regularMaterial)
            .overlay(shape.fill(Color(uiColor: .systemBackground)
                .opacity(opaque || contrast == .increased ? 1 : 0.42)))
            .overlay(shape.strokeBorder(.white.opacity(0.48), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private func stopTitle(_ index: Int) -> some View {
        let stop = stops[index]
        return VStack(alignment: .leading, spacing: 3) {
            Text(stop.name).font(.subheadline.bold()).lineLimit(2)
            Text("Stop \(index + 1) · On path").font(.caption).foregroundStyle(Color.primary.opacity(0.77))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            let target = stop.metres + (direction == .increment ? 5 : -5)
            if target > 0, target < route.track.length { perform(.move(stop.id, target)) }
        }
        .accessibilityHint("Adjust to move five metres earlier or later.")
    }

    private func removeButton(_ id: UUID) -> some View {
        Button(role: .destructive) {
            workspace.edit { editor in
                let previous = editor.draft.path.stops.firstIndex { $0.id == id } ?? 0
                try editor.remove(id)
                let remaining = editor.draft.path.stops
                if !remaining.isEmpty { try editor.select(remaining[min(previous, remaining.count - 1)].id) }
            }
        } label: { Image(systemName: "trash").foregroundStyle(ElsepinTheme.danger).frame(width: 44, height: 44) }
        .buttonStyle(.plain).accessibilityLabel("Remove stop")
        .accessibilityIdentifier("travel.stops.delete")
    }

    private func waitLabel(_ seconds: Double) -> String {
        seconds == 0 ? "Pass through" : "Wait \(StopDuration.label(seconds))"
    }

    @ViewBuilder private func waitMenu(_ stop: RouteStop) -> some View {
        let label = HStack(spacing: 7) {
            Text(waitLabel(stop.waitSeconds)).font(.footnote.weight(.semibold)).lineLimit(2)
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
        .padding(.horizontal, 12).frame(minHeight: 40)
        .background(Color(uiColor: .systemBackground).opacity(opaque ? 1 : 0.82), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
        .frame(minHeight: 44).contentShape(Rectangle())
        if compactPresets {
            Button { setPresets(true) } label: { label }
                .buttonStyle(.plain).accessibilityIdentifier("travel.stops.wait")
        } else {
            Menu {
                ForEach([0, 60, 120, 300, 600], id: \.self) { seconds in
                    Button { select(stop, seconds: seconds) } label: {
                        if stop.waitSeconds == Double(seconds) {
                            Label(waitLabel(Double(seconds)), systemImage: "checkmark")
                        } else { Text(waitLabel(Double(seconds))) }
                    }
                    .accessibilityIdentifier("travel.wait.preset.\(seconds)")
                }
                Divider()
                Button("Custom…") { custom(stop) }.accessibilityIdentifier("travel.wait.custom")
            } label: { label }
            .menuOrder(.fixed).buttonStyle(.plain)
            .accessibilityIdentifier("travel.stops.wait")
        }
    }

    // Keep the menu directly above the stop tray so the stop's name stays
    // visible. Landscape and larger text use the system's scrolling menu.
    private func presetList(_ stop: RouteStop) -> some View {
        VStack(spacing: 0) {
            ForEach([0, 60, 120, 300, 600], id: \.self) { seconds in
                let checked = stop.waitSeconds == Double(seconds)
                Button { select(stop, seconds: seconds) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.footnote.bold())
                            .foregroundStyle(.blue).opacity(checked ? 1 : 0)
                            .accessibilityHidden(true)
                        Text(waitLabel(Double(seconds)))
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(checked ? .isSelected : [])
                .accessibilityIdentifier("travel.wait.preset.\(seconds)")
                Divider()
            }
            Button { custom(stop) } label: {
                Text("Custom…").fontWeight(.semibold).padding(.leading, 23)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }.accessibilityIdentifier("travel.wait.custom")
        }
        .font(.subheadline).buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 4)
        .frame(width: 170)
        .background(traySurface(radius: 22))
        .accessibilityAction(.escape) { setPresets(false) }
    }

    private func setPresets(_ visible: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { presets = visible }
    }

    private func select(_ stop: RouteStop, seconds: Int) {
        setPresets(false)
        workspace.edit { editor in
            try editor.select(stop.id)
            try editor.beginWait()
            for part in StopDuration.Component.allCases {
                try editor.setWaitComponent(part, value: StopDuration.value(part, in: Double(seconds)))
            }
            try editor.applyWait()
        }
    }

    private func custom(_ stop: RouteStop) {
        setPresets(false)
        do {
            try workspace.editor.select(stop.id)
            try workspace.editor.beginWait()
            workspace.showsWait = true
        } catch { workspace.report(error) }
    }

    private func showHint() { hint = "Zoom in and choose a single stretch of the route." }

    private func perform(_ action: TravelMapInput.Action) {
        hint = nil
        workspace.edit { editor in
            switch action {
            case .select(let id): try editor.select(id)
            case .add(let metres):
                if let existing = editor.draft.path.stops.first(where: { abs($0.metres - metres) < 0.01 }) {
                    try editor.select(existing.id)
                } else { try editor.add(at: metres, name: "Path stop") }
            case .move(let id, let metres): try editor.move(id, to: metres)
            case .setJoin: return
            }
        }
    }

    private func detour(_ point: RoutePoint, _ metres: Double, _ id: UUID?) {
        workspace.propose(point, name: "Dropped pin", near: metres, moving: id)
    }
}

/// Native map gestures resolve a point in the map's own coordinate space.
/// Marker views are passive so a pan or pinch can begin over a number.
private struct TravelStopCanvas: UIViewRepresentable {
    struct Geometry {
        let id: UUID
        let index: RouteSnapIndex
        let line: MKPolyline
        let continuation: MKPolyline
        let skipped: MKPolyline?
        let matcher: RouteJoinMatcher
    }
    let geometry: Geometry
    let stops: [RouteStop]
    let selected: UUID?
    let current: CLLocationCoordinate2D
    let centered: Bool
    let reduceMotion: Bool
    let waitCover: CGFloat?
    let enabled: Bool
    let action: (TravelMapInput.Action) -> Void
    let detour: (RoutePoint, Double, UUID?) -> Void
    let missed: () -> Void

    func makeUIView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateUIView(_ view: Surface, context: Context) { view.render(self) }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.finish() }

    final class Surface: UIView, MKMapViewDelegate, UIGestureRecognizerDelegate {
        private let map = MKMapView()
        private var input = TravelMapInput()
        private var content: TravelStopCanvas?
        private var pins: [UUID: UILabel] = [:]
        private let origin = UIImageView(image: UIImage(systemName: "location.circle.fill"))
        private let destination = UIView()
        private var moving: UUID?
        private var moveOffset = CGPoint.zero
        private var needsFit = true
        private var cameraChanged = false
        private var previousCenter: CLLocationCoordinate2D?
        private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))

        override init(frame: CGRect) {
            super.init(frame: frame)
            clipsToBounds = true
            addSubview(map)
            map.delegate = self
            map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
            map.showsCompass = false
            map.isPitchEnabled = false
            map.isRotateEnabled = false
            map.accessibilityIdentifier = "travel.stops.map"
            origin.tintColor = .systemBlue
            origin.backgroundColor = .white
            origin.layer.cornerRadius = 15
            origin.bounds.size = CGSize(width: 30, height: 30)
            origin.accessibilityIdentifier = "travel.stops.origin"
            origin.accessibilityLabel = "Travel route start"
            destination.bounds.size = CGSize(width: 24, height: 24)
            destination.layer.cornerRadius = 12
            destination.layer.borderWidth = 6
            destination.layer.borderColor = UIColor.black.cgColor
            destination.backgroundColor = .white
            destination.accessibilityIdentifier = "travel.stops.destination"
            destination.accessibilityLabel = "Travel route destination"
            for view in [origin as UIView, destination] {
                view.isUserInteractionEnabled = false
                view.isAccessibilityElement = true
                view.accessibilityTraits = .image
                addSubview(view)
            }
            hold.minimumPressDuration = 0.38
            hold.numberOfTouchesRequired = 1
            hold.delegate = self
            pinch.delegate = self
            pinch.cancelsTouchesInView = false
            tap.require(toFail: hold)
            for gesture in [tap as UIGestureRecognizer, hold, pinch] { map.addGestureRecognizer(gesture) }
            input.enter(.stops)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

        func finish() {
            input.leave()
            map.delegate = nil
            content = nil
        }

        func render(_ value: TravelStopCanvas) {
            let previous = content
            content = value
            if previous?.geometry.id != value.geometry.id {
                cancelDrag()
                map.removeOverlays(map.overlays)
                if let skipped = value.geometry.skipped {
                    map.addOverlay(MKMultiPolyline([skipped]))
                    map.addOverlay(skipped)
                }
                map.addOverlay(MKMultiPolyline([value.geometry.continuation]))
                map.addOverlay(value.geometry.continuation)
                map.addOverlay(MKMultiPolyline([value.geometry.line]))
                map.addOverlay(value.geometry.line)
                needsFit = true
            }
            if previous?.centered != value.centered { cameraChanged = true }
            if !value.enabled { cancelDrag() }
            tap.isEnabled = value.enabled
            hold.isEnabled = value.enabled
            for id in Array(pins.keys) where !value.stops.contains(where: { $0.id == id }) {
                pins.removeValue(forKey: id)?.removeFromSuperview()
            }
            for (index, stop) in value.stops.enumerated() {
                let pin = pins[stop.id] ?? marker(for: stop.id)
                let selected = value.selected == stop.id
                pin.text = "\(index + 1)"
                pin.backgroundColor = selected ? .black : .systemBlue
                pin.layer.borderWidth = selected ? 3 : 2
                pin.accessibilityIdentifier = "travel.stops.pin.\(index + 1)"
                pin.accessibilityLabel = "Stop \(index + 1), \(stop.name)"
                pin.accessibilityValue = StopDuration.label(stop.waitSeconds)
                pin.accessibilityTraits = selected ? [.button, .selected] : .button
                if selected { bringSubviewToFront(pin) }
            }
            if previous?.waitCover != value.waitCover {
                revealSelectedStop(above: value.waitCover)
            }
            setNeedsLayout()
        }

        // The sheet changes the camera only if it would obscure this marker.
        // Panning keeps the zoom, geometry and stop coordinates unchanged.
        private func revealSelectedStop(above cover: CGFloat?) {
            guard let content, !map.bounds.isEmpty else { return }
            guard let cover else {
                if let previousCenter {
                    map.setCenter(previousCenter, animated: !content.reduceMotion)
                    self.previousCenter = nil
                }
                return
            }
            guard let id = content.selected, let pin = pins[id] else { return }
            let topEdge = bounds.maxY - cover - safeAreaInsets.bottom
            guard topEdge > safeAreaInsets.top + 100 else { return }
            let shift = pin.frame.maxY + 34 - topEdge
            guard shift > 0 else { return }
            let point = CGPoint(x: bounds.midX, y: bounds.midY + shift)
            let center = map.convert(point, toCoordinateFrom: self)
            guard CLLocationCoordinate2DIsValid(center) else { return }
            if previousCenter == nil { previousCenter = map.centerCoordinate }
            map.setCenter(center, animated: !content.reduceMotion)
        }

        private func marker(for id: UUID) -> UILabel {
            let pin = StopLabel(frame: CGRect(x: 0, y: 0, width: 33, height: 33))
            pin.textAlignment = .center
            pin.textColor = .white
            pin.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
            pin.layer.cornerRadius = 16.5
            pin.clipsToBounds = true
            pin.layer.borderColor = UIColor.white.cgColor
            pin.isAccessibilityElement = true
            pin.activate = { [weak self] in self?.content?.action(.select(id)) }
            pins[id] = pin
            addSubview(pin)
            return pin
        }

        private final class StopLabel: UILabel {
            var activate: (() -> Void)?
            override func accessibilityActivate() -> Bool { activate?(); return activate != nil }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let content, bounds.width > 80, bounds.height > 80 else { return }
            map.frame = bounds
            if needsFit || cameraChanged {
                let animate = !needsFit && !content.reduceMotion
                needsFit = false
                cameraChanged = false
                map.layoutIfNeeded()
                if content.centered {
                    map.setRegion(MKCoordinateRegion(center: content.current, latitudinalMeters: 350,
                                                     longitudinalMeters: 350), animated: animate)
                } else {
                    let rect = content.geometry.line.boundingMapRect.insetBy(dx: -100, dy: -100)
                    let inset = min(bounds.height * 0.23, 180)
                    map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: inset, left: 52, bottom: inset + 12, right: 52),
                                          animated: animate)
                }
            }
            positionPins()
        }

        private func positionPins() {
            guard let content, !map.bounds.isEmpty else { return }
            let track = content.geometry.matcher.track
            origin.center = map.convert(track.point(at: 0).coordinate, toPointTo: self)
            destination.center = map.convert(track.point(at: track.length).coordinate, toPointTo: self)
            for stop in content.stops where stop.id != moving {
                pins[stop.id]?.center = map.convert(track.point(at: stop.metres).coordinate, toPointTo: self)
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { positionPins() }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let outline = overlay as? MKMultiPolyline {
                let renderer = MKMultiPolylineRenderer(multiPolyline: outline)
                renderer.lineWidth = 10
                renderer.strokeColor = .white
                return renderer
            }
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.lineWidth = 6
            renderer.lineCap = .round
            renderer.lineJoin = .round
            if line === content?.geometry.skipped {
                renderer.strokeColor = .systemGray
                renderer.lineDashPattern = [7, 8]
            } else if line === content?.geometry.continuation {
                renderer.strokeColor = UIColor(inspectionInk)
            } else {
                renderer.strokeColor = .systemBlue
            }
            return renderer
        }

        private func marker(at location: CGPoint) -> UUID? {
            pins.map { ($0.key, hypot($0.value.center.x - location.x, $0.value.center.y - location.y)) }
                .filter { $0.1 <= 22 }.min { $0.1 < $1.1 }?.0
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === hold { return marker(at: touch.location(in: self)) != nil }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer === pinch || other === pinch || other is UIPinchGestureRecognizer
        }

        @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
            if gesture.state == .began { cancelDrag() }
        }

        private func cancelDrag() {
            input.cameraGesture()
            _ = input.end()
            moving = nil
            positionPins()
        }

        /// A touch radius in screen points, converted at this camera scale.
        private func tolerance(at location: CGPoint) -> Double {
            let a = RoutePoint(map.convert(location, toCoordinateFrom: self))
            let b = RoutePoint(map.convert(CGPoint(x: location.x + 21, y: location.y), toCoordinateFrom: self))
            return a.distance(to: b)
        }

        @objc private func tapped(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let content, content.enabled else { return }
            let location = gesture.location(in: self)
            input.begin(on: marker(at: location))
            let point = RoutePoint(map.convert(location, toCoordinateFrom: self))
            let radius = tolerance(at: location)
            let match = content.geometry.matcher.point(near: point, tolerance: radius)
            if let action = input.end(tapMetres: match?.metres) { content.action(action) }
            else { offPath(point, radius: radius, moving: nil) }
        }

        private func offPath(_ point: RoutePoint, radius: Double, moving id: UUID?) {
            guard let content, let nearest = content.geometry.index.nearest(to: point) else { return }
            // A miss near a crossing or endpoint is not permission to reroute.
            if content.geometry.matcher.track.point(at: nearest.metres).distance(to: point) <= radius {
                content.missed()
            } else { content.detour(point, nearest.metres, id) }
        }

        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            guard let content, content.enabled, gesture.numberOfTouches <= 1 else { cancelDrag(); return }
            var location = gesture.location(in: self)
            if gesture.state == .began {
                guard let id = marker(at: location), let pin = pins[id] else { return }
                input.begin(on: id)
                input.hold()
                moving = id
                moveOffset = CGPoint(x: pin.center.x - location.x, y: pin.center.y - location.y)
                bringSubviewToFront(pin)
            }
            guard let id = moving, let pin = pins[id] else { return }
            guard [.began, .changed, .ended].contains(gesture.state) else { cancelDrag(); return }
            location.x += moveOffset.x
            location.y += moveOffset.y
            if gesture.state == .ended && gesture.numberOfTouches == 0 { location = pin.center }
            let point = RoutePoint(map.convert(location, toCoordinateFrom: self))
            let radius = tolerance(at: location)
            input.refine(point, on: content.geometry.matcher, tolerance: radius)
            if let match = input.candidate {
                pin.center = map.convert(match.point.coordinate, toPointTo: self)
            } else { pin.center = location }
            if gesture.state == .ended {
                moving = nil
                positionPins()
                if let action = input.end() { content.action(action) }
                else { offPath(point, radius: radius, moving: id) }
            }
        }
    }
}
