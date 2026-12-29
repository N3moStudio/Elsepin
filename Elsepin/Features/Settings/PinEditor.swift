import MapKit
import SwiftUI
import UIKit

@MainActor final class PinDraft: ObservableObject, Identifiable {
    let id = UUID()
    let existing: SavedPlace?
    let center: CLLocationCoordinate2D?
    let hasFixedLocation: Bool
    let workspaceGeneration = AppDataWorkspace.shared.context.generation
    @Published var name: String
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var favorite: Bool
    @Published var symbol: SavedPlaceSymbol
    @Published var tint: SavedPlaceTint
    @Published var emoji: String
    @Published var usesCustomEmoji: Bool
    init(place: SavedPlace?, center: CLLocationCoordinate2D?, selectedCoordinate: CLLocationCoordinate2D? = nil) {
        hasFixedLocation = selectedCoordinate != nil
        existing = place; self.center = center; name = place?.name ?? ""
        // Merely centering the map must not create a selected pin.
        coordinate = place?.coordinate ?? selectedCoordinate
        favorite = place?.isFavorite ?? false; symbol = place?.symbol ?? .pin; tint = place?.tint ?? .mint
        emoji = place?.emoji ?? ""
        usesCustomEmoji = place?.emoji != nil
    }
    var canSave: Bool {
        guard let coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return false }
        // A legacy name over the cap stays valid until it is explicitly replaced.
        return NameLimit.pin.acceptsSave(name, replacing: existing?.name) &&
            (!usesCustomEmoji || PinAppearance.isSingleEmoji(emoji))
    }
}

struct PinEditor: View {
    /// A compact naming card over the map, not a full-screen sheet. On the
    /// 874-point test phone this is about a quarter of the screen. Shorter
    /// phones scroll the contents; accessibility text uses the full sheet.
    static let quickHeight: CGFloat = 230
    // Sheet scaling can reduce a 44 pt action to 42.4 pt on screen.
    // Borrow the extra space from the insets so the card stays compact.
    private static let quickActionSize: CGFloat = 48
    @ObservedObject var draft: PinDraft
    let centered: Bool
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var position: MapCameraPosition = .automatic
    @State private var savedPinViewport = SavedPinMapViewport()
    @State private var visiblePins: [SavedPlace] = []
    @State private var mapSize = CGSize.zero
    @State private var search = false
    @State private var expanded = false
    @State private var retainedCamera: MapCamera?
    @State private var error: String?
    @State private var saving = false
    /// One presentation rule for every Save pin entry path: a fixed coordinate
    /// is a compact card; the Library location editor stays a full sheet.
    @ViewBuilder static func presented(_ draft: PinDraft) -> some View {
        if draft.hasFixedLocation {
            PinEditor(draft: draft, centered: true)
        } else {
            PinEditor(draft: draft, centered: false).presentationDetents([.large])
        }
    }
    init(draft: PinDraft, centered: Bool = false) {
        self.draft = draft
        self.centered = centered
        let location = draft.coordinate ?? draft.center
        _position = State(initialValue: location.map {
            .region(MKCoordinateRegion(center: $0, latitudinalMeters: 600, longitudinalMeters: 600))
        } ?? .automatic)
    }
    private var needsLoadedRouteNames: Bool {
        guard let existing = draft.existing, let coordinate = draft.coordinate else { return false }
        return existing.name != draft.name && RoutePoint(existing.coordinate) == RoutePoint(coordinate)
    }
    private var canSave: Bool {
        draft.canSave && (!needsLoadedRouteNames || (library.isReady && library.isCurrentWorkspace))
    }
    var body: some View {
        if centered, draft.hasFixedLocation, let coordinate = draft.coordinate {
            // A small naming card over the map. The fixed height keeps the map
            // visible; the content scrolls for the keyboard and for larger text.
            // Accessibility text uses the full sheet so no control is clipped.
            ScrollView {
                namingPanel(for: coordinate)
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                    .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pin.card")
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(Self.quickHeight)])
            .presentationContentInteraction(.scrolls)
            .presentationDragIndicator(.visible)
            .presentationBackground(ElsepinPalette.color(.surface, style: preferences.visualStyle))
        } else {
            editor
        }
    }

    private func namingPanel(for coordinate: CLLocationCoordinate2D) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.medium))
                        .frame(width: Self.quickActionSize, height: Self.quickActionSize).contentShape(Rectangle())
                }
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier("pin.cancel")
                Spacer()
                Button(action: save) {
                    Image(systemName: "checkmark").font(.body.bold())
                        .foregroundStyle(ElsepinTheme.onAccent)
                        .frame(width: 34, height: 34)
                        .background(ElsepinTheme.accent, in: Circle())
                        .frame(width: Self.quickActionSize, height: Self.quickActionSize).contentShape(Rectangle())
                }
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.4)
                .accessibilityLabel("Save")
                .accessibilityIdentifier("pin.save")
            }
            .buttonStyle(.plain)
            .overlay {
                Text(draft.existing == nil ? "Save pin" : "Edit pin")
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, -8)
            HStack(spacing: 10) {
                Image(systemName: "mappin").font(.body.weight(.semibold))
                    .foregroundStyle(ElsepinTheme.accent).accessibilityHidden(true)
                TextField("Pin name", text: $draft.name)
                    .font(.body.weight(.medium)).textFieldStyle(.plain)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            NameLimitCaption(text: draft.name, existing: draft.existing?.name)
            if preferences.mapInterface.showCoordinates {
                Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
                    .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("pin.coordinates")
            }
            Button { draft.favorite.toggle() } label: {
                Label(draft.favorite ? "In Favorites" : "Add to Favorites",
                      systemImage: draft.favorite ? "star.fill" : "star")
                    .font(.body.weight(.medium)).foregroundStyle(ElsepinTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: Self.quickActionSize, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(draft.favorite ? "1" : "0")
            .accessibilityIdentifier("pin.favorite")
            if let error { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pin.quickEditor")
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Pin name", text: $draft.name)
                    NameLimitCaption(text: draft.name, existing: draft.existing?.name)
                    Toggle("Add to Favorites", isOn: $draft.favorite)
                }
                if draft.hasFixedLocation, let point = draft.coordinate {
                    if session.address(at: point) != nil || preferences.mapInterface.showCoordinates {
                        Section("Location") {
                            if let address = session.address(at: point) { Text(address) }
                            if preferences.mapInterface.showCoordinates {
                                Text(String(format: "%.5f, %.5f", point.latitude, point.longitude))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Section {
                        HStack {
                            Button("Search for a location", systemImage: "magnifyingglass") { search = true }
                                .frame(minHeight: 44)
                            Spacer()
                            Button("Expand map", systemImage: "arrow.up.left.and.arrow.down.right") {
                                preserveCamera(); expanded = true
                            }.labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        Group {
                            if expanded { Color.clear }
                            else { pinMap }
                        }
                        .frame(height: 380)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text("Tap to place or move the pin. Saving never teleports.")
                    }
                    Section("Pin appearance") {
                        Picker("Symbol", selection: symbolChoice) {
                            ForEach(SavedPlaceSymbol.allCases) { symbol in
                                Label(symbol.title, systemImage: symbol.rawValue).tag(Optional(symbol))
                            }
                            Label("Custom emoji", systemImage: "face.smiling").tag(nil as SavedPlaceSymbol?)
                        }
                        if draft.usesCustomEmoji {
                            SingleEmojiField(text: $draft.emoji)
                                .frame(minHeight: 44)
                        }
                        Picker("Color", selection: $draft.tint) {
                            ForEach(SavedPlaceTint.allCases) { tint in Text(tint.title).tag(tint) }
                        }
                    }
                }
                if needsLoadedRouteNames && (!library.isReady || !library.isCurrentWorkspace) {
                    Section { TripLibraryLoadStatus() }
                }
                if let error { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }
            }.elsepinSettingsScreen().loggedNavigationTitle(draft.existing == nil ? "Save pin" : "Edit pin")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save).disabled(!canSave)
                            .opacity(canSave ? 1 : 0.4)
                    }
                }
                .sheet(isPresented: Binding(get: { search && !expanded }, set: { if !expanded { search = $0 } })) { searchSheet }
                .fullScreenCover(isPresented: $expanded) {
                    NavigationStack {
                        pinMap
                            .safeAreaInset(edge: .top, spacing: 0) {
                                Button("Search for a location", systemImage: "magnifyingglass") { search = true }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity, minHeight: 44).background(ElsepinCanvas())
                            }
                            .navigationTitle("Place pin").navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { preserveCamera(); expanded = false } } }
                            .sheet(isPresented: $search) { searchSheet }
                    }
                }
        }
    }
    private var symbolChoice: Binding<SavedPlaceSymbol?> {
        Binding(get: { draft.usesCustomEmoji ? nil : draft.symbol }, set: { symbol in
            draft.usesCustomEmoji = symbol == nil
            if let symbol { draft.symbol = symbol; draft.emoji = "" }
        })
    }
    private var searchSheet: some View {
        RoutePlaceSearchSheet(title: "Place pin") { place in
            select(place.coordinate)
            // A search suggestion may fill a blank name, never replace a custom one.
            if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.name = place.name }
            center(place.coordinate)
        }
        .dynamicTypeSize(typeSize)
    }
    private var pinMap: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                ForEach(visiblePins) { pin in
                    Marker("", systemImage: pin.symbol.rawValue, coordinate: pin.coordinate).tint(pin.tint.swatch)
                }
                if let coordinate = draft.coordinate {
                    Annotation("", coordinate: coordinate) {
                        Group {
                            if PinAppearance.isSingleEmoji(draft.emoji) { Text(draft.emoji) }
                            else { Image(systemName: draft.symbol.rawValue).foregroundStyle(draft.tint.swatch) }
                        }
                        .font(.title)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Selected pin")
                        .accessibilityIdentifier("pin.editorSelection")
                        .allowsHitTesting(false)
                    }.annotationTitles(.hidden)
                }
            }
            .gesture(MapPinTapGesture(enabled: true, allowPinRetap: true) { coordinate in
                if draft.coordinate == nil, !position.positionedByUser { preserveCamera() }
                select(coordinate)
            })
            .onMapCameraChange(frequency: .onEnd) { context in
                retainedCamera = context.camera
                updateSavedPinViewport(context, proxy: proxy, force: true)
            }
            .onMapCameraChange(frequency: .continuous) { context in
                updateSavedPinViewport(context, proxy: proxy, force: false)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                mapSize = size
                if let rect = savedPinViewport.rect {
                    savedPinViewport.update(rect: rect, size: size) { proxy.convert($0, from: .named("pinEditorMap")) }
                    refreshSavedPins()
                }
            }
            .coordinateSpace(name: "pinEditorMap")
            .onChange(of: session.savedPins) { _, _ in refreshSavedPins() }
        }
    }
    private func updateSavedPinViewport(_ context: MapCameraUpdateContext, proxy: MapProxy, force: Bool) {
        savedPinViewport.update(rect: context.rect, size: mapSize) { proxy.convert($0, from: .named("pinEditorMap")) }
        refreshSavedPins(force: force)
    }
    private func refreshSavedPins(force: Bool = true) {
        guard savedPinViewport.shouldRefresh(maximumMiles: SavedPinVisibility.defaultMiles, force: force) else { return }
        let existingID = draft.existing?.id
        var pins = savedPinViewport.isVisible(maximumMiles: SavedPinVisibility.defaultMiles)
            ? savedPinViewport.visiblePins(session.savedPins) : []
        if let existingID { pins.removeAll { $0.id == existingID } }
        if visiblePins != pins { visiblePins = pins }
    }
    private func center(_ coordinate: CLLocationCoordinate2D) {
        retainedCamera = nil
        position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 600, longitudinalMeters: 600))
    }
    private func preserveCamera() {
        if let retainedCamera { position = .camera(retainedCamera) }
    }
    private func select(_ coordinate: CLLocationCoordinate2D) {
        draft.coordinate = coordinate
    }
    private func save() {
        guard !saving else { return }
        guard draft.canSave, let coordinate = draft.coordinate else { return }
        saving = true
        defer { saving = false }
        guard draft.workspaceGeneration == AppDataWorkspace.shared.context.generation else {
            error = "Your library changed. Close this editor and reopen the pin."; return
        }
        guard !needsLoadedRouteNames || (library.isReady && library.isCurrentWorkspace) else {
            error = "Wait for saved routes to finish loading before renaming this pin."
            return
        }
        if draft.existing == nil, session.savedPin(at: coordinate) != nil {
            error = "A pin was saved here while this editor was open. Reopen it from Library."
            return
        }
        if var existing = draft.existing {
            guard let current = session.savedPin(at: existing.coordinate) else {
                error = "This pin changed or was removed. Close the editor and reopen it."; return
            }
            // An address refresh is independent of the fields in this editor.
            existing.address = current.address
            guard existing == current else {
                error = "This pin changed or was removed. Close the editor and reopen it."; return
            }
        }
        if needsLoadedRouteNames, !library.verifyBeforeLinkedEdit() { return }
        guard session.savePin(name: draft.name, coordinate: coordinate, favorite: draft.favorite,
                              icon: draft.symbol, tint: draft.tint, replaceName: true,
                              emoji: draft.emoji, replacingID: draft.existing?.id) else {
            error = session.lastError ?? "Couldn't save this pin."; return
        }
        if let existing = draft.existing, existing.name != draft.name,
           RoutePoint(existing.coordinate) == RoutePoint(coordinate) {
            library.renameLinkedPlace(existing, to: draft.name)
        }
        DeveloperLogObserver.shared.recordMapEnergy(reason: "pin_saved")
        dismiss()
    }
}

/// A native field lets us reject invalid input before it appears, including paste.
/// Updating a SwiftUI binding alone can leave rejected text in the backing field.
private struct SingleEmojiField: UIViewRepresentable {
    @Binding var text: String
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 17

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = "Choose an emoji"
        field.accessibilityLabel = "Custom emoji"
        field.accessibilityHint = "Use the emoji keyboard to choose one symbol."
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.returnKeyType = .done
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        if field.text != text { field.text = text }
        let descriptor = UIFont.systemFont(ofSize: fontSize).fontDescriptor
        field.font = UIFont(descriptor: descriptor.withDesign(.rounded) ?? descriptor, size: fontSize)
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            guard let accepted = PinAppearance.applyingEmojiEdit(to: textField.text ?? "", range: range, replacement: string) else {
                return false
            }
            textField.text = accepted
            text.wrappedValue = accepted
            return false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}
