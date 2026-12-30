import Combine
import MapKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

struct MapHomeView: View {
    var isVisible = true
    @Binding var incomingPlace: RoutePlace?
    var onToolsHeightChange: (CGFloat) -> Void = { _ in }
    var toolsHeight: CGFloat = 0
    var trayFrame: CGRect = .zero
    @State private var toolsFrame = CGRect.zero
    @State private var mapFrame = CGRect.zero
    @State private var safeMapFrame = CGRect.zero
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.interfaceScale) private var interfaceScale
    @Environment(\.elsepinReducedResources) private var reducedResources
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var showSearch = false
    @State private var readingInstruction: ActiveRouteContext?
    private struct ActiveRouteContext: Identifiable {
        let route: PlannedRoute
        let generation: Int
        var fromMetres: Double = 0
        var id: UUID { route.id }

        @MainActor func isCurrent(in session: SpoofSession) -> Bool {
            session.activeRoute?.id == id && session.commandGeneration == generation
        }
    }
    @State private var browsedRoute: ActiveRouteContext?
    @State private var routeJump: ActiveRouteContext?
    @State private var selectedSavedPin: String?
    @State private var lastPinAdjustmentEnd = -Double.infinity
    @State private var thermallyLimited = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    @State private var savedPinViewport = SavedPinMapViewport()
    @State private var visibleSavedPins: [SavedPlace] = []
    @State private var savedMapAreas: [SavedMapArea] = []
    @State private var pendingBrowsePin: PinDraft?
    @State private var pendingBrowseStop: (context: ActiveRouteContext, place: RoutePlace, matchedMetres: Double?)?
    @State private var pendingRouteEdit: (trip: SavedTrip, savedID: UUID?, place: RoutePlace, matchedMetres: Double?, generation: Int)?
    @State private var showBrowseStopConfirmation = false
    @State private var pinEditor: PinDraft?
    @State private var pendingSearchPinDraft: PinDraft?
    @State private var pendingDestination: RoutePlace?
    @State private var pendingSavedTrip: SavedTrip?
    @State private var pendingPin: RoutePlace?
    @State private var showPathEditor = false
    @State private var sketchReady = false
    @State private var drawingCamera: MKMapCamera?
    @State private var drawing = RouteDrawing()
    @State private var drawingBeforeStroke: RouteDrawing?
    @State private var drawTool = DrawTool.points
    @State private var followMovement = true
    @State private var courseUp = false
    @State private var orientationFeedback: OrientationFeedback?
    @State private var lastCameraUpdate = Date.distantPast
    @State private var pendingRouteFollow: Task<Void, Never>?
    @State private var lastJoystickRecenter = -Double.infinity
    @State private var routeOverview: (detail: MapCameraPosition, followedLocation: Bool)?
    @State private var jumpCameraIntent: (attemptID: UUID, camera: MapCamera?, movedByUser: Bool)?
    @State private var jumpCameraSettlement: (attemptID: UUID, destination: RoutePoint, zoom: Double)?
    @State private var dismissingJumpSheet = false
    @State private var selection: RouteSeek?
    @State private var didPlaceRouteJumpMarker = false
    // Only the marker subscribes to presentation updates. Sending the offset
    // must not trigger a second reconciliation of the Map and its annotations.
    @State private var joystickMarkerOffsets = PassthroughSubject<CGSize, Never>()
    @State private var displayedJoystickPoint: RoutePoint?
    @State private var markerTrace: RouteDiagnosticAttempt?
    @State private var displayedPolyline: (routeID: UUID, line: MKPolyline)?
    @State private var snapIndex: (routeID: UUID, index: RouteSnapIndex)?
    @State private var markerScreenPoint: CGPoint?
    @State private var sketchViewport = SketchMapViewport()
    @State private var routeTouchMap = RouteTouchMapReference()
    @State private var followBadge: FollowBadge?
    @State private var markerDragging = false
    @State private var mapSize = CGSize.zero
    @State private var undoVisible = false
    @State private var pinAdjusting = false
    @State private var adjustedPin: CLLocationCoordinate2D?
    @State private var pinAdjustmentCamera: MKMapCamera?
#if ELSEPIN_UI_TESTING
    // Only the small test overlay observes this object, never the map itself.
    @State private var pinVisibilityProbe = ValidationPinVisibilityProbe()
    @State private var validationJoystickViewport = ValidationJoystickViewportProbe()
    @State private var validationRouteCamera = ""
    @State private var validationOrientationStarted: (id: UUID, uptime: TimeInterval)?
    @State private var validationOrientationHistory = ""
    @State private var validationRouteHoldPoints: [CGPoint] = []
    @State private var validationSeekViewport = ValidationSeekViewportProbe()
    @State private var validationMapZoomSettled = ""
    @State private var validationMapZoomRequests = 0
#endif

    private var visualUpdatesEnabled: Bool {
        isVisible && scenePhase == .active && !showSearch && browsedRoute == nil && !showPathEditor
            && pinEditor == nil && readingInstruction == nil && routeJump == nil && !dismissingJumpSheet && !planner.isDrawing
    }

    private var routeMarkerPresentationEnabled: Bool {
        visualUpdatesEnabled && !reduceMotion && !session.mapLowPower && !thermallyLimited && !reducedResources
            && session.routeActive && session.isSpoofing && !session.joystickActive && !session.routePaused
            && !session.routeJumping && !session.routeStopping
            && session.journey?.state == .moving && !markerDragging && selection == nil
    }

    private var showsOrientationFeedback: Bool {
        showsMapControl(.follow) && visualUpdatesEnabled && followMovement && !planner.isPresented && routeJump == nil
    }

    private var orientationTitle: String { courseUp ? "Facing travel" : "North up" }
    private var compactControls: Bool { interfaceScale.usesCompactLayout && !typeSize.isAccessibilitySize }

    private struct OrientationFeedback: Identifiable {
        let id = UUID()
        let title: String
    }

    private enum DrawTool: String, CaseIterable, Identifiable {
        case points = "Tap", freehand = "Draw", pan = "Pan"
        var sketchTool: SketchMapView.Tool {
            switch self { case .points: return .points; case .freehand: return .freehand; case .pan: return .pan }
        }
        var help: String {
            switch self {
            case .points: return "Tap for exact points. Two fingers move or zoom the map."
            case .freehand: return "Draw at the dot below your finger. Two fingers move or zoom the map."
            case .pan: return "Move the map with one finger. Pinch to zoom. No points are added."
            }
        }
        var id: String { rawValue }
    }
    private var mapStyle: MapStyle {
        switch session.mapStyleIndex {
        case 1: return .hybrid(elevation: .flat)
        case 2: return .imagery(elevation: .flat)
        default:
            let emphasis: MapStyle.StandardEmphasis = preferences.visualStyle == .bloom && session.journey != nil ? .muted : .automatic
            return .standard(elevation: .flat, emphasis: emphasis)
        }
    }
    private var displayedRoute: PlannedRoute? {
        session.journey != nil ? session.activeRoute : planner.preparedRoute?.route
    }
    private var interactionModes: MapInteractionModes {
        // A flat map keeps touch coordinates and the drawn path on one plane.
        // Route holds already arbitrate with map gestures. Reconfiguring the
        // map's recognizers from inside their .began callback is reentrant.
        // Keep MapKit's recognizers stable during a pin hold, too. The native
        // hold arbitrates single-finger panning; a second finger cancels it.
        [.pan, .zoom, .rotate]
    }
    private var canSelectRouteMarker: Bool {
        session.activeRoute != nil && !planner.isDrawing && session.canEditRouteMovement && !session.status.isDropped
    }
    private var canSnapRouteMarker: Bool {
        canSelectRouteMarker && snapIndex?.routeID == session.activeRoute?.id && activePolyline != nil
    }
    private var activePolyline: MKPolyline? {
        guard let route = displayedRoute else { return nil }
        return displayedPolyline?.routeID == route.id ? displayedPolyline?.line : route.preparedMapPolyline
    }
    private var canAdjustPin: Bool {
        guard let pin = session.pin else { return false }
        return !overlapsHeldLocation(pin) && session.journey == nil && planner.preparedRoute == nil && !planner.isDrawing && !session.isBusy
    }
    private var canPlacePin: Bool {
        MapPinPlacement.allowed(hasJourney: session.journey != nil, hasPreparedRoute: planner.preparedRoute != nil,
                                drawing: planner.isDrawing, adjusting: pinAdjusting)
    }
    private var shownPin: CLLocationCoordinate2D? { adjustedPin ?? session.pin }

    private var simulatedLocationMarker: SimulatedLocationMarker {
        SimulatedLocationMarker(isSpoofing: session.isSpoofing, hasJourney: session.journey != nil,
                                joystickActive: session.joystickActive)
    }

    private var heldLocation: CLLocationCoordinate2D? {
        simulatedLocationMarker == .held ? session.simulated : nil
    }

    private func overlapsHeldLocation(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard let heldLocation else { return false }
        return RoutePoint(coordinate).distance(to: RoutePoint(heldLocation)) < 1
    }

    private var displayedSavedPins: [SavedPlace] {
        guard let heldLocation else { return visibleSavedPins }
        let heldPoint = RoutePoint(heldLocation)
        return visibleSavedPins.filter {
            let point = RoutePoint($0.coordinate)
            return !point.couldBeWithin(1, of: heldPoint) || point.distance(to: heldPoint) >= 1
        }
    }

    private func hasVisibleSavedSymbol(at coordinate: CLLocationCoordinate2D) -> Bool {
        guard preferences.showSavedPinsOnMap else { return false }
        let point = RoutePoint(coordinate)
        return visibleSavedPins.contains {
            let candidate = RoutePoint($0.coordinate)
            return candidate.couldBeWithin(1, of: point) && candidate.distance(to: point) < 1
                && !overlapsHeldLocation($0.coordinate)
        }
    }

    private func pinStyle(at coordinate: CLLocationCoordinate2D) -> SavedPlace? {
        let point = RoutePoint(coordinate)
        return session.savedPins.first {
            let candidate = RoutePoint($0.coordinate)
            return candidate.couldBeWithin(5, of: point) && candidate.distance(to: point) <= 5
        }
    }

    private func pinAdjustmentGesture(onSavedSymbol: Bool = false) -> MapPinAdjustmentGesture {
        // Use the same visibility/distance rule as the selected marker below.
        let usesSavedSymbol = session.pin.map { hasVisibleSavedSymbol(at: $0) } == true
        return MapPinAdjustmentGesture(enabled: canAdjustPin && usesSavedSymbol == onSavedSymbol, pin: session.pin,
            savedSymbolSize: usesSavedSymbol ? preferences.mapPinSize : nil, heldLocation: heldLocation,
            onBegan: {
                pinAdjustmentCamera = sketchViewport.camera?.copy() as? MKMapCamera
                pinAdjusting = true
                followMovement = false
                DeveloperLogStore.shared.record("pin_adjustment_began")
            }, onMoved: { coordinate in
                var transaction = Transaction(); transaction.disablesAnimations = true
                withTransaction(transaction) { adjustedPin = coordinate }
            }, onEnded: { coordinate, cancelled in
                lastPinAdjustmentEnd = ProcessInfo.processInfo.systemUptime
#if ELSEPIN_UI_TESTING
                ValidationGestureTrace.record("commit \(String(describing: coordinate)) allowed=\(canAdjustPin) cancelled=\(cancelled)")
#endif
                // This edits only a preview. No location command is sent here.
                if !cancelled, canAdjustPin, let coordinate { session.selectPin(coordinate) }
                adjustedPin = nil
                pinAdjusting = false
                DeveloperLogStore.shared.record("pin_adjustment_ended", ["cancelled": String(cancelled || coordinate == nil)])
            })
    }

    // Separate opaque view boundaries keep Xcode from solving the map,
    // every gesture and both overlays as one large SwiftUI expression.
    @MapContentBuilder private func mapAnnotations(_ proxy: MapProxy, nativeMarker: Bool) -> some MapContent {
        if preferences.showNamedAreasOnMap, !planner.isDrawing {
            ForEach(savedMapAreas) { area in
                MapPolygon(area.polygon)
                    .foregroundStyle(ElsepinTheme.accent.opacity(0.10))
                    .stroke(ElsepinTheme.accent.opacity(0.65), lineWidth: 2)
            }
        }
        if visualUpdatesEnabled, session.simulated == nil { UserAnnotation() }
        if preferences.showSavedPinsOnMap, !planner.isDrawing {
            // Check the selected pin once. Each annotation still gets its own recognizer.
            let savedAdjustment = pinAdjustmentGesture(onSavedSymbol: true)
            ForEach(displayedSavedPins) { pin in
                Annotation("", coordinate: pin.coordinate, anchor: .center) {
                    SavedPinMapIcon(pin: pin, selected: selectedSavedPin == pin.id,
                        pinSize: preferences.mapPinSize,
                        labelBackground: ElsepinPalette.color(.surface, style: preferences.visualStyle),
                        preparesLocation: canPlacePin) {
                        // The annotation's SwiftUI button can deliver its tap
                        // after the native hold finishes. Do not reselect the old
                        // saved coordinate over the newly adjusted preview.
                        guard ProcessInfo.processInfo.systemUptime - lastPinAdjustmentEnd > 0.3 else { return }
                        let action = MapPinPlacement.savedPinAction(hasJourney: session.journey != nil,
                            hasPreparedRoute: planner.preparedRoute != nil, drawing: planner.isDrawing, adjusting: pinAdjusting)
                        guard action != .ignore else { return }
                        selectedSavedPin = selectedSavedPin == pin.id ? nil : pin.id
                        guard action == .prepareLocation else { return }
                        selection = nil
                        followMovement = false
                        session.selectPin(pin.coordinate, name: pin.displayName)
                    }
                    .contextMenu {
                        Button("Teleport to pin", systemImage: "location.fill") {
                            session.selectPin(pin.coordinate, name: pin.displayName)
                            session.teleport(to: pin.coordinate, pairing: pairing)
                        }
                        .disabled(!canPlacePin || session.isBusy)
                        Button(pin.isFavorite ? "Unfavorite pin" : "Favorite pin", systemImage: pin.isFavorite ? "star.slash" : "star") {
                            session.togglePinFavorite(pin)
                        }
                        Button(SpoofSession.isGenericFavoriteName(pin.name) ? "Name pin" : "Rename pin", systemImage: "pencil") {
                            pinEditor = PinDraft(place: pin, center: pin.coordinate, selectedCoordinate: pin.coordinate)
                        }
                    }
                    .gesture(savedAdjustment)
                }.annotationTitles(.hidden)
            }
        }
        if let route = displayedRoute, !planner.isDrawing {
            if let activePolyline { MapPolyline(activePolyline).stroke(ElsepinTheme.accent, lineWidth: 6) }
            ForEach(route.stops) { stop in
                Marker(stop.name, systemImage: "pause.circle.fill", coordinate: route.track.point(at: stop.metres).coordinate).tint(.orange)
            }
            // The tray retains the full accessible name. Avoid a multi-line label
            // covering the route or clipping past the edge of its fitted bounds.
            Marker(route.destination.name, systemImage: "flag.checkered", coordinate: route.destination.coordinate)
                .tint(ElsepinTheme.accent)
                .annotationTitles(route.destination.name.count > NameLimit.pin.maximumCharacters ? .hidden : .automatic)
            if session.journey == nil {
                Marker("Route start", systemImage: "circle", coordinate: route.origin.coordinate).tint(.secondary)
            }
        }
        if let pin = shownPin, !overlapsHeldLocation(pin), !hasVisibleSavedSymbol(at: pin),
           !simulatedLocationMarker.replacesRetainedPin(
               RoutePoint(pin), simulated: session.simulated.map { RoutePoint($0) },
               isPreview: session.pinIsPreview || adjustedPin != nil, joystickActive: session.joystickActive),
           (session.pinIsPreview || (session.journey == nil && planner.preparedRoute == nil)), !planner.isDrawing {
            let appearance = pinStyle(at: pin)
            Marker("", systemImage: appearance?.symbol.rawValue ?? "mappin",
                   coordinate: pin).tint(appearance?.tint.swatch ?? ElsepinTheme.accentSecondary)
        }
        if session.restoredRouteAwaitingConnection || session.recoveringRoute, let route = session.activeRoute, let progress = session.journey {
            Marker("Saved route position", systemImage: "pause.circle", coordinate: route.track.point(at: progress.travelledMetres).coordinate)
                .tint(.secondary)
        }
        if nativeMarker, let simulated = session.joystickActive ? (displayedJoystickPoint?.coordinate ?? session.simulated) : session.simulated {
            let marker = simulatedLocationMarker
            let title = simulatedLocationTitle(for: marker)
            let attached = marker == .held || (marker == .moving && session.joystickActive)
            // MapKit can leave the old title behind for a frame while a
            // rapidly moving annotation changes. Move the two together.
            let routeCaption = marker == .moving && !session.joystickActive && canRecheckRouteFollow
            let nativeTitle = !attached && !routeCaption
            Annotation(nativeTitle ? title : "", coordinate: simulated, anchor: .center) {
                let glyph = locationGlyph(marker, at: simulated, proxy: proxy, routeCaption: routeCaption)
                if attached {
                    glyph.overlay(alignment: .top) {
                        locationCaption(title, for: marker)
                    }
                    .modifier(JoystickMarkerInterpolation(offsets: joystickMarkerOffsets))
                } else {
                    glyph
                }
            }
            .annotationTitles(nativeTitle ? .automatic : .hidden)
        }
    }

    private func locationCaption(_ title: String, for marker: SimulatedLocationMarker) -> some View {
        Text(title)
            .font((marker == .held ? Font.callout : .caption).weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(1).fixedSize()
            .shadow(color: Color(uiColor: .systemBackground), radius: 1)
            .shadow(color: Color(uiColor: .systemBackground), radius: 1)
            .offset(y: marker == .held ? MapPinHitArea.heldLocationSide + 7 : LocationMarkerBadge.diameter + 6)
            .transaction { $0.animation = nil }
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    @ViewBuilder private func locationGlyph(_ marker: SimulatedLocationMarker, at coordinate: CLLocationCoordinate2D,
                                            proxy: MapProxy, routeCaption: Bool, projected: Bool = false) -> some View {
        switch marker {
        case .held:
            heldLocationMarker(at: coordinate)
        case .moving:
            movingLocationGlyph(at: coordinate, proxy: proxy, routeCaption: routeCaption, projected: projected)
                .allowsHitTesting(!projected)
                .accessibilityElement(children: .ignore)
#if ELSEPIN_UI_TESTING
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    ValidationFollowTrace.record("g", at: CGPoint(x: frame.midX, y: frame.midY))
                }
#endif
                .accessibilityLabel(session.journey?.state == .paused ? "Paused route location marker" : "Moving location marker")
                .accessibilityIdentifier("map.movingLocationMarker")
                .accessibilityValue(preferences.movingLocationSymbol.title)
                .accessibilityActions {
                    if !showsMapControl(.jump), let route = selectableJumpRoute {
                        Button("Choose route jump point") {
                            routeJump = ActiveRouteContext(route: route, generation: session.commandGeneration)
                        }
                    }
                }
        case .lastKnown:
            simulatedMarker(icon: "clock.arrow.circlepath", isLastKnown: true)
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last known simulated location")
                .accessibilityIdentifier("map.lastKnownLocationMarker")
        }
    }

    @ViewBuilder private func movingLocationGlyph(at coordinate: CLLocationCoordinate2D, proxy: MapProxy,
                                                   routeCaption: Bool, projected: Bool) -> some View {
        let glyph = simulatedMarker(icon: preferences.movingLocationSymbol.icon(travelMode: session.travelMode))
        if !session.joystickActive, let route = session.activeRoute {
            glyph.overlay(alignment: .top) {
                if routeCaption { locationCaption(simulatedLocationTitle(for: .moving), for: .moving) }
            }
                .modifier(RouteMarkerInterpolation(track: route.track, routeID: route.id,
                    generation: session.commandGeneration, anchor: RoutePoint(coordinate), proxy: proxy,
                    enabled: routeMarkerPresentationEnabled, updates: session.routeMarkerPresentation))
                .background { if !projected { RouteMarkerPriority() } }
        } else {
            glyph
        }
    }

    private func simulatedLocationTitle(for marker: SimulatedLocationMarker) -> String {
        switch marker {
        case .held: return "Held location"
        case .moving: return session.journey?.state == .paused ? "Paused route location" : "Simulated location"
        case .lastKnown: return "Last known simulated location"
        }
    }

    private func simulatedMarker(icon: String, isLastKnown: Bool = false) -> some View {
        LocationMarkerBadge(icon: icon, style: preferences.visualStyle, isLastKnown: isLastKnown)
    }

    @ViewBuilder private func heldLocationMarker(at coordinate: CLLocationCoordinate2D) -> some View {
        let selected = preferences.heldLocationSymbol
        let mode = session.travelMode
        let generation = session.commandGeneration
        let workspace = AppDataWorkspace.shared.context.generation
        let marker = simulatedMarker(icon: selected.icon(travelMode: mode))
            .frame(width: MapPinHitArea.heldLocationSide, height: MapPinHitArea.heldLocationSide)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Held location marker")
            .accessibilityValue(selected.title)
            .accessibilityIdentifier("map.heldLocationMarker")
        if simulatedLocationMarker.allowsCustomization(mapIsInteractive: visualUpdatesEnabled) {
            marker
                .accessibilityHint("Touch and hold to change the symbol.")
                .contextMenu {
                    ForEach(MapLocationSymbol.allCases) { symbol in
                        Button {
                            guard visualUpdatesEnabled,
                                  session.commandGeneration == generation,
                                  AppDataWorkspace.shared.context.generation == workspace,
                                  let current = heldLocation, RoutePoint(current) == RoutePoint(coordinate) else { return }
                            preferences.heldLocationSymbol = symbol
                        } label: {
                            Label(symbol.title, systemImage: selected == symbol ? "checkmark" : symbol.icon(travelMode: mode))
                        }
                    }
                }
        } else {
            marker.allowsHitTesting(false)
        }
    }

    private func mapWithGestures(_ proxy: MapProxy, nativeMarker: Bool) -> some View {
        Map(position: $position, interactionModes: interactionModes) {
            mapAnnotations(proxy, nativeMarker: nativeMarker)
        }
            .mapStyle(mapStyle)
            .mapControlVisibility(.hidden)
            // The UIKit delegates handle simultaneous recognition with the map.
            .gesture(pinTapGesture)
            .gesture(pinAdjustmentGesture())
            .gesture(routePressGesture)
    }

    private func homeMap(_ proxy: MapProxy, nativeMarker: Bool) -> some View {
        mapWithGestures(proxy, nativeMarker: nativeMarker)
            .onMapCameraChange(frequency: .onEnd) { context in
                guard visualUpdatesEnabled else { return }
                if let badge = activeFollowBadge, badge.placement?.point != badge.target {
                    projectFollowBadge(badge, proxy: proxy, cameraCenter: RoutePoint(context.camera.centerCoordinate))
                }
                if let settlement = jumpCameraSettlement {
                    let offset = RoutePoint(context.camera.centerCoordinate).distance(to: settlement.destination)
                    if offset <= 80, abs(context.camera.distance - settlement.zoom) <= 50 {
                        jumpCameraSettlement = nil
                        DeveloperLogStore.shared.record("route_seek_camera_settled", ["attempt": settlement.attemptID.uuidString,
                            "offset_metres": DiagnosticNumber.rounded(offset),
                            "zoom_metres": DiagnosticNumber.rounded(context.camera.distance)])
                    }
                }
                updateSavedPinViewport(context, proxy: proxy)
                refreshSavedPins(session.savedPins)
                if position.positionedByUser, session.joystickActive, let coordinate = session.simulated {
                    let point = RoutePoint(coordinate)
                    if displayedJoystickPoint != point { displayedJoystickPoint = point }
                }
#if ELSEPIN_UI_TESTING
                if ValidationFixture.joystickViewport, session.joystickActive, let coordinate = session.simulated {
                    validationJoystickViewport.record(camera: context.camera, coordinate: coordinate,
                        marker: proxy.convert(coordinate, to: .named("routeMap")),
                        mapFrame: mapFrame, manual: position.positionedByUser)
                }
                if ValidationFixture.mapZoomWorkload != nil, context.camera.distance.isFinite,
                   (0...50_000_000).contains(context.camera.distance) {
                    validationMapZoomSettled = String(Int(context.camera.distance.rounded()))
                }
                if ValidationFixture.scenario == "map-pins" {
                    pinVisibilityProbe.didSettle(camera: context.camera)
                    if let correction = pinVisibilityProbe.nextEdgeDistance(widthMeters: savedPinViewport.widthMeters) {
                        position = .camera(MapCamera(centerCoordinate: ValidationFixture.points[1],
                                                     distance: correction, heading: 0, pitch: 0))
                    }
                }
                sampleValidationRoute(proxy)
                if ValidationFixture.scenario == "route-camera", context.camera.distance.isFinite {
                    let offset = RoutePoint(context.camera.centerCoordinate).distance(to: RoutePoint(ValidationFixture.points[0]))
                    validationRouteCamera = "\(offset),\(context.camera.distance),\(context.camera.heading)"
                }
                if ValidationFixture.routeSeekResult != nil {
                    validationSeekViewport.recordSettled(context.camera)
                    if ValidationFixture.routeSeekResult == "accept-after-pan", position.positionedByUser,
                       session.routeJumping, let accepted = session.simulated {
                        validationSeekViewport.releaseAfterPan(accepted: RoutePoint(accepted))
                    }
                }
#endif
                if DeveloperLogStore.shared.enabled {
                    DeveloperLogStore.shared.record("map_viewport_settled", [
                        "style": String(session.mapStyleIndex), "distance": String(context.camera.distance),
                        "visible_pins": String(visibleSavedPins.count), "saved_areas": String(savedMapAreas.count),
                        "route": String(displayedRoute != nil), "pin_adjusting": String(pinAdjusting)])
                    DeveloperLogObserver.shared.recordMapEnergy(reason: "map_settled")
                }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                mapCameraChanged(context.camera, proxy: proxy)
                guard visualUpdatesEnabled else { return }
                recordUserCameraMovement(context.camera)
#if ELSEPIN_UI_TESTING
                if ValidationFixture.routeSeekResult != nil { validationSeekViewport.latest = context.camera }
#endif
                recordRouteTurnViewport(proxy: proxy, center: context.camera.centerCoordinate,
                                        distance: context.camera.distance, heading: context.camera.heading)
                guard needsLiveProjection else {
                    savedPinViewport.deferMeasurement(rect: context.rect)
                    return
                }
                updateSavedPinViewport(context, proxy: proxy)
                refreshSavedPins(session.savedPins, force: false)
            }
            // Keep this overlay on the actual Map, with the same named origin
            // as the gestures and coordinate conversion.
            .overlay(alignment: .topLeading) { interactionOverlay(proxy) }
            .coordinateSpace(name: "routeMap")
            .onReceive(session.locationEvidence.$coordinate) { coordinate in
                guard visualUpdatesEnabled, let coordinate else { return }
                if session.joystickActive {
                    updateJoystickMarker(coordinate, proxy: proxy)
                } else {
                    followRouteReceipt(coordinate, proxy: proxy)
                }
            }
            .onChange(of: session.joystickActive) { _, active in
                displayedJoystickPoint = active ? session.simulated.map { RoutePoint($0) } : nil
                joystickMarkerOffsets.send(.zero)
            }
            .onChange(of: session.journey?.travelledMetres) { previous, current in
                if DeveloperLogObserver.shared.routeTurnCaptureActive, let camera = sketchViewport.camera {
                    recordRouteTurnViewport(proxy: proxy, center: camera.centerCoordinate,
                                            distance: camera.centerCoordinateDistance, heading: camera.heading)
                }
                followRouteProgress(from: previous, to: current, proxy: proxy)
            }
            .onChange(of: selection) { (_: RouteSeek?, value: RouteSeek?) in
                routeSelectionChanged(value, proxy: proxy)
            }
#if ELSEPIN_UI_TESTING
            // The camera can settle before the planner closes, before Pause, or before layout.
            .onChange(of: validationRouteID, initial: true) { _, _ in sampleValidationRoute(proxy) }
            .onChange(of: mapFrame) { _, _ in sampleValidationRoute(proxy) }
            .overlay(alignment: .topLeading) {
                if ValidationFixture.scenario == "pin-adjustment" {
                    ValidationGestureTraceView()
                    VStack {
                        Text(session.pin.map { "\($0.latitude),\($0.longitude)" } ?? "none")
                            .accessibilityIdentifier("validation.adjustedPin")
                        Text(session.simulated == nil ? "No location sent" : "Location sent")
                            .accessibilityIdentifier("validation.pinCommand")
                    }.font(.caption).padding(.top, 280).allowsHitTesting(false)
                } else if ValidationFixture.scenario == "route-camera" {
                    VStack(spacing: 0) {
                        Text(validationRouteCamera).accessibilityIdentifier("validation.routeCamera")
                        Text(verbatim: validationOrientationHistory.isEmpty ? "No orientation feedback" : validationOrientationHistory)
                            .accessibilityIdentifier("validation.routeCameraFeedback")
                    }.font(.caption).padding(.top, 210).allowsHitTesting(false)
                } else if ValidationFixture.routeSeekResult != nil, let accepted = session.simulated {
                    ValidationSeekViewportEvidence(probe: validationSeekViewport, accepted: RoutePoint(accepted))
                        .padding(.top, 210).allowsHitTesting(false)
                }
            }
#endif
    }

#if ELSEPIN_UI_TESTING
    private var validationRouteID: UUID? {
        guard visualUpdatesEnabled, !planner.isPresented,
              ProcessInfo.processInfo.arguments.contains("--read-route-points") else { return nil }
        if ValidationFixture.scenario == "paused", session.routePaused { return session.activeRoute?.id }
        return nil
    }

    private func sampleValidationRoute(_ proxy: MapProxy) {
        guard let id = validationRouteID, let route = displayedRoute, route.id == id,
              let journey = session.journey, !mapFrame.isEmpty else {
            if !validationRouteHoldPoints.isEmpty { validationRouteHoldPoints = [] }
            return
        }
        let coordinates = [80.0, 60.0, 100.0].map { offset in
            route.track.point(at: journey.travelledMetres + offset).coordinate
        }
        // Match the map's gesture space and the joystick probe. XCTest uses window coordinates.
        let points = coordinates.compactMap { coordinate -> CGPoint? in
            guard let point = proxy.convert(coordinate, to: .named("routeMap")),
                  point.x.isFinite, point.y.isFinite else { return nil }
            return CGPoint(x: mapFrame.minX + point.x, y: mapFrame.minY + point.y)
        }
        if validationRouteHoldPoints != points { validationRouteHoldPoints = points }
    }

    private func setValidationPinCamera(_ action: String) {
        followMovement = false
        pinVisibilityProbe.request(action)
        let center = ValidationFixture.points[1]
        switch action {
        case "near":
            position = .camera(MapCamera(centerCoordinate: center, distance: 1_500))
        case "edge", "feet", "miles":
            // Specify a ground span directly. A prior pinch can finish between a
            // camera-distance read and a projection read, mixing different zooms.
            let point = MKMapPoint(center)
            let groundWidth: Double
            if action == "edge" {
                groundWidth = 0.9 * SavedPinVisibility.metersPerMile
            } else {
                // Pick a ground span inside each reported scale interval. The live
                // projection still calculates the label and rule width on the map.
                let rulerCapacity = action == "feet" ? 145 * 0.3048 : 2.25 * SavedPinVisibility.metersPerMile
                groundWidth = rulerCapacity * mapSize.width / min(110, mapSize.width / 3)
            }
            let span = groundWidth / MKMetersPerMapPointAtLatitude(center.latitude)
            position = .rect(MKMapRect(x: point.x - span / 2, y: point.y - span / 8,
                                       width: span, height: span / 4))
        case "rotate":
            guard let camera = pinVisibilityProbe.settledCamera else { return }
            position = .camera(MapCamera(centerCoordinate: camera.centerCoordinate, distance: camera.distance,
                                         heading: 45, pitch: camera.pitch))
        default:
            return
        }
    }

    private func setValidationMapZoom(distance: CLLocationDistance) {
        followMovement = false
        validationMapZoomSettled = ""
        position = .camera(MapCamera(centerCoordinate: ValidationFixture.mapZoomCenter, distance: distance))
        validationMapZoomRequests += 1
    }
#endif

    private func mapCameraChanged(_ camera: MapCamera, proxy: MapProxy) {
        guard visualUpdatesEnabled else { return }
        guard MapViewportSafety.validCamera(latitude: camera.centerCoordinate.latitude,
            longitude: camera.centerCoordinate.longitude, distance: camera.distance,
            pitch: camera.pitch, heading: camera.heading) else { return }
        session.updateJoystickMapHeading(camera.heading)
        updateMarkerProjection(proxy)
        sketchViewport.record(camera)
        if let badge = activeFollowBadge {
            projectFollowBadge(badge, proxy: proxy, cameraCenter: RoutePoint(camera.centerCoordinate))
        }
        if session.joystickActive { DeveloperLogObserver.shared.observedJoystickCameraChange() }
    }

    private func recordRouteTurnViewport(proxy: MapProxy, center: CLLocationCoordinate2D,
                                         distance: Double, heading: Double) {
        let diagnostics = DeveloperLogObserver.shared
        guard diagnostics.routeTurnCaptureActive, visualUpdatesEnabled, let route = session.activeRoute,
              diagnostics.mayRecordRouteTurnViewport(routeID: route.id), let journey = session.journey,
              let coordinate = session.simulated,
              let marker = proxy.convert(coordinate, to: .named("routeMap")) else { return }
        diagnostics.recordRouteTurnViewport(metres: journey.travelledMetres, marker: marker,
            offset: RoutePoint(coordinate).distance(to: RoutePoint(center)),
            zoom: distance, heading: heading, following: followMovement)
    }

    private func updateJoystickMarker(_ coordinate: CLLocationCoordinate2D, proxy: MapProxy) {
        let point = RoutePoint(coordinate)
        guard point != displayedJoystickPoint else { return }
        guard let marker = joystickScreenPoint(coordinate, proxy: proxy) else {
            displayedJoystickPoint = point
            joystickMarkerOffsets.send(.zero)
            return
        }
        let previous = displayedJoystickPoint.flatMap { joystickScreenPoint($0.coordinate, proxy: proxy) }
        if let previous, hypot(previous.x - marker.x, previous.y - marker.y) < 1 {
            // Accumulate fractions of a screen point against the last displayed
            // coordinate. The writer has already preserved the exact position.
            DeveloperLogObserver.shared.observedJoystickMarker(interpolated: false)
            followJoystick(coordinate, marker: marker, previous: previous, proxy: proxy)
            return
        }
        displayedJoystickPoint = point
        var offset = CGSize.zero
        if let previous, !reduceMotion, !session.mapLowPower, !thermallyLimited,
           !reducedResources, session.isSpoofing {
            let dx = previous.x - marker.x, dy = previous.y - marker.y
            if hypot(dx, dy) < 150 { offset = CGSize(width: dx, height: dy) }
        }
        joystickMarkerOffsets.send(offset)
        DeveloperLogObserver.shared.observedJoystickMarker(interpolated: offset != .zero)
        followJoystick(coordinate, marker: marker, previous: previous, proxy: proxy)
    }

    @MainActor private func joystickScreenPoint(_ coordinate: CLLocationCoordinate2D, proxy: MapProxy) -> CGPoint? {
        savedPinViewport.localPoint(for: coordinate, size: mapSize)
            ?? proxy.convert(coordinate, to: .named("routeMap"))
    }

    private var visibleMapRect: CGRect {
        let available = mapFrame.intersection(safeMapFrame)
        guard !available.isEmpty else { return .zero }
        let top = hasMapOverlay ? max(available.minY, toolsFrame.maxY) : available.minY
        let bottom = trayFrame.isEmpty ? available.maxY : min(available.maxY, trayFrame.minY)
        return CGRect(x: available.minX - mapFrame.minX, y: top - mapFrame.minY,
                      width: available.width, height: max(0, bottom - top))
    }

    private func followJoystick(_ coordinate: CLLocationCoordinate2D, marker: CGPoint,
                                previous: CGPoint?, proxy: MapProxy) {
        guard visualUpdatesEnabled, followMovement, !pinAdjusting else { return }
        let labelWidth = ("Simulated location" as NSString).size(withAttributes: [
            .font: UIFont.preferredFont(forTextStyle: .caption1)]).width
        guard let target = MapViewportSafety.joystickFollowCenter(marker: marker, previous: previous,
                  size: mapSize, visibleRect: visibleMapRect, labelWidth: labelWidth) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let interval = session.mapLowPower || thermallyLimited || reducedResources ? 0.75 : 0.30
        guard now - lastJoystickRecenter >= interval, let camera = sketchViewport.camera else { return }
        lastJoystickRecenter = now
        DeveloperLogObserver.shared.requestedJoystickRecenter()
        let center = proxy.convert(target, from: .named("routeMap")) ?? coordinate
        centerJoystick(on: CLLocationCoordinate2DIsValid(center) ? center : coordinate, camera: camera)
    }

    private func centerJoystick(on coordinate: CLLocationCoordinate2D, camera: MKMapCamera) {
        let next = MapCamera(centerCoordinate: coordinate, distance: camera.centerCoordinateDistance,
                             heading: camera.heading, pitch: camera.pitch)
        let animate = !reduceMotion && !session.mapLowPower && !thermallyLimited && !reducedResources
        withAnimation(animate ? .easeOut(duration: 0.24) : nil) { position = .camera(next) }
    }

    private var needsLiveProjection: Bool {
        DisplayEnergyPolicy.needsLiveProjection(
            joystickActive: session.joystickActive, pinsEnabled: preferences.showSavedPinsOnMap,
            hasPins: !session.savedPins.isEmpty)
    }

    private func updateSavedPinViewport(_ context: MapCameraUpdateContext, proxy: MapProxy) {
        savedPinViewport.update(rect: context.rect, size: mapSize,
            heading: context.camera.heading, latitude: context.camera.centerCoordinate.latitude, pitch: context.camera.pitch) {
            proxy.convert($0, from: .named("routeMap"))
        }
    }

    private func measureCurrentViewport(size: CGSize, proxy: MapProxy) {
        guard let rect = savedPinViewport.rect else { return }
        savedPinViewport.update(rect: rect, size: size,
            heading: sketchViewport.camera?.heading ?? 0,
            latitude: sketchViewport.camera?.centerCoordinate.latitude ?? 0,
            pitch: Double(sketchViewport.camera?.pitch ?? 0)) { proxy.convert($0, from: .named("routeMap")) }
        refreshSavedPins(session.savedPins)
    }

    private func refreshSavedPins(_ pins: [SavedPlace], force: Bool = true) {
        guard visualUpdatesEnabled else { return }
        guard savedPinViewport.shouldRefresh(maximumMiles: SavedPinVisibility.defaultMiles,
            enabled: preferences.showSavedPinsOnMap, force: force) else { return }
        let visible = preferences.showSavedPinsOnMap && savedPinViewport.isVisible(
            maximumMiles: SavedPinVisibility.defaultMiles)
            ? savedPinViewport.visiblePins(pins) : []
        if visibleSavedPins != visible { visibleSavedPins = visible }
#if ELSEPIN_UI_TESTING
        if ValidationFixture.scenario == "map-pins" {
            pinVisibilityProbe.record(width: savedPinViewport.widthMeters, pins: visible.count, continuous: !force)
        }
#endif
        if let selectedSavedPin, !visible.contains(where: { $0.id == selectedSavedPin }) {
            self.selectedSavedPin = nil
        }
    }

    private func routeSelectionChanged(_ value: RouteSeek?, proxy: MapProxy) {
        if value == nil { routeTouchMap.map = nil; markerDragging = false }
        updateMarkerProjection(proxy)
    }

    private var pinTapGesture: MapPinTapGesture {
        MapPinTapGesture(enabled: canPlacePin, heldLocation: heldLocation) { coordinate in
            guard canPlacePin else { return }
            followMovement = false
            DeveloperLogStore.shared.record("map_pin_input", ["projection": "native map"])
            selectedSavedPin = nil
            session.selectPin(coordinate)
        }
    }

    private var routePressGesture: RouteMapPressGesture {
        let routeID = session.activeRoute?.id
        return RouteMapPressGesture(enabled: canSnapRouteMarker,
            canBegin: { touch in
                guard canSelectRouteMarker, session.activeRoute?.id == routeID,
                      let candidate = markerCandidate(touch) else { return false }
                return candidate.distance <= 44
            }, onPress: { touch in
                guard canSelectRouteMarker, session.activeRoute?.id == routeID else { return }
                markerTrace = RouteDiagnosticAttempt(kind: .marker, routeID: routeID)
                markerTrace?.record("hold_began")
                routeTouchMap.map = touch.map
                markerDragging = true
                DeveloperLogStore.shared.record("route_marker_hold_began")
                placeMarker(touch, requireNearRoute: true)
                DeveloperLogStore.shared.record("route_marker_hold_ready", ["selected": String(selection != nil)])
                markerTrace?.record("marker_ready", ["selected": String(selection != nil)])
            }, onMoved: { touch in
                guard canSelectRouteMarker, session.activeRoute?.id == routeID else { return }
                placeMarker(touch, requireNearRoute: false)
            }, onEnded: { touch, cancelled in
                guard canSelectRouteMarker, session.activeRoute?.id == routeID else { return }
                if !cancelled, let touch { placeMarker(touch, requireNearRoute: false) }
                if !cancelled, selection != nil { didPlaceRouteJumpMarker = true }
                markerDragging = false
                refreshMarkerDeadline()
                DeveloperLogStore.shared.record("route_marker_hold_ended", ["cancelled": String(cancelled),
                    "metres": selection.map { String($0.metres) } ?? "none"])
                markerTrace?.record("hold_ended", ["cancelled": String(cancelled)])
            })
    }

    private func interactionOverlay(_ proxy: MapProxy) -> some View {
        GeometryReader { geometry in
            magnifierOverlay(proxy, size: geometry.size)
            routeMarkerOverlay(proxy, size: geometry.size)
        }
        // A hidden map needs no screen projection. Observe nil while away so
        // returning always measures the visible viewport, even at the same size.
        .onGeometryChange(for: CGRect?.self) { [isVisible] geometry in
            isVisible ? geometry.frame(in: .global) : nil
        } action: { frame in
            if let frame, frame != mapFrame { mapFrame = frame }
        }
        .onGeometryChange(for: CGSize?.self) { [isVisible] geometry in
            isVisible ? geometry.size : nil
        } action: { size in
            guard let size else { return }
            if size != mapSize { mapSize = size }
            measureCurrentViewport(size: size, proxy: proxy)
        }
        .onChange(of: visualUpdatesEnabled && needsLiveProjection) { _, needed in
            if needed, savedPinViewport.widthMeters == nil {
                measureCurrentViewport(size: mapSize, proxy: proxy)
            }
        }
    }

    @ViewBuilder private func magnifierOverlay(_ proxy: MapProxy, size: CGSize) -> some View {
        if pinAdjusting, let coordinate = adjustedPin,
           let point = proxy.convert(coordinate, to: .named("routeMap")) {
            PinMagnifier(coordinate: coordinate,
                distance: pinAdjustmentCamera?.centerCoordinateDistance ?? 1000,
                heading: pinAdjustmentCamera?.heading ?? 0, style: mapStyle)
                .position(magnifierPosition(near: point, size: size))
        }
    }

    private func magnifierPosition(near point: CGPoint, size: CGSize) -> CGPoint {
        let horizontalInset: CGFloat = 76
        let verticalInset: CGFloat = 86
        let verticalOffset: CGFloat = 130
        let desiredY: CGFloat = point.y > 210 ? point.y - verticalOffset : point.y + verticalOffset
        let maximumX: CGFloat = max(horizontalInset, size.width - horizontalInset)
        let maximumY: CGFloat = max(verticalInset, size.height - verticalInset)
        let x: CGFloat = min(max(horizontalInset, point.x), maximumX)
        let y: CGFloat = min(max(verticalInset, desiredY), maximumY)
        return CGPoint(x: x, y: y)
    }

    @ViewBuilder private func routeMarkerOverlay(_ proxy: MapProxy, size: CGSize) -> some View {
        if selection != nil, let point = markerScreenPoint,
           CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 14).contains(point) {
            markerView(at: point, availableSize: size)
        }
    }

    private var mapCanvas: some View {
        // MapContent and GeometryReader run at different times. Pick a single
        // renderer here so neither can drop the car expecting the other to draw it.
        let badge = activeFollowBadge
        return ZStack(alignment: .top) {
            MapReader { proxy in
                homeMap(proxy, nativeMarker: badge == nil)
                    .overlay(alignment: .topLeading) {
                        if let badge {
                            FollowBadgeLayer(badge: badge) { point in
                                locationGlyph(.moving, at: point.coordinate, proxy: proxy, routeCaption: true, projected: true)
                            }
                        }
                    }
            }
            .background(Color(uiColor: .systemBackground))
            .ignoresSafeArea()
            .allowsHitTesting(!planner.isDrawing)
            if planner.isDrawing {
                SketchMapView(points: drawing.points,
                              tool: drawTool.sketchTool,
                              initialCamera: drawingCamera,
                              initialCenter: session.pin ?? session.simulated ?? session.realCoordinate,
                              mapStyleIndex: session.mapStyleIndex,
                              onPoint: { drawing.append(RoutePoint($0), spacing: 0.05) },
                              onPoints: { coordinates in
                                  var next = drawing
                                  for coordinate in coordinates { next.append(RoutePoint(coordinate), spacing: 0.05) }
                                  drawing = next
                              },
                              onStrokeBegan: { drawingBeforeStroke = drawing; drawing.beginStroke() },
                              onStrokeEnded: { drawing.endStroke(); drawingBeforeStroke = nil },
                              onStrokeCancelled: {
                                  if let before = drawingBeforeStroke { drawing = before }
                                  drawingBeforeStroke = nil
                              },
                              onCameraChanged: { sketchViewport.camera = $0 },
                              onReady: {
                                  guard planner.isDrawing else { return }
                                  withAnimation(drawingAnimation) { sketchReady = true }
                              })
                    .ignoresSafeArea()
                    // Keep a tiny visible contribution while MapKit renders its
                    // first frame; an alpha-zero map can defer rendering entirely.
                    .opacity(sketchReady ? 1 : 0.02)
                    .allowsHitTesting(sketchReady)
                    .transition(.opacity)
            }

            mapTools
        }
        .onGeometryChange(for: CGRect?.self) { [isVisible] geo in
            guard isVisible else { return nil }
            let frame = geo.frame(in: .global)
            let insets = geo.safeAreaInsets
            return CGRect(x: frame.minX + insets.leading, y: frame.minY + insets.top,
                width: max(0, frame.width - insets.leading - insets.trailing),
                height: max(0, frame.height - insets.top - insets.bottom))
        } action: { frame in
            if let frame, frame != safeMapFrame { safeMapFrame = frame }
        }
        .overlay(alignment: .bottom) {
            if planner.isDrawing {
                drawingControls.padding(.horizontal, 16).padding(.bottom, 30)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
#if ELSEPIN_UI_TESTING
        .overlay(alignment: .topLeading) {
            // Keep evidence outside MapKit's annotation tree, alongside the joystick probe.
            if !validationRouteHoldPoints.isEmpty {
                Text("Route camera evidence")
                    .font(.caption2)
                    .accessibilityLabel(validationRouteHoldPoints.map { "\($0.x),\($0.y)" }.joined(separator: ";"))
                    .accessibilityIdentifier("validation.routeHoldPoints")
                    .padding(.top, 210)
                    .allowsHitTesting(false)
            }
            if ValidationFixture.scenario == "map-pins" {
                VStack(alignment: .leading, spacing: 5) {
                    ValidationPinVisibilityControls(probe: pinVisibilityProbe, move: setValidationPinCamera)
                    ValidationPinchSurface().frame(width: 300, height: 90)
                }
                .padding(.leading, 12).padding(.top, toolsHeight + 4)
            }
            if ValidationFixture.joystickViewport && session.joystickActive {
                ValidationJoystickViewportControls(probe: validationJoystickViewport) {
                    guard let coordinate = session.simulated else { return }
                    position = .camera(MapCamera(centerCoordinate: coordinate, distance: 335, heading: 30))
                }
                .padding(.leading, 12).padding(.top, toolsHeight + 4)
            }
        }
#endif
#if ELSEPIN_UI_TESTING
        .overlay(alignment: .top) {
            if let workload = ValidationFixture.mapZoomWorkload {
                // Above mapTools in the hit-test order, and above the
                // screenshot's central map crop and lower session tray.
                ValidationMapZoomControls(
                    settled: validationMapZoomSettled,
                    cameraRequests: validationMapZoomRequests,
                    workloadCount: workload == "route" ? activePolyline?.pointCount ?? 0 : session.savedPins.count,
                    visiblePins: visibleSavedPins.count,
                    move: setValidationMapZoom(distance:)
                )
                .padding(.top, 200)
            }
        }
#endif
        .animation(drawingAnimation, value: planner.isDrawing)
    }

    // Opaque boundaries keep the SwiftUI type checker from solving the map,
    // gestures, lifecycle, timers and sheets as one enormous expression.
    // All @State stays in MapHomeView; extracting these does not reset it.
    private var lifecycleMap: some View {
        mapCanvas
        .onAppear {
            session.updateJoystickMapHeading(sketchViewport.camera?.heading ?? 0)
            session.setMapLocationNeeded(visualUpdatesEnabled)
            consumeIncomingPlace()
        }
        .onChange(of: visualUpdatesEnabled, initial: true) { _, needed in session.setMapLocationNeeded(needed) }
        .onChange(of: canRecheckRouteFollow) { _, allowed in
            if !allowed {
                cancelRouteFollowRecheck()
                followBadge = nil
            }
        }
        .onChange(of: routeMarkerPresentationEnabled, initial: true) { _, needed in
            session.setRouteMarkerPresentationNeeded(needed)
        }
        .onChange(of: incomingPlace.map { RoutePoint($0.coordinate) }) { _, _ in consumeIncomingPlace() }
        .onChange(of: isVisible) { _, visible in if visible { consumeIncomingPlace() } }
        .onChange(of: canAdjustPin) { _, allowed in if !allowed { pinAdjusting = false; adjustedPin = nil } }
        .onDisappear {
            cancelRouteFollowRecheck()
            orientationFeedback = nil
            pinAdjusting = false; adjustedPin = nil
            markerDragging = false; routeTouchMap.map = nil; selection = nil
            session.setMapLocationNeeded(false)
            session.setRouteMarkerPresentationNeeded(false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { markerDragging = false; routeTouchMap.map = nil; selection = nil }
        }
    }

    private var observedRouteMap: some View {
        lifecycleMap
        .onChange(of: selection == nil) { _, cleared in
            if cleared {
                markerTrace?.record("preview_cleared")
                markerTrace = nil
            }
        }
        .onChange(of: session.activeRoute?.id, initial: true) { _, id in
            readingInstruction = nil
            dismissStaleRouteSearch()
            selection = nil
            routeTouchMap.map = nil
            followBadge = nil
            markerDragging = false
            jumpCameraIntent = nil
            jumpCameraSettlement = nil
            dismissingJumpSheet = false
            if snapIndex?.routeID != id { snapIndex = nil }
            orientationFeedback = nil
            courseUp = false
            if id != nil {
                routeOverview = nil
                followMovement = true
#if ELSEPIN_UI_TESTING
                if ValidationFixture.tightTurns, let route = session.activeRoute {
                    followMovement = ValidationFixture.tightTurnFollow
                    position = .camera(MapCamera(centerCoordinate: route.track.point(at: 20).coordinate,
                                                distance: ValidationFixture.tightTurnZoom))
                    lastCameraUpdate = Date()
                    return
                }
#endif
                if let route = session.activeRoute {
                    lastCameraUpdate = Date()
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        position = routeDetailPosition(route.track.point(at: session.journey?.travelledMetres ?? 0).coordinate)
                    }
                }
            }
        }
        .task(id: session.activeRoute?.id) {
            guard let route = session.activeRoute, let index = await route.prepareSnapIndex(),
                  !Task.isCancelled, session.activeRoute?.id == route.id else { return }
            snapIndex = (route.id, index)
        }
        .onChange(of: session.commandGeneration) { _, _ in dismissStaleRouteSearch() }
        .onChange(of: canSelectRouteMarker) { _, allowed in
            if !allowed { selection = nil; markerDragging = false; routeTouchMap.map = nil }
        }
        .onChange(of: session.journey == nil && routeOverview != nil ? visibleMapRect : .zero) { _, visible in
            // The prepared card may finish layout after the polyline. Observe
            // overlay geometry only, and leave detail views and manual pans alone.
            guard !visible.isEmpty, session.journey == nil, routeOverview != nil, !position.positionedByUser,
                  let next = overviewPosition, next != position else { return }
            position = next
        }
        .onChange(of: displayedRoute?.id, initial: true) { _, id in
            if displayedPolyline?.routeID != id { displayedPolyline = nil }
            if let route = displayedRoute, let line = route.preparedMapPolyline {
                displayedPolyline = (route.id, line)
            }
            if session.journey == nil {
                routeOverview = nil
                if let route = displayedRoute, activePolyline != nil {
                    showRouteOverview(returningTo: routeDetailPosition(route.track.point(at: 0).coordinate))
                }
            }
        }
        .task(id: displayedRoute?.id) {
            guard let route = displayedRoute, displayedPolyline?.routeID != route.id else { return }
            let initialPosition = position
            guard let line = await route.prepareMapPolyline(), !Task.isCancelled,
                  displayedRoute?.id == route.id else { return }
            displayedPolyline = (route.id, line)
            if session.journey == nil, routeOverview == nil, position == initialPosition || !position.positionedByUser {
                showRouteOverview(returningTo: routeDetailPosition(route.track.point(at: 0).coordinate))
            }
        }
        .onChange(of: session.routeSeekCompletion, initial: true) { _, _ in revealAcknowledgedJump() }
        .onChange(of: session.routeJumping) { _, jumping in
            if !jumping, visualUpdatesEnabled, session.routeSeekCompletion == nil { jumpCameraIntent = nil }
        }
        .onChange(of: visualUpdatesEnabled) { _, enabled in
            if enabled, session.joystickActive {
                displayedJoystickPoint = session.simulated.map { RoutePoint($0) }
            }
            guard enabled else { return }
            refreshSavedPins(session.savedPins)
            if session.routeSeekCompletion != nil { revealAcknowledgedJump() }
            else if !session.routeJumping, followMovement, session.activeRoute != nil, jumpCameraIntent == nil {
                centerOnLocation(preserveRouteZoom: true)
            }
            if !session.routeJumping { jumpCameraIntent = nil }
        }
        .onChange(of: showsOrientationFeedback) { _, showsFeedback in
            if !showsFeedback { orientationFeedback = nil }
        }
        .onChange(of: session.joystickGestureID) { _, _ in
            followMovement = true
            if position.positionedByUser, let camera = sketchViewport.camera {
                position = .camera(MapCamera(centerCoordinate: camera.centerCoordinate,
                    distance: camera.centerCoordinateDistance, heading: camera.heading, pitch: camera.pitch))
            }
            lastJoystickRecenter = -.infinity
        }
        .onChange(of: position.positionedByUser) { _, isUser in
            if isUser {
                followMovement = false
                routeOverview = nil
            }
        }
        .onChange(of: drawTool) { _, _ in drawing.endStroke() }
    }

    private var timedMap: some View {
        observedRouteMap
        .task(id: orientationFeedback?.id) {
            guard let id = orientationFeedback?.id else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            if orientationFeedback?.id == id { orientationFeedback = nil }
        }
        .task(id: selection?.expiresAt) {
            guard let current = selection else { return }
            let delay = max(0, current.expiresAt.timeIntervalSinceNow)
            do { try await Task.sleep(nanoseconds: UInt64(min(delay, 30) * 1_000_000_000)) } catch { return }
            if !markerDragging, selection?.routeID == current.routeID, selection?.expiresAt == current.expiresAt { selection = nil }
        }
        .task(id: session.jumpUndo?.expiresAt) {
            guard let undo = session.jumpUndo else { undoVisible = false; return }
            let delay = undo.expiresAt.timeIntervalSinceNow
            undoVisible = undo.isValid(routeID: session.activeRoute?.id, now: Date())
            guard delay > 0 else { return }
            do { try await Task.sleep(nanoseconds: UInt64(min(delay, RouteJumpUndo.duration) * 1_000_000_000)) } catch { return }
            if session.jumpUndo?.expiresAt == undo.expiresAt { undoVisible = false }
        }
    }

    var body: some View {
        timedMap
        .onChange(of: session.savedPins, initial: true) { _, pins in refreshSavedPins(pins) }
        .onChange(of: session.namedAreas, initial: true) { _, areas in
            savedMapAreas = areas.map(SavedMapArea.init)
        }
        .onChange(of: preferences.showSavedPinsOnMap) { _, _ in refreshSavedPins(session.savedPins) }
        .onChange(of: session.mapStyleIndex) { _, value in
            DeveloperLogStore.shared.record("map_style_changed", ["style": String(value), "route": String(displayedRoute != nil)])
            DeveloperLogObserver.shared.recordMapEnergy(reason: "map_style")
        }
        .onReceive(NotificationCenter.default.publisher(for: .elsepinPreviewPlace)) { note in
            guard let place = note.object as? RoutePlace else { return }
            previewPlace(place)
        }
        .sheet(isPresented: $showPathEditor) {
            PathEditorSheet(title: "Edit drawing", points: drawing.points) { edited in drawing.replacePoints(edited); return nil }
        }
        // Fixed-coordinate entries (map star, recent pin, along-route save) use
        // the compact naming card over the map. The Library location editor
        // remains its own full-screen screen.
        .sheet(item: $pinEditor) { draft in
            PinEditor.presented(draft)
        }
        .sheet(item: $readingInstruction, onDismiss: { dismissingJumpSheet = false }) { context in
            RouteDirectionsSheet(route: context.route, generation: context.generation) {
                recordQueuedJump()
                dismissingJumpSheet = true
                selection = nil
                readingInstruction = nil
            }
            .dynamicTypeSize(typeSize)
        }
        .sheet(item: $routeJump, onDismiss: { dismissingJumpSheet = false }) { context in
            RouteJumpSheet(length: context.route.track.length, initialFraction: session.journey?.fraction ?? 0,
                           canConfirm: canSelectRouteMarker && context.isCurrent(in: session)) { metres in
                guard canSelectRouteMarker, context.isCurrent(in: session) else { return }
                let target = RouteSeek(routeID: context.id, metres: metres, expiresAt: Date().addingTimeInterval(30))
                if session.seekRoute(target, pairing: pairing) {
                    recordQueuedJump()
                    dismissingJumpSheet = true
                    selection = nil
                    routeJump = nil
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            thermallyLimited = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        }
        .sheet(item: $browsedRoute, onDismiss: {
            if let draft = pendingBrowsePin { pendingBrowsePin = nil; pinEditor = draft }
            else if let choice = pendingBrowseStop, choice.context.isCurrent(in: session) {
                showBrowseStopConfirmation = true
            }
        }) { context in
            NavigationStack {
                RouteStopSearchSheet(route: context.route, fromMetres: context.fromMetres, browsing: true, onSavePin: { place in
                    let saved = session.savedPins.first { $0.id == "\(place.coordinate.latitude),\(place.coordinate.longitude)" }
                    let draft = PinDraft(place: saved, center: place.coordinate, selectedCoordinate: place.coordinate)
                    draft.name = saved?.name ?? NameLimit.pin.suggestion(place.name)
                    // Present the editor after the route-search sheet has dismissed.
                    pendingBrowsePin = draft
                }) { place, matchedMetres in
                    guard context.isCurrent(in: session) else { return }
                    pendingBrowseStop = (context, place, matchedMetres)
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { browsedRoute = nil } } }
            }
        }
        .alert("Hold location and edit this route?", isPresented: $showBrowseStopConfirmation) {
            Button("Hold location and add stop") { beginBrowseStopEdit() }
            Button("Cancel", role: .cancel) { pendingBrowseStop = nil }
        } message: {
            Text("Your location stays here while you edit. Tap Show route, then Start route to travel from the beginning.")
        }
        .onChange(of: session.journey == nil) { _, stopped in
            if stopped { finishBrowseStopEditIfReady() }
        }
        .sheet(isPresented: $showSearch, onDismiss: finishPlaceSearch) {
            RoutePlaceSearchSheet(title: "Where to?", nearbySearchRegion: savedPinViewport.rect.map { MKCoordinateRegion($0) }, onPreviewTeleport: { place in
                pendingPin = place
            }, onChooseTrip: { trip in pendingSavedTrip = trip },
               hasPreparedRoute: planner.preparedRoute != nil,
               directPreview: preferences.mapInterface.isSimple,
               onSaveFixedPin: { draft in pendingSearchPinDraft = draft }) { place in
                // Simple always previews the same place card as a map tap.
                // Advanced keeps its direct planner handoff.
                if preferences.mapInterface.isSimple { pendingPin = place }
                else { pendingDestination = place }
            }
                .dynamicTypeSize(typeSize)
                .presentationBackground { ElsepinCanvas() }
        }
    }

    private func finishPlaceSearch() {
        // Present a compact Save pin card at map level, never behind a full-height
        // search sheet. The draft keeps its coordinate and typed name.
        if let draft = pendingSearchPinDraft {
            pendingSearchPinDraft = nil
            pinEditor = draft
            return
        }
        if let place = pendingPin {
            planner.discardPreparedRoute()
            session.selectPin(place.coordinate, name: place.name)
            previewPlace(place)
            pendingPin = nil
        } else if let trip = pendingSavedTrip {
            pendingSavedTrip = nil
            guard session.journey == nil, !session.isBusy else { return }
            if library.trips.contains(where: { $0.id == trip.id }) { planner.useSaved(trip) }
            else { planner.useRecent(trip) }
        } else if let destination = pendingDestination {
            planner.initializeNewRouteIfNeeded(session: session, smooth: session.smoothMovement)
            planner.plan(to: destination, defaultOrigin: session.defaultRouteOrigin, mode: planner.draftMode)
            pendingDestination = nil
        }
    }

    private func dismissStaleRouteSearch() {
        if let readingInstruction, !readingInstruction.isCurrent(in: session) { self.readingInstruction = nil }
        if let browsedRoute, !browsedRoute.isCurrent(in: session) { self.browsedRoute = nil }
        if let choice = pendingBrowseStop, !choice.context.isCurrent(in: session) {
            pendingBrowseStop = nil
            showBrowseStopConfirmation = false
        }
        if let edit = pendingRouteEdit, edit.generation != session.commandGeneration {
            pendingRouteEdit = nil
        }
    }

    private func beginBrowseStopEdit() {
        guard pendingRouteEdit == nil else { return }
        guard let choice = pendingBrowseStop, choice.context.isCurrent(in: session), let route = session.activeRoute,
              route.stops.count < 8, !session.isBusy else {
            pendingBrowseStop = nil
            return
        }
        if let metres = choice.matchedMetres, let journey = session.journey, metres < journey.travelledMetres {
            pendingBrowseStop = nil
            session.lastError = "You've passed this place. Search again for a stop ahead."
            return
        }
        let trip = route.savedTrip(name: route.name, mode: session.travelMode,
            speed: session.speedMPH(for: session.travelMode), smooth: session.currentSmoothMovement,
            arrival: session.arrivalChoice)
        pendingRouteEdit = (trip, session.activeSavedTripID, choice.place, choice.matchedMetres, choice.context.generation)
        pendingBrowseStop = nil
        session.stopRoute()
        finishBrowseStopEditIfReady()
    }

    private func finishBrowseStopEditIfReady() {
        guard session.journey == nil, let edit = pendingRouteEdit else { return }
        pendingRouteEdit = nil
        guard session.commandGeneration == edit.generation else { return }
        planner.useSaved(edit.trip)
        planner.editingTripID = edit.savedID
        planner.addWaypoint(edit.place, mode: edit.trip.mode, speedMPH: edit.trip.speedMPH,
                            matchedMetres: edit.matchedMetres)
    }

    private var toolbarSpacing: CGFloat {
        interfaceScale.compactMetric(regular: typeSize.isAccessibilitySize ? 6 : 8, compact: 6, textSize: typeSize)
    }
    private var toolbarCapsulePadding: CGFloat { typeSize.isAccessibilitySize || compactControls ? 2 : 4 }

    private func showsMapControl(_ control: OptionalMapControl) -> Bool {
        let context: MapInterfaceContext = session.journey != nil ? (session.routePaused ? .paused : .running)
            : planner.preparedRoute != nil ? .prepared : .idle
        // Simple never edits a preset. The shared rule keeps Advanced identical.
        return preferences.mapInterface.shows(control, context: context, vpnShortcut: preferences.showVPNShortcut)
    }

    private var showsSimpleIdleHint: Bool {
        preferences.mapInterface.isSimple && session.journey == nil && planner.preparedRoute == nil
            && !session.pinIsPreview && session.pin == nil && !session.joystickActive && visualUpdatesEnabled
    }
    private var showsStatus: Bool { session.hasSession || session.status.isDropped || session.stopResult != nil }
    private var showsRouteHeader: Bool {
        session.activeRoute != nil && session.journey != nil
            && showsMapControl(.directions)
    }
    private var showsSearchLauncher: Bool { session.journey == nil && showsMapControl(.search) }
    private var showsRouteEditor: Bool {
        showsMapControl(.edit) && (session.journey != nil || planner.preparedRoute != nil)
    }
    private var showsDrawTool: Bool { showsMapControl(.draw) && displayedRoute == nil }
    private var showsVPNTool: Bool {
#if ELSEPIN_TUNNEL_SIGNING_CHECK
        preferences.showVPNShortcut && showsMapControl(.vpn)
#else
        false
#endif
    }
    private var showsActiveBookmark: Bool {
        showsMapControl(.favorite) && !session.pinIsPreview && (displayedRoute != nil || session.simulated != nil)
    }
    private var showsMapToolsGroup: Bool {
        showsRouteEditor || showsMapControl(.layers) || showsDrawTool || showsActiveBookmark || showsVPNTool
    }
    private var showsRouteOverview: Bool { showsMapControl(.overview) && displayedRoute != nil }
    private var showsCameraControls: Bool { showsRouteOverview || showsMapControl(.follow) }
    private var showsJumpHint: Bool {
        showsMapControl(.jumpHint) && canSnapRouteMarker && selection == nil && !didPlaceRouteJumpMarker
            && !typeSize.isAccessibilitySize && !voiceOverEnabled
    }
    private var selectableJumpRoute: PlannedRoute? {
        guard canSelectRouteMarker, let route = session.activeRoute,
              route.track.length.isFinite, route.track.length > 0 else { return nil }
        return route
    }
    private var showsJumpChooser: Bool {
        showsMapControl(.jump) && selectableJumpRoute != nil
            && (voiceOverEnabled || typeSize.isAccessibilitySize || preferences.mapInterface.isMinimized)
    }
    private var showsUndoJump: Bool {
        showsMapControl(.jump) && undoVisible
            && session.jumpUndo?.isValid(routeID: session.activeRoute?.id, now: Date()) == true
    }
    private var showsTrailingTools: Bool { showsUndoJump || showsJumpChooser || showsCameraControls }
    private var showsMapLegend: Bool {
        (showsOrientationFeedback && orientationFeedback != nil)
    }
    private var hasMapOverlay: Bool {
        showsStatus || (!planner.isDrawing &&
            (showsRouteHeader || showsSearchLauncher || showsMapToolsGroup || showsTrailingTools || showsMapLegend || showsJumpHint))
    }

    private var mapTools: some View {
        Group {
            if hasMapOverlay {
                mapToolsContent
                    .padding(.horizontal, 16).safeAreaPadding(.top, 8)
            } else {
                Color.clear.frame(height: 0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onGeometryChange(for: CGRect?.self) { [isVisible] geometry in
            isVisible ? geometry.frame(in: .global) : nil
        } action: { frame in
            if let frame, frame != toolsFrame { toolsFrame = frame }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            guard height.isFinite, height >= 0 else { return }
            onToolsHeightChange(hasMapOverlay ? height : 0)
        }
        .onChange(of: hasMapOverlay, initial: true) { _, visible in
            if !visible { onToolsHeightChange(0) }
        }
    }

    private var mapToolsContent: some View {
        VStack(spacing: interfaceScale.compactMetric(regular: 10, compact: 6, textSize: typeSize)) {
            if showsStatus && (planner.isDrawing || (!showsRouteHeader && !showsSearchLauncher)) {
                StatusBarView(isVisible: visualUpdatesEnabled)
                    .elsepinGlass(.mapLabel, in: Circle())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if showsRouteHeader, let route = session.activeRoute, let journey = session.journey, !planner.isDrawing {
                let step = session.currentRouteInstruction
                let stepDistance = step?.usesStepDistance(routeSource: route.source) == true
                let endDistance = stepDistance ? (step?.endDistance ?? route.track.length) : route.track.length
                let remainingMetres = max(0, endDistance - journey.travelledMetres)
                RouteDirectionsCard(showStatus: showsStatus, isVisible: visualUpdatesEnabled, instruction: step?.text ?? route.destination.name,
                                    remainingMetres: remainingMetres, showsStepDistance: stepDistance,
                                    showsInstruction: step != nil,
                                    motionAllowed: !reduceMotion && !session.mapLowPower,
                                    openDirections: {
                                        readingInstruction = ActiveRouteContext(route: route, generation: session.commandGeneration)
                                    }).id(route.id)
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                // Exercise the retired browser only in its isolated regression fixtures.
                if ProcessInfo.processInfo.arguments.contains("--route-browser-fixture") {
                    Button("Open test browser") {
                        pendingBrowseStop = nil
                        browsedRoute = ActiveRouteContext(route: route, generation: session.commandGeneration,
                                                         fromMetres: journey.travelledMetres)
                    }
                    .accessibilityIdentifier("validation.routeBrowser")
                }
#endif
            }
            if showsSearchLauncher && !planner.isDrawing {
                HStack(spacing: 0) {
                    searchLauncher
                    if showsStatus { StatusBarView(isVisible: visualUpdatesEnabled).padding(.trailing, 4) }
                }
                // Keep the combined glass surface out of both button frames.
                // Interactive glass on the container expands the search target
                // across the adjacent connection button.
                .background {
                    Color.clear
                        .elsepinGlass(.mapControl, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .anchorPreference(key: TourSearchBounds.self, value: .bounds) { $0 }
            }
            if showsSimpleIdleHint {
                Text("Tap the map to choose a place.")
                    .font(.footnote)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .elsepinGlass(.mapLabel, in: Capsule())
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("map.simpleHint")
            }
            if !planner.isDrawing {
                if showsMapToolsGroup || showsTrailingTools {
                    MapToolbarLayout(spacing: toolbarSpacing) {
                        if showsMapToolsGroup { controls }
                        if showsTrailingTools {
                            HStack(spacing: toolbarSpacing) {
                                undoJumpButton
                                routeJumpButton
                                cameraControls
                            }.layoutValue(key: TrailingMapTools.self, value: true)
                        }
                    }
                }
                if showsOrientationFeedback, orientationFeedback != nil { mapLegend }
                if showsJumpHint {
                    Text(compactControls ? "Hold route to jump" : "Hold the route to place a jump marker")
                        .font(.footnote).padding(.horizontal, 12).padding(.vertical, 6)
                        .elsepinGlass(.mapControl, in: Capsule()).allowsHitTesting(false)
                        .accessibilityIdentifier("map.routeJumpHint")
                }
            }
        }
    }

    private var searchLauncher: some View {
        Button { showSearch = true } label: {
            HStack(spacing: 10) {
                ElsepinMapIcon(selection: preferences.iconSelection, size: compactControls ? 28 : 34)
                Text("Where do you want to go?")
                    .elsepinTitle(.headline, fallbackWeight: .semibold)
                    .foregroundStyle(.primary)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.leading, interfaceScale.compactMetric(regular: 10, compact: 8, textSize: typeSize))
            .padding(.trailing, showsStatus ? 4 : 16)
            .padding(.vertical, interfaceScale.compactMetric(regular: 7, compact: 4, textSize: typeSize))
            .frame(minHeight: compactControls ? 44 : 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Where do you want to go?")
        .accessibilityIdentifier("map.whereTo")
    }

    private var mapLegend: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if showsOrientationFeedback, let orientationFeedback {
                Text(orientationFeedback.title)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .elsepinGlass(.mapControl, in: Capsule())
                    .layoutPriority(1)
                    .accessibilityIdentifier("map.orientationFeedback")
#if ELSEPIN_UI_TESTING
                    .onAppear {
                        guard ValidationFixture.scenario == "route-camera" else { return }
                        validationOrientationStarted = (orientationFeedback.id, ProcessInfo.processInfo.systemUptime)
                    }
                    .onDisappear {
                        guard ValidationFixture.scenario == "route-camera", let start = validationOrientationStarted,
                              start.id == orientationFeedback.id else { return }
                        let elapsed = ProcessInfo.processInfo.systemUptime - start.uptime
                        validationOrientationHistory += "\(orientationFeedback.title)@\(elapsed);"
                        validationOrientationStarted = nil
                    }
#endif
            }
        }
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            if showsRouteEditor {
                if session.journey != nil {
                    mapButton("point.topleft.down.to.point.bottomright.curvepath", label: "Route details") { planner.isPresented = true }
                } else {
                    mapButton("point.topleft.down.to.point.bottomright.curvepath", label: "Edit prepared route") { planner.editPreparedRoute() }
                }
            }
            if showsMapControl(.layers) {
                MapOptionsMenu(mapStyle: $session.mapStyleIndex)
            }
            if showsActiveBookmark { MapFavoriteButton() }
            if showsDrawTool {
                mapButton("pencil.tip", label: "Draw a route") { beginDrawing() }
            }
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            if showsVPNTool { DevelopmentVPNMapButton() }
            #endif
        }.padding(toolbarCapsulePadding).elsepinGlass(.mapControl, in: Capsule())
    }

    @ViewBuilder private var cameraControls: some View {
        if showsRouteOverview {
            HStack(spacing: 0) {
                mapButton(routeOverview == nil ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                          label: routeOverview == nil ? "Route overview" : "Return to route detail") { toggleRouteOverview() }
                    .disabled(activePolyline == nil && routeOverview == nil)
                if showsMapControl(.follow) { followButton }
            }
            .padding(toolbarCapsulePadding)
            .background {
                Color.clear
                    .elsepinGlass(.mapControl, in: Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else if showsMapControl(.follow) {
            followButton.background {
                Color.clear
                    .elsepinGlass(.mapControl, in: Circle())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private var followButton: some View {
        let onRoute = session.activeRoute != nil && session.journey != nil
        let togglesOrientation = onRoute && followMovement
        let facingTravel = onRoute && followMovement && courseUp
        return Button {
            guard visualUpdatesEnabled else { return }
            if togglesOrientation { courseUp.toggle() }
            routeOverview = nil
            followMovement = true
            selection = nil
            centerOnLocation(userInitiated: true)
            if togglesOrientation {
                let title = orientationTitle
                orientationFeedback = OrientationFeedback(title: title)
                if voiceOverEnabled { UIAccessibility.post(notification: .announcement, argument: title) }
            }
        } label: {
            Image(systemName: facingTravel ? "location.north.line.fill" : (followMovement ? "location.fill" : "location"))
                .font(.system(size: compactControls ? 17 : 20))
                .frame(width: compactControls ? 44 : 46, height: compactControls ? 44 : 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(togglesOrientation ? (facingTravel ? "Face north" : "Face direction of travel") : "Follow latest location")
        .accessibilityValue(followMovement ? (onRoute ? orientationTitle : "Following location") : "Browsing map")
        .accessibilityIdentifier("map.follow")
    }

    private func updateMarkerProjection(_ proxy: MapProxy) {
        guard let selected = selection, let route = session.activeRoute, selected.routeID == route.id else {
            if markerScreenPoint != nil { markerScreenPoint = nil }
            return
        }
        let projected = proxy.convert(route.track.point(at: selected.metres).coordinate, to: .named("routeMap"))
        let point = projected.flatMap { $0.x.isFinite && $0.y.isFinite ? $0 : nil }
        if markerScreenPoint != point { markerScreenPoint = point }
    }

    private func markerCandidate(_ touch: NativeRouteTouch) -> RouteScreenSnap? {
        guard let coordinate = touch.coordinate,
              let route = session.activeRoute, let snapIndex, snapIndex.routeID == route.id else { return nil }
        let preferred = selection?.metres ?? session.journey?.travelledMetres ?? 0
        let segments = snapIndex.index.candidateSegments(near: RoutePoint(coordinate), preferredDistance: preferred).compactMap { index -> RouteScreenSegment? in
            guard index > 0, route.track.points.indices.contains(index), route.track.cumulative.indices.contains(index),
                  let start = touch.project(route.track.points[index - 1].coordinate),
                  let end = touch.project(route.track.points[index].coordinate) else { return nil }
            return RouteScreenSegment(start: RouteScreenPoint(x: Double(start.x), y: Double(start.y)),
                                      end: RouteScreenPoint(x: Double(end.x), y: Double(end.y)),
                                      startMetres: route.track.cumulative[index - 1], endMetres: route.track.cumulative[index])
        }
        return RouteScreenSnap.closest(to: RouteScreenPoint(x: Double(touch.point.x), y: Double(touch.point.y)),
                                       segments: segments, preferredDistance: preferred)
    }

    private func placeMarker(_ touch: NativeRouteTouch, requireNearRoute: Bool) {
        guard let route = session.activeRoute, let closest = markerCandidate(touch),
              (!requireNearRoute || closest.distance <= 44),
              let projected = touch.project(route.track.point(at: closest.metres).coordinate),
              touch.map.bounds.insetBy(dx: 14, dy: 14).contains(projected) else { return }
        let expiry = markerDragging ? selection?.expiresAt ?? Date().addingTimeInterval(30) : Date().addingTimeInterval(30)
        // This callback changes only a distance cursor. SwiftUI projects it in
        // onChange/onMapCameraChange, never from the UIKit gesture callback.
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) {
            selection = RouteSeek(routeID: route.id, metres: closest.metres, expiresAt: expiry)
        }
    }

    private func refreshMarkerDeadline() {
        if let selected = selection {
            selection = RouteSeek(routeID: selected.routeID, metres: selected.metres, expiresAt: Date().addingTimeInterval(30))
        }
    }

    private func jumpCircle(_ selected: RouteSeek) -> some View {
        Circle().fill(ElsepinTheme.accentSecondary).frame(width: 28, height: 28)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .frame(width: 48, height: 48)
            .allowsHitTesting(false)
            .accessibilityLabel("Drag route jump marker")
            .accessibilityValue("\(JourneyText.distance(selected.metres)) from route start")
            .accessibilityAction(named: "Cancel route marker") { selection = nil }
            .accessibilityAdjustableAction { direction in
                guard let route = session.activeRoute, selected.routeID == route.id else { return }
                let delta = max(10, route.track.length / 100)
                let target = min(route.track.length, max(0, selected.metres + (direction == .increment ? delta : -delta)))
                selection = RouteSeek(routeID: route.id, metres: target, expiresAt: Date().addingTimeInterval(30))
            }
    }

    private func markerView(at point: CGPoint, availableSize: CGSize) -> some View {
        let alongside = point.x + 144 <= availableSize.width - 12 ? point.x + 88 : point.x - 88
        let buttonX = min(max(68, alongside), max(68, availableSize.width - 68))
        let buttonY = min(max(28, point.y), max(28, availableSize.height - 28))
        return ZStack(alignment: .topLeading) {
            if let selected = selection { jumpCircle(selected).position(point) }
            // This view never moves. It receives touches only inside the marker,
            // so panning elsewhere stays with MapKit and drag coordinates do not
            // depend on the marker's changing annotation/overlay position.
            RouteMarkerTouchLayer(center: point, mapReference: routeTouchMap, onBegan: { _ in
                if markerTrace == nil { markerTrace = RouteDiagnosticAttempt(kind: .marker, routeID: selection?.routeID) }
                markerTrace?.record("drag_began")
                DeveloperLogStore.shared.record("route_marker_drag_began")
                markerDragging = true
                refreshMarkerDeadline()
            }, onMoved: { touch in
                placeMarker(touch, requireNearRoute: false)
            }, onEnded: { touch, cancelled in
                if !cancelled, let touch { placeMarker(touch, requireNearRoute: false) }
                markerDragging = false
                refreshMarkerDeadline()
                DeveloperLogStore.shared.record("route_marker_drag_ended", ["cancelled": String(cancelled)])
                markerTrace?.record("drag_ended", ["cancelled": String(cancelled),
                                                  "metres": selection.map { String($0.metres) } ?? "none"])
            })
            .frame(width: availableSize.width, height: availableSize.height)
            Button {
                guard !markerDragging, let current = selection else { return }
                if session.seekRoute(current, pairing: pairing, trace: markerTrace) {
                    recordQueuedJump()
                    selection = nil
                }
            } label: {
                Text("Teleport").font(.subheadline.weight(.semibold))
                    .frame(width: 112, height: 44).contentShape(Capsule())
            }
            .elsepinGlass(.interactive, in: Capsule())
            .disabled(markerDragging)
            .accessibilityLabel("Teleport to selected route point")
            .position(x: buttonX, y: buttonY)
        }
        .frame(width: availableSize.width, height: availableSize.height, alignment: .topLeading)
        .buttonStyle(.plain).foregroundStyle(.primary)
        .onAppear { DeveloperLogStore.shared.record("route_marker_visible") }
        .onDisappear {
            // A map zoom or presentation change can remove an offscreen touch
            // surface before UIKit sends its terminal gesture event.
            if markerDragging {
                markerDragging = false
                refreshMarkerDeadline()
            }
        }
    }

    @ViewBuilder private var undoJumpButton: some View {
        if showsUndoJump {
            Button {
                session.undoRouteJump(pairing: pairing)
                recordQueuedJump()
                selection = nil
            } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.plain).elsepinGlass(.interactive, in: Circle())
            .disabled(!session.canUndoJump)
            .accessibilityLabel("Undo last route jump")
        }
    }

    @ViewBuilder private var routeJumpButton: some View {
        if showsJumpChooser, let route = selectableJumpRoute {
            mapButton("scope", label: "Choose route jump point") {
                routeJump = ActiveRouteContext(route: route, generation: session.commandGeneration)
            }
            .elsepinGlass(.interactive, in: Circle())
            .accessibilityIdentifier("map.chooseRouteJump")
        }
    }

    private var drawingAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.24)
    }
    private var drawingControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Draw your route").font(.headline)
                    Text(JourneyText.distance(drawing.distance)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button { leaveDrawing() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Cancel drawing")
            }
            Picker("Drawing tool", selection: $drawTool) {
                ForEach(DrawTool.allCases) { tool in Text(tool.rawValue).tag(tool) }
            }.pickerStyle(.segmented)
            Text(sketchReady ? drawTool.help : "Preparing the drawing map…")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Button { drawing.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .disabled(!drawing.canUndo).accessibilityLabel("Undo drawing")
                Button { drawing.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .disabled(!drawing.canRedo).accessibilityLabel("Redo drawing")
                Menu {
                    Button("Edit points", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { drawing.endStroke(); showPathEditor = true }
                        .disabled(drawing.points.count < 2)
                    Button("Clear drawing", systemImage: "trash", role: .destructive) { drawing.clear() }
                        .disabled(drawing.points.isEmpty)
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Drawing options")
                Spacer(minLength: 4)
                Button {
                    drawing.endStroke()
                    planner.useCustom(drawing.points.map(\.coordinate), source: .drawn)
                    if planner.error == nil { leaveDrawing() }
                    else { session.lastError = planner.error }
                } label: {
                    Text("Review route").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(ElsepinActionStyle(immediatePress: true))
                    .disabled(drawing.points.count < 2 || !sketchReady)
            }.buttonStyle(.plain)
            if drawing.points.count >= RouteDrawing.pointLimit {
                Text("Point limit reached. Review the route or undo part of the drawing.").font(.caption).foregroundStyle(ElsepinTheme.statusWarn)
            }
        }
        .padding(16).elsepinGlass(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    private func consumeIncomingPlace() {
        guard isVisible, let place = incomingPlace else { return }
        incomingPlace = nil
        previewPlace(place)
    }

    private func leaveDrawing() {
        if let camera = sketchViewport.camera {
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) {
                position = .camera(MapCamera(centerCoordinate: camera.centerCoordinate,
                    distance: camera.centerCoordinateDistance, heading: camera.heading, pitch: camera.pitch))
            }
        }
        withAnimation(drawingAnimation) { planner.isDrawing = false }
        // Keep the departing stroke visible through the fade. Starting a new
        // drawing resets it after the outgoing map is no longer on screen.
        drawingBeforeStroke = nil
    }
    private func beginDrawing() {
        guard session.journey == nil, !planner.isDrawing else { return }
        drawingCamera = sketchViewport.camera?.copy() as? MKMapCamera
        sketchReady = false
        drawing = RouteDrawing()
        drawingBeforeStroke = nil
        drawTool = .points
        selection = nil
        followMovement = false
        withAnimation(drawingAnimation) { planner.isDrawing = true }
    }
    private func mapButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 20)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func toggleRouteOverview() {
        guard let route = displayedRoute else { return }
        if let overview = routeOverview {
            routeOverview = nil
            if let journey = session.journey, session.activeRoute?.id == route.id {
                // A pan or a long overview can leave the old camera far behind the route.
                let point = route.track.point(at: journey.travelledMetres)
                followMovement = true
                selection = nil
                var camera = routeDetailPosition(point.coordinate).camera
                if overview.followedLocation, let zoom = overview.detail.camera?.distance {
                    camera?.distance = zoom
                }
                position = camera.map { .camera($0) } ?? routeDetailPosition(point.coordinate)
            } else {
                followMovement = false
                position = overview.detail
            }
            lastCameraUpdate = Date()
            return
        }
        let detail: MapCameraPosition
        if let camera = sketchViewport.camera {
            detail = .camera(MapCamera(centerCoordinate: camera.centerCoordinate,
                distance: camera.centerCoordinateDistance, heading: camera.heading, pitch: camera.pitch))
        } else {
            let point = route.track.point(at: session.journey?.travelledMetres ?? 0)
            detail = routeDetailPosition(point.coordinate)
        }
        showRouteOverview(returningTo: detail)
    }

    private var overviewPosition: MapCameraPosition? {
        guard let rect = activePolyline?.boundingMapRect, !rect.isNull else { return nil }
        let overview = rect.insetBy(dx: -max(rect.size.width * 0.2, 200), dy: -max(rect.size.height * 0.3, 200))
        guard session.journey == nil,
              let fit = MapViewportSafety.preparedRouteRect(
                bounds: CGRect(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height),
                overviewSize: CGSize(width: overview.width, height: overview.height),
                size: mapFrame.size, visibleRect: visibleMapRect) else { return .rect(overview) }
        return .rect(MKMapRect(x: fit.minX, y: fit.minY, width: fit.width, height: fit.height))
    }

    private func showRouteOverview(returningTo detail: MapCameraPosition) {
        guard let overviewPosition else { return }
        routeOverview = (detail, followMovement && session.journey != nil)
        followMovement = false
        position = overviewPosition
    }

    private func routeDetailPosition(_ coordinate: CLLocationCoordinate2D,
                                     confirmedMetres: Double? = nil) -> MapCameraPosition {
        var heading = 0.0
        if courseUp, let route = session.activeRoute, let journey = session.journey {
            heading = route.track.course(at: confirmedMetres ?? journey.travelledMetres)
        }
        return .camera(MapCamera(centerCoordinate: coordinate, distance: 1050, heading: heading, pitch: 0))
    }

    private func previewPlace(_ place: RoutePlace) {
        routeOverview = nil
        followMovement = false
        let region = MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1600, longitudinalMeters: 1600)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { position = .region(region) }
    }
    private func recordQueuedJump() {
        guard let attemptID = session.pendingRouteSeekID else { return }
        jumpCameraSettlement = nil
        jumpCameraIntent = (attemptID, sketchViewport.camera.map { MapCamera($0) }, false)
    }

    private func recordUserCameraMovement(_ camera: MapCamera) {
        guard position.positionedByUser, let intent = jumpCameraIntent, !intent.movedByUser else { return }
        if let previous = intent.camera {
            let offset = RoutePoint(camera.centerCoordinate).distance(to: RoutePoint(previous.centerCoordinate))
            let heading = abs(RoutePoint.longitudeDelta(camera.heading - previous.heading))
            guard offset > 1 || abs(camera.distance - previous.distance) > 1 || heading > 1 else { return }
        }
        jumpCameraIntent?.movedByUser = true
    }

    private func revealAcknowledgedJump() {
        guard visualUpdatesEnabled, let completion = session.routeSeekCompletion else { return }
        if let camera = sketchViewport.camera { recordUserCameraMovement(MapCamera(camera)) }
        session.consumeRouteSeekCompletion(completion.attemptID)
        let intent = jumpCameraIntent
        let userMoved = intent?.attemptID == completion.attemptID && intent?.movedByUser == true
        if intent?.attemptID == completion.attemptID { jumpCameraIntent = nil }
        guard let route = session.activeRoute,
              completion.isCurrent(routeID: route.id, generation: session.commandGeneration) else { return }
        lastCameraUpdate = Date()
        let attempt = ["attempt": completion.attemptID.uuidString]
        guard !userMoved else {
            DeveloperLogStore.shared.record("route_seek_camera_preserved_pan", attempt)
            return
        }

        let destination = route.track.point(at: completion.metres)
        if let overview = routeOverview {
            let heading = courseUp && overview.followedLocation
                ? route.track.course(at: completion.metres) : (overview.detail.camera?.heading ?? 0)
            routeOverview?.detail = .camera(MapCamera(centerCoordinate: destination.coordinate,
                distance: overview.detail.camera?.distance ?? 1050, heading: heading, pitch: 0))
            DeveloperLogStore.shared.record("route_seek_camera_overview", attempt)
            return
        }

        let previous = sketchViewport.camera
        let heading = followMovement ? (courseUp ? route.track.course(at: completion.metres) : 0)
            : (previous?.heading ?? 0)
        let next = MapCamera(centerCoordinate: destination.coordinate,
                             distance: previous?.centerCoordinateDistance ?? 1050, heading: heading, pitch: 0)
        jumpCameraSettlement = (completion.attemptID, destination, next.distance)
        DeveloperLogStore.shared.record("route_seek_camera_requested", attempt)
        let offset = previous.map { RoutePoint($0.centerCoordinate).distance(to: destination) } ?? .infinity
        if reduceMotion || offset > next.distance {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { position = .camera(next) }
        } else {
            withAnimation(.easeOut(duration: 0.25)) { position = .camera(next) }
        }
    }

    private var routeFollowInterval: TimeInterval {
        DisplayEnergyPolicy.cameraInterval(lowPower: session.mapLowPower,
            thermallyLimited: thermallyLimited, reducedResources: reducedResources)
    }

    private var canTrackRouteProgress: Bool {
        visualUpdatesEnabled && session.routeActive && routeOverview == nil && selection == nil
            && !markerDragging && !session.routeJumping && session.routeSeekCompletion == nil
    }

    private var canRecheckRouteFollow: Bool {
        canTrackRouteProgress && followMovement && !position.positionedByUser
            && routeFollowInterval == 1 && session.isSpoofing && !session.routePaused
            && !session.routeStopping && session.journey?.state == .moving
    }

    private var activeFollowBadge: FollowBadge? {
        guard let followBadge, followBadge.routeID == session.activeRoute?.id,
              followBadge.generation == session.commandGeneration, canRecheckRouteFollow,
              !session.joystickActive else { return nil }
        return followBadge
    }

    private func cancelRouteFollowRecheck() {
        guard let pendingRouteFollow else { return }
        pendingRouteFollow.cancel()
        self.pendingRouteFollow = nil
    }

    // The coordinate is published on acknowledgement, before the journey
    // advances. Waiting for onChange alone can draw the car on the old map.
    private func followRouteReceipt(_ coordinate: CLLocationCoordinate2D, proxy: MapProxy) {
        guard let target = session.pendingRouteTarget, session.pendingRouteSeekID == nil,
              canRecheckRouteFollow, let route = session.activeRoute,
              let start = session.journey?.travelledMetres, target > start,
              route.track.point(at: target) == RoutePoint(coordinate) else { return }
        let urgent = MapViewportSafety.centerOnRouteReceipt(
            elapsed: Date().timeIntervalSince(lastCameraUpdate), size: mapSize, visibleRect: visibleMapRect,
            project: { proxy.convert(coordinate, to: .named("routeMap")) },
            previousAtTurn: { pointBeforeTurn(from: start, to: target, proxy: proxy) })
        if urgent || activeFollowBadge != nil {
            updateFollowBadge(at: coordinate, from: start, route: route, proxy: proxy, snapping: urgent)
        }
        guard urgent else { return }
        #if ELSEPIN_UI_TESTING
        if DeveloperLogObserver.shared.routeTurnCaptureActive {
            ValidationFixture.recordCameraDecision(.recenter, metres: target, interval: routeFollowInterval)
        }
        #endif
        cancelRouteFollowRecheck()
        centerOnLocation(preserveRouteZoom: true, immediate: true, confirmedMetres: target)
    }

    // MapKit may move or cull an annotation a frame before the matching
    // camera arrives. Once a close drive needs a correction, project the same
    // glyph over the map. Regular and manual drives keep native annotations.
    private func updateFollowBadge(at coordinate: CLLocationCoordinate2D, from start: Double,
                                   route: PlannedRoute, proxy: MapProxy, snapping: Bool) {
        let point = RoutePoint(coordinate)
        let badge = activeFollowBadge ?? FollowBadge(routeID: route.id, generation: session.commandGeneration, target: point)
        if badge.target != point {
            badge.intermediate = badge.target
            badge.target = point
            badge.snappedCenter = nil
        } else if badge.placement?.point == point, !snapping || badge.snappedCenter == point {
            return
        }
        if snapping { badge.snappedCenter = point }
        let initial = badge.placement == nil ? route.track.point(at: start) : nil
        projectFollowBadge(badge, proxy: proxy, initial: initial)
    }

    private func projectFollowBadge(_ badge: FollowBadge, proxy: MapProxy, initial: RoutePoint? = nil,
                                    cameraCenter: RoutePoint? = nil) {
        let next = MapViewportSafety.followBadge(target: badge.target, previous: badge.placement?.point ?? initial,
            intermediate: badge.intermediate, snappedCenter: badge.snappedCenter, cameraCenter: cameraCenter,
            size: mapSize, visibleRect: visibleMapRect) {
                proxy.convert($0.coordinate, to: .named("routeMap"))
            }
        guard let next else {
#if ELSEPIN_UI_TESTING
            let separation = cameraCenter.map { $0.distance(to: badge.target) * 100 } ?? -1
            ValidationFollowTrace.record("n", at: CGPoint(x: separation, y: badge.snappedCenter == badge.target ? 1 : 0))
#endif
            // A replaced map may temporarily fail to project any receipt.
            // Let the native annotation take over until the next correction.
            followBadge = nil
            return
        }
        if next.point == badge.target || next.point == badge.intermediate { badge.intermediate = nil }
#if ELSEPIN_UI_TESTING
        if next != badge.placement { ValidationFollowTrace.record("p", at: next.screen) }
#endif
        if next != badge.placement { badge.placement = next }
        if followBadge !== badge { followBadge = badge }
    }

    private func pointBeforeTurn(from start: Double, to metres: Double, proxy: MapProxy) -> CGPoint? {
        guard let route = session.activeRoute, route.track.isSharpTurn(at: metres) else { return nil }
        return proxy.convert(route.track.point(at: start).coordinate, to: .named("routeMap"))
    }

    private func followRouteProgress(from previous: Double?, to current: Double?, proxy: MapProxy) {
        cancelRouteFollowRecheck()
        guard let previous, let current, current > previous, canTrackRouteProgress else { return }
        updateRouteFollow(from: previous, metres: current, proxy: proxy, recheck: false)
    }

    private func updateRouteFollow(from previous: Double, metres: Double, proxy: MapProxy, recheck: Bool) {
        let elapsed = Date().timeIntervalSince(lastCameraUpdate)
        let interval = routeFollowInterval
        func project() -> CGPoint? {
            guard !session.routePaused, !session.routeStopping,
                  session.isSpoofing, session.journey?.state == .moving, let coordinate = session.simulated else { return nil }
            return proxy.convert(coordinate, to: .named("routeMap"))
        }
        // If SwiftUI coalesced the coordinate receipt, or it arrived before
        // the 300 ms limit, the same corner must still be checked here.
        lazy var previousAtTurn = pointBeforeTurn(from: previous, to: metres, proxy: proxy)
        let action = MapViewportSafety.routeFollow(following: followMovement, positionedByUser: position.positionedByUser,
            elapsed: elapsed, interval: interval, size: mapSize, visibleRect: visibleMapRect,
            previousAtTurn: { previousAtTurn }, alreadyTargeted: {
                guard let camera = position.camera, let coordinate = session.simulated else { return false }
                return RoutePoint(camera.centerCoordinate) == RoutePoint(coordinate)
                    && camera.heading == routeDetailPosition(coordinate).camera?.heading
            }, project: project)
        if recheck && action != .recenter { return }
        if canRecheckRouteFollow, action == .recenter || activeFollowBadge != nil,
           let route = session.activeRoute, let coordinate = session.simulated {
            updateFollowBadge(at: coordinate, from: previous, route: route, proxy: proxy, snapping: action == .recenter)
        }
        #if ELSEPIN_UI_TESTING
        if DeveloperLogObserver.shared.routeTurnCaptureActive {
            ValidationFixture.recordCameraDecision(action, metres: metres, interval: interval)
        }
        #endif
        if action != .hold {
            centerOnLocation(preserveRouteZoom: true, immediate: action == .recenter, earlyCorrection: elapsed < interval)
            return
        }
        guard let delay = MapViewportSafety.routeRecheckDelay(following: followMovement,
            positionedByUser: position.positionedByUser, elapsed: elapsed, interval: interval,
            size: mapSize, visibleRect: visibleMapRect,
            previousAtTurn: { previousAtTurn }, project: project),
              let id = session.activeRoute?.id, let point = session.simulated else { return }
        // Don't wait for another location. Reproject the confirmed point just
        // once when the camera is eligible, unless another action took over.
        let generation = session.commandGeneration
        let cameraDate = lastCameraUpdate
        let deadline = ContinuousClock.now.advanced(by: .seconds(delay))
        pendingRouteFollow = Task { @MainActor in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            pendingRouteFollow = nil
            guard canRecheckRouteFollow, generation == session.commandGeneration,
                  id == session.activeRoute?.id, metres == session.journey?.travelledMetres,
                  point.latitude == session.simulated?.latitude, point.longitude == session.simulated?.longitude,
                  cameraDate == lastCameraUpdate else { return }
            updateRouteFollow(from: previous, metres: metres, proxy: proxy, recheck: true)
        }
    }

    private func centerOnLocation(userInitiated: Bool = false, preserveRouteZoom: Bool = false,
                                  immediate: Bool = false, earlyCorrection: Bool = false,
                                  confirmedMetres: Double? = nil) {
        guard visualUpdatesEnabled else { return }
        if session.joystickActive, let coordinate = session.simulated, let camera = sketchViewport.camera {
            centerJoystick(on: coordinate, camera: camera)
            return
        }
        let coordinate: CLLocationCoordinate2D
        if let route = session.activeRoute, let journey = session.journey {
            // The previous location can still be un-cleared while the first
            // route write is pending. Use this journey's start or progress.
            coordinate = route.track.point(at: confirmedMetres ?? journey.travelledMetres).coordinate
        } else if let latest = session.simulated ?? session.realCoordinate {
            coordinate = latest
        } else { return }
        lastCameraUpdate = Date()
        let desired = routeDetailPosition(coordinate, confirmedMetres: confirmedMetres)
        let detail: MapCameraPosition
        if preserveRouteZoom, session.journey != nil,
           let camera = desired.camera, let previous = sketchViewport.camera {
            detail = .camera(MapCamera(centerCoordinate: coordinate, distance: previous.centerCoordinateDistance,
                                       heading: camera.heading, pitch: camera.pitch))
        } else {
            detail = desired
        }
        if reduceMotion || immediate {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { position = detail }
        }
        else {
            let motion: Animation = userInitiated || earlyCorrection ? .easeOut(duration: 0.25) : .linear(duration: 0.4)
            withAnimation(motion) { position = detail }
        }
    }
}

#if ELSEPIN_UI_TESTING
@MainActor
private final class ValidationSeekViewportProbe: ObservableObject {
    @Published var latest: MapCamera?
    @Published private(set) var settled: (camera: MapCamera, revision: Int)?

    @Published private(set) var pendingPan: (camera: MapCamera, revision: Int, accepted: RoutePoint)?

    func recordSettled(_ camera: MapCamera) {
        settled = (camera, (settled?.revision ?? 0) + 1)
        latest = camera
    }

    // Freeze the real, settled user pan before the adapter can acknowledge.
    // XCTest may take longer than the connection deadline to read this state.
    func releaseAfterPan(accepted: RoutePoint) {
        let write = LocationEngine.routeSeekWrite
        guard pendingPan == nil, write.pending, let settled else { return }
        pendingPan = (settled.camera, settled.revision, accepted)
        write.release()
    }
}

private struct ValidationSeekViewportEvidence: View {
    @ObservedObject var probe: ValidationSeekViewportProbe
    let accepted: RoutePoint

    var body: some View {
        VStack(spacing: 0) {
            if let settled = probe.settled {
                Text(verbatim: reading(settled.camera, revision: settled.revision, accepted: accepted))
                    .accessibilityIdentifier("validation.seekViewport")
            }
            if let latest = probe.latest {
                Text(verbatim: reading(latest, revision: probe.settled?.revision ?? 0, accepted: accepted))
                    .accessibilityIdentifier("validation.seekViewportLatest")
            }
            if let pan = probe.pendingPan {
                Text(verbatim: reading(pan.camera, revision: pan.revision, accepted: pan.accepted))
                    .accessibilityIdentifier("validation.seekViewportPendingPan")
            }
        }
        .font(.caption)
        .foregroundStyle(.clear)
    }

    private func reading(_ camera: MapCamera, revision: Int, accepted: RoutePoint) -> String {
        let origin = RoutePoint(ValidationFixture.points[0])
        let center = RoutePoint(camera.centerCoordinate)
        let panOffset = probe.pendingPan.map { center.distance(to: RoutePoint($0.camera.centerCoordinate)) } ?? -1
        return [String(revision), String(center.distance(to: origin)), String(center.distance(to: accepted)),
                String(camera.distance), String(accepted.distance(to: origin)), String(panOffset)].joined(separator: "|")
    }
}
#endif

private struct RouteJumpSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var fraction: Double
    let length: Double
    let canConfirm: Bool
    let confirm: (Double) -> Void

    init(length: Double, initialFraction: Double, canConfirm: Bool, confirm: @escaping (Double) -> Void) {
        self.length = length
        self.canConfirm = canConfirm
        self.confirm = confirm
        _fraction = State(initialValue: initialFraction)
    }

    var body: some View {
        let distance = JourneyText.distance(fraction * length)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(distance) from route start").font(.headline)
                    Slider(value: $fraction, in: 0...1, step: 0.01) {
                        Text("Position along route")
                    }
                    .accessibilityValue(Text("\(distance) from route start"))
                    .accessibilityIdentifier("map.routeJumpPosition")
                    Text("Your location changes only when you tap Teleport.").font(.footnote)
                }
                .padding()
            }
            .navigationTitle("Jump along route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("map.cancelRouteJump")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Teleport") { confirm(fraction * length) }
                        .disabled(!canConfirm)
                        .accessibilityIdentifier("map.confirmRouteJump")
                }
            }
        }
    }
}

private struct RouteDirectionsCard: View {
    let showStatus: Bool
    let isVisible: Bool
    let instruction: String
    let remainingMetres: Double
    let showsStepDistance: Bool
    let showsInstruction: Bool
    let motionAllowed: Bool
    let openDirections: () -> Void

    var body: some View {
        let turn = CompactTurn(instruction)
        let distance = JourneyText.distance(remainingMetres)
        let remaining = showsStepDistance ? "\(distance) left in this step" : "\(distance) remaining"
        return HStack(spacing: 0) {
            directionsButton(turn: turn, distance: distance, remaining: remaining)
            if showStatus {
                StatusBarView(isVisible: isVisible).padding(.trailing, 4)
            }
        }
        .elsepinGlass(.mapControl, in: RoundedRectangle(cornerRadius: 18))
    }

    private func directionsButton(turn: CompactTurn, distance: String, remaining: String) -> some View {
        Button(action: openDirections) {
            HStack(spacing: 12) {
                if showsInstruction, let symbol = turn.symbol {
                    Image(systemName: symbol)
                        .font(.title2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if showsInstruction {
                        Text(showsStepDistance ? distance : remaining)
                            .font(.headline.weight(.bold)).monospacedDigit()
                            .lineLimit(1)
                            .contentTransition(motionAllowed ? .numericText(value: remainingMetres) : .identity)
                            .animation(motionAllowed ? .easeOut(duration: 0.18) : nil, value: distance)
                    }
                    Text(showsInstruction ? turn.label : instruction)
                        .font(showsInstruction ? .subheadline.weight(.medium) : .headline)
                        .lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(instruction))
        .accessibilityValue(showsInstruction ? remaining : "")
        .accessibilityHint(showsInstruction ? "Shows all directions" : "Shows route details")
        .accessibilityIdentifier("map.routeInstruction")
    }
}

struct TrailingMapTools: LayoutValueKey { static let defaultValue = false }

/// Each map tool group is measured at its intrinsic size.
struct MapToolbarLayout: Layout {
    let spacing: CGFloat

    private func rows(width: CGFloat, subviews: Subviews) -> [[Int]] {
        var rows: [[Int]] = []
        var used: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            guard size.width > 0, size.height > 0 else { continue }
            if rows.isEmpty || used + spacing + size.width > width {
                rows.append([index])
                used = size.width
            } else {
                rows[rows.count - 1].append(index)
                used += spacing + size.width
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
        let width = max(sizes.map(\.width).max() ?? 0, proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? natural)
        let lines = rows(width: width, subviews: subviews)
        let height = lines.reduce(CGFloat(0)) { $0 + ($1.map { sizes[$0].height }.max() ?? 0) }
        return CGSize(width: width, height: height + spacing * CGFloat(max(0, lines.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            let height = row.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0
            var x = bounds.minX
            for index in row {
                let view = subviews[index]
                let size = view.sizeThatFits(.unspecified)
                let left = view[TrailingMapTools.self] ? bounds.maxX - size.width : x
                view.place(at: CGPoint(x: left, y: y + (height - size.height) / 2),
                           proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += height + spacing
        }
    }
}

extension Notification.Name {
    static let elsepinPreviewPlace = Notification.Name("locus.previewPlace")
}

/// A fixed-size transparent touch surface. Moving the route cursor never moves
/// the gesture's coordinate space, and all touches outside its circle pass to MapKit.
private struct RouteMarkerTouchLayer: UIViewRepresentable {
    var center: CGPoint
    let mapReference: RouteTouchMapReference
    var onBegan: (NativeRouteTouch) -> Void
    var onMoved: (NativeRouteTouch) -> Void
    var onEnded: (NativeRouteTouch?, Bool) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isOpaque = false
        return view
    }
    func updateUIView(_ view: TouchView, context: Context) {
        view.markerCenter = center
        view.mapReference = mapReference
        view.onBegan = onBegan; view.onMoved = onMoved; view.onEnded = onEnded
    }
    static func dismantleUIView(_ view: TouchView, coordinator: ()) {
        view.onBegan = nil; view.onMoved = nil; view.onEnded = nil
        view.gestureRecognizers?.forEach { view.removeGestureRecognizer($0) }
    }
    final class TouchView: UIView {
        var markerCenter = CGPoint.zero
        var mapReference: RouteTouchMapReference?
        var onBegan: ((NativeRouteTouch) -> Void)?
        var onMoved: ((NativeRouteTouch) -> Void)?
        var onEnded: ((NativeRouteTouch?, Bool) -> Void)?
        private var dragging = false
        private var grabOffset = CGPoint.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
            press.minimumPressDuration = 0
            press.allowableMovement = CGFloat.greatestFiniteMagnitude
            press.numberOfTouchesRequired = 1
            press.cancelsTouchesInView = true
            press.delaysTouchesBegan = false; press.delaysTouchesEnded = false
            addGestureRecognizer(press)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.contains(point) && hypot(point.x - markerCenter.x, point.y - markerCenter.y) <= 24
        }
        @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: self)
            if recognizer.state == .began {
                grabOffset = CGPoint(x: markerCenter.x - point.x, y: markerCenter.y - point.y)
            }
            let touch: NativeRouteTouch?
            if let map = mapReference?.map, let window, map.window === window {
                let adjusted = CGPoint(x: point.x + grabOffset.x, y: point.y + grabOffset.y)
                touch = NativeRouteTouch(map: map, point: convert(adjusted, to: map))
            } else { touch = nil }
            guard recognizer.numberOfTouches <= 1, let touch, touch.coordinate != nil else {
                if dragging { dragging = false; onEnded?(nil, true) }
                return
            }
            switch recognizer.state {
            case .began: dragging = true; onBegan?(touch)
            case .changed: if dragging { onMoved?(touch) }
            case .ended, .cancelled, .failed:
                let wasDragging = dragging
                dragging = false
                if wasDragging { onEnded?(touch, recognizer.state != .ended) }
            default: break
            }
        }
    }
}

/// Capture the native map and first-contact point, but project only after a
/// single tap is recognized. Pinch/pan contacts never need map conversion.
/// The map owns both coordinate spaces; no SwiftUI converter is retained.
struct MapPinTapGesture: UIGestureRecognizerRepresentable {
    var enabled: Bool
    var heldLocation: CLLocationCoordinate2D? = nil
    var allowPinRetap = false
    var onTap: (CLLocationCoordinate2D) -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(heldLocation: heldLocation, allowPinRetap: allowPinRetap)
    }
    func makeUIGestureRecognizer(context: Context) -> PinTapRecognizer {
        let tap = PinTapRecognizer()
        tap.numberOfTouchesRequired = 1
        tap.numberOfTapsRequired = 1
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = context.coordinator
        tap.isEnabled = enabled
        return tap
    }
    func updateUIGestureRecognizer(_ tap: PinTapRecognizer, context: Context) {
        context.coordinator.heldLocation = heldLocation
        context.coordinator.allowPinRetap = allowPinRetap
        if tap.isEnabled != enabled { tap.isEnabled = enabled }
    }
    func handleUIGestureRecognizerAction(_ tap: PinTapRecognizer, context: Context) {
        guard enabled, tap.state == .ended, let coordinate = tap.coordinate else { return }
        // Commit the selection on the first recognized tap, without waiting for a
        // SwiftUI map gesture or animating the marker from its previous position.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { onTap(coordinate) }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var heldLocation: CLLocationCoordinate2D?
        var allowPinRetap: Bool
        init(heldLocation: CLLocationCoordinate2D?, allowPinRetap: Bool) {
            self.heldLocation = heldLocation
            self.allowPinRetap = allowPinRetap
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let candidate = view {
                if candidate is UIControl || (!allowPinRetap && candidate is MKAnnotationView) { return false }
                if let map = candidate as? MKMapView {
                    let finger = touch.location(in: map)
                    if let heldLocation, let anchor = NativeRouteTouch(map: map, point: finger).project(heldLocation),
                       MapPinHitArea.heldLocationBounds(anchor: anchor).contains(finger) { return false }
                    break
                }
                view = candidate.superview
            }
            return true
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
    final class PinTapRecognizer: UITapGestureRecognizer {
        private weak var sourceMap: MKMapView?
        private var contactPoint: CGPoint?
        private var contactCount = 0
        var coordinate: CLLocationCoordinate2D? {
            guard state == .ended, contactCount == 1, let sourceMap, let contactPoint,
                  sourceMap.bounds.contains(contactPoint) else { return nil }
            return NativeRouteTouch(map: sourceMap, point: contactPoint).coordinate
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            contactCount += touches.count
            sourceMap = nil
            contactPoint = nil
            if contactCount == 1, let touch = touches.first {
                var ancestor = touch.view
                while let view = ancestor {
                    if let map = view as? MKMapView {
                        let point = touch.location(in: map)
                        if point.x.isFinite, point.y.isFinite, map.bounds.contains(point) {
                            sourceMap = map
                            contactPoint = point
                        }
                        break
                    }
                    ancestor = view.superview
                }
            }
            super.touchesBegan(touches, with: event)
        }
        override func reset() {
            super.reset()
            sourceMap = nil
            contactPoint = nil
            contactCount = 0
        }
    }
}

/// A hold near the route owns its entire drag. A normal pan begins immediately;
/// a hold away from the route fails and leaves the map's gestures alone.
private struct RouteMapPressGesture: UIGestureRecognizerRepresentable {
    var enabled: Bool
    var canBegin: (NativeRouteTouch) -> Bool
    var onPress: (NativeRouteTouch) -> Void
    var onMoved: (NativeRouteTouch) -> Void
    var onEnded: (NativeRouteTouch?, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(canBegin: canBegin)
    }
    func makeUIGestureRecognizer(context: Context) -> RoutePressRecognizer {
        let recognizer = RoutePressRecognizer()
        recognizer.minimumPressDuration = 0.3
        recognizer.allowableMovement = 18
        recognizer.numberOfTouchesRequired = 1
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = enabled
        return recognizer
    }
    func updateUIGestureRecognizer(_ recognizer: RoutePressRecognizer, context: Context) {
        context.coordinator.canBegin = canBegin
        // Never disable this recognizer in response to its own .began event.
        if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
    }
    func handleUIGestureRecognizerAction(_ recognizer: RoutePressRecognizer, context: Context) {
        let coordinate = recognizer.routeTouch
        if recognizer.numberOfTouches > 1 {
            if context.coordinator.dragging { context.coordinator.dragging = false; onEnded(nil, true) }
            return
        }
        switch recognizer.state {
        case .began:
            guard let coordinate else { return }
            context.coordinator.dragging = true
            onPress(coordinate)
        case .changed:
            if context.coordinator.dragging, let coordinate { onMoved(coordinate) }
        case .ended, .cancelled, .failed:
            let wasDragging = context.coordinator.dragging
            context.coordinator.dragging = false
            if wasDragging { onEnded(coordinate, recognizer.state != .ended || coordinate == nil) }
        default: break
        }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canBegin: (NativeRouteTouch) -> Bool
        var dragging = false
        init(canBegin: @escaping (NativeRouteTouch) -> Bool) { self.canBegin = canBegin }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var ancestor = touch.view
            while let view = ancestor {
                if view is UIControl || view is MKAnnotationView { return false }
                if view is MKMapView { break }
                ancestor = view.superview
            }
            return true
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer.numberOfTouches == 1,
                  let coordinate = (gestureRecognizer as? RoutePressRecognizer)?.routeTouch else { return false }
            return canBegin(coordinate)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Panning alongside a recognized hold moves the map under the cursor.
            // Pinches/rotations stay independent and cancel the single-finger edit.
            other is UIPinchGestureRecognizer || other is UIRotationGestureRecognizer
        }
    }

    /// Read touches from the native map, including in shouldBegin. Do not retain
    /// a SwiftUI event converter in a UIKit delegate that outlives that event.
    final class RoutePressRecognizer: UILongPressGestureRecognizer {
        private weak var sourceMap: MKMapView?
        private var lastPoint: CGPoint?
        var routeTouch: NativeRouteTouch? {
            guard let map = sourceMap, map.window != nil else { return nil }
            if numberOfTouches > 0 { lastPoint = location(in: map) }
            guard let point = lastPoint else { return nil }
            let touch = NativeRouteTouch(map: map, point: point)
            return touch.coordinate == nil ? nil : touch
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if sourceMap == nil, let touch = touches.first {
                var ancestor = touch.view
                while let view = ancestor {
                    if let map = view as? MKMapView { sourceMap = map; break }
                    ancestor = view.superview
                }
            }
            super.touchesBegan(touches, with: event)
        }
        override func reset() {
            super.reset()
            sourceMap = nil
            lastPoint = nil
        }
    }
}

// Isolate projection changes to the glyph. A camera sample must not
// invalidate the whole map or retain a MapProxy beyond its callback.
@MainActor private final class FollowBadge: ObservableObject {
    let routeID: UUID
    let generation: Int
    var target: RoutePoint
    var intermediate: RoutePoint?
    var snappedCenter: RoutePoint?
    @Published var placement: MapViewportSafety.BadgePlacement?

    init(routeID: UUID, generation: Int, target: RoutePoint) {
        self.routeID = routeID
        self.generation = generation
        self.target = target
    }
}

private struct FollowBadgeLayer<Glyph: View>: View {
    @ObservedObject var badge: FollowBadge
    let glyph: (RoutePoint) -> Glyph

    var body: some View {
        if let placement = badge.placement {
            glyph(placement.point).position(placement.screen)
#if ELSEPIN_UI_TESTING
                .onAppear { ValidationFollowTrace.record("a") }
                .onDisappear { ValidationFollowTrace.record("d") }
#endif
                .transaction { $0.animation = nil }
        }
    }
}

/// A saved pin just south of the route can otherwise paint over the car.
/// Rank one annotation on attachment, without measuring every pin on each tick.
private struct RouteMarkerPriority: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIView(_ view: Anchor, context: Context) {}
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.restore() }

    final class Anchor: UIView {
        private weak var host: MKAnnotationView?
        private var previous = MKAnnotationViewZPriority.defaultUnselected

        override func didMoveToWindow() {
            super.didMoveToWindow()
            restore()
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let annotation = view as? MKAnnotationView {
                    host = annotation
                    previous = annotation.zPriority
                    annotation.zPriority = .max
                    break
                }
                ancestor = view.superview
            }
        }

        func restore() {
            if let host, host.zPriority == .max { host.zPriority = previous }
            host = nil
        }
    }
}

private struct RouteMarkerInterpolation: ViewModifier {
    let track: RouteTrack
    let routeID: UUID
    let generation: Int
    let anchor: RoutePoint
    let proxy: MapProxy
    let enabled: Bool
    let updates: CurrentValueSubject<RouteMarkerPresentation?, Never>
    @State private var presentation: RouteMarkerPresentation?

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: RouteMarkerTravel.frameInterval,
                                paused: !enabled || presentation == nil)) { _ in
            content.offset(offset(at: ProcessInfo.processInfo.systemUptime))
                .transaction { $0.animation = nil }
        }
        .onReceive(updates) { update in
            let now = ProcessInfo.processInfo.systemUptime
            guard enabled, let update, update.routeID == routeID, update.generation == generation,
                  now - update.acknowledgedAt < update.travel.duration else {
                presentation = nil
                return
            }
            presentation = update
        }
        .onChange(of: enabled) { _, enabled in if !enabled { presentation = nil } }
        .task(id: presentation?.acknowledgedAt) {
            guard let current = presentation else { return }
            let remaining = current.travel.duration - (ProcessInfo.processInfo.systemUptime - current.acknowledgedAt)
            if remaining > 0 {
                do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            }
            if presentation?.acknowledgedAt == current.acknowledgedAt { presentation = nil }
        }
    }

    private func offset(at now: TimeInterval) -> CGSize {
        guard let update = presentation, enabled, update.routeID == routeID, update.generation == generation,
              anchor == update.endpoint else { return .zero }
        let elapsed = now - update.acknowledgedAt
        guard elapsed >= 0, elapsed < update.travel.duration,
              let target = proxy.convert(anchor.coordinate, to: .named("routeMap")),
              let displayed = proxy.convert(update.travel.point(on: track, elapsed: elapsed).coordinate,
                                            to: .named("routeMap")) else { return .zero }
        let x = displayed.x - target.x, y = displayed.y - target.y
        return hypot(x, y) <= 320 ? CGSize(width: x, height: y) : .zero
    }
}

private struct JoystickMarkerInterpolation: ViewModifier {
    let offsets: PassthroughSubject<CGSize, Never>
    @State private var offset = CGSize.zero
    @State private var revision = 0

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(1), trigger: revision) { [offset] glyph, progress in
            glyph.offset(x: offset.width * (1 - progress), y: offset.height * (1 - progress))
        } keyframes: { _ in
            MoveKeyframe(CGFloat.zero)
            LinearKeyframe(CGFloat(1), duration: MovementPlaybackClock.joystickInterval * 0.8)
        }
        .onReceive(offsets) { next in
            if next != offset { offset = next }
            if next != .zero { revision &+= 1 }
        }
    }
}
