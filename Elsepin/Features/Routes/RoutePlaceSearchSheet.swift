import MapKit
import SwiftUI

struct RoutePlaceSearchSheet: View {
    @Environment(\.dynamicTypeSize) private var inheritedTypeSize
    @Environment(\.systemDynamicTypeSize) private var systemTypeSize
    @EnvironmentObject private var preferences: SessionPreferences
    private var scale: InterfaceScale { preferences.interfaceScale }
    private var typeSize: DynamicTypeSize {
        // Resolve the current preference inside the sheet from the unadjusted system size.
        systemTypeSize.map { scale.textSize(relativeTo: $0) } ?? inheritedTypeSize
    }
    let title: String
    let onChoose: (RoutePlace) -> Void
    private let reviewingImport: Bool
    let onPreviewTeleport: ((RoutePlace) -> Void)?
    let allowsDeviceOrigin: Bool
    private let originPinCenter: CLLocationCoordinate2D?
    let onChooseTrip: ((SavedTrip) -> Void)?
    let nearbySearchRegion: MKCoordinateRegion?
    let hasPreparedRoute: Bool
    /// Simple presents the map place card directly. Advanced keeps the existing
    /// Show pin / Plan route / Save pin action panel.
    let directPreview: Bool
    /// Map hosts present this after the search sheet closes, so the map stays
    /// visible above the compact Save pin card instead of another full sheet.
    let onSaveFixedPin: ((PinDraft) -> Void)?
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinEditorEmbedded) private var embedded
    @StateObject private var completer = PlaceSearchCompleter()
    @State private var query = ""
    @State private var resolvingSuggestion: PlaceSearchSuggestion.ID?
    @State private var frozenSuggestions: [PlaceSearchSuggestion]?
    @State private var error: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var activeSearch: PlaceSearchRequest?
    @State private var searchGeneration = UUID()
    @State private var pinEditor: PinDraft?
    @State private var selectedTrip: SavedTrip?
    @State private var renameTrip = false
    @State private var tripName = RouteNameDraft(origin: "", destination: "")
    @State private var resultNote: String?
    @State private var selectedPlace: PlaceSearchResult?
    @State private var pendingAction: (PlaceAction, PlaceSearchResult)?
    @State private var showDeviceLocation = false
    @State private var showMapPin = false
    @State private var switchToMapPin = false
    @State private var pendingDeviceOrigin: RoutePlace?
    @State private var searchResults: [PlaceSearchResult]?
    @State private var resultsFromSuggestion = false
    @State private var searchArea: MKCoordinateRegion?
    @State private var showSearchArea = false
    #if ELSEPIN_UI_TESTING
    // The accessibility result frame includes the full row and its minimum tap area.
    @State private var firstResultTitleHeight: CGFloat = 0
    #endif
    @FocusState private var searchFocused: Bool
    private var isResolving: Bool { searchTask != nil }
    private var allowsSearchArea: Bool { hasPreparedRoute || (session.journey != nil && session.activeRoute != nil) }
    @MainActor private static var recentSearches = PlaceSearchCache<PlaceSearchPage>()

    init(title: String, importQuery: String? = nil, nearbySearchRegion: MKCoordinateRegion? = nil,
         onPreviewTeleport: ((RoutePlace) -> Void)? = nil, allowsDeviceOrigin: Bool = false,
         originPinCenter: CLLocationCoordinate2D? = nil,
         onChooseTrip: ((SavedTrip) -> Void)? = nil, hasPreparedRoute: Bool = false,
         directPreview: Bool = false, onSaveFixedPin: ((PinDraft) -> Void)? = nil,
         onChoose: @escaping (RoutePlace) -> Void) {
        self.title = title
        reviewingImport = importQuery != nil
        _query = State(initialValue: importQuery ?? "")
        self.onChooseTrip = onChooseTrip
        self.onPreviewTeleport = onPreviewTeleport
        self.allowsDeviceOrigin = allowsDeviceOrigin
        self.originPinCenter = originPinCenter
        self.onChoose = onChoose
        self.nearbySearchRegion = nearbySearchRegion
        self.hasPreparedRoute = hasPreparedRoute
        self.directPreview = directPreview
        self.onSaveFixedPin = onSaveFixedPin
    }

    var body: some View {
        ElsepinEditorContainer {
            List {
                if query.isEmpty {
                    Section("Use a location") {
                        if allowsDeviceOrigin {
                            Button {
                                searchFocused = false
                                showDeviceLocation = true
                            } label: { Label("Use device location", systemImage: "location.fill") }
                        }
                        if let current = session.defaultRouteOrigin, !allowsDeviceOrigin || session.hasSession {
                            Button { choose(current) } label: { Label(current.name, systemImage: "location") }
                        }
                        Button {
                            searchFocused = false
                            showMapPin = true
                        } label: { Label("Drop a pin on map", systemImage: "mappin.and.ellipse") }
                        .accessibilityIdentifier("placeSearch.dropPin")
                        if session.pinIsPreview, let pin = session.pin {
                            Button {
                                choose(RoutePlace(name: session.suggestedFavoriteName(for: pin), coordinate: pin))
                            } label: { Label("Use current pin", systemImage: "mappin") }
                        }
                    }
                    if !session.recents.isEmpty {
                        Section("Recent pins") {
                            ForEach(session.recents.prefix(8)) { place in
                                let saved = session.savedPin(at: place.coordinate)
                                let current = saved ?? place
                                Button { openLibraryPlace(current) } label: {
                                    HStack(spacing: 10) {
                                        placeRow(current.displayName, subtitle: current.address ?? "", kind: "Pin")
                                        if current.isFavorite && saved != nil {
                                            Image(systemName: "star.fill").font(.caption)
                                        }
                                    }
                                }
                                .accessibilityIdentifier("placeSearch.recentPin")
                                .contextMenu { savedPlaceActions(current) }
                                .swipeActions {
                                    Button("Delete", role: .destructive) { session.removeRecent(place) }
                                }
                            }
                        }
                    }
                    if onChooseTrip != nil, !library.isReady {
                        Section("Saved routes") { TripLibraryLoadStatus() }
                    }
                    if onChooseTrip != nil, !session.recentRoutes.isEmpty {
                        Section("Recent routes") {
                            let workspace = AppDataWorkspace.shared.context.generation
                            ForEach(session.recentRoutes.prefix(8)) { recent in
                                Button { chooseTrip(recent.trip) } label: {
                                    let saved = library.trips.first { $0.id == recent.trip.id }
                                    let current = saved ?? recent.trip
                                    HStack(spacing: 10) {
                                        let endpoints = "\(current.originName) → \(current.destinationName)"
                                        placeRow(saved?.name ?? endpoints, subtitle: saved == nil ? current.movementTitle : endpoints,
                                                 symbol: "point.topleft.down.curvedto.point.bottomright.up",
                                                 kind: saved == nil ? "Recent route" : "Saved route")
                                        if current.isFavorite { Image(systemName: "star.fill").font(.caption) }
                                    }
                                }
                                .accessibilityIdentifier("placeSearch.recentRoute")
                                .disabled(!library.isReady || session.journey != nil || session.isBusy)
                                .contextMenu {
                                    Button("Name route", systemImage: "pencil") {
                                        beginNaming(recent.trip)
                                    }.disabled(!library.isReady)
                                }
                                .swipeActions {
                                    // Wait for persistence before animating the row away.
                                    Button("Delete") { session.removeRecentRoute(recent, workspace: workspace) }
                                        .tint(.red)
                                }
                            }
                            if session.failedRecentRoute != nil {
                                Text("Couldn’t delete this recent route. Try again.")
                                    .font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                            }
                        }
                    }
                } else {
                    savedMatches
                    if let searchResults, !searchResults.isEmpty {
                        Section("Search results") {
                            ForEach(searchResults) { result in
                                Button { choose(result) } label: {
                                    placeRow(result.place.name, subtitle: result.address,
                                             measuresTitle: result.id == searchResults.first?.id)
                                }
                                .buttonStyle(ElsepinActionStyle(kind: .row))
                                .accessibilityIdentifier("placeSearch.result")
                                #if ELSEPIN_UI_TESTING
                                .accessibilityValue(result.id == searchResults.first?.id ? "\(firstResultTitleHeight)" : "")
                                #endif
                            }
                        }
                    } else if searchResults == nil {
                        ForEach(frozenSuggestions ?? completer.results) { suggestion in
                            Button { selectSuggestion(suggestion) } label: {
                                placeRow(suggestion.label.title, subtitle: suggestion.label.subtitle,
                                         symbol: resolvingSuggestion == suggestion.id ? "ellipsis" : "mappin.and.ellipse")
                            }
                            .buttonStyle(ElsepinActionStyle(kind: .row))
                            .accessibilityIdentifier("placeSearch.suggestion")
                        }
                    }
                    if let resultNote, searchResults?.isEmpty == false { Text(resultNote).elsepinSupportingText() }
                    // A finished text search already shows these matches. Refocusing
                    // the field still allows resubmission without changing the text.
                    if searchResults?.isEmpty != false || resultsFromSuggestion || searchFocused || error != nil {
                        Button("Search for “\(query)”", action: searchAll)
                            .elsepinRowAction()
                            .disabled(isResolving || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if let error { Text(error).elsepinSupportingText() }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        RouteSearchField(query: $query, focused: $searchFocused,
                                         prompt: "Saved name, address, or place", submit: searchAll)
                        // Keep the suggestions under the user's finger during a lookup.
                        // Only route searches already have a second row for this action.
                        if isResolving && !allowsSearchArea {
                            cancelSearchButton.padding(.trailing, 16)
                        }
                    }
                    if allowsSearchArea && (searchArea != nil || !PlaceSearchCacheKey.trimmedQuery(query).isEmpty) {
                        areaControls
                    }
                }.background(ElsepinCanvas())
            }
            .onAppear {
                completer.setRegion(searchArea ?? nearbyRegion, required: searchArea != nil)
                completer.query = query
            }
            .sheet(isPresented: $showSearchArea) {
                PlaceSearchAreaPicker(initialRegion: searchArea ?? nearbyRegion ?? MKCoordinateRegion(.world)) { changeSearchArea($0) }
                    .dynamicTypeSize(typeSize)
            }
            .onChange(of: query) { _, value in
                cancelSearch()
                searchResults = nil
                selectedPlace = nil
                completer.query = value
                resultNote = nil
                error = nil
            }
            .onChange(of: allowsSearchArea) { _, allowed in
                if !allowed, searchArea != nil || showSearchArea {
                    showSearchArea = false
                    changeSearchArea(nil)
                }
            }
            .elsepinSettingsScreen().loggedNavigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancelSearch(); dismiss() } } } }
            .sheet(item: $selectedPlace, onDismiss: finishPlaceAction) { result in
                PlaceActionPanel(name: result.place.name, address: result.address,
                                 isSaved: session.savedPin(at: result.place.coordinate) != nil) { action in
                    pendingAction = (action, result)
                    selectedPlace = nil
                }
                .dynamicTypeSize(typeSize)
            }
            .sheet(item: $pinEditor) { draft in
                PinEditor.presented(draft)
            }
            .routeNameAlert(isPresented: $renameTrip, draft: $tripName, canSubmit: library.isReady, onCancel: {
                if let selectedTrip { library.discardPendingName(for: selectedTrip.id) }
            }) { name in
                if let trip = selectedTrip, !library.saveRecent(trip, name: name) {
                    error = library.recoveringEdit ? nil : library.error
                }
            }
            .sheet(isPresented: $showDeviceLocation, onDismiss: {
                if switchToMapPin {
                    switchToMapPin = false
                    showMapPin = true
                } else { finishOriginChoice() }
            }) {
                DeviceOriginSheet(onDropPin: {
                    switchToMapPin = true
                    showDeviceLocation = false
                }) { place in pendingDeviceOrigin = place; showDeviceLocation = false }
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showMapPin, onDismiss: finishOriginChoice) {
                RouteOriginPinPicker(region: nearbySearchRegion,
                                     center: originPinCenter ?? session.defaultRouteOrigin?.coordinate ?? session.pin) { place in
                    pendingDeviceOrigin = place
                    showMapPin = false
                }
            }
            .dynamicTypeSize(typeSize)
            .environment(\.interfaceScale, scale)
            .onDisappear { searchFocused = false; cancelSearch() }
        }
        .dynamicTypeSize(typeSize)
    }

    private var cancelSearchButton: some View {
        Button { cancelSearch() } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Text("Searching…").font(.footnote)
                    Image(systemName: "xmark.circle")
                }.fixedSize(horizontal: true, vertical: false)
                Image(systemName: "xmark.circle")
            }
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .font(.subheadline).buttonStyle(.borderless)
        .accessibilityLabel("Cancel search")
        .accessibilityHint("A place search is in progress")
    }

    private var areaControls: some View {
        HStack {
            if allowsSearchArea {
                Button {
                    searchFocused = false
                    cancelSearch()
                    showSearchArea = true
                } label: {
                    Label(searchArea == nil ? "Search area" : "Search in map area", systemImage: "map")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true))
                .layoutPriority(1)
                .accessibilityIdentifier("placeSearch.area")
            }
            Spacer()
            if isResolving {
                cancelSearchButton
            } else if searchArea != nil {
                Button { changeSearchArea(nil) } label: {
                    Text("Reset").frame(minWidth: 44)
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true, horizontalPadding: 8))
            }
        }
        .font(.subheadline).buttonStyle(.borderless).padding(.horizontal, 16)
    }

    private func placeRow(_ name: String, subtitle: String, symbol: String = "mappin.and.ellipse",
                          kind: String? = nil, measuresTitle: Bool = false) -> some View {
        let detail = [kind, subtitle.isEmpty ? nil : subtitle].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: scale.compactMetric(regular: 4, compact: 4, textSize: typeSize)) {
                Text(name).font(.body.weight(.medium)).foregroundStyle(.primary)
                    #if ELSEPIN_UI_TESTING
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if measuresTitle { firstResultTitleHeight = height }
                    }
                    #endif
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: scale.compactMetric(regular: 52, compact: 50, step: 2, textSize: typeSize), alignment: .leading)
        .contentShape(Rectangle())
    }

    private func searchAll() {
        let text = PlaceSearchCacheKey.trimmedQuery(query)
        guard !text.isEmpty, !isResolving else { return }
        // Keyboard Search and the list button share one path. A general query
        // never opens a dialog or picks the first business/address implicitly.
        searchFocused = false
        resolve {
            let request = MKLocalSearch.Request()
            PlaceSearchRequest.configure(request, query: text)
            return request
        }
    }

    private var nearbyRegion: MKCoordinateRegion? {
        if let nearbySearchRegion, nearbySearchRegion.searchBounds.isValid { return nearbySearchRegion }
        guard let center = session.pin ?? session.defaultRouteOrigin?.coordinate ?? session.realCoordinate,
              CLLocationCoordinate2DIsValid(center) else { return nil }
        return MKCoordinateRegion(center: center, latitudinalMeters: 12_000, longitudinalMeters: 12_000)
    }
    private func changeSearchArea(_ area: MKCoordinateRegion?) {
        cancelSearch()
        searchArea = area
        completer.setRegion(area ?? nearbyRegion, required: area != nil)
        searchResults = nil
        resultNote = nil
        error = nil
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { searchAll() }
    }

    private func savedPinMatches(for search: SavedNameSearch.Query) -> (places: [SavedPlace], hasMore: Bool) {
        var places: [SavedPlace] = []
        for pin in session.savedPins where search.matches(fields: [pin.displayName, pin.address ?? ""]) {
            // The next match only controls the Library hint.
            if places.count == 20 { return (places, true) }
            places.append(pin)
        }
        return (places, false)
    }

    @ViewBuilder private var savedMatches: some View {
        let search = SavedNameSearch.Query(query)
        let matches = savedPinMatches(for: search)
        if !matches.places.isEmpty {
            Section("Saved pins") {
                ForEach(matches.places) { place in
                    Button { openLibraryPlace(place) } label: {
                        HStack(spacing: 10) {
                            placeRow(place.displayName, subtitle: place.address ?? "", kind: "Pin")
                            if place.isFavorite { Image(systemName: "star.fill").font(.caption) }
                        }
                    }
                    .contextMenu { savedPlaceActions(place) }
                }
                if matches.hasMore { Text("Find more pins in Library.").elsepinSupportingText() }
            }
        }
        if onChooseTrip != nil, !library.isReady {
            Section("Saved routes") { TripLibraryLoadStatus() }
        }
        if onChooseTrip != nil, library.isReady {
            let trips = library.trips.filter { search.matches(trip: $0) }
            if !trips.isEmpty {
                Section {
                    ForEach(trips) { trip in
                        Button { chooseTrip(trip) } label: {
                            placeRow(trip.name, subtitle: "\(trip.originName) → \(trip.destinationName)",
                                     symbol: "point.topleft.down.curvedto.point.bottomright.up", kind: "Saved route")
                        }.disabled(session.journey != nil || session.isBusy)
                    }
                } header: { Text("Saved routes") } footer: {
                    Text(session.journey != nil ? "Stop your current route before opening a saved trip."
                         : "Review the trip before you tap Start route.")
                }
            }
        }
    }

    private func openLibraryPlace(_ place: SavedPlace) {
        let destination = RoutePlace(name: place.displayName, coordinate: place.coordinate)
        if let onPreviewTeleport {
            cancelSearch()
            searchFocused = false
            session.pushNamedRecent(name: destination.name, coordinate: destination.coordinate)
            onPreviewTeleport(destination)
            dismiss()
        } else {
            openPlanner(destination)
        }
    }

    @ViewBuilder private func savedPlaceActions(_ place: SavedPlace) -> some View {
        if onPreviewTeleport != nil {
            Button("Show pin", systemImage: "mappin") { openLibraryPlace(place) }
            Button("Plan a route", systemImage: "point.topleft.down.curvedto.point.bottomright.up") {
                openPlanner(RoutePlace(name: place.displayName, coordinate: place.coordinate))
            }
            if session.savedPin(at: place.coordinate) == nil {
                Button("Save pin", systemImage: "star") {
                    let draft = PinDraft(place: nil, center: place.coordinate, selectedCoordinate: place.coordinate)
                    draft.name = place.displayName
                    presentPinEditor(draft)
                }
            }
        }
    }

    // Recent snapshots have no explicit-name bit. Keep imported titles even
    // when the GPX author chose exactly the destination's name.
    private func recentTitle(_ trip: SavedTrip) -> String? {
        trip.source == .gpx || trip.name != trip.destinationName ? trip.name : nil
    }

    private func beginNaming(_ recent: SavedTrip) {
        let saved = library.trips.first { $0.id == recent.id }
        let trip = saved ?? recent
        var draft = RouteNameDraft(origin: trip.originName, destination: trip.destinationName,
                                   saved: saved?.name, explicit: recentTitle(trip))
        if let pending = library.pendingName(for: trip.id) { draft.input = pending }
        selectedTrip = trip
        tripName = draft
        renameTrip = true
    }

    private func chooseTrip(_ trip: SavedTrip) {
        guard library.isReady, session.journey == nil, !session.isBusy, let onChooseTrip else { return }
        cancelSearch(); searchFocused = false
        DeveloperLogStore.shared.record("recent_route_opened", ["route": trip.id.uuidString])
        onChooseTrip(library.trips.first(where: { $0.id == trip.id }) ?? trip)
        dismiss()
    }

    private func selectSuggestion(_ suggestion: PlaceSearchSuggestion) {
        guard resolvingSuggestion != suggestion.id else { return }
        resolve(suggestion: suggestion, makeRequest: suggestion.makeRequest)
    }

    private func finishOriginChoice() {
        guard let place = pendingDeviceOrigin else { return }
        pendingDeviceOrigin = nil
        choose(place)
    }

    private func choose(_ place: RoutePlace, address: String = "") {
        choose(PlaceSearchResult(place: place, address: address))
    }

    private func choose(_ result: PlaceSearchResult) {
        let place = result.place
        if reviewingImport {
            cancelSearch()
            searchFocused = false
            onChoose(place)
            dismiss()
            return
        }
        DeveloperLogStore.shared.record("route_search_choice", ["screen": title, "place": place.name,
            "latitude": String(place.coordinate.latitude), "longitude": String(place.coordinate.longitude)])
        cancelSearch()
        searchFocused = false
        if onPreviewTeleport != nil {
            if directPreview {
                session.pushNamedRecent(name: place.name, coordinate: place.coordinate)
                onPreviewTeleport?(place)
                dismiss()
            } else {
                selectedPlace = result
            }
        } else { openPlanner(place) }
    }

    private func finishPlaceAction() {
        guard let (action, result) = pendingAction else { return }
        pendingAction = nil
        let place = result.place
        switch action {
        case .showPin:
            session.pushNamedRecent(name: place.name, coordinate: place.coordinate)
            onPreviewTeleport?(place)
            dismiss()
        case .planRoute, .addStop:
            openPlanner(place)
        case .savePin:
            let saved = session.savedPin(at: place.coordinate)
            let draft = PinDraft(place: saved, center: place.coordinate, selectedCoordinate: place.coordinate)
            draft.name = saved?.name ?? NameLimit.pin.suggestion(place.name)
            presentPinEditor(draft)
        }
    }

    private func presentPinEditor(_ draft: PinDraft) {
        if let onSaveFixedPin, draft.hasFixedLocation {
            // The host dismisses this search, then shows the pin sheet over the map.
            onSaveFixedPin(draft)
            dismiss()
        } else {
            pinEditor = draft
        }
    }

    private func openPlanner(_ place: RoutePlace) {
        DeveloperLogStore.shared.record("route_search_handoff", ["screen": title])
        onChoose(place)
        selectedPlace = nil
        dismiss()
    }

    private func cancelSearch() {
        searchGeneration = UUID()
        activeSearch?.cancel()
        searchTask?.cancel()
        finishSearch()
    }

    private func finishSearch() {
        activeSearch = nil
        searchTask = nil
        resolvingSuggestion = nil
        frozenSuggestions = nil
    }

    /// Broad categories use a short nearby query first, then Apple's POI index.
    /// The fallback explicitly labels broader results instead of claiming every restaurant is fast food.
    @MainActor private func response(_ operation: PlaceSearchRequest, text: String, region: MKCoordinateRegion?,
                                     requiredArea: MKCoordinateRegion?, general: Bool,
                                     contextMatches: @MainActor () -> Bool) async throws -> (PlaceSearchResponse, String?) {
        var firstError: Error?
        do {
            let result = try await operation.start()
            if !general || !result.mapItems.isEmpty { return (result, nil) }
        } catch { firstError = error }
        try Task.checkCancellation()
        guard general else { throw firstError ?? NSError(domain: MKErrorDomain, code: Int(MKError.Code.placemarkNotFound.rawValue)) }
        guard contextMatches() else { throw CancellationError() }
        // The prior rows can stay visible during a retry. Only their replacement owns this note.
        let note: String?
        let fallback: PlaceSearchRequest
        if let category = PlaceSearchIntent.category(for: text), let region {
            let nearby = MKLocalPointsOfInterestRequest(coordinateRegion: region)
            nearby.pointOfInterestFilter = MKPointOfInterestFilter(including: category.mapCategories)
            fallback = PlaceSearchRequest(pointsOfInterest: nearby)
            note = category == .food ? "Showing nearby restaurants." : nil
        } else {
            note = nil
            let wider = MKLocalSearch.Request()
            PlaceSearchRequest.configure(wider, query: text)
            if let region {
                wider.region = requiredArea ?? MKCoordinateRegion(center: region.center, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
                if requiredArea != nil { wider.regionPriority = .required }
            }
            fallback = PlaceSearchRequest(wider)
        }
        activeSearch = fallback
        return (try await fallback.start(), note)
    }

    private func resolve(suggestion: PlaceSearchSuggestion? = nil, makeRequest: () -> MKLocalSearch.Request) {
        let visibleSuggestions = frozenSuggestions ?? completer.results
        cancelSearch()
        let requestedArea = searchArea
        let region = requestedArea ?? nearbyRegion
        let workspace = AppDataWorkspace.shared.context.generation
        let access = session.verification.locationAccess
        @MainActor func contextMatches() -> Bool {
            workspace == AppDataWorkspace.shared.context.generation && access == session.verification.locationAccess
        }
        // MapKit may implicitly bias a regionless request using the device's location.
        let key = region.flatMap { region -> PlaceSearchCacheKey? in
            guard region.searchBounds.isValid else { return nil }
            let viewport = PlaceSearchCacheKey.Viewport(latitude: region.center.latitude, longitude: region.center.longitude,
                latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta, required: requestedArea != nil)
            let key = PlaceSearchCacheKey(query: query, suggestionTitle: suggestion?.label.title,
                suggestionSubtitle: suggestion?.label.subtitle, viewport: viewport, workspace: workspace, access: access)
            // Duplicate display labels cannot distinguish two provider completions.
            if suggestion != nil, visibleSuggestions.lazy.filter({
                key.matchesSuggestion(title: $0.label.title, subtitle: $0.label.subtitle)
            }).prefix(2).count != 1 { return nil }
            return key
        }
        error = nil
        resultNote = nil
        if let key, let page = Self.recentSearches.value(for: key) {
            present(page, suggestion: suggestion != nil)
            return
        }
        let request = makeRequest()
        if let region {
            request.region = region
            request.regionPriority = requestedArea == nil ? .default : .required
        }
        let generation = searchGeneration
        let fallbackName = suggestion?.label.title ?? PlaceSearchCacheKey.trimmedQuery(query)
        let search = PlaceSearchRequest(request)
        activeSearch = search
        resolvingSuggestion = suggestion?.id
        frozenSuggestions = visibleSuggestions
        DeveloperLogStore.shared.record("place_search_started", ["kind": suggestion == nil ? "general" : "suggestion"])
        searchTask = Task { @MainActor in
            do {
                let (response, note) = try await self.response(search, text: fallbackName, region: region,
                    requiredArea: requestedArea, general: suggestion == nil, contextMatches: contextMatches)
                guard !Task.isCancelled, generation == searchGeneration else { return }
                // Clear the completed task before user selection can cancel it.
                finishSearch()
                guard contextMatches() else { return }
                var seen = Set<PlaceSearchResult.ID>()
                let matches = response.mapItems.compactMap { item -> PlaceSearchResult? in
                    let coordinate = item.placemark.coordinate
                    guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
                    guard requestedArea?.containsPlace(coordinate) != false else { return nil }
                    let street = [item.placemark.subThoroughfare, item.placemark.thoroughfare].compactMap { $0 }.joined(separator: " ")
                    let address = [street, item.placemark.locality, item.placemark.administrativeArea]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
                    let place = RoutePlace(name: item.name ?? fallbackName, coordinate: coordinate)
                    let result = PlaceSearchResult(place: place, address: address, item: item)
                    return seen.insert(result.id).inserted ? result : nil
                }
                DeveloperLogStore.shared.record("place_search_finished", ["results": String(matches.count)])
                guard !matches.isEmpty else {
                    searchResults = suggestion == nil ? [] : nil
                    error = requestedArea == nil
                        ? "No matching places. Try a street address or city."
                        : "No matches here. Enlarge the area or tap Reset."
                    return
                }
                let page = PlaceSearchPage(results: matches, note: note)
                if let key, matches.count <= 40 {
                    Self.recentSearches.insert(page, for: key)
                }
                present(page, suggestion: suggestion != nil)
            } catch {
                guard !Task.isCancelled, generation == searchGeneration else { return }
                finishSearch()
                guard contextMatches() else { return }
                self.error = PlaceSearchRequest.message(for: error)
                DeveloperLogStore.shared.record("place_search_failed", ["domain": (error as NSError).domain, "code": String((error as NSError).code)])
            }
        }
    }

    private func present(_ page: PlaceSearchPage, suggestion: Bool) {
        resultNote = page.note
        // Saved names are current workspace data and can change between two searches.
        let pins = session.savedPins
        let matches = pins.isEmpty ? page.results : page.results.map { result in
            let coordinate = result.place.coordinate
            let point = RoutePoint(coordinate)
            guard let pin = pins.first(where: { pin in
                let candidate = RoutePoint(pin.coordinate)
                return candidate.couldBeWithin(5, of: point)
                    && candidate.distance(to: point) <= 5 && !PlaceLabel.isCoordinate(pin.name)
            }) else { return result }
            var named = result
            named.place = RoutePlace(name: pin.name, coordinate: coordinate)
            if pin.latitude == coordinate.latitude, pin.longitude == coordinate.longitude,
               let address = pin.address, !address.isEmpty { named.address = address }
            return named
        }
        if suggestion, matches.count == 1, let result = matches.first { choose(result) }
        else {
            resultsFromSuggestion = suggestion
            searchResults = matches
        }
    }
}

private struct PlaceSearchPage {
    let results: [PlaceSearchResult]
    let note: String?
}

private struct PlaceSearchResult: Identifiable {
    enum ID: Hashable {
        case mapItem(MKMapItem.Identifier)
        case place(name: String, latitude: Double, longitude: Double, address: String)
    }
    let id: ID
    var place: RoutePlace
    var address: String

    init(place: RoutePlace, address: String, item: MKMapItem? = nil) {
        self.place = place
        self.address = address
        if let identifier = item?.identifier {
            id = .mapItem(identifier)
        } else {
            id = .place(name: item?.name ?? place.name, latitude: place.coordinate.latitude,
                        longitude: place.coordinate.longitude, address: address)
        }
    }
}

/// MapKit can refresh a suggestion's object while its visible identity stays the same.
struct PlaceSearchSuggestion: Identifiable {
    struct Label: Hashable { let title: String; let subtitle: String }
    struct ID: Hashable { let label: Label; let occurrence: Int }
    let label: Label
    var occurrence = 0
    let makeRequest: () -> MKLocalSearch.Request
    var id: ID { ID(label: label, occurrence: occurrence) }
}

private struct RouteOriginPinPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition
    @State private var pin: CLLocationCoordinate2D?
    @State private var camera: MapCamera?
    let onChoose: (RoutePlace) -> Void

    init(region: MKCoordinateRegion?, center: CLLocationCoordinate2D?, onChoose: @escaping (RoutePlace) -> Void) {
        let initial = region ?? center.map { MKCoordinateRegion(center: $0, latitudinalMeters: 1800, longitudinalMeters: 1800) }
        _position = State(initialValue: initial.map { MapCameraPosition.region($0) } ?? .automatic)
        self.onChoose = onChoose
    }

    var body: some View {
        NavigationStack {
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                if let pin {
                    Annotation("Dropped pin", coordinate: pin, anchor: .center) {
                        DroppedPinTarget()
                    }.annotationTitles(.hidden)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { camera = $0.camera }
            .gesture(MapPinTapGesture(enabled: true, allowPinRetap: true) { coordinate in
                // An automatic camera would reframe itself around the first pin.
                if pin == nil, !position.positionedByUser, let camera { position = .camera(camera) }
                pin = coordinate
            })
            .accessibilityIdentifier("origin.map")
            .loggedNavigationTitle("Drop a pin").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    if let pin { onChoose(RoutePlace(name: "Dropped pin", coordinate: pin)) }
                } label: {
                    Label(pin == nil ? "Tap the map to drop a pin" : "Use this pin",
                          systemImage: pin == nil ? "mappin.and.ellipse" : "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 50)
                        .elsepinGlass(pin == nil ? .mapControl : .mapLabel, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(pin == nil)
                .accessibilityIdentifier("origin.usePin")
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
    }
}

/// A point at the actual coordinate rather than a marker whose center appears
/// several millimeters above the finger. The cross remains legible on roads.
struct DroppedPinTarget: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(ElsepinTheme.accent)
            .shadow(color: .white, radius: 1)
            .frame(width: 32, height: 32)
            .allowsHitTesting(false)
            .accessibilityLabel("Dropped pin")
            .accessibilityIdentifier("picker.droppedPin")
    }
}

private struct DeviceOriginSheet: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var deadline = Date().addingTimeInterval(5)
    @State private var waitedForFix = false
    let onDropPin: () -> Void
    let onChoose: (RoutePlace) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(session.hasSession
                         ? "Use the location saved before spoofing. Your session stays active."
                         : "Use your iPhone’s latest location.")
                        .elsepinSupportingText()
                    ForegroundTimeline { context in
                        if let fix = session.deviceLocationFix,
                           session.hasSession || context.timeIntervalSince(fix.timestamp) < 30 {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 4) {
                                    Text("Recorded")
                                    Text(fix.timestamp, style: .relative)
                                    Text("ago")
                                }.font(.caption).foregroundStyle(.secondary)
                                Text("Accuracy: about \(Int(fix.horizontalAccuracy.rounded())) m")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button {
                                    onChoose(RoutePlace(name: session.hasSession ? "Device location before spoofing" : "Device location",
                                                        coordinate: fix.coordinate))
                                } label: {
                                    Text(session.hasSession ? "Use saved device location" : "Use this location")
                                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.borderless)
                            }
                        } else if session.hasSession {
                            Text("No earlier location is available. Search for your starting address.")
                                .foregroundStyle(.secondary)
                        } else if waitedForFix {
                            Text("No recent location. Check location access in Settings or drop a pin.")
                                .foregroundStyle(.secondary)
                        } else { ProgressView("Getting device location…") }
                    }
                }
                Section {
                    Button("Drop a pin on map", systemImage: "mappin.and.ellipse", action: onDropPin)
                    if waitedForFix && !session.hasSession {
                        Button("Try again") {
                            waitedForFix = false
                            deadline = Date().addingTimeInterval(5)
                        }
                    }
                }
            }
            .elsepinScreen().loggedNavigationTitle("Device location").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: deadline) {
                guard !session.hasSession else { return }
                if scenePhase == .active { session.refreshDeviceLocation() }
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
                catch { return }
                guard !Task.isCancelled else { return }
                waitedForFix = true
                session.cancelDeviceLocationRefresh()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && deadline > Date() { session.refreshDeviceLocation() }
            }
            .onDisappear { session.cancelDeviceLocationRefresh() }
        }
    }
}
