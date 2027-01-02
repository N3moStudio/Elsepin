import CoreLocation
import SwiftUI
import UIKit
import WidgetKit

struct RootView: View {
    @Binding private var opensMapAfterWelcome: Bool
    @Binding var incomingShortcut: ElsepinShortcut?
    @Binding var incomingSessionDetails: Bool
    @State private var showSessionDetails = false
    @State private var reviewingShare = false
    @State private var reviewingReminder = false
    @State private var mapPreview: RoutePlace?
    @State private var mapToolsHeight: CGFloat = 0
    @EnvironmentObject private var privacy: AppPrivacyController
    @EnvironmentObject private var reset: AppResetController
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.elsepinVisualStyle) private var visualStyle
    @StateObject private var planner: RoutePlanner
    @StateObject private var tripLibrary: TripLibrary
    private enum RootTab: String { case map, library, settings }
    @SceneStorage("shift.selectedTab") private var selectedTab = RootTab.map
    @State private var tour: SpotlightStep?
    @State private var notice: String?
    @State private var noticeID = UUID()
    @StateObject private var gpxImport = GPXImportReviewModel()
    @State private var pendingGPX: GPXSelection?
    @State private var importContext: RouteReviewContext?
    @State private var review: LibraryRouteReview?
    private var reviewContext: RouteReviewContext {
        RouteReviewContext(workspace: AppDataWorkspace.shared.context.generation,
                           generation: session.commandGeneration,
                           journeyID: session.journey == nil ? nil : session.activeRoute?.id)
    }
    private var reviewBlocked: Bool {
        reset.isResetting || !tripLibrary.isCurrentWorkspace || !privacy.canOpenContent ||
            session.isBusy || session.routeStopping || session.isStopping || session.clearUnconfirmed ||
            (session.journey != nil && session.activeRoute == nil) ||
            planner.isDrawing || planner.isPresented || reviewingShare || reviewingReminder || showSessionDetails
    }

    @MainActor
    init(incomingShortcut: Binding<ElsepinShortcut?>, incomingSessionDetails: Binding<Bool>,
         opensMapAfterWelcome: Binding<Bool> = .constant(false), tripLibrary: TripLibrary? = nil,
         planner: RoutePlanner? = nil) {
        _planner = StateObject(wrappedValue: planner ?? RoutePlanner())
        _opensMapAfterWelcome = opensMapAfterWelcome
        _incomingShortcut = incomingShortcut
        _incomingSessionDetails = incomingSessionDetails
        _tripLibrary = StateObject(wrappedValue: tripLibrary ?? TripLibrary(deferredLoad: true))
    }

    var body: some View {
        tabsWithActivityHandoff
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ElsepinReturnToMap"))) { _ in
            guard privacy.canOpenContent else { return }
            selectedTab = .map
        }
        .onChange(of: incomingSessionDetails) { _, _ in openShortcutIfAllowed() }
        .onChange(of: incomingShortcut) { _, _ in openShortcutIfAllowed() }
        .onChange(of: privacy.canOpenContent) { _, _ in openShortcutIfAllowed() }
        .loggedAlert("Session needs attention", isPresented: Binding(
            get: { session.lastError != nil },
            // Alert actions already clear the error. Don't publish a second
            // nil while SwiftUI reconciles the native alert's dismissal.
            set: { if !$0, session.lastError != nil { session.lastError = nil } }
        )) {
            Button("Connection details") {
                session.lastError = nil
                incomingSessionDetails = true
            }
            Button("OK", role: .cancel) { session.lastError = nil }
        } message: { Text(session.lastError ?? "") }
        .overlay(alignment: .center) { noticeOverlay }
        .task(id: noticeID) { await dismissNoticeAfterDelay() }
    }

    private var tabsWithActivityHandoff: some View {
        tabsWithPresenters
        .onContinueUserActivity(NSUserActivityTypeLiveActivity) { activity in
            receiveLiveActivity(activity)
        }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        .overlay {
            if ValidationFixture.enabled && ProcessInfo.processInfo.arguments.contains("--activity-handoff-fixture") {
                Button("Simulate activity tap") {
                    receiveLiveActivity(NSUserActivity(activityType: NSUserActivityTypeLiveActivity))
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("validation.activityTap")
            }
        }
        #endif
    }

    private var tabsWithPresenters: some View {
        presentedTabs
        .modifier(SessionSafetyPresenter(canPresent: review == nil && !planner.isPresented && !showSessionDetails && !gpxImport.isPresented && !reviewingShare && !reviewingReminder))
        .modifier(RouteReminderPresenter(library: tripLibrary, reviewing: $reviewingReminder, canPresent: review == nil && !planner.isPresented && !planner.isDrawing && !showSessionDetails && !gpxImport.isPresented && tour == nil && !reviewingShare) { trip in
            selectedTab = .map
            planner.useSaved(trip)
        })
        .modifier(SharedMapPresenter(library: tripLibrary, planner: planner, reviewing: $reviewingShare,
                                     available: review == nil && !reviewingReminder && !showSessionDetails && !gpxImport.isPresented && tour == nil && incomingShortcut == nil && !incomingSessionDetails) { action in
            switch action {
            case .pin(let place):
                selectedTab = .map
                planner.discardPreparedRoute()
                session.selectPin(place.coordinate, name: place.name)
                mapPreview = place
            case .route(let places, let movement):
                selectedTab = .map
                planner.importDirections(places, movement: movement)
                planner.isPresented = true
            case .discard: break
            }
        })
        .onChange(of: tour) { _, step in
            selectedTab = step?.destination == nil ? .map : .settings
        }
        .onChange(of: selectedTab) { _, tab in
            session.joystickMapTabChanged(isSelected: tab == .map)
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if tab == .map { ValidationJoystickSettingsTrace.current?.returnedToMap() }
            #endif
            if tour?.destination != nil && tab != .settings { tour = nil }
        }
        .onChange(of: session.hasSession) { _, active in if active { tour = nil } }
        .onReceive(NotificationCenter.default.publisher(for: .elsepinImportGPX)) { note in
            if let url = note.object as? URL { importGPX(url) }
        }
        .sheet(isPresented: $gpxImport.isPresented, onDismiss: finishGPX) {
            GPXImportReviewView(model: gpxImport, reviewingDuringTrip: importContext?.journeyID != nil) {
                pendingGPX = $0
            }
        }
        .onChange(of: review?.id) { _, id in
            if id == nil { openShortcutIfAllowed() }
        }
        .onChange(of: selectedTab) { _, tab in
            if tab != .map { review = nil }
        }
        .onChange(of: session.clearUnconfirmed || session.isStopping || session.journey?.state == .interrupted) { _, unsafe in
            if unsafe { review = nil }
        }
        .onChange(of: reviewContext) { _, current in
            if let review, current != review.context { self.review = nil }
            if let importContext, current != importContext { cancelGPX() }
        }
        .onDisappear { cancelGPX(); review = nil }
        .onChange(of: reset.isResetting) { _, resetting in if resetting { cancelGPX(); review = nil } }
        .onChange(of: reviewingReminder) { _, active in if !active { openShortcutIfAllowed() } }
        .onChange(of: reviewingShare) { _, active in if !active { openShortcutIfAllowed() } }
    }

    private var navigationTabs: some View {
        tabs.modifier(ElsepinTabBarBehavior())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ElsepinCanvas())
            .tint(ElsepinPalette.color(.accent, style: visualStyle))
            .environmentObject(planner)
            .environmentObject(tripLibrary)
    }

    private var presentedTabs: some View {
        navigationTabs
        .allowsHitTesting(tour == nil || tour?.destination != nil)
        .accessibilityHidden(tour != nil && tour?.destination == nil)
        .overlayPreferenceValue(TourSearchBounds.self) { search in
            if let step = tour, step.destination == nil {
                MapSpotlight(step: step, search: search, skip: { tour = nil },
                             advance: { tour = SpotlightStep(rawValue: step.rawValue + 1) })
            }
        }
        .fullScreenCover(isPresented: $planner.isPresented, onDismiss: {
            if session.journey == nil { planner.rememberDraft(in: session) }
            planner.discardDraft()
        }) {
            RoutePlannerSheet().environmentObject(planner).environmentObject(tripLibrary)
                .environment(\.elsepinEditorEmbedded, true)
        }
        .onAppear {
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            if TunnelConfig.provider == .builtIn { DevelopmentTunnelController.shared.refresh() }
            #endif
            if opensMapAfterWelcome {
                selectedTab = .map
                opensMapAfterWelcome = false
                if SpotlightStep.offerAfterWelcome && !session.hasSession { tour = .search }
            }
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--start-spotlight") && tour == nil {
                tour = .search
            }
            #endif
            DeveloperLogStore.shared.record("screen_opened", ["screen": "Map"])
            publishWidgets()
            openShortcutIfAllowed()
        }
        .task { await tripLibrary.loadIfNeeded() }
        .onChange(of: tripLibrary.isReady, initial: true) { _, ready in
            if ready { session.resolveLegacyTripLink(in: tripLibrary.trips) }
        }
        // nil while unavailable, then one ready snapshot even for an empty library.
        .onChange(of: tripLibrary.isReady ? tripLibrary.trips : nil) { _, _ in publishWidgets() }
        .onChange(of: tripLibrary.loadState) { _, _ in openShortcutIfAllowed() }
        .onChange(of: session.savedPins) { _, _ in publishWidgets() }
        .sheet(isPresented: $showSessionDetails) {
            NavigationStack { ConnectionDetailsView().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showSessionDetails = false } }
            } }.presentationDetents([.large])
        }
    }

    private func importGPX(_ url: URL) {
        guard !reset.isResetting, tripLibrary.isCurrentWorkspace, privacy.canOpenContent else { return }
        guard !reviewBlocked, review == nil, !gpxImport.isPresented, importContext == nil else {
            showNotice("Finish the current action before importing a GPX file.")
            return
        }
        importContext = reviewContext
        gpxImport.start(url)
    }

    private func cancelGPX() {
        gpxImport.cancel()
        pendingGPX = nil
        importContext = nil
    }

    private func finishGPX() {
        let context = importContext, selection = pendingGPX
        cancelGPX()
        guard let selection, let context, review == nil,
              let destination = context.destination(now: reviewContext, blocked: reviewBlocked) else { return }
        if destination == .planner {
            selectedTab = .map
            planner.useGPX(selection)
            if let error = planner.error { session.lastError = error }
            return
        }
        let draft = RoutePlanner()
        draft.initializeNewRouteIfNeeded(session: session, smooth: session.currentSmoothMovement)
        draft.useGPX(selection)
        guard let route = draft.selectedRoute, let current = session.activeRoute else {
            showNotice(draft.error ?? "Couldn’t open this path.")
            return
        }
        let target = PreparedRoute.storedPath(route, mode: draft.draftMode, speedMPH: draft.draftSpeedMPH,
            smoothMovement: draft.draftSmoothMovement, arrival: draft.draftArrival, editingTripID: nil)
        selectedTab = .map
        review = LibraryRouteReview(context: context, prepared: target, original: nil, currentName: current.name) { prepared, name in
            let route = prepared.route
            guard context.destination(now: reviewContext, blocked: reviewBlocked) == .preview,
                  tripLibrary.isReady else { return "The current route or library changed." }
            guard !tripLibrary.trips.contains(where: { $0.points == route.track.points }) else {
                return "This path is already in Library."
            }
            let saved = tripLibrary.save(route: route, name: name,
                                         mode: prepared.mode, speed: prepared.speedMPH, smooth: prepared.smoothMovement,
                                         arrival: prepared.arrival)
            return saved ? nil : (tripLibrary.error ?? "Couldn’t save the route.")
        }
    }

    @ViewBuilder private var noticeOverlay: some View {
        if let notice {
            Text(notice)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .padding(.horizontal, 20).padding(.vertical, 14)
                .background(Color(uiColor: .systemGray5), in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .frame(maxWidth: 290)
                .padding(24)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private func dismissNoticeAfterDelay() async {
        guard let notice else { return }
        UIAccessibility.post(notification: .announcement, argument: notice)
        do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
        DeveloperLogStore.shared.record("popup_dismissed", ["message": notice])
        withAnimation(.easeOut(duration: 0.15)) { self.notice = nil }
    }

    // Return from the compact menu action before changing the tab that owns
    // it. A second animation would resize the map and its gesture surfaces
    // as UIKit dismisses the menu and restores the full tab bar.
    private func leaveJoystickMap(for tab: RootTab) {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        let trace = tab == .settings ? ValidationJoystickSettingsTrace.begin(session: session) : nil
        #endif
        DispatchQueue.main.async {
            guard selectedTab == .map, privacy.canOpenContent, !planner.isDrawing else { return }
            // Start before SwiftUI has to lay out the destination tab.
            session.joystickMapTabChanged(isSelected: false)
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            trace?.willSetTab()
            #endif
            var transition = Transaction(animation: nil)
            transition.disablesAnimations = true
            withTransaction(transition) { selectedTab = tab }
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            trace?.didSetTab()
            #endif
        }
    }

    // Keep the tab tree small enough for Debug/simulator type checking. These
    // callbacks still act on the same RootView-owned planner and library.
    private var tabs: some View {
        TabView(selection: $selectedTab) {
            Tab("Map", systemImage: "map.fill", value: RootTab.map) {
                Group {
                    if let review {
                        LibraryRouteReviewSheet(review: review, now: reviewContext, blocked: reviewBlocked) {
                            self.review = nil
                        }.id(review.id)
                    } else {
                        MapTabContent(incomingPlace: $mapPreview,
                            toolsHeight: $mapToolsHeight,
                            isVisible: selectedTab == .map && !planner.isPresented && !showSessionDetails && !reviewingShare && !reviewingReminder && privacy.canOpenContent,
                            isDrawing: planner.isDrawing, showNotice: showNotice)
                    }
                }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if session.joystickActive && !planner.isDrawing {
                            Menu {
                                Button("Library", systemImage: "square.stack.fill") { leaveJoystickMap(for: .library) }
                                Button("Settings", systemImage: "gearshape.fill") { leaveJoystickMap(for: .settings) }
                            } label: {
                                Image(systemName: "map.fill").frame(width: 48, height: 44)
                                    .elsepinGlass(.mapControl, in: Capsule())
                            }
                            .accessibilityLabel("Map, switch tab")
                        }
                    }
                    .toolbar(planner.isDrawing || session.joystickActive ? .hidden : .visible, for: .tabBar)
                    .modifier(ElsepinTabBarSurface())
            }
            Tab("Library", systemImage: "square.stack.fill", value: RootTab.library) {
                PlacesView(isRoot: true, onTrip: openSavedTrip, onPlace: openSavedPin,
                           onCreateRoute: createRoute, onImportGPX: importGPX)
                    .safeAreaInset(edge: .bottom) { if selectedTab == .library { deadlineStatus } }
                    .modifier(ElsepinTabBarSurface())
            }
            Tab("Settings", systemImage: "gearshape.fill", value: RootTab.settings) {
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                let _ = ValidationJoystickSettingsTrace.current?.mark(.tabContent)
                #endif
                SettingsView(isRoot: true, guide: $tour)
                    .safeAreaInset(edge: .bottom) { if selectedTab == .settings { deadlineStatus } }
                    .modifier(ElsepinTabBarSurface())
            }
        }
    }

    @ViewBuilder private var deadlineStatus: some View {
        if session.autoStopTriggered, privacy.canOpenContent {
            StopStatusTray(showDetails: $showSessionDetails)
                .padding(.horizontal, 12)
        }
    }

    private func openSavedTrip(_ trip: SavedTrip, route: PlannedRoute) {
        guard selectedTab == .library, !reset.isResetting, tripLibrary.isReady,
              tripLibrary.isCurrentWorkspace, !planner.isPresented, !planner.isDrawing else { return }
        guard !reviewBlocked, review == nil, importContext == nil else { return }
        if session.journey != nil, let current = session.activeRoute {
            let target = PreparedRoute.storedPath(route, mode: trip.mode, speedMPH: trip.speedMPH,
                smoothMovement: trip.smoothMovement, arrival: trip.arrival ?? .stay, editingTripID: trip.id)
            selectedTab = .map
            review = LibraryRouteReview(context: reviewContext, prepared: target, original: trip,
                                        currentName: current.name, saveImport: nil)
            return
        }
        selectedTab = .map
        planner.useSaved(trip, prepared: route)
    }
    private func openSavedPin(_ place: SavedPlace) {
        guard session.journey == nil, !session.isBusy else { showNotice("End the current route before choosing another place."); return }
        selectedTab = .map
        planner.discardPreparedRoute()
        session.selectPin(place.coordinate, name: place.displayName)
        mapPreview = RoutePlace(name: place.name, coordinate: place.coordinate)
    }
    private func createRoute() {
        guard tripLibrary.isReady else { showNotice("Wait for saved routes to finish loading before creating a library route."); return }
        guard session.journey == nil, !session.isBusy, !planner.isDrawing else { showNotice("End the current route or close its editor before creating another."); return }
        selectedTab = .map
        planner.discardDraft()
        planner.savesToLibraryOnCompletion = true
        planner.isPresented = true
    }

    private func receiveLiveActivity(_ activity: NSUserActivity) {
        // Pairing and expired cards just bring the app forward. Leave the
        // current editor, privacy gate and any pending pairing prompts intact.
        guard activity.activityType == NSUserActivityTypeLiveActivity, session.hasSession,
              !PairOnDeviceService.nativeWorkOutstanding, !reset.isResetting else { return }
        incomingSessionDetails = true
    }

    private func openShortcutIfAllowed() {
        // Let the map install its preview receiver before consuming a cold-start link.
        DispatchQueue.main.async {
            guard review == nil, importContext == nil, privacy.canOpenContent, !reset.isResetting, !reviewingShare, !reviewingReminder, tripLibrary.isCurrentWorkspace else { return }
            if incomingSessionDetails {
                incomingSessionDetails = false
                guard !planner.isPresented, !planner.isDrawing else {
                    showNotice("Close the route editor, then tap the status at the top of the map."); return
                }
                selectedTab = .map
                showSessionDetails = true
                return
            }
            guard let shortcut = incomingShortcut else { return }
            // Keep route widget requests pending until the disk snapshot is
            // available. An unread library is not a deleted saved route.
            if shortcut.kind != .place, !tripLibrary.isReady {
                if tripLibrary.loadState == .failed {
                    selectedTab = .library
                    showNotice("Saved routes couldn't be loaded. Retry in Library to open this route.")
                }
                return
            }
            incomingShortcut = nil
            guard !planner.isPresented, !planner.isDrawing else {
                showNotice("Close the open editor or menu, then tap the widget again."); return
            }
            selectedTab = .map
            switch shortcut.kind {
            case .place:
                guard let place = HomeWidgetPublisher.place(for: shortcut.id, among: session.savedPins) else { showNotice("That saved place is no longer available."); return }
                planner.discardPreparedRoute()
                session.selectPin(place.coordinate, name: place.displayName)
                mapPreview = RoutePlace(name: place.name, coordinate: place.coordinate)
            case .trip:
                guard session.journey == nil, !session.isBusy else { showNotice("Stop the current route before preparing another route."); return }
                guard let trip = tripLibrary.trips.first(where: { $0.id == shortcut.id }) else { showNotice("That saved trip is no longer available."); return }
                planner.useSaved(trip)
            case .tripStart:
                guard let trip = tripLibrary.trips.first(where: { $0.id == shortcut.id }), let start = trip.points.first else {
                    showNotice("That saved route is no longer available."); return
                }
                planner.discardPreparedRoute()
                session.selectPin(start.coordinate, name: trip.originName)
                mapPreview = RoutePlace(name: trip.originName, coordinate: start.coordinate)
            }
            // Selecting a pin must never send a location, cancel an active route,
            // or start a session. Only the explicit Teleport/Start controls do that.
            if shortcut.kind != .trip { showNotice("Pin ready. Your location hasn’t changed.") }
        }
    }

    private func publishWidgets() {
        guard !reset.isResetting, tripLibrary.isReady, !DevModeController.shared.switching else { return }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        ValidationLibraryTrace.shared.record(trips: tripLibrary.trips.count)
        #endif
        _ = HomeWidgetPublisher.publish(places: session.savedPins, trips: tripLibrary.trips)
    }
    private func showNotice(_ message: String) {
        DeveloperLogStore.shared.record("popup_requested", ["message": message])
        withAnimation(.easeOut(duration: 0.15)) { notice = message }
        noticeID = UUID()
    }
}

private struct MapTabContent: View {
    @Binding var incomingPlace: RoutePlace?
    @Binding var toolsHeight: CGFloat
    let isVisible: Bool
    let isDrawing: Bool
    let showNotice: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trayFrame = CGRect.zero

    var body: some View {
        MapHomeView(isVisible: isVisible, incomingPlace: $incomingPlace,
                    onToolsHeightChange: { toolsHeight = $0 },
                    toolsHeight: toolsHeight, trayFrame: trayFrame)
        // Preserve a fixed map viewport while the overlay's content changes.
        .overlay(alignment: .bottom) {
            if !isDrawing {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        BottomControlsView(showNotice: showNotice,
                            controlsEnabled: isVisible,
                            availableWidth: max(0, geometry.size.width - 32),
                            availableHeight: max(0, geometry.size.height - toolsHeight - 38))
                            .onGeometryChange(for: CGRect?.self) { [isVisible] geometry in
                                isVisible ? geometry.frame(in: .global) : nil
                            } action: { frame in
                                if let frame, trayFrame != frame { trayFrame = frame }
                            }
                    }
                    .padding(.horizontal, 16)
                    // Preserve the map attribution/legal strip below the tray.
                    // The tab shell already reserves space below this geometry.
                    // Subtracting it again would float the tray too high and
                    // squeeze the large-text details into an unusable sliver.
                    .padding(.bottom, 30)
                }
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

private struct ElsepinTabBarBehavior: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Map gestures must never collapse or move the navigation targets.
            content.tabBarMinimizeBehavior(.never)
        } else {
            content
        }
    }
}

private struct ElsepinTabBarSurface: ViewModifier {
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.elsepinVisualStyle) private var visualStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        // Keep each tab's navigation stack mounted while its bar changes material.
        content.background {
            tabBarAppearance.allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var tabBarAppearance: some View {
        if reduceTransparency || contrast == .increased {
            Color.clear
                .toolbarBackground(ElsepinPalette.color(.surface, style: visualStyle), for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        } else if !preferences.glassPanel {
            Color.clear
                .toolbarBackground(.regularMaterial, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        } else if #available(iOS 26.0, *) {
            Color.clear
        } else {
            Color.clear
                .toolbarBackground(.bar, for: .tabBar)
                .toolbarBackground(.automatic, for: .tabBar)
        }
    }
}

/// Status text only needs a clock while its screen is visible. Session work
/// continues independently; returning to the view evaluates real timestamps.
struct ForegroundTimeline<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    var enabled = true
    @ViewBuilder var content: (Date) -> Content

    var body: some View {
        TimelineView(ForegroundSchedule(paused: !visible || scenePhase != .active || !enabled)) { context in
            content(context.date)
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}

private struct ForegroundSchedule: TimelineSchedule {
    var paused: Bool
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        // One entry refreshes the text at a lifecycle transition, with no
        // subsequent timer events until the screen is active again.
        if paused { return AnySequence([startDate]) }
        return AnySequence(PeriodicTimelineSchedule(from: startDate, by: 1).entries(from: startDate, mode: mode))
    }
}

/// Keep the connection target independent from search and turn navigation.
struct StatusBarView: View {
    var isVisible = true
    @EnvironmentObject private var session: SpoofSession
    @State private var showDetails = false

    var body: some View {
        ForegroundTimeline(enabled: isVisible && !showDetails && session.hasSession) { _ in
            let accepted = session.isSpoofing && session.lastConfirmedAt != nil
                && !session.isStopping && !session.clearUnconfirmed && !session.showsClosedSessionNotice
            let warning = session.clearUnconfirmed || session.showsClosedSessionNotice ||
                session.status.isDropped || session.effectivePhase == .unverified
            Button { showDetails = true } label: {
                Group {
                    if session.isStopping || session.effectivePhase == .connecting || session.effectivePhase == .reconnecting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: accepted ? "checkmark.circle.fill" :
                              warning ? "exclamationmark.triangle.fill" : "info.circle")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(accepted ? Color.green : warning ? ElsepinTheme.statusWarn : Color.secondary)
                    }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.statusTitle)
            .accessibilityValue(accepted ? "Latest location update accepted" : session.statusTitle)
            .accessibilityHint("Open connection details")
            .accessibilityIdentifier("map.connectionStatus")
        }
        .sheet(isPresented: $showDetails) {
            NavigationStack { ConnectionDetailsView().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showDetails = false } }
            } }.presentationDetents([.medium, .large])
        }
    }
}

/// Carries only the reason for opening Connection. There is no pending
/// movement to replay when the sheet closes or a check finishes.
struct MapConnectionPrompt: View {
    var routePreview = false
    @Environment(\.dismiss) private var dismiss

    static func needed(_ session: SpoofSession, _ pairing: PairingStore) -> Bool {
        guard !session.hasSession, !session.isBusy, !session.isStopping else { return false }
        guard pairing.hasPairingFile, !session.clearUnconfirmed, !session.clearVerificationPending else { return true }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        // Validation supplies a simulated connected transport for ordinary
        // movement fixtures and a separate offline startup case.
        if ValidationFixture.enabled {
            return ProcessInfo.processInfo.arguments.contains("--fresh-cellular") && !ValidationFixture.cellularHandoff
        }
        #endif
        switch TunnelConfig.provider {
        case .builtIn: return !TunnelConfig.builtInReady
        case .directWiFi: return TunnelConfig.targetIP.isEmpty || session.wifiAvailable != true
        case .wireGuard, .localDevVPN, .clashMi:
            if LocalDevVPN.hasMatchingInterface { return false }
            // Some working external providers have no visible matching route.
            // A recent authenticated check allows an explicit start attempt.
            guard session.wifiAvailable != false, pairing.isPairingVerified,
                  let (config, date) = ConnectionMethods.shared.lastVerification,
                  config.provider == TunnelConfig.provider, config.tunnelAddress == TunnelConfig.targetIP,
                  config.pairingRevision == pairing.revision else { return true }
            let age = Date().timeIntervalSince(date)
            return age < 0 || age >= SetupReadiness.verificationLifetime
        }
    }

    var body: some View {
        NavigationStack {
            ConnectionDetailsView(title: routePreview ? "Connect to start your route" : "Connect to teleport",
                                  routePreview: routePreview)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

struct BottomControlsView: View {
    @EnvironmentObject private var library: TripLibrary
    @Environment(\.interfaceScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var preferences: SessionPreferences
    let showNotice: (String) -> Void
    var controlsEnabled = true
    var availableWidth: CGFloat = 0
    var availableHeight: CGFloat = .infinity
    @State private var pendingStop: StopRequest?
    @State private var collapsed = false
    @State private var routeDetailsCollapsed = false
    @State private var showMovementSheet = false
    @State private var showRecovery = false
    @State private var confirmDiscardRecovery = false
    @State private var showClearDetails = false
    @State private var handleDrag = ControlTrayDrag()
    @GestureState private var handleTouchActive = false
    @State private var detailHeight: CGFloat = 0
    @State private var simplePinEditor: PinDraft?
    @State private var showPinConnection = false
    private var activeTrayInset: CGFloat { 16 }
    private var traySpacing: CGFloat { scale.compactMetric(regular: 10, compact: 4, textSize: typeSize) }
    private let activeTrayRadius: CGFloat = 27
    private var activeActionRadius: CGFloat { activeTrayRadius - activeTrayInset }
    private var compactJourneyControls: Bool { typeSize == .accessibility5 }

    private var canCollapse: Bool {
        // Pin/held-location details are already compact. Only substantial
        // preview/joystick content needs the separate collapse control.
        planner.preparedRoute != nil || session.joystickActive
    }
    private var expansion: CGFloat {
        guard canCollapse else { return 1 }
        let base: CGFloat = collapsed ? 0 : 1
        return min(1, max(0, base - CGFloat(handleDrag.translation) / max(80, detailHeight)))
    }

    private var interactionsAvailable: Bool {
        controlsEnabled && scenePhase == .active && !showMovementSheet && !showRecovery && session.journey == nil
    }

    private var joystickInputEnabled: Bool { interactionsAvailable && !handleTouchActive }

    var body: some View {
        VStack(spacing: traySpacing) {
            CellularReminder()
            if planner.preparedRoute == nil, let undo = session.availableTeleportUndo {
                TeleportUndoButton(undo: undo).id(undo.id)
            }
            if session.autoStopTriggered || session.isStopping || session.clearUnconfirmed {
                StopStatusTray(showDetails: $showClearDetails)
            } else if session.restoredRouteAwaitingConnection {
                // The saved route needs review even when map details are minimized.
                compactJourneyPanel
            } else if session.cellularPinAccepted || session.canRetryConnection || session.showsClosedSessionNotice ||
                        (session.hasSession && session.status.isDropped) {
                reconnectPanel
            } else if session.journey == nil, planner.preparedRoute == nil, !session.joystickActive,
               session.pinIsPreview, let pin = session.pin {
                placeCard(pin)
            } else if preferences.mapInterface.isSimple {
                simplePanel
            } else if preferences.mapInterface.isMinimized {
                minimizedPanel
            } else if session.journey != nil {
                compactJourneyPanel
            } else {
                if session.joystickActive && collapsed && !inlineJoystick {
                    compactJoystickPad.frame(maxWidth: .infinity, alignment: .trailing)
                }
                HStack(alignment: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if inlineJoystick {
                            joystickControls
                        } else {
                            standardControls
                        }
                    }
                    .padding(.horizontal, activeTrayInset)
                    .padding(.top, scale.compactMetric(regular: 12, compact: 6, textSize: typeSize))
                    .modifier(ControlPanelStyle())
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("map.actionTray")
                    .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
                    // Keep the compact pad beside the bar. Stacking it above
                    // would reserve more camera height than the expanded tray.
                    if inlineJoystick && collapsed {
                        compactJoystickPad.frame(width: joystickPadColumn)
                    }
                }
            }
        }
        .background { StopConfirmationHost(pendingStop: $pendingStop, isVisible: controlsEnabled) }
        .sheet(isPresented: $showMovementSheet) { MovementControlsSheet() }
        .sheet(isPresented: $showPinConnection) { MapConnectionPrompt() }
        .sheet(item: $simplePinEditor) { draft in
            PinEditor.presented(draft)
        }
        .sheet(isPresented: $showClearDetails) {
            NavigationStack { ConnectionDetailsView().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showClearDetails = false } }
            } }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showRecovery) {
            NavigationStack {
                TripRecoveryView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showRecovery = false } } }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in interruptHandle() }
        .onChange(of: canCollapse) { _, available in if !available { setCollapsed(false) } }
        .onChange(of: handleTouchActive) { _, active in
            if !active {
                // A canceled drag returns to its previous anchor; only onEnded commits.
                withAnimation(interactionsAvailable ? panelAnimation : nil) { handleDrag.gestureDidReset() }
            }
        }
        .onChange(of: interactionsAvailable) { _, available in if !available { interruptHandle() } }
        .onChange(of: session.pinSelectionID) { _, selection in
            planner.cancelPendingPreview(unlessMatching: selection)
        }
        .onChange(of: session.activeRoute?.id) { _, _ in routeDetailsCollapsed = false }
        .onChange(of: reduceMotion) { _, _ in interruptHandle() }
        .onChange(of: preferences.mapInterface.isMinimized) { _, _ in
            if session.joystickActive { session.updateJoystick(vector: .zero) }
            interruptHandle()
        }
        .onAppear { if !handleTouchActive { handleDrag.gestureDidReset() } }
        .onDisappear { interruptHandle() }
    }

    // Reserve the entire pad and a gap before measuring the two rows.
    // Extra shortcuts, recovery and route actions keep their full-width rows.
    @ScaledMetric(relativeTo: .subheadline) private var joystickRowWidth: CGFloat = 226
    private let joystickPadColumn: CGFloat = 108 // 92 pt touch area plus 16 pt separation
    private var inlineJoystick: Bool {
        session.joystickActive && session.hasSession && !session.recoveryAvailable &&
            !session.pinIsPreview && planner.preparedRoute == nil &&
            preferences.panelShortcuts == [.joystick] && !typeSize.isAccessibilitySize &&
            availableWidth - 2 * activeTrayInset >= joystickPadColumn + max(200, joystickRowWidth)
    }

    private var joystickControls: some View {
        VStack(spacing: 0) {
            collapsibleDetails
            HStack(spacing: 4) {
                stopSpoofing
                trayItems
                panelHandle
            }
        }
        .padding(.trailing, collapsed ? 0 : joystickPadColumn)
        .overlay(alignment: .trailing) {
            if !collapsed {
                expandedJoystickPad
                    .opacity(expansion)
                    .allowsHitTesting(!handleTouchActive)
            }
        }
        .padding(.bottom, 4)
    }

    private var compactJoystickPad: some View {
        JoystickPad(radius: 27, inputEnabled: joystickInputEnabled, onChange: session.updateJoystick)
#if ELSEPIN_UI_TESTING
            .modifier(ValidationJoystickTrayProbe(point: session.simulated.map { RoutePoint($0) }))
#endif
    }

    private var expandedJoystickPad: some View {
        JoystickPad(radius: 32, inputEnabled: joystickInputEnabled, onChange: session.updateJoystick)
            .transition(.identity)
    }

    @ViewBuilder private var standardControls: some View {
        if planner.preparedRoute != nil && !session.joystickActive {
            if !collapsed { preparedHeader }
        } else {
            collapsibleDetails
        }
        VStack(spacing: traySpacing) {
            if collapsed, planner.preparedRoute != nil, !session.joystickActive {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    primaryActions
                    preparedOptions
                }
            } else {
                primaryActions
            }
            let shortcutsLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
            if planner.preparedRoute == nil || session.joystickActive {
                HStack(alignment: .center, spacing: 4) {
                    shortcutsLayout { trayItems }
                    if canCollapse { panelHandle }
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var collapsibleDetails: some View {
        // Keep the same details in the tree throughout the drag. Only their
        // visible height changes; the map and its coordinate space never resize.
        expandedDetails
            .padding(.vertical, 4)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                guard height.isFinite, height >= 0, height != detailHeight else { return }
                interruptHandle()
                detailHeight = height
            }
            .frame(height: detailHeight > 0 ? detailHeight * expansion : nil, alignment: .bottom)
            .opacity(expansion)
            .clipped()
            .allowsHitTesting((!canCollapse || !collapsed) && !handleTouchActive)
            .accessibilityHidden(canCollapse && collapsed)
    }

    /// Simple keeps one card at a time. It reuses the existing route panel, so
    /// progress, Pause/Resume and Stop are the shipped commands, not copies.
    @ViewBuilder private var simplePanel: some View {
        if session.journey != nil {
            compactJourneyPanel
        } else if planner.preparedRoute != nil {
            simplePreparedCard
        } else if session.joystickActive {
            VStack(spacing: traySpacing) {
                HStack(spacing: 8) {
                    Button { session.stopJoystick() } label: {
                        Label("Close joystick", systemImage: "gamecontroller")
                    }.buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true))
                    Spacer(minLength: 0)
                    JoystickPad(radius: 27, inputEnabled: joystickInputEnabled, onChange: session.updateJoystick)
                }
                if session.hasSession { stopSpoofing }
            }
            .padding(activeTrayInset)
            .modifier(ControlPanelStyle(cornerRadius: activeTrayRadius, active: true))
        } else if session.hasSession {
            // Only a real session gets a holding card. An idle error is shown by
            // the app-level alert, not as a fake location with a dead Stop.
            simpleHoldCard
        }
    }

    private var simplePreparedCard: some View {
        Group {
            if let prepared = planner.preparedRoute {
                VStack(alignment: .leading, spacing: 8) {
                    preparedTitle(prepared, simple: true)
                    PreparedRouteControls(prepared: prepared)
                    if session.hasSession { stopSpoofing }
                }
                .padding(activeTrayInset)
                .modifier(ControlPanelStyle(cornerRadius: activeTrayRadius, active: true,
                                            textBacking: session.hasSession ? 0.68 : 0))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("simple.routePreview")
            }
        }
    }

    private func placeCard(_ pin: CLLocationCoordinate2D) -> some View {
        let name = session.suggestedFavoriteName(for: pin)
        let saved = session.savedPin(at: pin)
        let coordinate = String(format: "%.5f, %.5f", pin.latitude, pin.longitude)
        return VStack(alignment: .leading, spacing: 10) {
            PlaceCardContent(name: name, address: session.selectedPinAddress,
                             coordinate: preferences.mapInterface.showCoordinates ? coordinate : nil,
                             saved: saved != nil, isFavorite: saved?.isFavorite == true,
                             simple: preferences.mapInterface.isSimple,
                             busy: session.isBusy, save: { saveSelectedPin(pin) }, dismiss: {
                planner.cancelPendingPreview()
                session.clearPinPreview()
            }, route: { routeFromSelection(pin, name: name) }, teleport: {
                guard !MapConnectionPrompt.needed(session, pairing) else {
                    showPinConnection = true
                    return
                }
                planner.cancelPendingPreview()
                session.teleport(to: pin, pairing: pairing)
            })
            .id(session.pinSelectionID)
            // A new preview can sit over a held location. Keep Stop in this card
            // instead of hiding it behind another tray.
            if session.hasSession { stopSpoofing }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 17)
        .modifier(ControlPanelStyle(cornerRadius: activeTrayRadius, active: true))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("simple.placeCard")
    }

    /// Route here uses the same planner and preview as every other entry.
    /// It never starts movement; Start route stays an explicit choice.
    private func routeFromSelection(_ pin: CLLocationCoordinate2D, name: String) {
        guard session.journey == nil, !session.isBusy else { return }
        let place = RoutePlace(name: name, coordinate: pin)
        planner.previewPlan(to: place, session: session)
    }

    /// The bookmark opens the compact pin editor. Save writes
    /// once; Cancel or a downward dismissal writes nothing.
    private func saveSelectedPin(_ pin: CLLocationCoordinate2D) {
        let saved = session.savedPin(at: pin)
        let draft = PinDraft(place: saved, center: pin, selectedCoordinate: pin)
        draft.name = saved?.name ?? NameLimit.pin.suggestion(session.placeName(at: pin) ?? "")
        simplePinEditor = draft
    }

    /// Holding a location still shows an immediately available Stop.
    private var simpleHoldCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                traySymbol("location.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.isSpoofing ? "Holding location" : session.statusTitle)
                        .font(.subheadline.weight(.semibold))
                    if let point = session.simulated {
                        Text(session.suggestedFavoriteName(for: point))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            if let error = session.lastError {
                Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            stopSpoofing
        }
        .padding(activeTrayInset)
        .modifier(ControlPanelStyle(cornerRadius: activeTrayRadius, active: true))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("simple.holdingCard")
    }

    private func driveSpeedSummary(for route: PlannedRoute, at metres: Double) -> String {
        if let mph = route.appliedRoadLimits?.stretchMPH(at: metres) {
            return "Custom speed · \(preferences.speedUnit.formatted(mph: mph))"
        }
        return DriveSpeedSummary.text(targetMPH: session.speedMPH(for: .drive), manual: route.manualDriveMPH != nil,
                               limit: route.roadLimits?.limit(at: metres), unit: preferences.speedUnit)
    }

    @ViewBuilder private var compactJourneyPanel: some View {
        if let route = session.activeRoute, let trip = session.journey {
            let showTarget = session.travelMode == .drive && session.effectivePhase == .active
                && trip.state == .moving && !session.restoredRouteAwaitingConnection && !session.recoveringRoute
            let status = showTarget ? driveSpeedSummary(for: route, at: trip.travelledMetres)
                : RouteJourneyPresentation.subtitle(phase: session.effectivePhase, state: trip.state,
                restored: session.restoredRouteAwaitingConnection, recovering: session.recoveringRoute,
                stop: session.currentStop, remaining: session.stopProgress.remainingSeconds)
            let remaining = JourneyText.distance(trip.remainingMetres)
            VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 8 : 10) {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            routeStatus(status)
                        }.font(.caption.weight(.semibold))
                        Text(compactJourneyControls ? "\(remaining) left" : "\(remaining) remaining")
                            .font(compactJourneyControls ? .caption2 : .caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(remaining) remaining")
                            .accessibilityIdentifier("route.remainingDistance")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                }
                // The summary and movement actions keep their space when details scroll.
                if routeDetailsCollapsed {
                    journeyDetails(route: route, trip: trip, status: status, remaining: remaining, showTarget: showTarget)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ViewThatFits(in: .vertical) {
                    journeyDetails(route: route, trip: trip, status: status, remaining: remaining, showTarget: showTarget)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        journeyDetails(route: route, trip: trip, status: status, remaining: remaining, showTarget: showTarget)
                    }.scrollBounceBehavior(.basedOnSize)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("route.detailsScroll")
                    }
                }
                journeyActions(trip: trip, inset: activeTrayInset)
                    .fixedSize(horizontal: false, vertical: true).layoutPriority(2)
            }
            .padding(.horizontal, activeTrayInset)
            .padding(.vertical, 14)
            .frame(maxHeight: availableHeight, alignment: .bottom)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(ControlPanelStyle(cornerRadius: preferences.visualStyle == .bloom ? activeTrayRadius : nil,
                                        active: true, textBacking: trip.state == .arrived ? 0.36 : 0))
            .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("route.controlTray")
        }
    }

    @ViewBuilder private func routeStatus(_ status: String) -> some View {
        if session.routeJumping {
            ProgressView().controlSize(.mini).accessibilityHidden(true)
        }
        Text(status).accessibilityIdentifier("route.activeStatus")
    }

    private func liveRouteTitle(_ route: PlannedRoute) -> String {
        // Saving from the map links the live ID without mutating its geometry.
        if let id = session.activeSavedTripID, let trip = library.trips.first(where: { $0.id == id }) {
            return trip.name
        }
        return route.hasExplicitName ? route.name : route.destination.name
    }

    private func journeyDetails(route: PlannedRoute, trip: JourneyProgress, status: String, remaining: String, showTarget: Bool) -> some View {
        // Keep the summary passive. Route details is in the actions menu.
        let simple = preferences.mapInterface.isSimple
        let interrupted = session.restoredRouteAwaitingConnection
        let summaryOnly = simple || routeDetailsCollapsed || interrupted
        let showsDestination = session.journey != nil
        return VStack(alignment: .leading, spacing: 10) {
            let headerLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            headerLayout {
                if showsDestination || !typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2 + (typeSize.isAccessibilitySize ? 0 : scale.extraTextSpacing)) {
                        if showsDestination {
                            Text(liveRouteTitle(route)).elsepinTitle(.headline, fallbackWeight: .semibold)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(liveRouteTitle(route))
                                .accessibilityIdentifier("route.destinationName")
                        }
                        if !typeSize.isAccessibilitySize {
                            HStack(spacing: 6) {
                                routeStatus(status).lineLimit(1).truncationMode(.tail)
                                if interrupted || (routeDetailsCollapsed && !simple) { Text("· \(remaining)").monospacedDigit() }
                            }
                            .font(showsDestination ? .caption : .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if !simple && !interrupted {
                    HStack(spacing: 8) {
                        Button {
                            // Presentation only: never change the map viewport or route commands.
                            withAnimation(session.mapLowPower ? nil : panelAnimation) { routeDetailsCollapsed.toggle() }
                        } label: {
                            Image(systemName: routeDetailsCollapsed ? "chevron.up" : "chevron.down")
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!controlsEnabled || scenePhase != .active)
                        .accessibilityLabel(routeDetailsCollapsed ? "Expand route details" : "Collapse route details")
                        .accessibilityValue(routeDetailsCollapsed ? "Collapsed" : "Expanded")
                        .accessibilityHint("Route progress, Pause or Resume, and Stop stay available.")
                    }
                }
                routeActionsMenu
            }
            if !interrupted && (!routeDetailsCollapsed || simple) {
                HStack(spacing: 9) {
                    Text(remaining)
                        .accessibilityLabel("\(remaining) remaining")
                    if session.effectivePhase == .active, let seconds = session.journeyRemainingSeconds {
                        Text("·").accessibilityHidden(true)
                        Text(JourneyText.duration(seconds))
                            .accessibilityLabel("About \(JourneyText.duration(seconds)) including stops")
                    }
                    if !simple {
                        Text("·").accessibilityHidden(true)
                        RecentRouteSpeedLabel(distinguishFromTarget: showTarget)
                            .accessibilityIdentifier("route.recentSpeed")
                    }
                }
                .font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1)
            }
            if !simple {
                ProgressView(value: trip.fraction).tint(ElsepinTheme.accent).accessibilityLabel("Route progress")
            }
            if interrupted {
                Text(session.hasSession ? "Route interrupted. The last location may still be set." : "Route interrupted. Review before resuming.")
                    .font(.subheadline).foregroundStyle(ElsepinTheme.statusWarn)
                    .accessibilityIdentifier("map.interruptedRoute")
                    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                    .modifier(ValidationRecoveryEvidence())
                    #endif
                if session.automaticRecoveryPending {
                    Text("Waiting for Wi-Fi.").font(.caption).foregroundStyle(.secondary)
                } else if let hint = session.recoveryConnectionMessage {
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                }
            } else if session.effectivePhase != .active {
                Text("Waiting for your iPhone to confirm the connection. Arrival time is unavailable.").font(.caption).foregroundStyle(ElsepinTheme.statusWarn)
            } else if trip.state == .arrived {
                Text("Your iPhone may still use this location. Tap Stop to clear it.")
                    .font(.caption).foregroundStyle(.primary)
                    .accessibilityIdentifier("route.arrivalHint")
            }
            if !summaryOnly, session.currentStop == nil, let next = route.stops.first(where: { $0.metres > trip.travelledMetres + 0.001 }) {
                Text("Next: \(next.name)").font(.caption).foregroundStyle(.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            }
            let path = route.pathSpans.first { $0.endMetres > trip.travelledMetres }?.source ?? route.source
            if let note = path.trayNote(mode: session.travelMode) {
                Text(note).font(.caption).foregroundStyle(.primary)
                    .accessibilityHint(path.cyclingWarning ?? "")
            }
            if !interrupted {
                RouteExtrasControls(showStopSummary: trip.state != .waiting || session.effectivePhase != .active)
            }
            ArrivalControls()
            if session.pinIsPreview, let point = session.pin {
                Text(session.suggestedFavoriteName(for: point)).font(.caption).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                teleportPin
            }
        }
    }

    private var routeActionsMenu: some View {
        Menu {
            Button("Mode & speed", systemImage: "speedometer") { showMovementSheet = true }
            Button("Route details", systemImage: "list.bullet") { planner.isPresented = true }
            if session.nextRoutePlan != nil {
                Button("Cancel next route", systemImage: "xmark.circle") { session.cancelNextRoute() }
            }
            if !session.restoredRouteAwaitingConnection {
                Divider()
                Button("End route and hold location", systemImage: "stop.fill") { session.stopRoute() }
                    .disabled(session.isBusy || session.routeStopping)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 20))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Route controls and shortcuts")
        .accessibilityIdentifier("route.actions")
    }

    @ViewBuilder private var minimizedPanel: some View {
        let layout = preferences.mapInterface
        if let trip = session.journey, let route = session.activeRoute {
            if layout.shows(.details) || layout.shows(.progress) {
                VStack(alignment: .leading, spacing: 4) {
                    if layout.shows(.details) {
                        HStack {
                            Text(liveRouteTitle(route)).font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            routeActionsMenu
                        }
                    }
                    if layout.shows(.progress) {
                        Text("\(JourneyText.distance(trip.remainingMetres)) remaining").font(.caption)
                        ProgressView(value: trip.fraction).tint(ElsepinTheme.accent)
                            .accessibilityLabel("Route progress")
                    }
                }.padding(10).modifier(ControlPanelStyle())
            }
            journeyActions(trip: trip)
        } else {
            if session.joystickActive {
                HStack {
                    Button { session.stopJoystick() } label: {
                        Label("Close joystick", systemImage: "gamecontroller")
                    }.buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true, overMap: true))
                    Spacer()
                    JoystickPad(radius: 27, inputEnabled: joystickInputEnabled, onChange: session.updateJoystick)
                }
            }
            primaryActions
        }
        if layout.shows(.shortcuts), planner.preparedRoute == nil || session.joystickActive {
            let arrangement = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
            arrangement { trayItems }.modifier(ControlPanelStyle())
        }
    }

    private func journeyActions(trip: JourneyProgress, inset: CGFloat = 0) -> some View {
        let stacked = typeSize.isAccessibilitySize && !compactJourneyControls
        let showsPause = session.routeActive && !session.routeStopping
        let spacing: CGFloat = 10
        // The minimized tray has no inner inset. Keep recovery and single actions flexible.
        let leadingWidth = ((availableWidth - 2 * inset - spacing) * 0.42).rounded()
        let stopWidth: CGFloat? = showsPause && !stacked && leadingWidth >= 44 ? leadingWidth : nil
        return VStack(spacing: 8) {
            let actions = stacked
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: spacing))
            actions {
                if session.restoredRouteAwaitingConnection {
                    Button { showRecovery = true } label: {
                        recoveryActionLabel("Review", icon: "map")
                    }
                    .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true, cornerRadius: activeActionRadius, horizontalPadding: 8))
                    .accessibilityLabel("Review route")
                    .accessibilityHint("Opens saved progress without starting movement")
                    .accessibilityIdentifier("map.reviewRoute")
                    Button { confirmDiscardRecovery = true } label: {
                        recoveryActionLabel("Discard", icon: "trash")
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true, cornerRadius: activeActionRadius, horizontalPadding: 8))
                    .accessibilityLabel("Discard saved progress")
                    .accessibilityIdentifier("map.discardRecovery")
                    .loggedAlert("Discard saved progress?", isPresented: $confirmDiscardRecovery) {
                        Button("Discard", role: .destructive) {
                            if session.restoredRouteAwaitingConnection { session.stopRoute() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("This removes the recovery point. It won’t clear a simulated location.") }
                }
                if session.hasSession {
                    stopSpoofing(cornerRadius: activeActionRadius, liveRoute: showsPause)
                        .frame(width: stopWidth)
                }
                if showsPause {
                    let title = trip.state == .pausing ? "Pausing…" : session.routePaused ? "Resume" : "Pause"
                    let icon = session.routePaused ? "play.fill" : "pause.fill"
                    let request = session.routePauseRequest
                    Button { session.applyRoutePause(request) } label: {
                        Group {
                            if compactJourneyControls {
                                compactJourneyActionTitle(title, icon: icon)
                            } else if typeSize.isAccessibilitySize {
                                Text(title)
                            } else {
                                Label(title, systemImage: icon)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .modifier(LiveActionFinish(finish: liveActionFinish, stop: false, radius: activeActionRadius))
                    .disabled(!session.canEditRouteMovement || trip.state == .pausing || (session.routePaused && session.effectivePhase != .active))
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("session.pause")
                }
            }
            if session.routeStopping { ProgressView("Ending route…").font(.caption) }
        }
    }

    private var liveActionFinish: StopPauseFinish {
        session.lowPower ? .solid : preferences.stopPauseFinish
    }

    // Only the active pair opts into glass. A nil finish preserves the standard
    // compact Stop treatment for pins, disconnected sessions and recovery.
    private struct LiveActionFinish: ViewModifier {
        let finish: StopPauseFinish?
        let stop: Bool
        let radius: CGFloat?
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.colorScheme) private var scheme

        private var glassInk: Color {
            if scheme == .dark { return stop ? ElsepinTheme.danger : .primary }
            return stop ? Color(red: 0.706, green: 0.027, blue: 0.141)
                        : Color(red: 0.086, green: 0.137, blue: 0.165)
        }

        // The v7 study reflects light at opposite corners. Keep the centre
        // transparent so the changing map provides the colour under Pause.
        private var reflection: LinearGradient {
            let light = Color.white.opacity(scheme == .dark ? 0.58 : 0.98)
            return LinearGradient(stops: [
                .init(color: light, location: 0.09),
                .init(color: light.opacity(0.49), location: 0.24),
                .init(color: .black.opacity(0.08), location: 0.35),
                .init(color: .black.opacity(0.06), location: 0.62),
                .init(color: light.opacity(0.53), location: 0.77),
                .init(color: light, location: 0.92)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        }

        func body(content: Content) -> some View {
            if #available(iOS 26.0, *),
               finish?.resolved(supportsGlass: true, reduceTransparency: reduceTransparency,
                                increasedContrast: contrast == .increased) == .glass {
                let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
                let sheen = stop ? Color(red: 1, green: 0.60, blue: 0.64).opacity(0.25)
                                 : Color(red: 0.54, green: 0.75, blue: 0.81).opacity(0.13)
                content
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(glassInk)
                    .frame(minHeight: 48)
                    .background {
                        shape.fill(LinearGradient(colors: [.white.opacity(0.16), sheen, .clear],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                            .allowsHitTesting(false)
                    }
                    .glassEffect(.clear.interactive(), in: shape)
                    .overlay {
                        shape.strokeBorder(reflection, lineWidth: 1.7)
                            .allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    .shadow(color: .black.opacity(0.09), radius: 4, y: 2)
            } else {
                content.buttonStyle(ElsepinActionStyle(kind: stop ? .destructive : .primary,
                    immediatePress: true, compact: finish == nil, cornerRadius: radius,
                    horizontalPadding: stop ? 8 : 13, overMap: stop))
            }
        }
    }

    @ViewBuilder private func recoveryActionLabel(_ title: String, icon: String) -> some View {
        if compactJourneyControls {
            compactJourneyActionTitle(title, icon: icon)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        } else {
            Text(title).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
    }

    private func compactJourneyActionTitle(_ title: String, icon: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(title).font(.caption2.weight(.semibold)).fixedSize(horizontal: true, vertical: false)
            Image(systemName: icon).font(.system(size: 22, weight: .semibold)).accessibilityHidden(true)
        }
    }

    private var panelHandle: some View {
        Button { setCollapsed(!collapsed) } label: {
            Image(systemName: collapsed ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!interactionsAvailable)
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .updating($handleTouchActive) { _, active, _ in active = true }
                .onChanged { value in
                    guard interactionsAvailable else { interruptHandle(); return }
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        handleDrag.update(x: Double(value.translation.width), y: Double(value.translation.height))
                    }
                }
                .onEnded { value in
                    guard interactionsAvailable else { interruptHandle(); return }
                    withAnimation(panelAnimation) {
                        collapsed = handleDrag.finish(collapsed: collapsed, height: Double(detailHeight),
                                                      predictedY: Double(value.predictedEndTranslation.height))
                    }
                }
        )
        .accessibilityLabel(collapsed ? "Expand controls" : "Collapse controls")
        .accessibilityIdentifier("map.trayHandle")
    }

    @ViewBuilder private var expandedDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !session.joystickActive && !session.hasSession && !session.isStopping &&
                        !session.pinIsPreview && session.pin == nil && session.simulated == nil && session.lastError == nil {
                idleMapHeading
            } else if !session.joystickActive {
                HStack(alignment: .center, spacing: 8) {
                    traySymbol(session.pinIsPreview ? "mappin" : session.hasSession ? "location.fill" : "map")
                    VStack(alignment: .leading, spacing: 2 + (typeSize.isAccessibilitySize ? 0 : scale.extraTextSpacing)) {
                        Text(session.isStopping ? "Stopping session" : session.pinIsPreview ? session.pin.map { session.suggestedFavoriteName(for: $0) } ?? "Dropped pin" : session.isSpoofing ? "Holding location" : session.hasSession || session.lastError != nil ? session.statusTitle : "Where to next?")
                            .font(.subheadline.weight(.semibold))
                        if let point = session.pinIsPreview ? session.pin : session.simulated {
                            if !session.pinIsPreview || (preferences.mapInterface.showCoordinates && session.selectedPinAddress == nil) {
                                Text(session.pinIsPreview ? String(format: "%.5f, %.5f", point.latitude, point.longitude) : session.suggestedFavoriteName(for: point))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        } else {
                            Text("Search or draw a route.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            if inlineJoystick {
                HStack(spacing: 8) {
                    RouteModeMenu()
                    Spacer(minLength: 0)
                    speedButton
                }
            } else if session.joystickActive {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        RouteModeMenu()
                        speedButton
                    }
                    Spacer(minLength: 0)
                    Group {
                        if collapsed {
                            // Preserve the expandable height without leaving a
                            // second set of joystick accessibility controls mounted.
                            Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                        } else {
                            expandedJoystickPad
                        }
                    }
                    .frame(width: 96, height: 96)
                }
            }
        }
    }

    private func preparedTitle(_ prepared: PreparedRoute, simple: Bool) -> some View {
        let distance = JourneyText.distance(prepared.route.track.length)
        let savedID = prepared.editingTripID ?? prepared.historyID
        let name = library.trips.first { $0.id == savedID }?.name ?? prepared.route.name
        return Button { planner.editPreparedRoute() } label: {
            VStack(alignment: .leading, spacing: simple ? 8 : 2) {
                Text(name)
                    .font(simple ? .headline.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1).truncationMode(.tail)
                Text(simple ? "Preview · \(distance)" : distance)
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.isBusy || session.routeActive)
        .accessibilityLabel(name)
        .accessibilityValue(distance)
        .accessibilityHint("Opens the full route name and details")
        .accessibilityIdentifier("route.preparedName")
    }

    @ViewBuilder private var preparedHeader: some View {
        if let prepared = planner.preparedRoute {
            HStack(spacing: 6) {
                preparedTitle(prepared, simple: false)
                preparedOptions
            }
        }
    }

    private var preparedOptions: some View {
        HStack(spacing: 2) {
            panelHandle
            Menu {
                Button("Edit route", systemImage: "slider.horizontal.3") { planner.editPreparedRoute() }
                    .disabled(session.isBusy || session.routeActive)
                Button("Joystick", systemImage: "gamecontroller", action: toggleJoystick)
                    .disabled(session.isBusy || session.routeActive)
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Route options")
        }
    }

    private var idleMapHeading: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Where to next?").elsepinTitle(.title3, fallbackWeight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Text("Tap the map to drop a pin.").font(.caption).foregroundStyle(.primary)
        }
        .padding(.leading, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func traySymbol(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.subheadline.weight(.semibold))
            .foregroundStyle(ElsepinTheme.accent).frame(width: 32, height: 32)
            .background(ElsepinTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private var speedButton: some View {
        Button { showMovementSheet = true } label: {
            HStack(spacing: 7) {
                Text(preferences.speedUnit.formatted(mph: session.speedMPH(for: session.travelMode))).monospacedDigit()
                Image(systemName: "slider.horizontal.3").font(.caption)
            }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Adjust movement speed")
    }

    @ViewBuilder private var primaryActions: some View {
        if session.recoveryAvailable {
            Button { showRecovery = true } label: {
                Label("Resume interrupted trip…", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true))
        }
        if session.journey == nil && planner.preparedRoute == nil && session.pin != nil && (session.pinIsPreview || !session.hasSession) {
            if session.hasSession {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                layout { teleportPin; stopSpoofing }
            } else { teleportPin }
        }
        if session.journey != nil {
            if session.routeJumping {
                ProgressView("Moving to selected point…").font(.caption)
            }
            RoutePlaybackControls(compact: true)
        } else if let prepared = planner.preparedRoute {
            PreparedRouteControls(prepared: prepared, minimized: collapsed && !typeSize.isAccessibilitySize)
        }
        if session.hasSession && !(session.journey == nil && planner.preparedRoute == nil && session.pin != nil && session.pinIsPreview) { stopSpoofing }
    }

    @ViewBuilder private var trayItems: some View {
        ForEach(preferences.panelShortcuts.filter { session.journey == nil || $0 != .speed }) { item in
            let request = session.routePauseRequest
            trayItem(shortcutTitle(item), icon: shortcutIcon(item), selected: (item == .joystick && session.joystickActive)) {
                activate(item, pause: request)
            }
        }
    }

    private func shortcutTitle(_ item: PanelShortcut) -> String {
        return item == .pause ? (session.routePaused ? "Continue" : "Pause") : item.title
    }
    private func shortcutIcon(_ item: PanelShortcut) -> String {
        item == .pause && session.routePaused ? "play.fill" : item.icon
    }
    private func toggleJoystick() {
        if session.joystickActive { session.stopJoystick() }
        else if let message = session.startJoystick(pairing: pairing) { showNotice(message) }
    }

    private func activate(_ item: PanelShortcut, pause: RoutePauseRequest) {
        switch item {
        case .batterySaver, .settings, .saved: break // Legacy shortcuts are removed during normalization.
        case .joystick: toggleJoystick()
        case .speed:
            if session.joystickActive { showMovementSheet = true }
            else if session.journey != nil { showNotice("Open ••• and choose Mode & speed.") }
            else { showNotice("Start a route or open the joystick to adjust speed.") }
        case .pause:
            if session.routeActive { session.applyRoutePause(pause) }
            else { showNotice("No moving route to pause.") }
        }
    }

    private var teleportPin: some View {
        Button {
            guard let pin = session.pin else { return }
            guard !MapConnectionPrompt.needed(session, pairing) else {
                showPinConnection = true
                return
            }
            session.teleport(to: pin, pairing: pairing)
        } label: {
            Label("Teleport", systemImage: "location.fill")
                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true))
        .disabled(session.pin == nil || session.isBusy)
    }

    private var recoveryActionsLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    }

    private var reconnectPanel: some View {
        let interrupted = session.showsClosedSessionNotice
        let acceptedPin = session.cellularPinAccepted && !session.status.isDropped
        let title = acceptedPin ? "Pin accepted" : interrupted ? "Session interrupted" :
            (session.effectivePhase == .unverified ? "Connection unverified" : "Connection lost")
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: acceptedPin ? "mappin" : interrupted ? "exclamationmark.triangle" : "wifi.slash")
                .font(.headline)
            if let route = session.activeRoute, let trip = session.journey {
                let summary = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                summary {
                    Text(route.destination.name)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("map.reconnect.destination")
                    Text("\(JourneyText.distance(trip.remainingMetres)) left")
                        .monospacedDigit().layoutPriority(1)
                        .accessibilityIdentifier("map.reconnect.remaining")
                }
                .font(.subheadline.weight(.medium))
                Text("Reconnecting keeps the trip paused.")
                    .font(.footnote)
            } else {
                Text(acceptedPin ? "Your iPhone accepted the pin. Other apps may take time to update." :
                     "The last simulated location may still be set.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            recoveryActionsLayout {
                if session.canRetryConnection {
                    SessionRetryButton()
                        .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true, cornerRadius: activeActionRadius, horizontalPadding: 8))
                } else {
                    // An unfinished session can lack a saved point to resend.
                    connectionDetailsButton
                }
                stopSpoofing(cornerRadius: activeActionRadius)
            }
        }
        .padding(activeTrayInset)
        .modifier(ControlPanelStyle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.reconnect")
    }

    private var connectionDetailsButton: some View {
        Button { showClearDetails = true } label: {
            Text("Details").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true, cornerRadius: activeActionRadius))
        .accessibilityIdentifier("map.clearDetails")
    }

    private var stopSpoofing: some View {
        stopSpoofing(cornerRadius: nil)
    }

    private var compactStopTitle: String {
        if session.isStopping { return "Stopping…" }
        return SessionLifetime.shared.stopPending ? "Clear" : "Stop"
    }

    private func stopSpoofing(cornerRadius: CGFloat?, liveRoute: Bool = false) -> some View {
        StopSpoofingButton(pendingStop: $pendingStop, isVisible: controlsEnabled) {
            Group {
                if cornerRadius != nil && compactJourneyControls && !session.isStopping {
                    compactJourneyActionTitle(compactStopTitle, icon: session.recoveringRoute ? "xmark" : "stop.circle.fill")
                } else {
                    HStack(spacing: 4) {
                        if session.isStopping { ProgressView().controlSize(.small) }
                        else if !typeSize.isAccessibilitySize {
                            Image(systemName: "stop.circle")
                        }
                        Text(compactStopTitle)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .modifier(LiveActionFinish(finish: liveRoute ? liveActionFinish : nil, stop: true, radius: cornerRadius))
        .disabled(session.isStopping)
        .accessibilityLabel(session.stopButtonTitle)
        .accessibilityIdentifier("session.stop")
    }

    private var panelAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.32)
    }

    private func setCollapsed(_ value: Bool) {
        guard interactionsAvailable else { return }
        withAnimation(panelAnimation) {
            handleDrag.interrupt(gestureActive: handleTouchActive)
            collapsed = value
        }
    }

    private func interruptHandle() {
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { handleDrag.interrupt(gestureActive: handleTouchActive) }
    }
    private func trayItem(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.subheadline.weight(.medium))
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? ElsepinTheme.accent : ElsepinPalette.color(
                preferences.glassPanel ? .text : .muted, style: preferences.visualStyle))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private struct PreparedRouteControls: View {
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var planner: RoutePlanner
    let prepared: PreparedRoute
    var minimized = false
    @State private var showRouteConnection = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let next = prepared.nextRoute {
                Text("Next: \(next.summary)")
                    .font(.caption.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("route.nextPreview")
            }
            if let warning = prepared.route.cyclingWarning {
                Text(warning).font(.caption).foregroundStyle(ElsepinTheme.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { planner.discardPreparedRoute() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Discard route preview")
                    .disabled(session.isBusy || session.routeActive)
                Button {
                    guard !MapConnectionPrompt.needed(session, pairing) else {
                        showRouteConnection = true
                        return
                    }
                    var linked = prepared
                    if linked.editingTripID == nil, let id = linked.historyID, library.trips.contains(where: { $0.id == id }) {
                        linked.editingTripID = id
                    }
                    session.startPreparedRoute(linked, pairing: pairing) { [weak planner = planner, routeID = prepared.id] in
                        planner?.discardPreparedRoute(ifMatching: routeID)
                    }
                } label: {
                    Label("Start route", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true))
                .frame(maxWidth: minimized ? 198 : .infinity)
                .disabled(session.isBusy || session.routeActive || session.status == .stopping)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            if let note = prepared.continuationNote {
                Text(note).font(.caption).foregroundStyle(.primary)
            }
        }
        .sheet(isPresented: $showRouteConnection) { MapConnectionPrompt(routePreview: true) }
    }
}

/// One tray per visible tab. Hiding progress never cancels a clear or
/// dismisses an unresolved location warning.
private struct StopStatusTray: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Binding var showDetails: Bool

    private var automatic: Bool { session.autoStopTriggered }
    private var warning: Bool { session.clearUnconfirmed && !session.isStopping }
    private var dismissSuccess: Bool {
        automatic && !warning && !session.isStopping && !session.clearVerificationPending &&
            phase == .active && !showDetails && !voiceOver && !UIAccessibility.isSwitchControlRunning && !typeSize.isAccessibilitySize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if warning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    Text("Clear not confirmed")
                        .accessibilityIdentifier(automatic ? "safety.unconfirmed" : "map.clearUnconfirmed")
                }.font(.headline)
                Text(SpoofSession.stoppedNote).font(.subheadline)
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 10) { details; retry }
                } else {
                    ClearActionLayout { details; retry }
                }
            } else if automatic {
                HStack(alignment: .top, spacing: 8) {
                    if session.isStopping {
                        ProgressView().controlSize(.small)
                    } else if session.postClearFix == .device {
                        Image(systemName: "checkmark.circle").foregroundStyle(ElsepinTheme.statusGood)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Time limit reached").font(.headline)
                        if session.isStopping {
                            Text("Clearing location…").accessibilityIdentifier("safety.pending")
                        } else if session.clearVerificationPending {
                            Text("Clear request accepted. Waiting for a fresh iPhone location.")
                                .accessibilityIdentifier("safety.accepted")
                        } else if session.postClearFix == .device {
                            Text("Simulation cleared.").accessibilityIdentifier("safety.cleared")
                        } else {
                            Text("The session ended before a location was sent.")
                        }
                    }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Button { session.autoStopTriggered = false } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold))
                            .frame(width: 26, height: 26).background(.primary.opacity(0.08), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Hide").accessibilityIdentifier("safety.hide")
                }
                if session.isStopping { details }
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Clearing location…").font(.headline).accessibilityIdentifier("map.clearPending")
                }
                Text("Waiting for your iPhone to confirm.").font(.subheadline).foregroundStyle(.secondary)
                details
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .modifier(ControlPanelStyle())
        .task(id: dismissSuccess) {
            guard dismissSuccess else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if !Task.isCancelled, dismissSuccess { session.autoStopTriggered = false }
        }
    }

    private var details: some View {
        Button { showDetails = true } label: {
            Text("Details").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true,
                                       cornerRadius: 11, horizontalPadding: 6))
        .accessibilityIdentifier("map.clearDetails")
    }

    private var retry: some View {
        Button { session.retryClear(pairing: pairing) } label: {
            Text("Retry clear").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true, cornerRadius: 11))
        .disabled(session.isBusy)
        .accessibilityIdentifier(automatic ? "safety.retry" : "map.retryClear")
    }
}

private struct ClearActionLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let usable = max(0, width - 10)
        let height = subviews.enumerated().map { index, item in
            item.sizeThatFits(.init(width: usable * (index == 0 ? 0.35 : 0.65), height: nil)).height
        }.max() ?? 44
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let usable = max(0, bounds.width - 10)
        for (index, item) in subviews.enumerated() {
            let width = usable * (index == 0 ? 0.35 : 0.65)
            item.place(at: .init(x: index == 0 ? bounds.minX : bounds.maxX - width, y: bounds.midY),
                       anchor: .leading, proposal: .init(width: width, height: bounds.height))
        }
    }
}

private struct ControlPanelStyle: ViewModifier {
    @Environment(\.elsepinVisualStyle) private var style
    var cornerRadius: CGFloat? = nil
    var active = false
    var textBacking: Double = 0
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius ?? style.cornerRadius + 6, style: .continuous)
        content
            .background {
                // A held marker can show through the preview title. Arrival
                // instructions need less backing against ordinary map labels.
                if textBacking > 0 {
                    shape.fill(ElsepinPalette.color(.surface, style: style).opacity(textBacking))
                        .allowsHitTesting(false)
                }
            }
            .elsepinGlass(active ? .mapControl : .regular, in: shape)
    }
}

extension SessionPhase {
    var color: Color {
        switch self {
        case .active: return ElsepinTheme.accent
        case .disconnected: return ElsepinTheme.statusBad
        case .connecting, .reconnecting, .stopping, .unverified: return .orange
        case .idle: return .secondary
        }
    }
}

/// The tour renders this same card with inert actions and sample data.
struct PlaceCardContent: View {
    @Environment(\.elsepinVisualStyle) private var visualStyle
    let name: String
    var address: String? = nil
    @State private var showingAddress = false
    let coordinate: String?
    let saved: Bool
    var isFavorite = false
    let simple: Bool
    let busy: Bool
    let save: () -> Void
    let dismiss: () -> Void
    let route: () -> Void
    let teleport: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    if let address, !address.isEmpty {
                        Button {
                            showingAddress.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                placeTitle
                                Image(systemName: showingAddress ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }.frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(showingAddress ? "Hide full address" : "Show full address")
                        .accessibilityIdentifier("map.pinAddressToggle")
                    } else {
                        placeTitle
                    }
                    if let coordinate {
                        Text(coordinate)
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            .accessibilityIdentifier("simple.coordinates")
                    }
                }
                Spacer(minLength: 0)
                Button(action: save) {
                    Image(systemName: !saved ? "bookmark" : "bookmark.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ElsepinTheme.accent)
                .accessibilityLabel(!saved ? "Save pin" : "Edit pin")
                .accessibilityValue(isFavorite ? "Favorited" : "Not favorited")
                .accessibilityIdentifier("simple.save")
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss place")
                .accessibilityIdentifier("simple.dismiss")
            }
            if showingAddress, let address {
                ViewThatFits(in: .vertical) {
                    fullAddress(address)
                    ScrollView { fullAddress(address) }
                        .scrollBounceBehavior(.basedOnSize)
                        .accessibilityIdentifier("map.pinAddressDetails")
                }
                .frame(maxHeight: 112, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
            }
            layout {
                Button(action: route) {
                    Label("Route here", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 48)
                        .padding(.horizontal, 14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ElsepinTheme.accent)
                .disabled(busy)
                .accessibilityIdentifier("simple.route")
                Button(action: teleport) {
                    Label("Teleport here", systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true, cornerRadius: 15))
                .disabled(busy)
                .accessibilityIdentifier(simple ? "simple.teleport" : "Teleport")
            }
        }
    }

    private var placeTitle: some View {
        Text(name).font(.title3.weight(.semibold)).lineLimit(1).truncationMode(.tail)
            .accessibilityLabel(name)
    }

    private func fullAddress(_ address: String) -> some View {
        Text(address).font(.subheadline).foregroundStyle(ElsepinPalette.color(.muted, style: visualStyle))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

private struct TeleportUndoButton: View {
    let undo: TeleportUndo
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var reviewing = false
    var body: some View {
        Button { reviewing = true } label: {
            Label("Undo teleport", systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .modifier(ControlPanelStyle())
        .accessibilityIdentifier("map.undoTeleport")
        .alert("Teleport back?", isPresented: $reviewing, presenting: undo) { item in
            Button("Teleport back") { session.returnFromTeleport(item.id, pairing: pairing) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            let name = session.placeName(at: item.from.coordinate) ?? "Previous location"
            Text(preferences.mapInterface.showCoordinates
                 ? name + String(format: "\n%.5f, %.5f", item.from.latitude, item.from.longitude) : name)
        }
    }
}
