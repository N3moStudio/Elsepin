import SwiftUI

struct RecentlyDeletedView: View {
    @ObservedObject private var bin = RecentlyDeletedStore.shared
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selecting = false
    @State private var selection = DeletedItemsSelection()
    @State private var deleting: DeletedItemsDeletion?
    @State private var notice: Notice?
    @State private var rowFrames: [UUID: CGRect] = [:]
    @State private var sweep: DeletedItemsSelectionSweep?

    private enum ItemKind: String, CaseIterable {
        case pins = "Pins", routes = "Routes", areas = "Areas"

        init(_ payload: DeletedPayload) {
            switch payload {
            case .place: self = .pins
            case .trip: self = .routes
            case .area: self = .areas
            }
        }

        var symbol: String {
            switch self {
            case .pins: "mappin"
            case .routes: "point.topleft.down.to.point.bottomright.curvepath"
            case .areas: "square.dashed"
            }
        }
    }

    private struct Notice {
        let title: String
        let message: String
    }

    var body: some View {
        let now = Date()
        let grouped = Dictionary(grouping: bin.items.filter { $0.isRetained(at: now) }) { ItemKind($0.payload) }
        let orderedItems = ItemKind.allCases.flatMap { grouped[$0] ?? [] }
        return List {
            ForEach(ItemKind.allCases, id: \.self) { group in
                if let items = grouped[group] {
                    Section {
                        ForEach(items) { item in
                            if selecting { selectionRow(item) }
                            else { itemRow(item) }
                        }
                    } header: {
                        Label(group.rawValue, systemImage: group.symbol)
                            .accessibilityIdentifier("recentlyDeleted.section." + group.rawValue.lowercased())
                    }
                    .elsepinSettingsRows()
                }
            }
            if let error = bin.error {
                Section { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }.elsepinSettingsRows()
            } else if orderedItems.isEmpty {
                Section { Text("Nothing recently deleted").elsepinSupportingText() }.elsepinSettingsRows()
            }
        }
        .gesture(selectionDrag(orderedIDs: orderedItems.map(\.id)))
        .onPreferenceChange(DeletedSelectionFrames.self) { rowFrames = $0 }
        .overlay(alignment: .top) {
#if ELSEPIN_UI_TESTING
            ValidationGestureTraceView()
#endif
        }
        .onDisappear { sweep = nil; rowFrames = [:] }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background { ElsepinCanvas() }
        .listRowSpacing(0)
        .loggedNavigationTitle("Recently Deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if selecting || !orderedItems.isEmpty {
                if selecting {
                    ToolbarItem(placement: .topBarLeading) {
                        let allSelected = selection.ids.count == orderedItems.count
                        Button(allSelected ? "Deselect" : "Select All") {
                            sweep = nil
                            if allSelected { selection.ids.removeAll() }
                            else { selection.selectAll(orderedItems, now: Date()) }
                        }
                        .accessibilityLabel(allSelected ? "Deselect All" : "Select All")
                        .accessibilityIdentifier("recentlyDeleted.selectAll")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Done" : "Select") {
                        sweep = nil
                        selecting.toggle()
                        selection.ids = []
                        rowFrames = [:]
                    }
                    .disabled(!bin.canEdit)
                    .accessibilityIdentifier("recentlyDeleted.select")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting, !orderedItems.isEmpty {
                selectionActions(orderedItems)
            }
        }
        .onAppear { bin.prune() }
        .onChange(of: bin.items) { _, items in
            sweep = nil
            selection.reconcile(with: items, now: Date())
        }
        .loggedAlert(deletionTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) { deleting = nil }
            if let plan = deleting {
                Button("Permanently delete", role: .destructive) {
                    if bin.permanentlyDelete(plan) { selection.ids.subtract(plan.items.map(\.id)) }
                    else if let error = bin.error { notice = Notice(title: "Couldn't delete selection", message: error) }
                    deleting = nil
                }
            }
        } message: {
            Text("This will remove \(deleting?.summary ?? "") from Recently Deleted. You can’t undo this.")
        }
        .loggedAlert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        } message: { Text(notice?.message ?? "") }
    }

    private var deletionTitle: String {
        guard let deleting, deleting.items.count > 1 else { return "Delete this item permanently?" }
        return "Delete \(deleting.items.count) items permanently?"
    }

    private var actionsLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private func itemRow(_ item: DeletedLibraryItem) -> some View {
        HStack {
            itemLabel(item).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            Menu {
                Button("Restore", systemImage: "arrow.uturn.backward") { restore([item]) }
                Button("Delete permanently", systemImage: "trash", role: .destructive) {
                    deleting = DeletedItemsDeletion(items: [item])
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.buttonStyle(.borderless).accessibilityLabel("Options for " + item.payload.name)
        }
        .disabled(!bin.canEdit)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") { deleting = DeletedItemsDeletion(items: [item]) }
                .tint(.red).disabled(!bin.canEdit)
            Button("Restore", systemImage: "arrow.uturn.backward") { restore([item]) }
                .tint(ElsepinTheme.accent).disabled(!bin.canEdit)
        }
    }

    private func selectionActions(_ items: [DeletedLibraryItem]) -> some View {
        let selected = items.filter { selection.ids.contains($0.id) }
        return VStack(spacing: 0) {
            if !selected.isEmpty {
                Text("\(selected.count) selected")
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            actionsLayout {
                restoreButton {
                    sweep = nil
                    restore(selected)
                }
                .accessibilityIdentifier("recentlyDeleted.restoreSelected")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                deleteButton {
                    sweep = nil
                    deleting = selection.review(items, now: Date())
                }
                .accessibilityIdentifier("recentlyDeleted.deleteSelected")
            }
            .disabled(selected.isEmpty || !bin.canEdit)
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(.bar)
    }

    private func restoreButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Restore")
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.borderless)
    }

    private func deleteButton(action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Text("Delete permanently")
                .foregroundStyle(ElsepinTheme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 44, minHeight: 44)
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.borderless)
    }

    private func selectionRow(_ item: DeletedLibraryItem) -> some View {
        HStack(spacing: 4) {
            // Only the circle gutter claims a drag; the item label can scroll the list.
            Button { selection.toggle(item.id) } label: {
                Image(systemName: selection.ids.contains(item.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection.ids.contains(item.id) ? ElsepinTheme.accent : .secondary)
                    .frame(width: 44, height: 52).contentShape(Rectangle())
            }
            Button { selection.toggle(item.id) } label: {
                itemLabel(item).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: DeletedSelectionFrames.self,
                    value: [item.id: geometry.frame(in: .global)])
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(PlaceLabel.readable(item.payload.name)), \(item.payload.kind), expires \(item.expiresAt.formatted(date: .abbreviated, time: .omitted))")
        .accessibilityValue(selection.ids.contains(item.id) ? "Selected" : "Not selected")
        .accessibilityAddTraits(selection.ids.contains(item.id) ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction { selection.toggle(item.id) }
        .accessibilityIdentifier("recentlyDeleted.row." + item.payload.name)
    }

    private func selectionDrag(orderedIDs: [UUID]) -> DeletedSelectionPanGesture {
        DeletedSelectionPanGesture(canBegin: { point in
            selecting && deleting == nil && notice == nil && rowFrames.contains { _, frame in
                CGRect(x: frame.minX, y: frame.minY, width: 44, height: frame.height).contains(point)
            }
        }, onBegan: { point in
            guard let anchor = SelectionRowHitTest.target(y: point.y, frames: rowFrames) else { return }
            sweep = DeletedItemsSelectionSweep(anchor: anchor, orderedIDs: orderedIDs, selectedIDs: selection.ids)
        }, onChanged: { point in
            guard selecting, deleting == nil,
                  let target = SelectionRowHitTest.target(y: point.y, frames: rowFrames),
                  let ids = sweep?.selection(through: target) else { return }
            if ids != selection.ids { selection.ids = ids }
        }, onEnded: { sweep = nil })
    }

    private func itemLabel(_ item: DeletedLibraryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PlaceLabel.readable(item.payload.name)).elsepinTitle(.body, fallbackWeight: .semibold)
                .foregroundStyle(.primary)
            Text("Expires \(item.expiresAt.formatted(date: .abbreviated, time: .omitted))")
                .elsepinSupportingText(.footnote)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func restore(_ items: [DeletedLibraryItem]) {
        guard bin.canEdit, library.isCurrentWorkspace else { return }
        var restoredIDs: Set<UUID> = []
        var failures: [(name: String, message: String)] = []
        for item in items {
            if let error = restoreItem(item) {
                failures.append((PlaceLabel.readable(item.payload.name), error))
            } else {
                restoredIDs.insert(item.id)
            }
        }
        if !restoredIDs.isEmpty, !bin.remove(restoredIDs) {
            let count = restoredIDs.count
            let title = items.count == 1 ? "Restored to your library" : "Restored \(count) of \(items.count)"
            let message = "The restored entries are still in Recently Deleted and can be deleted permanently."
            notice = Notice(title: title, message: message)
            return
        }
        if items.count == 1, let failure = failures.first {
            notice = Notice(title: "Couldn't finish restoring", message: failure.message)
        } else if let firstFailure = failures.first {
            let count = restoredIDs.count
            let title = count == 0 ? "Couldn't finish restoring" : "Restored \(count) of \(items.count)"
            let details = "\(firstFailure.name)\n\(firstFailure.message)"
            let additionalCount = failures.count - 1
            let message = additionalCount > 0 ? details + "\n\n\(additionalCount) more to review." : details
            notice = Notice(title: title, message: message)
        }
    }

    private func restoreItem(_ item: DeletedLibraryItem) -> String? {
        guard item.isRetained(at: Date()), bin.items.contains(item) else {
            bin.prune()
            return "This item has expired or changed. Review Recently Deleted and try again."
        }
        do {
            switch item.payload {
            case .trip(let trip):
                guard !library.trips.contains(where: { $0.id == trip.id }) else { throw RestoreError.exists }
                guard try library.merge([trip]) else { return library.error ?? "This route couldn't be restored." }
            case .place(let place):
                guard !session.savedPins.contains(where: { $0.id == place.id }) else { throw RestoreError.exists }
                guard session.restoreFavorite(place) else { return session.lastError ?? "This pin couldn't be restored." }
            case .area(let area):
                guard !session.namedAreas.contains(where: { $0.id == area.id }) else { throw RestoreError.exists }
                guard session.replaceNamedAreas(session.namedAreas + [area]) else { return session.lastError ?? "This area couldn't be restored." }
            }
            return nil
        } catch { return error.localizedDescription }
    }

    private enum RestoreError: LocalizedError {
        case exists
        var errorDescription: String? { "An item with this identity is already saved. Keep it, or delete it before restoring the older version." }
    }
}

/// A list-level recognizer survives selection-driven cell replacement. Only
/// touches beginning in a measured circle gutter can claim the scrolling pan.
private struct DeletedSelectionPanGesture: UIGestureRecognizerRepresentable {
    var canBegin: (CGPoint) -> Bool
    var onBegan: (CGPoint) -> Void
    var onChanged: (CGPoint) -> Void
    var onEnded: () -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(parent: self) }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.parent = self
    }
    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
#if ELSEPIN_UI_TESTING
        ValidationGestureTrace.record("list pan state \(recognizer.state.rawValue)")
#endif
        switch recognizer.state {
        case .began:
            onBegan(context.coordinator.start)
            onChanged(recognizer.location(in: nil))
        case .changed: onChanged(recognizer.location(in: nil))
        case .ended:
            onChanged(recognizer.location(in: nil)); onEnded()
        case .cancelled, .failed: onEnded()
        default: break
        }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: DeletedSelectionPanGesture
        var start = CGPoint.zero
        init(parent: DeletedSelectionPanGesture) { self.parent = parent }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            start = touch.location(in: nil)
            return parent.canBegin(start)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}

private struct DeletedSelectionFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
