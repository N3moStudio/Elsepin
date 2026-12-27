import SwiftUI
import WidgetKit

struct MyWidgetsView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var widgets: [SavedWidget] = []
    @State private var workspace: UUID?
    @State private var editor: SavedWidget?
    @State private var deletion: SavedWidget?
    @State private var message: String?
    @State private var showHelp = false

    private var choices: [WidgetLibraryItem] {
        guard library.isReady, library.isCurrentWorkspace else { return [] }
        return HomeWidgetPublisher.choices(places: session.savedPins, trips: library.trips)
    }

    var body: some View {
        let items = choices
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 21) {
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
                        .foregroundStyle(ElsepinTheme.statusWarn)
                }
                if widgets.isEmpty && workspace != nil {
                    intro(items)
                } else {
                    ForEach(widgets) { widget in
                        let missing = library.isReady && widget.slots(in: WidgetLibrary(items: [], availableItems: items)).contains(nil)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 9) {
                                Text(widget.name).font(.headline).lineLimit(1)
                                Spacer(minLength: 0)
                                Button(missing ? "Repair" : "Edit", systemImage: missing ? "wrench" : "pencil") { editor = widget }
                                    .buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true))
                                    .disabled(!library.isReady)
                                    .accessibilityIdentifier(missing ? "myWidget.repair.\(widget.name)" : "myWidget.edit.\(widget.name)")
                                Menu {
                                    Button("Duplicate", systemImage: "plus.square.on.square") {
                                        editor = widget.duplicate(among: widgets)
                                    }.accessibilityIdentifier("myWidget.duplicate")
                                    Button("Delete widget", systemImage: "trash", role: .destructive) {
                                        deletion = widget
                                    }.accessibilityIdentifier("myWidget.delete")
                                } label: {
                                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                                }.accessibilityLabel("Options for \(widget.name)")
                                .accessibilityIdentifier("myWidget.options.\(widget.name)")
                            }
                            SavedWidgetPreview(widget: widget, choices: items, style: preferences.visualStyle)
                                .allowsHitTesting(false).accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(widget.name), \(widget.keys.count) items, \(widget.theme.title)")
                        }
                    }
                    if !widgets.isEmpty { instructions }
                }
            }.padding(.horizontal, 22).padding(.vertical, 12)
        }
        .elsepinSettingsScreen()
        .navigationTitle("My widgets").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("How to add a widget", systemImage: "questionmark.circle") { showHelp = true }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                editor = SavedWidget(theme: HomeWidgetTheme(rawValue: AppDataWorkspace.defaults.string(forKey: HomeWidgetTheme.key) ?? "") ?? .matchApp)
            } label: {
                Label("New widget", systemImage: "plus").frame(maxWidth: .infinity)
            }.buttonStyle(ElsepinActionStyle()).padding(.horizontal, 22).padding(.vertical, 9)
                .background(.bar).accessibilityIdentifier("myWidget.new")
                .disabled(workspace == nil || items.isEmpty)
        }
        .onAppear { load() }
        .onChange(of: AppDataWorkspace.shared.context.generation) {
            editor = nil
            deletion = nil
            load()
        }
        .sheet(item: $editor) { starting in
            SavedWidgetEditor(original: starting, widgets: widgets, choices: items,
                              style: preferences.visualStyle) { edited in
                var next = widgets
                if let i = next.firstIndex(where: { $0.id == edited.id }) { next[i] = edited }
                else { next.append(edited) }
                return persist(next)
            }
        }
        .alert("Add to your Home Screen", isPresented: $showHelp) {
            Button("Done", role: .cancel) {}
        } message: {
            Text("Hold your Home Screen and choose Edit → Add Widget → Elsepin → My widget. Add a medium or large copy. Hold it, tap Edit Widget, then choose your saved widget. Repeat for another layout.")
        }
        .confirmationDialog("Delete this widget?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), titleVisibility: .visible, presenting: deletion) { widget in
            Button("Delete widget", role: .destructive) { _ = persist(widgets.filter { $0.id != widget.id }) }
            Button("Cancel", role: .cancel) {}
        } message: { widget in
            Text("Your pins and routes stay saved. Copies of “\(widget.name)” on your Home Screen will need a new selection.")
        }
    }

    private func intro(_ items: [WidgetLibraryItem]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Your places, your way").font(.title2.bold())
            Text(items.isEmpty ? "Save a pin or route in your Library first." :
                    "Group up to four pins and routes. Give each widget its own layout and colors.")
                .font(.subheadline).foregroundStyle(ElsepinPalette.color(.muted, style: preferences.visualStyle))
            if !items.isEmpty {
                let sample = example(items)
                SavedWidgetPreview(widget: sample, choices: items, style: preferences.visualStyle)
                    .allowsHitTesting(false).accessibilityHidden(true)
                Text("Example using your saved places").font(.caption).foregroundStyle(ElsepinPalette.color(.muted, style: preferences.visualStyle))
            }
            instructions
        }.padding(.top, 12)
    }

    private func example(_ items: [WidgetLibraryItem]) -> SavedWidget {
        var value = SavedWidget(name: "Example", theme: .lagoon)
        if let route = items.first(where: { $0.kind == "trip" }) { value.append(route) }
        for item in items where value.keys.count < 3 { value.append(item) }
        return value
    }

    private var instructions: some View {
        Label("On your Home Screen, add Elsepin → My widget. Hold the widget and choose Edit Widget to pick a saved layout. For an independent copy, duplicate the layout here first.",
              systemImage: "iphone.gen3").font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: preferences.visualStyle))
    }

    private func load() {
        do {
            widgets = try SavedWidgetStore.load(from: AppDataWorkspace.defaults)
            workspace = AppDataWorkspace.shared.context.generation
            message = !HomeWidgetPublisher.available ? HomeWidgetPublisher.unavailableMessage : nil
        } catch {
            widgets = []
            workspace = nil
            message = "Saved widgets couldn’t be read. Your existing layouts are untouched."
        }
    }

    private func persist(_ next: [SavedWidget]) -> Bool {
        guard library.isReady, library.isCurrentWorkspace,
              workspace == AppDataWorkspace.shared.context.generation else { return false }
        do {
            try SavedWidgetStore.save(next, to: AppDataWorkspace.defaults)
            widgets = next
            message = HomeWidgetPublisher.publish(places: session.savedPins, trips: library.trips)
            return true
        } catch {
            message = "Couldn’t save changes to your widgets."
            return false
        }
    }
}

struct SavedWidgetPreview: View {
    let widget: SavedWidget
    let choices: [WidgetLibraryItem]
    let style: ElsepinVisualStyle
    var large = false
    var selected: Int? = nil
    var select: ((Int) -> Void)? = nil

    var body: some View {
        SavedWidgetCard(widget: widget, library: WidgetLibrary(items: [], availableItems: choices), style: style,
                        family: large ? .systemLarge : .systemMedium, selected: selected, select: select)
            .padding(15).frame(maxWidth: 358).frame(height: large ? 344 : 158)
            .background { HomeWidgetSurface(theme: widget.theme, style: style, illustration: widget.keys.count == 1) }
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(.primary.opacity(0.09)))
            .frame(maxWidth: .infinity)
    }
}

private struct SavedWidgetEditor: View {
    let original: SavedWidget
    let widgets: [SavedWidget]
    let choices: [WidgetLibraryItem]
    let style: ElsepinVisualStyle
    let save: (SavedWidget) -> Bool
    @State private var draft: SavedWidget
    @State private var selected: Int?
    @State private var large = false
    @State private var picker: PickerMode?
    @State private var discard = false
    @State private var failed = false
    @FocusState private var editingName: Bool
    @Environment(\.dismiss) private var dismiss

    private struct PickerMode: Identifiable {
        let id = UUID()
        var replace: Int?
    }

    init(original: SavedWidget, widgets: [SavedWidget], choices: [WidgetLibraryItem],
         style: ElsepinVisualStyle, save: @escaping (SavedWidget) -> Bool) {
        self.original = original
        self.widgets = widgets
        self.choices = choices
        self.style = style
        self.save = save
        _draft = State(initialValue: original)
    }

    private var existing: Bool { widgets.contains { $0.id == draft.id } }
    private var slots: [WidgetLibraryItem?] { draft.slots(in: WidgetLibrary(items: [], availableItems: choices)) }
    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameError: String? {
        if name.count > SavedWidget.nameLimit { return "Use \(SavedWidget.nameLimit) characters or fewer." }
        if widgets.contains(where: { $0.id != draft.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return "That name is already in use."
        }
        return nil
    }

    var body: some View {
        let canSave = draft.named(name, among: widgets) != nil && !slots.contains(nil)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    if existing {
                        Text("Saving updates every Home Screen copy using this layout. For separate changes, choose … → Duplicate in My widgets.")
                            .font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                            .accessibilityIdentifier("myWidget.sharedEdits")
                    }
                    if let missing = slots.firstIndex(of: nil) { repair(missing) }
                    if draft.keys.isEmpty {
                        empty
                    } else {
                        preview
                        if draft.keys.count == 2 || draft.keys.count == 3 { layouts }
                    }
                    nameField
                    if !draft.keys.isEmpty { contentEditor }
                    themePicker
                    Text("Each tap opens a preview in Elsepin. Your saved names are visible on the Home Screen.")
                        .font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                }.padding(.horizontal, 21).padding(.vertical, 13)
            }
            .scrollDismissesKeyboard(.interactively)
            .elsepinSettingsScreen()
            .navigationTitle(existing ? "Edit widget" : "New widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if draft != original { discard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let value = draft.named(name, among: widgets) else { return }
                        if save(value) { dismiss() } else { failed = true }
                    }
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.4)
                    .accessibilityIdentifier("myWidget.save")
                }
            }
            .confirmationDialog("Discard changes?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .alert("Couldn’t save this widget", isPresented: $failed) { Button("OK", role: .cancel) {} }
            .sheet(item: $picker) { action in
                WidgetItemPicker(choices: choices, current: draft, replacement: action.replace) { items in
                    editingName = false
                    selected = nil
                    if let index = action.replace, let first = items.first {
                        draft.replace(index, with: first)
                    } else {
                        items.forEach { draft.append($0) }
                    }
                    if name.isEmpty && draft.keys.count == 1, let first = items.first {
                        draft.name = String(first.title.prefix(SavedWidget.nameLimit))
                    }
                }
            }
        }.interactiveDismissDisabled(draft != original)
    }

    @ViewBuilder private func repair(_ index: Int) -> some View {
        let position = draft.arrangement.positions[index]
        let hasChoice = choices.contains { !draft.keys.contains(WidgetPinDestination($0)?.id ?? "") }
        VStack(alignment: .leading, spacing: 6) {
            Label("\(position) tile unavailable", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold)).foregroundStyle(ElsepinTheme.statusWarn)
            if hasChoice {
                Button {
                    editingName = false
                    picker = PickerMode(replace: index)
                } label: {
                    Text("Choose a replacement").frame(maxWidth: .infinity)
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true))
                .accessibilityIdentifier("myWidget.repairSlot.\(index)")
            } else {
                Text(draft.keys.count > 1 ? "Remove the tile below or save another pin or route in Library." :
                     "Save a pin or route in Library, then return here to replace this tile.")
                    .font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: style))
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.2x2").font(.title).foregroundStyle(.secondary)
            Text("Choose pins and routes").font(.headline)
            Text("Pick up to four in the order you want. You can rearrange them here.")
                .font(.subheadline).foregroundStyle(ElsepinPalette.color(.muted, style: style)).multilineTextAlignment(.center)
            addButton
        }.padding(18).background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 24))
    }

    private var preview: some View {
        VStack(spacing: 9) {
            Picker("Preview size", selection: $large) {
                Text("Medium").tag(false)
                Text("Large").tag(true)
            }.pickerStyle(.segmented)
            SavedWidgetPreview(widget: draft, choices: choices, style: style, large: large, selected: selected) { position in
                editingName = false
                if let first = selected {
                    draft.swap(first, position)
                    selected = nil
                } else if slots[position] == nil {
                    picker = PickerMode(replace: position)
                } else { selected = position }
            }
            if draft.keys.count > 1 {
                Label(selected == nil ? "Tap two tiles to swap them." : "Tap a second tile, or tap the same one to cancel.",
                      systemImage: "arrow.left.arrow.right").font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: style))
            }
        }
    }

    private var layouts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.keys.count == 2 ? "Layout" : "Large tile").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(WidgetArrangement.options(for: draft.keys.count)) { layout in
                    let active = draft.arrangement == layout
                    Button {
                        selected = nil
                        draft.arrange(layout)
                    } label: {
                        VStack(spacing: 5) {
                            GeometryReader { box in
                                let rects = layout.frames(in: box.size, gap: 2)
                                ForEach(rects.indices, id: \.self) { i in
                                    let rect = rects[i]
                                    RoundedRectangle(cornerRadius: 2).frame(width: rect.width, height: rect.height)
                                        .offset(x: rect.minX, y: rect.minY)
                                }
                            }.frame(width: 32, height: 19).accessibilityHidden(true)
                            Text(layout.title).font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity).frame(height: 59)
                        .foregroundStyle(active ? ElsepinTheme.onAccent : .primary)
                        .background(active ? ElsepinTheme.accent : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("myWidget.layout.\(layout.rawValue)")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Widget name").font(.subheadline.weight(.semibold))
                Spacer()
                if name.count >= SavedWidget.nameLimit - 5 {
                    Text("\(name.count) / \(SavedWidget.nameLimit)").font(.caption)
                }
            }
            TextField("E.g. Weekend walks", text: $draft.name)
                .focused($editingName).submitLabel(.done).onSubmit { editingName = false }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 15))
                .accessibilityIdentifier("myWidget.name")
            if let nameError { Text(nameError).font(.caption).foregroundStyle(ElsepinTheme.danger) }
        }
    }

    private var contentEditor: some View {
        let items = slots
        return VStack(alignment: .leading, spacing: 6) {
            Text("Shortcuts · \(items.count) of \(SavedWidget.capacity)").font(.subheadline.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    if index > 0 { Divider() }
                    let item = items[index]
                    HStack {
                        Button {
                            editingName = false
                            picker = PickerMode(replace: index)
                        } label: {
                            HStack(spacing: 13) {
                                Image(systemName: item == nil ? "exclamationmark.triangle" :
                                        item?.kind == "trip" ? "point.topleft.down.curvedto.point.bottomright.up" : "mappin")
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item?.title ?? "Choose a replacement").font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text(draft.arrangement.positions[index]).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                            }.frame(minHeight: 58).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("myWidget.replace.\(index)")
                        Button(role: .destructive) {
                            selected = nil
                            draft.remove(index)
                        } label: {
                            Image(systemName: "minus.circle").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Remove \(item?.title ?? "unavailable item") from widget")
                        .accessibilityIdentifier("myWidget.remove.\(index)")
                    }
                }
            }.padding(.leading, 14).padding(.trailing, 4)
                .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 20))
            if items.count < SavedWidget.capacity { addButton }
        }
    }

    private var addButton: some View {
        Button {
            editingName = false
            picker = PickerMode()
        } label: {
            Label("Add pins or routes", systemImage: "plus").frame(maxWidth: .infinity)
        }.buttonStyle(ElsepinActionStyle(kind: draft.keys.isEmpty ? .primary : .secondary))
            .accessibilityIdentifier("myWidget.add")
    }

    private var themePicker: some View {
        NavigationLink {
            WidgetThemeChooser(theme: $draft.theme, style: style, draft: draft, items: choices)
        } label: {
            HStack {
                Label("Widget theme", systemImage: "paintpalette")
                Spacer()
                Text(draft.theme.title).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.medium))
            }.padding(.horizontal, 14).frame(minHeight: 54)
                .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier("myWidget.theme")
    }
}

private struct WidgetItemPicker: View {
    let choices: [WidgetLibraryItem]
    let current: SavedWidget
    let replacement: Int?
    let commit: ([WidgetLibraryItem]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: [WidgetLibraryItem] = []
    @State private var filter = "All"
    @State private var search = ""

    private var results: [WidgetLibraryItem] {
        choices.filter { item in
            (filter == "All" || item.kind == (filter == "Pins" ? "place" : "trip")) &&
            (search.isEmpty || item.title.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(["All", "Pins", "Routes"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented)
                }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    if results.isEmpty { Text("No saved items match.").foregroundStyle(.secondary) }
                    ForEach(results) { item in choice(item) }
                } header: {
                    Text(replacement == nil ? "\(current.keys.count + selected.count) of \(SavedWidget.capacity) shortcuts" : "Choose a replacement")
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen()
            .searchable(text: $search, prompt: "Find a pin or route")
            .navigationTitle(replacement == nil ? "Pins and routes" : "Replace shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if replacement == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            commit(selected)
                            dismiss()
                        }.disabled(selected.isEmpty).accessibilityIdentifier("myWidget.addSelection")
                    }
                }
            }
        }
    }

    private func choice(_ item: WidgetLibraryItem) -> some View {
        let inUse = current.keys.contains(WidgetPinDestination(item)?.id ?? "")
        let index = selected.firstIndex(of: item)
        let full = selected.count + current.keys.count >= SavedWidget.capacity
        return Button {
            if replacement != nil { commit([item]); dismiss() }
            else if let index { selected.remove(at: index) }
            else if !full { selected.append(item) }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: item.kind == "trip" ? "point.topleft.down.curvedto.point.bottomright.up" : "mappin")
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1).font(.body)
                    Text(item.kind == "trip" ? "Route" : "Pin").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if inUse { Text("Added").font(.caption).foregroundStyle(.secondary) }
                else if let index {
                    Text("\(current.keys.count + index + 1)").font(.footnote.bold())
                        .frame(width: 26, height: 26).foregroundStyle(ElsepinTheme.onAccent)
                        .background(ElsepinTheme.accent, in: Circle())
                } else { Image(systemName: replacement == nil ? "circle" : "chevron.right").foregroundStyle(.secondary) }
            }.frame(minHeight: 48).contentShape(Rectangle())
        }
        .disabled(inUse || (replacement == nil && index == nil && full))
        .accessibilityIdentifier("myWidget.item.\(item.title)")
        .accessibilityAddTraits(index != nil ? .isSelected : [])
    }
}
