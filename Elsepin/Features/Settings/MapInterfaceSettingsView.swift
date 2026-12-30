import SwiftUI

struct MapInterfaceSettingsView: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var expandedGroups: Set<MapControlGroup> = []
    @State private var help: OptionalMapControl?
    @State private var namingPreset = false
    @State private var renamingPreset = false
    @State private var presetName = ""
    @State private var confirmingDelete = false

    private var layout: MapInterfacePreferences { preferences.mapInterface }
    private var isCustom: Bool { layout.selection.id != MapLayoutPreset.minimal.id }

    var body: some View {
        List {
            Section {
                Toggle("Minimize UI", isOn: $preferences.mapInterface.isMinimized)
                    .accessibilityIdentifier("mapInterface.enabled")
                Picker("Layout preset", selection: $preferences.mapInterface.selectedID) {
                    Text(MapLayoutPreset.minimal.name).tag(MapLayoutPreset.minimal.id)
                    ForEach(layout.presets) { preset in Text(preset.name).tag(preset.id) }
                }
                .accessibilityIdentifier("mapInterface.preset")
                Button("New preset", systemImage: "plus") {
                    renamingPreset = false
                    presetName = ""
                    namingPreset = true
                }.accessibilityIdentifier("mapInterface.newPreset")
                if isCustom {
                    Button("Rename preset", systemImage: "pencil") {
                        renamingPreset = true
                        presetName = layout.selection.name
                        namingPreset = true
                    }.accessibilityIdentifier("mapInterface.renamePreset")
                    Button("Delete preset", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }.accessibilityIdentifier("mapInterface.deletePreset")
                }
            }.elsepinSettingsRows()

            Section {
                ForEach(MapControlGroup.allCases) { group in
                    DisclosureGroup(isExpanded: expansion(for: group)) {
                        ForEach(group.controls) { control in
                            HStack(spacing: 8) {
                                Toggle(control.title, isOn: option(for: control))
                                    .accessibilityIdentifier("mapInterface.option.\(control.rawValue)")
                                Button { help = control } label: {
                                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("About \(control.title)")
                                .accessibilityIdentifier("mapInterface.help.\(control.rawValue)")
                            }
                        }
                    } label: {
                        Text(group.rawValue)
                            .accessibilityIdentifier("mapInterface.group.\(group)")
                    }
                }
            } header: {
                Text("Map controls")
            }.elsepinSettingsRows()

        }
        .elsepinSettingsScreen()
        // A rightward switch drag must not pop this list back to Settings.
        .background { EdgeBackNavigationPolicy(restoreOnExit: true).allowsHitTesting(false) }
        .loggedNavigationTitle("Minimize UI")
        .navigationBarTitleDisplayMode(.inline)
        .alert(help?.title ?? "", isPresented: Binding(get: { help != nil }, set: { if !$0 { help = nil } })) {
            Button("OK", role: .cancel) { help = nil }
        } message: { Text(help?.help ?? "") }
        .loggedAlert(renamingPreset ? "Rename preset" : "New preset", isPresented: $namingPreset) {
            TextField("Preset name", text: $presetName)
                .accessibilityIdentifier("mapInterface.presetName")
            Button(renamingPreset ? "Save" : "Create") {
                if renamingPreset { preferences.mapInterface.renameSelection(presetName) }
                else { preferences.mapInterface.addPreset(named: presetName) }
            }.disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .loggedAlert("Delete \(layout.selection.name)?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { preferences.mapInterface.deleteSelection() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Minimal will become the selected preset.")
        }
    }

    private func expansion(for group: MapControlGroup) -> Binding<Bool> {
        Binding(get: { expandedGroups.contains(group) }, set: { expanded in
            if expanded { expandedGroups.insert(group) }
            else { expandedGroups.remove(group) }
        })
    }

    private func option(for control: OptionalMapControl) -> Binding<Bool> {
        Binding(get: { layout.selection.controls.contains(control.rawValue) }, set: {
            preferences.mapInterface.set(control, visible: $0)
        })
    }
}
