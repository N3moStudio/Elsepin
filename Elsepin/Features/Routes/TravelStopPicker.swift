import MapKit
import SwiftUI

/// The map owns unreviewed changes. Only Review stops (or an explicitly
/// confirmed search result) advances the checkpoint used by the planner.
@MainActor
final class TravelStopWorkspace: ObservableObject {
    let routeDraft: TravelRouteDraft
    // These lines give the join context only. Hit testing always uses the approach.
    let continuation: MKPolyline
    let skipped: MKPolyline?
    var editor: TravelStopEditor<PlannedRoute> {
        get { routeDraft.editor }
        set {
            objectWillChange.send()
            routeDraft.editor = newValue
        }
    }

    init(_ draft: TravelRouteDraft, skipped coordinates: [CLLocationCoordinate2D]) {
        routeDraft = draft
        let target = draft.target.route
        continuation = target.preparedMapPolyline ?? MKPolyline(coordinates: target.coordinates, count: target.coordinates.count)
        skipped = coordinates.count > 1 ? MKPolyline(coordinates: coordinates, count: coordinates.count) : nil
    }

    enum Notice: Identifiable {
        case detour(UUID, moving: Bool)
        case failure(String)
        var id: String {
            switch self {
            case .detour(let id, _): return id.uuidString
            case .failure(let message): return message
            }
        }
    }

    @Published var notice: Notice?
    @Published var routing: UUID?
    @Published var showsWait = false
    var selected: RouteStop? { editor.draft.path.stops.first { $0.id == editor.selectedID } }

    func edit(_ change: (inout TravelStopEditor<PlannedRoute>) throws -> Void) {
        do { try change(&editor) } catch { report(error) }
    }

    func report(_ error: Error) {
        switch error as? TravelEditError {
        case .directionsLimit:
            notice = .failure("New directions support up to 8 stops. Keep this path or remove a stop.")
        case .exactPathLimit:
            notice = .failure("This path has 20 stops. Remove one to add another.")
        default:
            notice = .failure("Your route is unchanged. Try another point or check your connection.")
        }
    }

    func propose(_ point: RoutePoint, name: String, near metres: Double, moving id: UUID? = nil) {
        let next = editor.draft.path.stops.first { $0.metres > metres }?.id ?? RouteLegChoice.destinationID
        do {
            try editor.proposeDetour(to: point, name: name, before: next, replacing: id)
            if let proposal = editor.proposal { notice = .detour(proposal.id, moving: id != nil) }
        } catch { report(error) }
    }

    func discard() {
        routing = nil
        editor.discardMapEdits()
    }
}

struct TravelStopPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var workspace: TravelStopWorkspace
    @State private var model: RouteStopSearchModel?
    @State private var searchFailed = false
    @State private var showsMap = false
    @State private var reviewed = false
    private let currentPosition: CLLocationCoordinate2D
    private let onReview: () -> Void

    init(draft: TravelRouteDraft, currentPosition: CLLocationCoordinate2D,
         skipped: [CLLocationCoordinate2D] = [], onReview: @escaping () -> Void) {
        _workspace = StateObject(wrappedValue: TravelStopWorkspace(draft, skipped: skipped))
        self.currentPosition = currentPosition
        self.onReview = onReview
    }

    var body: some View {
        ZStack {
            if showsMap {
                TravelStopMap(workspace: workspace, currentPosition: currentPosition, back: back, review: review)
            } else {
                NavigationStack {
                    Group {
                        if let model {
                            TravelStopSearch(model: model, draft: workspace.editor.reviewed,
                                             continuation: workspace.continuation, skipped: workspace.skipped,
                                             chooseMap: openMap, choosePlace: addResult)
                        } else if searchFailed {
                            ContentUnavailableView("Route unavailable", systemImage: "map",
                                                   description: Text("Return to the planner and try again."))
                        } else { ProgressView("Preparing route…") }
                    }
                    .navigationTitle("Add stop")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(action: back) { Image(systemName: "chevron.left") }
                                .accessibilityLabel("Back to travel route")
                                .accessibilityIdentifier("travel.stops.close")
                        }
                    }
                }
            }
        }
        .disabled(workspace.routing != nil)
        .overlay { if let id = workspace.routing { routingOverlay(id) } }
        .alert(item: $workspace.notice) { notice in
            switch notice {
            case .detour(let id, let moving):
                return Alert(title: Text("Change the blue route?"),
                             message: Text("New directions will replace the travel path. The live trip keeps its current state."),
                             primaryButton: .default(Text(moving ? "Move and reroute" : "Add and reroute")) {
                                guard workspace.editor.proposal?.id == id else { return }
                                workspace.routing = id
                             }, secondaryButton: .cancel(Text("Keep this path")) { workspace.editor.cancel(id) })
            case .failure(let message):
                return Alert(title: Text("Unable to update stops"), message: Text(message), dismissButton: .default(Text("OK")))
            }
        }
        .task {
            let path = workspace.editor.reviewed.path
            guard model == nil else { return }
            guard let index = await path.prepareSnapIndex() else {
                if !Task.isCancelled { searchFailed = true }
                return
            }
            guard !Task.isCancelled else { return }
            model = RouteStopSearchModel(route: path, fromMetres: 0, index: index)
        }
        .task(id: workspace.routing) {
            guard let id = workspace.routing else { return }
            do {
                try await workspace.routeDraft.confirmDirections(id)
                guard workspace.routing == id, !Task.isCancelled else { return }
                workspace.routing = nil
                if !showsMap { review() }
            } catch {
                guard workspace.routing == id, !Task.isCancelled else { return }
                workspace.routing = nil
                workspace.report(error)
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase != .active {
                if let id = workspace.routing { cancelRouting(id) }
                model?.cancel()
            }
        }
        .onDisappear {
            model?.cancel()
            if !reviewed && !workspace.showsWait { workspace.discard() }
        }
    }

    private func routingOverlay(_ id: UUID) -> some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea().contentShape(Rectangle())
            VStack(spacing: 8) {
                ProgressView("Finding directions…")
                Button("Cancel") { cancelRouting(id) }.frame(minHeight: 44)
            }
            .padding(20).elsepinGlass(.regular)
        }
    }

    private func cancelRouting(_ id: UUID) {
        workspace.editor.cancel(id)
        workspace.routing = nil
    }

    private func openMap() {
        model?.cancel()
        if workspace.editor.selectedID == nil, let stop = workspace.editor.draft.path.stops.last {
            workspace.edit { try $0.select(stop.id) }
        }
        showsMap = true
    }

    private func addResult(_ place: RouteStopSearchModel.Result) {
        model?.cancel()
        workspace.propose(RoutePoint(place.place.coordinate), name: place.place.name, near: place.match.metresAlong)
    }

    private func review() {
        guard !reviewed else { return }
        do {
            try workspace.editor.reviewStops()
            reviewed = true
            onReview()
            dismiss()
        } catch { workspace.report(error) }
    }

    private func back() {
        workspace.discard()
        if showsMap { showsMap = false } else { dismiss() }
    }
}

private struct TravelStopSearch: View {
    @ObservedObject var model: RouteStopSearchModel
    let draft: TravelDraft<PlannedRoute>
    let continuation: MKPolyline
    let skipped: MKPolyline?
    let chooseMap: () -> Void
    let choosePlace: (RouteStopSearchModel.Result) -> Void
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.elsepinVisualStyle) private var style
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.interfaceScale) private var scale
    @FocusState private var focused: Bool
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        VStack(spacing: 0) {
            RouteSearchField(query: $model.query, focused: $focused, prompt: "Search places or addresses") {
                focused = false
                model.search(in: session)
            }
            .mask {
                Capsule().padding(.horizontal, 20)
                    .padding(.vertical, scale.compactMetric(regular: 12, compact: 10, textSize: textSize))
            }
            GeometryReader { bounds in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        routeMap
                            .frame(height: max(142, bounds.size.height * (model.hasTravelQuery ? 0.38 : 0.76)))
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                        Button {
                            focused = false
                            chooseMap()
                        } label: {
                            HStack {
                                Label("Choose on map", systemImage: "mappin.circle").font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16).frame(minHeight: 52)
                            .background(surface, in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("travel.stops.chooseMap")
                        if model.hasTravelQuery { results }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background { ElsepinSettingsCanvas() }
        .onAppear { model.prepareLine() }
        .task(id: model.query) {
            let query = model.query
            guard model.hasTravelQuery, model.results.isEmpty, model.feedback == nil else { return }
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            guard !Task.isCancelled, model.query == query, model.results.isEmpty,
                  model.feedback == nil, !model.isSearching else { return }
            model.search(in: session)
        }
    }

    private var surface: Color { ElsepinPalette.color(.surface, style: style) }

    private var routeMap: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            if let skipped {
                MapPolyline(skipped).stroke(.white, lineWidth: 8)
                MapPolyline(skipped).stroke(.gray, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [7, 8]))
            }
            MapPolyline(continuation).stroke(.white, lineWidth: 8)
            MapPolyline(continuation).stroke(inspectionInk, lineWidth: 5)
            if let line = model.line {
                MapPolyline(line).stroke(.white, lineWidth: 9)
                MapPolyline(line).stroke(Color.blue, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            Annotation("Start", coordinate: draft.origin.coordinate) {
                Image(systemName: "location.fill").font(.caption).foregroundStyle(.white)
                    .frame(width: 24, height: 24).background(.blue, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }.annotationTitles(.hidden)
            Annotation("Destination", coordinate: draft.destination.coordinate) {
                Circle().fill(.white).frame(width: 17, height: 17).overlay(Circle().stroke(.black, lineWidth: 5))
            }.annotationTitles(.hidden)
            if model.hasTravelQuery {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                    Annotation(result.place.name, coordinate: result.place.coordinate) {
                        badge(index)
                    }.annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat)).mapControlVisibility(.hidden)
        .onChange(of: model.line != nil, initial: true) { _, _ in fitResults() }
        .onChange(of: model.results.count) { _, _ in fitResults() }
    }

    private func fitResults() {
        guard let line = model.line, !camera.positionedByUser else { return }
        var bounds = line.boundingMapRect
        for result in model.results {
            bounds = bounds.union(MKMapRect(origin: MKMapPoint(result.place.coordinate),
                                             size: MKMapSize(width: 1, height: 1)))
        }
        camera = .rect(bounds.insetBy(dx: -max(100, bounds.width * 0.2), dy: -max(100, bounds.height * 0.2)))
    }

    private func badge(_ index: Int) -> some View {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return Text(index < alphabet.count ? String(alphabet[index]) : "\(index + 1)")
            .font(.caption.bold()).foregroundStyle(.white)
            .frame(minWidth: 27, minHeight: 27).background(Color(red: 0.03, green: 0.32, blue: 0.78), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
    }

    @ViewBuilder private var results: some View {
        if model.isSearching {
            HStack {
                ProgressView("Searching places…").controlSize(.small)
                Spacer()
                Button("Cancel") { model.cancel() }.frame(minHeight: 44)
            }
        }
        if !model.results.isEmpty {
            Text("Search results").font(.headline).padding(.leading, 12)
            LazyVStack(spacing: 0) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                    if index > 0 { Divider().padding(.leading, 56) }
                    Button {
                        focused = false
                        choosePlace(result)
                    } label: {
                        HStack(spacing: 12) {
                            badge(index)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.place.name).font(.subheadline.weight(.semibold))
                                if !result.address.isEmpty { Text(result.address).elsepinSupportingText(.caption) }
                                Text(model.proximity(of: result.match)).elsepinSupportingText(.caption)
                                if let detour = result.detour { Text(detour).elsepinSupportingText(.caption) }
                            }
                            Spacer(minLength: 2)
                            Image(systemName: "plus.circle").font(.title2)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("travel.stops.result.\(index)")
                }
            }
            .background(surface, in: RoundedRectangle(cornerRadius: 21))
        }
        if let feedback = model.feedback { Text(feedback).elsepinSupportingText(.subheadline) }
        if let more = model.moreLabel {
            Button(more) { model.continueSearch(in: session) }.frame(minHeight: 44)
        }
        if model.hiddenCount > 0 { Button("Show more results") { model.showMoreResults() }.frame(minHeight: 44) }
    }
}
