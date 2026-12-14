import MapKit
import SwiftUI

private struct RouteStopChoice: Identifiable {
    let id = UUID()
    let place: RoutePlace
    let metres: Double?
}

struct RouteStopSearchSheet: View {
    let route: PlannedRoute
    var fromMetres: Double = 0
    var browsing = false
    var onSavePin: ((RoutePlace) -> Void)? = nil
    let onChoose: (RoutePlace, Double?) -> Void

    var body: some View {
        PreparedRouteStopSearch(route: route, fromMetres: fromMetres, title: browsing ? "Along your route" : "Find a stop") { model in
            RouteStopSearchContent(route: route, browsing: browsing, onChoose: onChoose, onSavePin: onSavePin, model: model)
        }
        .id(route.id)
    }
}

private struct PreparedRouteStopSearch<Content: View>: View {
    let route: PlannedRoute
    let fromMetres: Double
    let title: String
    let content: (RouteStopSearchModel) -> Content
    @EnvironmentObject private var session: SpoofSession
    @StateObject private var preparation: RouteStopSearchPreparation
    @State private var waitingQuery = ""
    @State private var submittedQuery: String?
    @State private var showsProgress = false
    @FocusState private var waitingFocused: Bool

    init(route: PlannedRoute, fromMetres: Double, title: String, @ViewBuilder content: @escaping (RouteStopSearchModel) -> Content) {
        self.route = route
        self.fromMetres = fromMetres
        self.title = title
        self.content = content
        _preparation = StateObject(wrappedValue: RouteStopSearchPreparation(route: route, fromMetres: fromMetres))
    }

    var body: some View {
        Group {
            if let model = preparation.model, model.routeID == route.id {
                content(model.search)
            } else {
                List {
                    if showsProgress { ProgressView("Preparing route search").controlSize(.small) }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    RouteSearchField(query: $waitingQuery, focused: $waitingFocused,
                                     prompt: "Place, address, or category") {
                        submittedQuery = waitingQuery
                        waitingFocused = false
                    }
                }
                .elsepinSettingsScreen()
                .loggedNavigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .task(id: route.id) {
                    showsProgress = false
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                    showsProgress = true
                }
            }
        }
        .task(id: route.id) {
            guard preparation.model?.routeID != route.id, let index = await route.prepareSnapIndex(), !Task.isCancelled else { return }
            let model = RouteStopSearchModel(route: route, fromMetres: fromMetres, index: index)
            model.query = waitingQuery
            if !waitingQuery.isEmpty {
                if submittedQuery == waitingQuery { model.search(in: session) }
                else { model.refreshProgress(in: session) }
            }
            preparation.model = (route.id, model)
        }
        .task(id: route.id) { await route.prepareMapProjection() }
    }
}

@MainActor
private final class RouteStopSearchPreparation: ObservableObject {
    @Published var model: (routeID: UUID, search: RouteStopSearchModel)?

    init(route: PlannedRoute, fromMetres: Double) {
        if let index = route.preparedSnapIndex {
            model = (route.id, RouteStopSearchModel(route: route, fromMetres: fromMetres, index: index))
        }
    }
}

private struct RouteStopSearchContent: View {
    let route: PlannedRoute
    let browsing: Bool
    let onChoose: (RoutePlace, Double?) -> Void
    let onSavePin: ((RoutePlace) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject var model: RouteStopSearchModel
    @State private var selectedID: String?
    @State private var fullMap = false
    @State private var pendingMapPlace: RouteStopChoice?
    @State private var pendingBrowsePlace: RouteStopChoice?
    @State private var pendingBrowseAction: (choice: RouteStopChoice, savePin: Bool)?
    @State private var nearbySaved: [SavedPlace] = []
    @State private var nearbyRecents: [SavedPlace] = []
    @State private var resultPosition: MapCameraPosition = .automatic
    @FocusState private var searchFocused: Bool

    init(route: PlannedRoute, browsing: Bool, onChoose: @escaping (RoutePlace, Double?) -> Void,
         onSavePin: ((RoutePlace) -> Void)?, model: RouteStopSearchModel) {
        self.route = route
        self.browsing = browsing
        self.onChoose = onChoose
        self.onSavePin = onSavePin
        self.model = model
    }

    var body: some View {
        List {
            Section {
                resultMap
                if let result = model.results.first(where: { $0.id == selectedID }) { resultRow(result) }
            }.elsepinSettingsRows()
            if model.query.isEmpty {
                Section("Find a stop") {
                    ForEach(["Fast food", "Coffee", "Groceries", "Parks", "Fuel"], id: \.self) { category in
                        Button(category) { model.query = category; submit() }.frame(minHeight: 44)
                    }
                }.elsepinSettingsRows()
                if !nearbySaved.isEmpty {
                    Section("Saved places") {
                        ForEach(nearbySaved) { place in
                            Button(place.displayName) { choose(model.choice(for: RoutePlace(name: place.displayName, coordinate: place.coordinate))) }
                                .frame(minHeight: 44)
                        }
                    }.elsepinSettingsRows()
                }
                if !nearbyRecents.isEmpty {
                    Section("Recent places") {
                        ForEach(nearbyRecents) { place in
                            Button(place.displayName) { choose(model.choice(for: RoutePlace(name: place.displayName, coordinate: place.coordinate))) }
                                .frame(minHeight: 44)
                        }
                    }.elsepinSettingsRows()
                }
            }
            if model.isSearching {
                Section {
                    HStack {
                        ProgressView("Searching places…").controlSize(.small)
                        Spacer()
                        Button("Cancel") { model.cancel() }.buttonStyle(.borderless)
                    }.frame(minHeight: 44)
                }.elsepinSettingsRows()
            }
            if !model.results.isEmpty {
                Section {
                    ForEach(model.results) { result in resultRow(result) }
                    RouteShowMoreResults(model: model)
                } header: {
                    Text("Stops along your route").accessibilityIdentifier("routeSearch.resultsHeader")
                }.elsepinSettingsRows()
            }
            if model.feedback != nil || model.moreLabel != nil {
                Section { RouteStopSearchStatus(model: model) }.elsepinSettingsRows()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .elsepinSettingsScreen().loggedNavigationTitle(browsing ? "Along your route" : "Find a stop")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            RouteSearchField(query: $model.query, focused: $searchFocused,
                             prompt: "Place, address, or category", submit: submit)
        }
        .onChange(of: model.query) { _, query in
            selectedID = nil
            if query.isEmpty { refreshSavedPlaces() }
        }
        .navigationDestination(isPresented: $fullMap) {
            RouteStopMapPicker(model: model, buttonTitle: browsing && onSavePin != nil ? "Choose action" : "Add stop here") {
                pendingMapPlace = $0
            }
        }
        .onChange(of: fullMap) { _, shown in if !shown { applyMapChoice() } }
        .onAppear {
            if model.query.isEmpty { refreshSavedPlaces() }
            applyMapChoice()
        }
        .onDisappear { searchFocused = false; if !fullMap { model.cancel() } }
        .sheet(item: $pendingBrowsePlace, onDismiss: applyBrowseChoice) { choice in
            PlaceActionPanel(name: choice.place.name,
                address: route.stops.count >= 8 ? "This route already has eight stops." : "You'll confirm before ending travel to add a stop.",
                isSaved: session.savedPin(at: choice.place.coordinate) != nil,
                routeAllowsStop: route.stops.count < 8) { action in
                pendingBrowseAction = (choice, action == .savePin)
                pendingBrowsePlace = nil
            }
        }
    }

    private var resultMap: some View {
        Map(position: $resultPosition, selection: $selectedID) {
            if let line = model.line { MapPolyline(line).stroke(ElsepinTheme.accent, lineWidth: 4) }
            ForEach(model.results) { result in
                Marker(result.place.name, coordinate: result.place.coordinate).tint(ElsepinTheme.accentSecondary).tag(result.id)
            }
        }
        .mapStyle(.standard(elevation: .flat)).mapControlVisibility(.hidden)
        .frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityLabel("Route and matching stops. The same places are listed below.")
        .overlay(alignment: .bottomTrailing) {
            Button { searchFocused = false; fullMap = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(width: 44, height: 44).elsepinGlass(.regular, in: Circle())
            }.buttonStyle(.plain).padding(8).accessibilityLabel("Choose stop on full-screen map")
                .accessibilityIdentifier("routeSearch.fullMap")
        }
    }

    private func resultRow(_ result: RouteStopSearchModel.Result) -> some View {
        Button { choose(result.choice) } label: {
            HStack(spacing: 12) {
                RouteStopResultLabel(result: result, model: model)
                Spacer(minLength: 4)
                Image(systemName: browsing ? "mappin.circle.fill" : "plus.circle.fill").foregroundStyle(ElsepinTheme.accent)
            }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityHint(browsing ? "Choose Add stop or Save pin" : "Add this stop to the route preview")
            .accessibilityIdentifier("routeSearch.result")
    }

    private func choose(_ choice: RouteStopChoice) {
        if browsing && onSavePin != nil { pendingBrowsePlace = choice }
        else { finishChoice(choice) }
    }

    private func applyBrowseChoice() {
        guard let action = pendingBrowseAction else { return }
        pendingBrowseAction = nil
        if action.savePin {
            model.cancel()
            onSavePin?(action.choice.place)
            dismiss()
        } else { finishChoice(action.choice) }
    }

    private func finishChoice(_ choice: RouteStopChoice) {
        searchFocused = false
        model.cancel()
        let place = choice.place
        DeveloperLogStore.shared.record("route_search_choice", ["screen": "Find a stop", "place": place.name,
            "latitude": String(place.coordinate.latitude), "longitude": String(place.coordinate.longitude)])
        session.pushNamedRecent(name: place.name, coordinate: place.coordinate)
        onChoose(place, choice.metres)
        dismiss()
    }

    private func applyMapChoice() {
        guard let choice = pendingMapPlace else { return }
        pendingMapPlace = nil
        Task { @MainActor in await Task.yield(); choose(choice) }
    }

    private func refreshSavedPlaces() {
        model.refreshProgress(in: session)
        nearbySaved = model.alongRoute(session.favorites)
        nearbyRecents = model.alongRoute(session.recents, limit: 8)
    }

    private func submit() { searchFocused = false; selectedID = nil; model.search(in: session) }
}

struct RouteStopMapSelection: View {
    let route: PlannedRoute
    var fromMetres: Double = 0
    let onChoose: (RoutePlace, Double) -> Void

    var body: some View {
        PreparedRouteStopSearch(route: route, fromMetres: fromMetres, title: "Choose stop") { model in
            RouteStopMapPicker(model: model, buttonTitle: "Use this place") { choice in
                if let metres = choice.metres ?? model.nearestMetres(to: choice.place) { onChoose(choice.place, metres) }
            }
        }
        .id(route.id)
    }
}

private struct RouteStopMapPicker: View {
    @ObservedObject var model: RouteStopSearchModel
    let buttonTitle: String
    let onChoose: (RouteStopChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @State private var position: MapCameraPosition = .automatic
    @State private var pin: RouteStopChoice?
    @State private var center: CLLocationCoordinate2D?
    @FocusState private var searchFocused: Bool

    var body: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                if let line = model.line { MapPolyline(line).stroke(ElsepinTheme.accent, lineWidth: 4) }
                ForEach(model.results) { result in
                    Annotation(result.place.name, coordinate: result.place.coordinate) {
                        Button { select(result.choice) } label: {
                            Image(systemName: "mappin.circle.fill").font(.title).foregroundStyle(ElsepinTheme.accent)
                                .frame(width: 44, height: 44)
                        }.buttonStyle(.plain).accessibilityLabel(result.place.name)
                    }
                }
                if let pin { Marker(pin.place.name, coordinate: pin.place.coordinate).tint(ElsepinTheme.accent) }
            }
            .mapStyle(.standard(elevation: .flat)).mapControlVisibility(.hidden)
            .onTapGesture(coordinateSpace: .named("stopPickerMap")) { point in
                guard let coordinate = proxy.convert(point, from: .named("stopPickerMap")) else { return }
                drop(at: coordinate)
            }
            .coordinateSpace(name: "stopPickerMap")
            .onMapCameraChange(frequency: .onEnd) { center = $0.region.center }
            .overlay(alignment: .top) { searchResults }
        }
        .loggedNavigationTitle("Choose stop").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            RouteSearchField(query: $model.query, focused: $searchFocused, prompt: "Place, address, or category") {
                searchFocused = false; pin = nil; model.search(in: session)
            }
        }
        .onChange(of: model.query) { _, _ in pin = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                HStack {
                    Text(pin?.place.name ?? "Tap the map to drop a pin").font(.subheadline).lineLimit(2)
                    Spacer()
                    Button("Map center") { if let center { drop(at: center) } }.font(.caption).frame(minHeight: 44)
                }
                Button(buttonTitle) {
                    guard let pin else { return }
                    model.cancel(); onChoose(pin); dismiss()
                }.buttonStyle(ElsepinActionStyle(compact: true)).disabled(pin == nil)
            }.padding(12).background { ElsepinSettingsCanvas() }
        }
        .onAppear { model.prepareLine() }
        .onDisappear { searchFocused = false; model.cancel() }
    }

    @ViewBuilder private var searchResults: some View {
        if !model.query.isEmpty, pin == nil || searchFocused,
           model.isSearching || model.feedback != nil || model.moreLabel != nil || !model.results.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.isSearching { ProgressView("Searching places…").padding(.vertical, 8) }
                    ForEach(model.results) { result in
                        Button { select(result.choice) } label: {
                            RouteStopResultLabel(result: result, model: model)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    RouteShowMoreResults(model: model)
                    RouteStopSearchStatus(model: model)
                }.padding(.horizontal, 12)
            }.frame(maxHeight: 180).background { ElsepinSettingsCanvas() }
        }
    }

    private func drop(at coordinate: CLLocationCoordinate2D) {
        pin = model.choice(for: RoutePlace(name: "Dropped pin", coordinate: coordinate))
        searchFocused = false
    }

    private func select(_ choice: RouteStopChoice) {
        pin = choice; searchFocused = false
        position = .region(MKCoordinateRegion(center: choice.place.coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200))
    }
}

private struct RouteStopResultLabel: View {
    let result: RouteStopSearchModel.Result
    let model: RouteStopSearchModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(result.place.name).font(.body.weight(.medium)).foregroundStyle(.primary)
            if !result.address.isEmpty { Text(result.address).font(.caption).foregroundStyle(.secondary) }
            Text(model.proximity(of: result.match)).font(.caption).foregroundStyle(.secondary)
            if let detour = result.detour { Text(detour).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 4)
    }
}

private struct RouteShowMoreResults: View {
    @ObservedObject var model: RouteStopSearchModel

    var body: some View {
        if model.hiddenCount > 0 {
            Button("Show more results") { model.showMoreResults() }
                .frame(minHeight: 44).buttonStyle(.borderless)
                .accessibilityValue("\(model.hiddenCount) more places")
                .accessibilityIdentifier("routeSearch.moreResults")
        }
    }
}

private struct RouteStopSearchStatus: View {
    @ObservedObject var model: RouteStopSearchModel
    @EnvironmentObject private var session: SpoofSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let feedback = model.feedback {
                Text(feedback).elsepinSupportingText()
                    .accessibilityIdentifier(model.results.isEmpty ? "routeSearch.empty" : "routeSearch.note")
            }
            if let more = model.moreLabel {
                Button(more) { model.continueSearch(in: session) }
                    .frame(minHeight: 44).buttonStyle(.borderless).accessibilityIdentifier("routeSearch.more")
            }
        }
    }
}

@MainActor
private final class RouteStopSearchModel: ObservableObject {
    private struct RequestContext: Hashable {
        let workspace: UUID
        let access: PlaceSearchCacheKey.LocationAccess
        let locale = Locale.current
        let languages = Locale.preferredLanguages

        @MainActor init(_ session: SpoofSession) {
            workspace = AppDataWorkspace.shared.context.generation
            access = session.verification.locationAccess
        }
    }

    private struct DetourKey: Hashable {
        let originLatitude: Double, originLongitude: Double
        let placeLatitude: Double, placeLongitude: Double
        let transport: MKDirectionsTransportType.RawValue
        let context: RequestContext
    }

    struct Result: Identifiable {
        let id: String
        let providerID: String?
        let place: RoutePlace
        let address: String
        let match: RouteSearchCorridor.Match
        let relevance: Int
        var detour: String?
        var choice: RouteStopChoice { RouteStopChoice(place: place, metres: match.metresAlong) }
    }

    @Published var query = "" {
        didSet {
            if query != oldValue { reset() }
        }
    }
    @Published private(set) var results: [Result] = []
    @Published private(set) var hiddenCount = 0
    @Published private(set) var isSearching = false
    @Published private(set) var feedback: String?
    @Published private(set) var line: MKPolyline?

    private let route: PlannedRoute
    private var corridor: RouteSearchCorridor
    private var lineStart: Double?
    private var lineTask: Task<Void, Never>?
    private var order: RouteSearchCorridor.WindowOrder
    private var nextWindow: Int?
    private var missed = Set<Int>()
    private var searched = 0
    private var found: [Result] = []
    private var foundIndex: [String: Int] = [:]
    private var byProvider: [String: Int] = [:]
    private var byName: [String: [Int]] = [:]
    private var visibleLimit = 30
    private var measured = Set<String>()
    private var started = false
    private var task: Task<Void, Never>?
    private var activeSearch: PlaceSearchRequest?
    private var regionalResults = PlaceSearchCache<[MKMapItem]>()
    private var detourEstimates = RecentSearchValues<DetourKey, String>()
    private var submittedContext: RequestContext?
    private var generation = UUID()

    init(route: PlannedRoute, fromMetres: Double, index: RouteSnapIndex) {
        self.route = route
        let corridor = RouteSearchCorridor(track: route.track, index: index, fromMetres: fromMetres)
        self.corridor = corridor
        order = RouteSearchCorridor.WindowOrder(count: corridor.windowCount)
        if let cached = route.preparedRemainingPolyline(from: corridor.startMetres) {
            line = cached
            lineStart = corridor.startMetres
        }
    }

    func prepareLine() {
        let start = corridor.startMetres
        guard lineStart != start else { return }
        lineStart = start
        lineTask?.cancel()
        if let cached = route.preparedRemainingPolyline(from: start) {
            line = cached
            return
        }
        lineTask = Task { [weak self, route] in
            guard let prepared = await route.prepareRemainingPolyline(from: start), !Task.isCancelled,
                  let self, lineStart == start else { return }
            line = prepared
        }
    }

    func refreshProgress(in session: SpoofSession) {
        if session.activeRoute?.id == route.id, let metres = session.journey?.travelledMetres,
           metres.isFinite, abs(metres - corridor.startMetres) > 0.01 {
            corridor.start(at: metres)
        }
        prepareLine()
    }

    var moreLabel: String? {
        guard started, !isSearching else { return nil }
        if nextWindow != nil { return "Search more of route" }
        return missed.isEmpty ? nil : "Retry missed sections"
    }

    func proximity(of match: RouteSearchCorridor.Match) -> String {
        let position = JourneyText.distance(max(0, match.metresAlong - corridor.startMetres))
        let location = corridor.startMetres > 0 ? "\(position) ahead" : "\(position) from start"
        return "\(JourneyText.distance(match.metresAway)) from route · \(location)"
    }

    func choice(for place: RoutePlace) -> RouteStopChoice {
        RouteStopChoice(place: place, metres: corridor.match(RoutePoint(place.coordinate))?.metresAlong)
    }

    func alongRoute(_ places: [SavedPlace], limit: Int? = nil) -> [SavedPlace] {
        let matches = { (place: SavedPlace) in self.corridor.match(RoutePoint(place.coordinate)) != nil }
        guard let limit else { return places.filter(matches) }
        guard limit > 0 else { return [] }
        var matched: [SavedPlace] = []
        for place in places where matches(place) {
            matched.append(place)
            if matched.count == limit { break }
        }
        return matched
    }

    func nearestMetres(to place: RoutePlace) -> Double? {
        corridor.nearestMetres(to: RoutePoint(place.coordinate))
    }

    func cancel() {
        generation = UUID()
        activeSearch?.cancel()
        activeSearch = nil
        task?.cancel()
        task = nil
        if isSearching {
            isSearching = false
            feedback = "Search paused. \(searched) of \(corridor.windowCount) route sections searched."
        }
    }

    private func reset() {
        cancel()
        results = []
        feedback = nil
        found = []
        foundIndex = [:]
        byProvider = [:]
        byName = [:]
        visibleLimit = 30
        hiddenCount = 0
        measured = []
        missed = []
        searched = 0
        started = false
        submittedContext = nil
        order = RouteSearchCorridor.WindowOrder(count: corridor.windowCount)
        nextWindow = nil
    }

    func search(in session: SpoofSession) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isSearching else { return }
        refreshProgress(in: session)
        reset()
        started = true
        submittedContext = RequestContext(session)
        nextWindow = order.next()
        guard nextWindow != nil else { feedback = "You've reached the end of this route."; return }
        continueSearch(in: session)
    }

    func continueSearch(in session: SpoofSession) {
        guard !isSearching, nextWindow != nil || !missed.isEmpty else { return }
        let context = RequestContext(session)
        guard submittedContext == context else { search(in: session); return }
        cancel()
        let ticket = generation
        feedback = nil
        isSearching = true
        let text = PlaceSearchCacheKey.trimmedQuery(query)
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            guard !Task.isCancelled, ticket == generation else { return }
            guard context == RequestContext(session) else { reset(); return }
            let deadline = ProcessInfo.processInfo.systemUptime + 24
            var retries = missed.sorted().makeIterator()
            for _ in 0..<11 {
                guard !Task.isCancelled, ticket == generation else { return }
                let timeLeft = deadline - ProcessInfo.processInfo.systemUptime
                guard timeLeft > 0.1, let number = nextWindow ?? retries.next() else { break }
                let window = corridor.region(at: number)
                let region = MKCoordinateRegion(center: window.center.coordinate,
                    latitudinalMeters: window.diameter, longitudinalMeters: window.diameter)
                let viewport = PlaceSearchCacheKey.Viewport(latitude: region.center.latitude, longitude: region.center.longitude,
                    latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta, required: true)
                let key = PlaceSearchCacheKey(query: text, viewport: viewport, locale: context.locale,
                    languages: context.languages, workspace: context.workspace, access: context.access)
                var throttled = false
                do {
                    let cached = regionalResults.value(for: key)
                    let items: [MKMapItem]
                    if let cached {
                        items = cached
                        await Task.yield()
                    } else {
                        let request = MKLocalSearch.Request()
                        PlaceSearchRequest.configure(request, query: text)
                        request.region = region
                        request.regionPriority = .required
                        let search = PlaceSearchRequest(request)
                        activeSearch = search
                        items = try await search.start(seconds: min(5, timeLeft)).mapItems
                    }
                    guard !Task.isCancelled, ticket == generation else { return }
                    guard context == RequestContext(session) else { reset(); return }
                    if cached == nil, items.count <= 40 { regionalResults.insert(items, for: key) }
                    accept(items, query: text, window: window)
                    missed.remove(number)
                    searched += 1
                } catch {
                    guard !Task.isCancelled, ticket == generation else { return }
                    guard context == RequestContext(session) else { reset(); return }
                    if (error as? MKError)?.code == .placemarkNotFound {
                        missed.remove(number)
                        searched += 1
                    } else {
                        missed.insert(number)
                        throttled = (error as? MKError)?.code == .loadingThrottled
                        DeveloperLogStore.shared.record("route_stop_search_failed",
                            ["domain": (error as NSError).domain, "code": String((error as NSError).code)])
                    }
                }
                activeSearch = nil
                if number == nextWindow { nextWindow = order.next() }
                if throttled { break }
            }
            guard !Task.isCancelled, ticket == generation else { return }
            publishResults(limit: visibleLimit)
            isSearching = false
            if searched == 0 && !missed.isEmpty {
                feedback = "Map search couldn't reach these route sections. Check your connection and try again."
            } else if nextWindow != nil || !missed.isEmpty {
                feedback = "\(searched) of \(corridor.windowCount) route sections searched."
            } else if found.isEmpty {
                feedback = corridor.startMetres > 0 ? "No matches along the remaining route" : "No matches along the route"
            }
            await measureShortlist(ticket: ticket, context: context, session: session)
        }
    }

    private func accept(_ items: [MKMapItem], query: String, window: RouteSearchCorridor.Region) {
        var changedExisting = false
        for item in items {
            let point = RoutePoint(item.placemark.coordinate)
            guard let match = corridor.match(point, preferredMetres: window.centreMetres) else { continue }
            let place = RoutePlace(name: item.name ?? query, coordinate: point.coordinate)
            let providerID = item.identifier?.rawValue
            let name = RouteSearchCorridor.normalized(place.name)
            let fallback = byName[name]?.first { index in
                let previous = found[index]
                guard previous.providerID == nil || providerID == nil else { return false }
                return RouteSearchCorridor.isDuplicate(name: place.name, point: point, ofName: previous.place.name,
                                                       point: RoutePoint(previous.place.coordinate))
            }
            if let duplicate = providerID.flatMap({ byProvider[$0] }) ?? fallback {
                // Overlapping requests can discover both visits to the same POI.
                // Prefer the next equally near pass, retaining the marker identity.
                let previous = found[duplicate]
                if let providerID { byProvider[providerID] = duplicate }
                let earlierPass = match.metresAlong < previous.match.metresAlong && match.metresAway <= previous.match.metresAway + 1
                if earlierPass || (previous.providerID == nil && providerID != nil) {
                    changedExisting = true
                    found[duplicate] = Result(id: previous.id, providerID: previous.providerID ?? providerID,
                        place: previous.place, address: previous.address, match: earlierPass ? match : previous.match,
                        relevance: previous.relevance, detour: earlierPass ? nil : previous.detour)
                    if earlierPass { measured.remove(previous.id) }
                }
                continue
            }
            let street = [item.placemark.subThoroughfare, item.placemark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let address = [street, item.placemark.locality, item.placemark.administrativeArea]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            let id = providerID.map { "map-\($0)" } ??
                "\(name)-\(Int((point.latitude * 100_000).rounded()))-\(Int((point.longitude * 100_000).rounded()))"
            if let providerID { byProvider[providerID] = found.count }
            byName[name, default: []].append(found.count)
            foundIndex[id] = found.count
            found.append(Result(id: id, providerID: providerID, place: place, address: address, match: match,
                                relevance: RouteSearchCorridor.relevance(name: place.name, query: query)))
        }
        // Reserve room for the middle and destination while the first windows
        // arrive. Previously published places stay in their original rows.
        let limit = corridor.windowCount > 2 && searched < 2 ? min(visibleLimit, (searched + 1) * 8) : visibleLimit
        publishResults(limit: limit, changedExisting: changedExisting)
    }

    func showMoreResults() {
        visibleLimit += 30
        publishResults(limit: visibleLimit)
    }

    private func publishResults(limit: Int, changedExisting: Bool = false) {
        if results.count >= limit || results.count == found.count {
            if changedExisting { results = results.compactMap { foundIndex[$0.id].map { found[$0] } } }
            let hidden = found.count - results.count
            if hiddenCount != hidden { hiddenCount = hidden }
            return
        }
        let visible = results.compactMap { foundIndex[$0.id] }
        let indices = corridor.displayIndices(keeping: visible, matches: found.map(\.match),
                                              relevance: found.map(\.relevance), limit: limit)
        results = indices.map { found[$0] }
        hiddenCount = found.count - results.count
    }

    private func representative(_ candidates: [Result], limit: Int) -> [Result] {
        corridor.representativeIndices(for: candidates.map(\.match), relevance: candidates.map(\.relevance), limit: limit)
            .map { candidates[$0] }
    }

    /// A round trip to the place and back to the same route point has a known baseline.
    /// Publish an estimate only when MapKit supplies both directed legs on the correct network.
    private func measureShortlist(ticket: UUID, context: RequestContext, session: SpoofSession) async {
        guard route.source.isAutomatic else { return }
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        for candidate in representative(results, limit: 3) {
            guard !Task.isCancelled, ticket == generation, ProcessInfo.processInfo.systemUptime < deadline else { return }
            guard context == RequestContext(session) else { return }
            guard candidate.match.metresAway > 25, !measured.contains(candidate.id),
                  let transport = transport(at: candidate.match.metresAlong) else { continue }
            measured.insert(candidate.id)
            let anchor = route.track.point(at: candidate.match.metresAlong).coordinate
            let place = candidate.place.coordinate
            let key = DetourKey(originLatitude: anchor.latitude, originLongitude: anchor.longitude,
                                placeLatitude: place.latitude, placeLongitude: place.longitude,
                                transport: transport.rawValue, context: context)
            do {
                let estimate: String
                if let cached = detourEstimates.value(for: key) {
                    estimate = cached
                } else {
                    let outbound = try await detourLeg(from: anchor, to: place, by: transport, deadline: deadline)
                    try Task.checkCancellation()
                    guard context == RequestContext(session) else { return }
                    let inbound = try await detourLeg(from: place, to: anchor, by: transport, deadline: deadline)
                    guard !Task.isCancelled, ticket == generation, context == RequestContext(session) else { return }
                    let distance = JourneyText.distance(outbound.distance + inbound.distance)
                    let duration = JourneyText.duration(outbound.expectedTravelTime + inbound.expectedTravelTime)
                    estimate = "Est. \(duration) out and back · \(distance)"
                    detourEstimates.insert(estimate, for: key)
                }
                guard let index = foundIndex[candidate.id] else { continue }
                found[index].detour = estimate
                if let row = results.firstIndex(where: { $0.id == candidate.id }) { results[row] = found[index] }
            } catch {
                if Task.isCancelled || ticket != generation || (error as? MKError)?.code == .loadingThrottled { return }
            }
        }
    }

    private func transport(at metres: Double) -> MKDirectionsTransportType? {
        let network: RouteNetwork
        switch route.source {
        case .apple(let value): network = value
        case .walkingForCycling: network = .walking
        case .mixedModes:
            guard let section = route.travelSections.first(where: { $0.endMetres >= metres }),
                  section.mode.routeNetwork != .cycling else { return nil }
            network = section.mode.routeNetwork
        case .mixedCyclingWalking, .drawn, .gpx: return nil
        }
        switch network {
        case .walking: return .walking
        case .driving: return .automobile
        case .cycling:
            if #available(iOS 26, *) { return .cycling }
            return nil
        }
    }

    private func detourLeg(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
                           by transport: MKDirectionsTransportType, deadline: Double) async throws -> MKRoute {
        let seconds = min(3, deadline - ProcessInfo.processInfo.systemUptime)
        guard seconds > 0.1 else { throw URLError(.timedOut) }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        request.transportType = transport
        request.requestsAlternateRoutes = false
        let response = try await RouteDirectionsRequest(request).calculate(seconds: seconds)
        guard let leg = response.routes.first(where: { $0.transportType == transport }),
              leg.distance.isFinite, leg.distance > 0, leg.expectedTravelTime.isFinite, leg.expectedTravelTime > 0,
              leg.polyline.pointCount > 1 else { throw URLError(.cannotParseResponse) }
        let points = leg.polyline.points()
        guard RoutePoint(points[0].coordinate).distance(to: RoutePoint(from)) <= 100,
              RoutePoint(points[leg.polyline.pointCount - 1].coordinate).distance(to: RoutePoint(to)) <= 100 else {
            throw URLError(.cannotParseResponse)
        }
        return leg
    }
}
