import MapKit
import SwiftUI

struct MapsRouteImportView: View {
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    let incoming: SharedMapLink?
    let accept: ((MapShareDecision) -> Void)?
    @State private var text: String

    init(incoming: SharedMapLink? = nil, accept: ((MapShareDecision) -> Void)? = nil) {
        self.incoming = incoming
        self.accept = accept
        _text = State(initialValue: incoming?.url.absoluteString ?? "")
    }

    @State private var request: UUID?
    @State private var error: String?
    @State private var review: MapsDirectionsLink?
    @State private var selected: [Int: RoutePlace] = [:]
    @State private var mode: TravelMode = .drive
    @State private var separateLegs = false
    @State private var expandedLeg: Int?
    @State private var overrides: [Int: RouteLegChoice] = [:]
    @FocusState private var editing: Bool

    var body: some View {
        List {
            if let review {
                itinerary(review)
            } else {
                Section {
                    if let incoming {
                        Label("Shared from \(incoming.provider)", systemImage: "square.and.arrow.down")
                    } else {
                        HStack {
                            TextField("Google Maps or Apple Maps link", text: $text)
                                .textContentType(.URL).keyboardType(.URL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($editing).submitLabel(.go).onSubmit(startReview)
                                .accessibilityIdentifier("maps.link")
                            PasteButton(payloadType: String.self) { strings in
                                text = strings.joined(separator: "\n")
                            }.labelStyle(.iconOnly)
                        }.disabled(request != nil)
                    }
                    Button(action: startReview) {
                        HStack {
                            if request != nil { ProgressView() }
                            Label("Review stops", systemImage: "list.number")
                        }.frame(maxWidth: .infinity)
                    }.buttonStyle(ElsepinActionStyle(kind: .primary))
                        .disabled(request != nil || text.isEmpty)
                        .accessibilityIdentifier("maps.review")
                    if let error { Text(error).foregroundStyle(.secondary) }
                } header: {
                    Text(incoming == nil ? "Paste a place or directions from Google Maps or Apple Maps." : "Check your link")
                } footer: {
                    Text("Full links stay on this phone. Short links open with the map provider. Apple Maps supplies directions.")
                }.elsepinSettingsRows()
            }
            if let accept {
                Button("Discard link", role: .destructive) { accept(.discard) }
                    .accessibilityIdentifier("maps.discard")
            }
        }
        .toolbar {
            if incoming != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } }
            }
        }
        .elsepinSettingsScreen().textCase(nil)
        .navigationTitle(review == nil ? "Import from Maps" : "Review stops")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: request) {
            guard let id = request else { return }
            do {
                let link = try await MapsDirectionsLink.resolve(text, includingPlaces: true)
                guard !Task.isCancelled, request == id else { return }
                var resolved: [Int: RoutePlace] = [:]
                for (i, place) in link.places.enumerated() {
                    switch place {
                    case .plannerStart:
                        resolved[i] = planner.origin ?? session.defaultRouteOrigin
                    case .coordinate(let point):
                        let name = i == link.places.count - 1 ? link.destinationName : nil
                        resolved[i] = RoutePlace(name: name ?? role(i, in: link), coordinate: point.coordinate)
                    case .search:
                        break
                    }
                }
                selected = resolved
                mode = link.mode ?? .drive
                expandedLeg = nil
                separateLegs = false
                overrides = [:]
                review = link
                text = ""
            } catch {
                guard !Task.isCancelled, request == id else { return }
                self.error = (error as? MapsDirectionsLink.Problem)?.errorDescription
                    ?? MapsDirectionsLink.Problem.shortLink.errorDescription
            }
            request = nil
        }
    }

    private func startReview() {
        guard request == nil, !text.isEmpty else { return }
        editing = false
        error = nil
        request = UUID()
    }

    private func role(_ index: Int, in link: MapsDirectionsLink) -> String {
        if index == 0 { return "Start" }
        return index == link.places.count - 1 ? "Destination" : "Stop \(index)"
    }

    private func query(_ place: MapsDirectionsLink.Place) -> String {
        if case let .search(name) = place { return name }
        return ""
    }

    private func locationLabel(_ index: Int, link: MapsDirectionsLink) -> String {
        let search = query(link.places[index])
        guard let place = selected[index] else { return search.isEmpty ? "Choose a start" : search }
        if case .coordinate = link.places[index], place.name == role(index, in: link) {
            if preferences.mapInterface.showCoordinates {
                return String(format: "%.5f, %.5f", place.coordinate.latitude, place.coordinate.longitude)
            }
            if index == 0 { return "Shared starting point" }
            return index == link.places.count - 1 ? "Shared destination" : "Shared stop \(index)"
        }
        return place.name
    }

    private func usualChoice(_ mode: TravelMode) -> RouteLegChoice {
        RouteLegChoice(mode: mode, speedMPH: mode.clampedSpeedMPH(session.usualSpeedMPH(for: mode)))
    }

    private var movement: MapsImportMovement {
        MapsImportMovement(standard: usualChoice(mode), overrides: separateLegs ? overrides : [:],
                           smoothMovement: session.smoothMovement)
    }

    private func leg(to index: Int, in link: MapsDirectionsLink) -> some View {
        let choice = movement.choice(to: index)
        let title = "\(role(index - 1, in: link)) → \(role(index, in: link))"
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                expandedLeg = expandedLeg == index ? nil : index
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: choice.mode.icon).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.caption).foregroundStyle(.secondary)
                        Text("\(choice.mode.title) · \(preferences.speedUnit.formatted(mph: choice.speedMPH))")
                    }
                    Spacer()
                    Image(systemName: expandedLeg == index ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("maps.leg.\(index)")
            if expandedLeg == index {
                Picker("Travel mode", selection: Binding(get: { movement.choice(to: index).mode }, set: { newMode in
                    if newMode != choice.mode { overrides[index] = usualChoice(newMode) }
                })) {
                    ForEach(TravelMode.allCases) { item in
                        Label(item.title, systemImage: item.icon).tag(item)
                    }
                }.pickerStyle(.menu).accessibilityIdentifier("maps.mode.\(index)")
                TargetSpeedControl(mph: Binding(get: { movement.choice(to: index).speedMPH }, set: { speed in
                    overrides[index] = RouteLegChoice(mode: choice.mode, speedMPH: choice.mode.clampedSpeedMPH(speed))
                }), mode: choice.mode)
            }
        }
    }

    @ViewBuilder
    private func itinerary(_ link: MapsDirectionsLink) -> some View {
        let indices = link.places.indices
        let places = indices.compactMap { selected[$0] }
        let ready = places.count == indices.count && places.allSatisfy { RoutePoint($0.coordinate).isValid }
        let next = indices.first { selected[$0] == nil }
        let replacing = planner.destination != nil || !planner.waypoints.isEmpty
        Section {
            if !separateLegs && next == nil {
                Picker("Mode", selection: $mode) {
                    ForEach([TravelMode.drive, .walk, .cycle]) { item in Text(item.title).tag(item) }
                }.pickerStyle(.segmented)
            }
            if indices.count > 2 && next == nil {
                Toggle("Mode & speed per leg", isOn: $separateLegs)
                    .accessibilityIdentifier("maps.separateLegs")
                    .onChange(of: separateLegs) { _, _ in expandedLeg = nil }
            }
            if !places.isEmpty {
                Map {
                    ForEach(indices, id: \.self) { i in
                        if let place = selected[i] {
                            Marker(role(i, in: link), coordinate: place.coordinate)
                        }
                    }
                }
                .id(places.map { RoutePoint($0.coordinate) }.flatMap { [$0.latitude, $0.longitude] })
                .frame(height: ready ? 160 : 210).clipShape(RoundedRectangle(cornerRadius: 16))
            }
            ForEach(indices, id: \.self) { i in
                let title = role(i, in: link)
                let search = query(link.places[i])
                NavigationLink {
                    RoutePlaceSearchSheet(title: title, importQuery: search, allowsDeviceOrigin: i == 0) { place in
                        selected[i] = place
                    }.environment(\.elsepinEditorEmbedded, true)
                } label: {
                    if i == next {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(i == 0 ? "Choose a start" : "Choose \(title.lowercased())", systemImage: "magnifyingglass")
                                .font(.body.weight(.semibold))
                            if !search.isEmpty { Text(search).font(.subheadline).lineLimit(2) }
                        }
                        .foregroundStyle(ElsepinTheme.accent)
                        .padding(.horizontal, 14).padding(.vertical, 13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ElsepinTheme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.caption).foregroundStyle(.secondary)
                            Text(locationLabel(i, link: link)).lineLimit(2)
                            if selected[i] == nil {
                                Text("Choose a match").font(.subheadline).foregroundStyle(ElsepinTheme.accent)
                            }
                        }.frame(minHeight: 44)
                    }
                }.accessibilityIdentifier("maps.place.\(i)")
                if separateLegs && i > 0 {
                    leg(to: i, in: link)
                }
            }
        }.elsepinSettingsRows()

        Section {
            if ready {
                Button {
                    guard library.isCurrentWorkspace, !session.isBusy, session.journey == nil, !planner.isLoading else { return }
                    if let accept { accept(.route(places, movement)) }
                    else {
                        planner.importDirections(places, movement: movement)
                        dismiss()
                    }
                } label: {
                    Text(replacing ? "Replace current plan" : "Build route")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ElsepinActionStyle(kind: .primary))
                .disabled(!library.isCurrentWorkspace || session.isBusy || session.journey != nil || planner.isLoading)
                .accessibilityIdentifier("maps.build")
            }
            if link.isSinglePlace, let accept, let pin = selected[1] {
                Button { accept(.pin(pin)) } label: {
                    Label("Show on map", systemImage: "map").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(ElsepinActionStyle(kind: .secondary)).accessibilityIdentifier("maps.previewPin")
            }
            if incoming == nil { Button("Use another link") { review = nil; selected = [:] } }
        } footer: {
            if ready {
                Text("Apple Maps may change roads or toll options. You’ll review before starting.")
            }
        }.elsepinSettingsRows()
    }
}
