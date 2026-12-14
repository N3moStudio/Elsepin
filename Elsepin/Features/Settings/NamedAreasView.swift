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
            if !favoritesOnly && areas.isEmpty {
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
    @State private var editingCorners = false
    @State private var confirmDiscard = false
    @State private var error: String?
    @State private var cameraRequest: SketchCameraRequest?
    @State private var expandedMap = false
    private var otherAreas: [NamedArea] { session.namedAreas.filter { $0.id != draft.id } }
    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Area name, like School", text: $draft.name).textFieldStyle(.roundedBorder)
                    NameLimitCaption(text: draft.name, existing: draft.originalName, limit: .area)
                }.padding(.horizontal)
                Text("Map").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                Text("Tap corners around the edge. Use two fingers to move or zoom. Add at least 3 corners without crossing the outline.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal)
                MapLocationSearch(center: draft.viewport.camera?.centerCoordinate ?? draft.center) { coordinate in
                    cameraRequest = SketchCameraRequest(center: coordinate)
                }.padding(.horizontal)
                // Don't keep two live maps rendering behind the full-screen editor.
                Group {
                    if expandedMap { Color.clear }
                    else { drawingMap }
                }
                .frame(height: 380).clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .bottomTrailing) {
                    Button { cameraRequest = nil; expandedMap = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44).background(ElsepinCanvas()).clipShape(Circle())
                    }.accessibilityLabel("Expand area map").padding(10)
                }.padding(.horizontal)
                Text("Saved areas are outlined in gray. Separate areas may use the same name; borders can touch without overlapping.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                if let error { Text(error).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn).padding(.horizontal) }
                cornerControls
                HStack {
                    Button("Edit corners") { editingCorners = true }.frame(minHeight: 44).disabled(draft.points.count < 3)
                    Spacer()
                    Text("\(draft.points.count) corners").font(.caption).foregroundStyle(.secondary)
                }.buttonStyle(.borderless).padding(.horizontal)
                Text("Drawing an area doesn’t change your spoofed location.").font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical)
            }
            .sheet(isPresented: $editingCorners) {
                PathEditorSheet(title: "Edit area", points: draft.points, area: true, referenceAreas: otherAreas) { edited in
                    var area = draft.area; area.points = edited
                    if let conflict = area.conflictingArea(in: otherAreas) { return NamedArea.overlapMessage(conflict.name) }
                    draft.points = edited; return nil
                }
            }
            .fullScreenCover(isPresented: $expandedMap, onDismiss: { cameraRequest = nil }) {
                NavigationStack {
                    drawingMap
                        .safeAreaInset(edge: .top, spacing: 0) {
                            MapLocationSearch(center: draft.viewport.camera?.centerCoordinate ?? draft.center) { coordinate in
                                cameraRequest = SketchCameraRequest(center: coordinate)
                            }.padding(12).background(ElsepinCanvas())
                        }
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            VStack(spacing: 0) {
                                Text("Tap to add a corner · Two fingers to move or zoom")
                                    .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                                cornerControls
                            }.background(ElsepinCanvas())
                        }
                        .loggedNavigationTitle("Draw area").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { cameraRequest = nil; expandedMap = false }
                            }
                        }
                        .elsepinScreen()
                }
            }
            .elsepinScreen().loggedNavigationTitle("Name an area").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if draft.points.isEmpty && draft.name.isEmpty { dismiss() } else { confirmDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let conflict = draft.area.conflictingArea(in: otherAreas),
                           session.namedAreas.first(where: { $0.id == draft.id })?.points != draft.points {
                            error = NamedArea.overlapMessage(conflict.name)
                        } else if onSave(draft.area) { dismiss() }
                        else { error = session.lastError ?? "This area could not be saved. Try again." }
                    }.disabled(!draft.area.isValid || !draft.canSaveName)
                }
            }
        }
        .interactiveDismissDisabled()
        .onChange(of: draft.points) { _, _ in error = nil }
        .confirmationDialog("Discard this area edit?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep drawing", role: .cancel) { }
        }
    }

    private var drawingMap: some View {
        SketchMapView(points: draft.points, outline: .area, referenceAreas: otherAreas,
                      initialCamera: draft.viewport.camera, initialCenter: draft.center,
                      cameraRequest: cameraRequest, onPoint: { coordinate in
            guard draft.points.count < 200 else { return }
            let point = RoutePoint(coordinate)
            if point.isValid, draft.points.last.map({ $0.distance(to: point) > 0.2 }) ?? true {
                draft.points.append(point)
            }
        }, onCameraChanged: { draft.viewport.camera = $0.copy() as? MKMapCamera })
    }

    private var cornerControls: some View {
        HStack(spacing: 16) {
            Button { draft.undoCorner() } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.disabled(!draft.canUndo).accessibilityLabel("Undo corner")
            Button { draft.redoCorner() } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.disabled(!draft.canRedo).accessibilityLabel("Redo corner")
        }.buttonStyle(.borderless).padding(.horizontal)
    }
}
