import MapKit
import SwiftUI

struct NamedAreasSection: View {
    var onEdit: (NamedArea?) -> Void
    var favoritesOnly = false
    var onlyArea: NamedArea? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var session: SpoofSession
    @State private var deletingArea: NamedArea?

    var body: some View {
        let areas = onlyArea.map { [$0] } ?? (favoritesOnly ? session.namedAreas.filter { $0.favorite == true } : session.namedAreas)
        return Group {
            if !favoritesOnly && session.areaReadFailed {
                Text("Saved areas couldn’t be read. Your original data was kept.")
                    .elsepinSupportingText().foregroundStyle(ElsepinTheme.statusWarn)
            } else if !favoritesOnly && areas.isEmpty {
                Text("No areas").elsepinSupportingText()
            }
            ForEach(areas) { area in
                HStack {
                    Button { onEdit(area) } label: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize { LibraryItemIcon(kind: .area) }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(area.name).elsepinTitle(.body, fallbackWeight: .semibold).foregroundStyle(.primary)
                                Text("Named area · \(area.points.count) corners").font(.footnote).foregroundStyle(.secondary)
                            }.fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    Menu {
                        Button(area.favorite == true ? "Unfavorite" : "Favorite", systemImage: "star") {
                            var updated = area
                            updated.favorite = area.favorite != true
                            _ = session.replaceNamedAreas(session.namedAreas.map { $0.id == area.id ? updated : $0 })
                        }
                        Button("Edit area", systemImage: "pencil") { onEdit(area) }
                        Button("Delete area", systemImage: "trash", role: .destructive) { deletingArea = area }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(ElsepinTheme.accent).frame(width: 44, height: 44)
                    }.buttonStyle(.borderless).accessibilityLabel("Options for " + area.name)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash") { deletingArea = area }.tint(.red)
                }
                .contextMenu {
                    Button("Delete area", systemImage: "trash", role: .destructive) { deletingArea = area }
                }
            }
        }
        .loggedAlert("Delete area?", isPresented: Binding(get: { deletingArea != nil }, set: { if !$0 { deletingArea = nil } })) {
            Button("Cancel", role: .cancel) { deletingArea = nil }
            if let area = deletingArea {
                Button("Delete area", role: .destructive) {
                    session.deleteNamedArea(area)
                    deletingArea = nil
                }
            }
        } message: {
            Text("\(deletingArea?.name ?? "This area") will move to Recently Deleted.")
        }
    }
}

/// Owned by the screen outside List's reusable sections. Session publications
/// can rebuild rows without replacing the presentation, draft, or camera.
@MainActor final class NamedAreaDraft: ObservableObject, Identifiable {
    let id: UUID
    let favorite: Bool?
    /// The stored label, so an unchanged legacy name can stay in full.
    let originalName: String?
    @Published var name: String
    @Published private var cornerHistory: AreaCornerHistory
    var points: [RoutePoint] {
        get { cornerHistory.points }
        set { cornerHistory.replace(newValue) }
    }
    var canUndo: Bool { cornerHistory.canUndo }
    var canRedo: Bool { cornerHistory.canRedo }
    func undoCorner() { cornerHistory.undo() }
    func redoCorner() { cornerHistory.redo() }
    let center: CLLocationCoordinate2D?
    let viewport = SketchMapViewport()
    init(area: NamedArea?, center: CLLocationCoordinate2D?) {
        id = area?.id ?? UUID()
        favorite = area?.favorite
        originalName = area?.name
        name = area?.name ?? ""
        cornerHistory = AreaCornerHistory(area?.points ?? [])
        self.center = center
    }
    var area: NamedArea {
        NamedArea(id: id, name: NameLimit.normalized(name), points: points, favorite: favorite)
    }
    var canSaveName: Bool { NameLimit.area.acceptsSave(name, replacing: originalName) }
}

struct NamedAreaEditor: View {
    @ObservedObject var draft: NamedAreaDraft
    @EnvironmentObject private var session: SpoofSession
    let onSave: (NamedArea) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceScale) private var scale
    @Environment(\.systemDynamicTypeSize) private var systemSize
    @Environment(\.dynamicTypeSize) private var inheritedSize
    @State private var confirmDiscard = false
    @State private var error: String?
    @State private var cameraRequest: SketchCameraRequest?
    @State private var expandedMap = false
    @State private var selection: Int?
    @State private var inserting = false
    @State private var editingCoordinates = false
    @State private var replacingIndex: Int?
    @State private var latitude = ""
    @State private var longitude = ""
    private var otherAreas: [NamedArea] { session.namedAreas.filter { $0.id != draft.id } }
    private var typeSize: DynamicTypeSize {
        systemSize.map { scale.textSize(relativeTo: $0) } ?? inheritedSize
    }
    private var spacing: CGFloat {
        scale.compactMetric(regular: 12, compact: 10, textSize: typeSize) + scale.extraTextSpacing
    }
    private var selected: Int? {
        guard let selection, draft.points.indices.contains(selection) else { return draft.points.indices.last }
        return selection
    }
    private var instruction: String {
        if inserting, let selected { return "Tap to insert after corner \(selected + 1)." }
        return "Tap to add corners. Hold and drag to move one. Use two fingers to pan or zoom."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Area name, like School", text: $draft.name)
                            .textFieldStyle(.roundedBorder).frame(minHeight: 44)
                        NameLimitCaption(text: draft.name, existing: draft.originalName, limit: .area)
                    }
                    search
                    Text(instruction).elsepinSupportingText(.footnote)
                    // Don't keep two live maps rendering behind the full-screen editor.
                    Group {
                        if expandedMap { Color.clear }
                        else { drawingMap }
                    }
                    .frame(height: scale.compactMetric(regular: 380, compact: 352, step: 12, textSize: typeSize))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(alignment: .bottomTrailing) {
                        Button { cameraRequest = nil; expandedMap = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .frame(width: 44, height: 44).background(ElsepinCanvas()).clipShape(Circle())
                        }.accessibilityLabel("Expand area map").padding(10)
                    }
                    cornerControls(expanded: false)
                    if !otherAreas.isEmpty {
                        Text("Gray outlines are saved areas. Borders may touch without overlapping.")
                            .elsepinSupportingText(.footnote)
                    }
                }.padding(.horizontal).padding(.vertical, spacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .elsepinScreen().loggedNavigationTitle("Name an area").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if draft.points.isEmpty && draft.name.isEmpty { dismiss() }
                        else { confirmDiscard = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    let canSave = draft.area.isValid && draft.canSaveName
                    Button("Save", action: save)
                        .disabled(!canSave)
                        .opacity(canSave ? 1 : 0.4)
                }
            }
        }
        .dynamicTypeSize(typeSize)
        .interactiveDismissDisabled()
        .fullScreenCover(isPresented: $expandedMap, onDismiss: { cameraRequest = nil }) {
            NavigationStack {
                drawingMap
                    .safeAreaInset(edge: .top, spacing: 0) {
                        search.padding(.horizontal).padding(.vertical, spacing).background(ElsepinCanvas())
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        VStack(alignment: .leading, spacing: spacing) {
                            Text(instruction).elsepinSupportingText(.footnote)
                            cornerControls(expanded: true)
                        }.padding(.horizontal).padding(.vertical, spacing).background(ElsepinCanvas())
                    }
                    .loggedNavigationTitle("Draw area").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { cameraRequest = nil; expandedMap = false }
                        }
                    }
                    .elsepinScreen()
            }
            .dynamicTypeSize(typeSize)
        }
        .onChange(of: draft.points) { _, _ in error = nil }
        .confirmationDialog("Discard this area edit?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep drawing", role: .cancel) { }
        }
    }

    private func save() {
        if let conflict = draft.area.conflictingArea(in: otherAreas),
           session.namedAreas.first(where: { $0.id == draft.id })?.points != draft.points {
            error = NamedArea.overlapMessage(conflict.name)
        } else if onSave(draft.area) { dismiss() }
        else { error = session.lastError ?? "This area could not be saved. Try again." }
    }

    private var search: some View {
        MapLocationSearch(center: draft.viewport.camera?.centerCoordinate ?? draft.center) { coordinate in
            cameraRequest = SketchCameraRequest(center: coordinate)
        }
    }

    private var drawingMap: some View {
        AreaSketch(draft: draft, otherAreas: otherAreas, cameraRequest: cameraRequest,
                   selectedIndex: selection, onSelect: { select($0) }, onAdd: insert)
    }

    private func select(_ index: Int?) {
        selection = index
        inserting = false
    }

    private func insert(_ point: RoutePoint) {
        guard point.isValid, draft.points.count < 200 else { return }
        let index = inserting ? (selected.map { $0 + 1 } ?? draft.points.count) : draft.points.count
        guard !draft.points.contains(where: { $0.distance(to: point) <= 0.2 }) else {
            error = "Choose a different spot for this corner."
            return
        }
        draft.points.insert(point, at: index)
        select(index)
    }

    private func cornerControls(expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button { draft.undoCorner(); select(nil) } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                }.disabled(!draft.canUndo).accessibilityLabel("Undo corner")
                Button { draft.redoCorner(); select(nil) } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward").frame(maxWidth: .infinity)
                }.disabled(!draft.canRedo).accessibilityLabel("Redo corner")
                cornerMenu
            }
            .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true))
            if let error {
                Text(error).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            } else if draft.points.count < 3 {
                Text("Add at least 3 corners to outline the area.").elsepinSupportingText(.footnote)
            } else if !NamedArea(name: "Draft", points: draft.points).isValid {
                Text("Keep corners apart and avoid crossing the outline.")
                    .font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            } else if draft.points.count == 200 {
                Text("This area has reached the 200-corner limit.").elsepinSupportingText(.footnote)
            }
        }
        .loggedAlert(replacingIndex == nil ? "Add corner" : "Edit coordinates",
                     isPresented: Binding(get: { expandedMap == expanded && editingCoordinates },
                                          set: { editingCoordinates = $0 })) {
            TextField("Latitude", text: $latitude).keyboardType(.numbersAndPunctuation)
            TextField("Longitude", text: $longitude).keyboardType(.numbersAndPunctuation)
            Button("Cancel", role: .cancel) { }
            Button("Apply", action: applyCoordinates)
        }
    }

    private var cornerMenu: some View {
        Menu {
            if let selected {
                Picker("Select corner", selection: Binding(get: { selected }, set: { select($0) })) {
                    ForEach(draft.points.indices, id: \.self) { index in
                        Text("Corner \(index + 1)").tag(index)
                    }
                }.pickerStyle(.menu)
                Button(inserting ? "Cancel insertion" : "Insert after corner \(selected + 1)", systemImage: "plus") {
                    selection = selected
                    inserting.toggle()
                }.disabled(draft.points.count >= 200)
                Button("Edit coordinates", systemImage: "pencil") { coordinates(for: selected) }
                Button("Delete corner", systemImage: "trash", role: .destructive) {
                    guard draft.points.indices.contains(selected) else { return }
                    draft.points.remove(at: selected)
                    select(nil)
                }
            }
            Button("Add by coordinates", systemImage: "plus.circle") { coordinates(for: nil) }
                .disabled(draft.points.count >= 200)
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44)
                .background(Color.primary.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Corner options")
        .accessibilityValue(selected.map { "Corner \($0 + 1)" } ?? "No selection")
    }

    private func coordinates(for index: Int?) {
        replacingIndex = index
        latitude = index.map { String(draft.points[$0].latitude) } ?? ""
        longitude = index.map { String(draft.points[$0].longitude) } ?? ""
        editingCoordinates = true
    }

    private func applyCoordinates() {
        guard let lat = Double(latitude), let lon = Double(longitude),
              RoutePoint(latitude: lat, longitude: lon).isValid else {
            error = "Enter a latitude from −90 to 90 and longitude from −180 to 180."
            return
        }
        let point = RoutePoint(latitude: lat, longitude: lon)
        if let index = replacingIndex {
            guard draft.points.indices.contains(index) else { return }
            draft.points[index] = point
            select(index)
        } else { insert(point) }
        cameraRequest = SketchCameraRequest(center: point.coordinate)
    }
}

/// Keep touch-by-touch previews local to the map. Saving, validation, history
/// and other editor controls only see the position committed on release.
private struct AreaSketch: View {
    @ObservedObject var draft: NamedAreaDraft
    let otherAreas: [NamedArea]
    let cameraRequest: SketchCameraRequest?
    let selectedIndex: Int?
    let onSelect: (Int) -> Void
    let onAdd: (RoutePoint) -> Void
    @State private var preview: SketchMapView.CornerPreview?

    private var points: [RoutePoint] {
        var points = draft.points
        if let preview, points.indices.contains(preview.index) {
            points[preview.index] = RoutePoint(preview.coordinate)
        }
        return points
    }

    var body: some View {
        SketchMapView(points: points, tool: .corners, outline: .area, referenceAreas: otherAreas,
                      initialCamera: draft.viewport.camera, initialCenter: draft.center,
                      cameraRequest: cameraRequest, selectedIndex: selectedIndex,
                      onPoint: { onAdd(RoutePoint($0)) }, onSelection: onSelect,
                      onMove: { index, coordinate in
                          guard draft.points.indices.contains(index) else { return }
                          draft.points[index] = RoutePoint(coordinate)
                      }, onCornerPreview: { preview = $0 },
                      onCameraChanged: { draft.viewport.camera = $0.copy() as? MKMapCamera })
            .overlay {
                if let preview {
                    GeometryReader { geometry in
                        PinMagnifier(coordinate: preview.coordinate, distance: preview.distance,
                                     heading: preview.heading, style: .standard)
                            .position(position(near: preview.anchor, in: geometry.size))
                    }.allowsHitTesting(false)
                }
            }
    }

    private func position(near point: CGPoint, in size: CGSize) -> CGPoint {
        let x = min(max(74, point.x), size.width - 74)
        let y = point.y >= size.height / 2 ? point.y - 126 : point.y + 126
        return CGPoint(x: x, y: min(max(74, y), size.height - 74))
    }
}
