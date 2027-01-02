import SwiftUI
import CoreLocation

/// The selected coordinate stays fixed for the lifetime of a naming sheet.
struct MapFavoriteButton: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @State private var pinDraft: PinDraft?
    @State private var saveChoice = false
    @State private var pendingRouteID: UUID?
    @State private var pendingFavorite = false
    @State private var showRouteName = false
    @State private var routeName = RouteNameDraft(origin: "", destination: "")

    private var route: PlannedRoute? { session.activeRoute ?? planner.preparedRoute?.route }
    private var coordinate: CLLocationCoordinate2D? { session.pinIsPreview ? session.pin : session.simulated ?? session.pin }
    private var savedRoute: SavedTrip? {
        let id = session.activeRoute == nil ? (planner.preparedRoute?.editingTripID ?? planner.preparedRoute?.historyID) : session.activeSavedTripID
        return library.trips.first { $0.id == id }
    }
    private var isFavorite: Bool {
        if route != nil { return savedRoute?.isFavorite == true }
        return coordinate.flatMap { session.savedPin(at: $0) }?.isFavorite == true
    }
    var body: some View {
        if route != nil || coordinate != nil {
            Button(action: toggle) {
                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 20))
                    .foregroundStyle(isFavorite ? ElsepinTheme.accent : Color.primary).frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel((isFavorite ? "Unfavorite " : "Favorite ") + (route == nil ? "pin" : "route"))
                .accessibilityIdentifier("map.favorite")
                .accessibilityValue(isFavorite ? "Favorited" : "Not favorited")
                // The editor owns the compact naming-card detent.
                .sheet(item: $pinDraft) { draft in
                    PinEditor.presented(draft)
                }
                .confirmationDialog("Save this route", isPresented: $saveChoice, titleVisibility: .visible) {
                    Button("Save to Library") { beginSave(favorite: false) }
                    Button("Save & Favorite") { beginSave(favorite: true) }
                    Button("Cancel", role: .cancel) { pendingRouteID = nil }
                }
                .routeNameAlert(isPresented: $showRouteName, draft: $routeName,
                                canSubmit: route?.id == pendingRouteID,
                                onCancel: { pendingRouteID = nil }) { name in
                    saveRoute(name: name, favorite: pendingFavorite)
                }
        }
    }
    private func toggle() {
        if let route {
            if let savedRoute { library.toggleFavorite(savedRoute); return }
            pendingRouteID = route.id
            saveChoice = true
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationDeferredLibraryRoot.bookmarkOffered()
            #endif
        } else if let coordinate {
            let saved = session.savedPin(at: coordinate)
            if let saved, !SpoofSession.isGenericFavoriteName(saved.name) {
                session.togglePinFavorite(saved)
                return
            }
            let draft = PinDraft(place: saved, center: coordinate, selectedCoordinate: coordinate)
            draft.name = saved?.name ?? NameLimit.pin.suggestion(session.placeName(at: coordinate) ?? "")
            draft.favorite = true
            pinDraft = draft
        }
    }
    private func beginSave(favorite: Bool) {
        guard let route, route.id == pendingRouteID else { return }
        if let savedRoute {
            if favorite && !savedRoute.isFavorite { library.toggleFavorite(savedRoute) }
            pendingRouteID = nil
            return
        }
        pendingFavorite = favorite
        routeName = route.saveNameDraft()
        showRouteName = true
    }

    private func saveRoute(name: String, favorite: Bool) {
        defer { pendingRouteID = nil }
        if let route, route.id == pendingRouteID {
            // The deferred Library read can finish while this dialog is open.
            // Keep the linked trip and never toggle off an existing favorite.
            if let savedRoute {
                if favorite && !savedRoute.isFavorite { library.toggleFavorite(savedRoute) }
                return
            }
            let active = session.activeRoute != nil
            let start = active ? route.plannedStart(in: session) :
                RouteLegChoice(mode: planner.preparedRoute?.mode ?? .walk, speedMPH: planner.preparedRoute?.speedMPH ?? 3)
            guard library.save(route: route, name: name, mode: start.mode, speed: start.speedMPH,
                smooth: active ? session.currentSmoothMovement : planner.preparedRoute?.smoothMovement ?? false,
                arrival: active ? session.arrivalChoice : planner.preparedRoute?.arrival ?? .stay, favorite: favorite),
                let id = library.lastSavedID else { session.lastError = library.error; return }
            if active { session.rememberSavedTrip(id, routeID: route.id) }
            else { planner.rememberSavedTrip(id, routeID: route.id) }
        }
    }
}
