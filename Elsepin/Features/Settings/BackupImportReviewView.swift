import SwiftUI

struct BackupImportReviewView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @EnvironmentObject private var planner: RoutePlanner
    @EnvironmentObject private var preferences: SessionPreferences
    let backup: LibraryBackup
    let finished: (String) -> Void
    @Binding var selection: BackupImportSelection
    @State private var confirmation = false
    @State private var confirmedContext: BackupImportContext?
    @State private var message: String?

    private var current: BackupImportContext {
        BackupImportContext(preferences: session.backupPreferences,
            places: session.savedPins.map(\.backupPlace), trips: library.trips, areas: session.namedAreas,
            widgets: backup.widgets == nil ? [] : (try? SavedWidgetStore.load(from: AppDataWorkspace.defaults)))
    }

    var body: some View {
        Group {
            if library.isCurrentWorkspace && (library.isReady || backup.trips.isEmpty) {
                reviewContent
            } else {
                List {
                    Section { TripLibraryLoadStatus() }.elsepinSettingsRows()
                    Section {
                        Button("Cancel import", role: .cancel) { finished("Import canceled. Nothing was changed.") }
                            .frame(minHeight: 44)
                    }.elsepinSettingsRows()
                }
            }
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Review import").navigationBarTitleDisplayMode(.inline)
    }

    private var reviewContent: some View {
        let review = BackupImportReview(backup: backup, current: current)
        let result = Result { try review.plan(selection) }
        let plan = try? result.get()
        let settings = review.changes
        let changedSettings = Set(settings.filter(\.changesValue).map(\.key))
        let available = review.defaultSelection
        let appliedSettings = Dictionary(uniqueKeysWithValues: (plan.map { review.settingChanges(in: $0) } ?? [])
            .map { ($0.key, $0.after) })
        return List {
            Section {
                if let plan {
                    Text(plan.summary)
                        .accessibilityIdentifier("backup.review.summary")
                } else if case .failure(let error) = result {
                    Text(error.localizedDescription).font(.footnote)
                }
            } header: {
                Text("Selected for import")
            }.elsepinSettingsRows()

            if !settings.isEmpty {
                let count = selection.settings.intersection(changedSettings).count
                let status = count == 0 ? "Keep current" : "\(count) selected"
                Section {
                    DisclosureGroup("Settings · \(status)") {
                        selectionButtons(all: changedSettings, values: $selection.settings, name: "settings")
                        ForEach(BackupSettingGroup.allCases) { group in
                            let changes = settings.filter { $0.changesValue && $0.key.group == group }
                            if !changes.isEmpty {
                                Text(group.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(changes) { change in
                                    let after = appliedSettings[change.key] ?? change.after
                                    BackupImportCheckRow(title: change.key.title, detail: "\(change.before) → \(after)",
                                        isSelected: selected(change.key, in: $selection.settings))
                                }
                            }
                        }
                        let unchanged = settings.filter { !$0.changesValue }
                        if !unchanged.isEmpty {
                            DisclosureGroup("Already the same · \(unchanged.count)") {
                                ForEach(unchanged) { change in
                                    BackupImportCheckRow(title: change.key.title, detail: change.before,
                                        isSelected: .constant(false), enabled: false)
                                }
                            }
                        }
                    }
                }.elsepinSettingsRows()
            }
            if !backup.trips.isEmpty || !backup.places.isEmpty || !(backup.areas ?? []).isEmpty {
                Section {
                    if !backup.trips.isEmpty {
                        DisclosureGroup {
                            selectionButtons(all: available.trips, values: $selection.trips, name: "routes")
                            ForEach(backup.trips) { trip in
                                let exists = review.existingTrips.contains(trip.id)
                                BackupImportCheckRow(title: trip.name,
                                    detail: exists ? "Already saved — keep current version" : "Add route · \(trip.points.count) points · \(trip.stops.count) stops\n\(trip.originName) → \(trip.destinationName)",
                                    isSelected: selected(trip.id, in: $selection.trips), enabled: !exists)
                            }
                        } label: {
                            libraryLabel("Routes", count: selection.trips.intersection(available.trips).count)
                        }
                    }
                    if !backup.places.isEmpty {
                        DisclosureGroup {
                            selectionButtons(all: available.places, values: $selection.places, name: "pins")
                            ForEach(backup.places, id: \.id) { place in
                                let exists = review.existingPlaces.contains(place.id)
                                BackupImportCheckRow(title: place.name,
                                    detail: exists ? "Already saved — keep current version" : "\(place.latitude.formatted(.number.precision(.fractionLength(5)))), \(place.longitude.formatted(.number.precision(.fractionLength(5))))",
                                    isSelected: selected(place.id, in: $selection.places), enabled: !exists)
                            }
                        } label: {
                            libraryLabel("Pins", count: selection.places.intersection(available.places).count)
                        }
                    }
                    if let areas = backup.areas, !areas.isEmpty {
                        DisclosureGroup {
                            selectionButtons(all: available.areas, values: $selection.areas, name: "areas")
                            ForEach(areas) { area in
                                let exists = review.existingAreas.contains(area.id)
                                BackupImportCheckRow(title: area.name,
                                    detail: exists ? "Already saved — keep current boundary" : "Add named area · \(area.points.count) boundary points",
                                    isSelected: selected(area.id, in: $selection.areas), enabled: !exists)
                            }
                        } label: {
                            libraryLabel("Named areas", count: selection.areas.intersection(available.areas).count)
                        }
                    }
                }.elsepinSettingsRows()
            }
            if let layouts = backup.widgets, !layouts.isEmpty {
                widgetSection(review)
            }
            Section {
                if let warning = plan?.historyRemovalNotice {
                    Text(warning)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Import selected changes") {
                    confirmedContext = current
                    confirmation = true
                }
                .frame(minHeight: 44)
                .disabled((plan?.count ?? 0) == 0 || plan?.needsStoppedSession(hasSession: session.hasSession, isBusy: session.isBusy) == true)
                .accessibilityIdentifier("backup.review.apply")
                .loggedConfirmationDialog("Apply selected changes?", isPresented: $confirmation, titleVisibility: .visible) {
                    Button("Import selected changes") { apply() }
                        .accessibilityIdentifier("backup.review.confirmApply")
                    Button("Keep reviewing", role: .cancel) { }
                } message: {
                    Text([plan?.summary ?? "No changes selected", plan?.historyRemovalNotice].compactMap { $0 }.joined(separator: "\n\n"))
                }
                Button("Cancel import", role: .cancel) { finished("Import canceled. Nothing was changed.") }
                    .frame(minHeight: 44)
            } footer: {
                if plan?.needsStoppedSession(hasSession: session.hasSession, isBusy: session.isBusy) == true {
                    Text("Stop spoofing before applying settings, or import library items only.")
                }
            }.elsepinSettingsRows()
            if let message { Section { Text(message).font(.footnote) }.elsepinSettingsRows() }
        }
    }

    // A badge on the disclosure itself can push its children into the title row
    // and replace their accessibility values with the group count.
    private func libraryLabel(_ title: LocalizedStringKey, count: Int) -> some View {
        HStack {
            Text(title)
            if count > 0 {
                Spacer()
                Text(count, format: .number).foregroundStyle(.secondary)
            }
        }
    }

    private func widgetSection(_ review: BackupImportReview) -> some View {
        let changes = review.widgetChanges(selection)
        let available = Set(changes.filter { !$0.existing }.map(\.id))
        let count = available.intersection(selection.widgets).count
        return Section {
            if review.current.widgets == nil {
                Text("Saved widgets couldn’t be read. You can still import the other items.")
                if !selection.widgets.isEmpty {
                    Button("Skip widgets") { selection.widgets.removeAll() }.frame(minHeight: 44)
                }
            } else {
                DisclosureGroup("My widgets · \(count) selected") {
                    selectionButtons(all: available, values: $selection.widgets, name: "widgets")
                    ForEach(changes) { change in
                        BackupImportCheckRow(title: change.original.name, detail: widgetDetail(change),
                            isSelected: selected(change.id, in: $selection.widgets), enabled: !change.existing)
                            .accessibilityIdentifier("backup.review.widget.\(change.id.uuidString)")
                    }
                }
            }
        } footer: {
            Text("Widgets use pins and routes already saved or selected above. Other tiles stay empty until you repair them in My widgets.")
        }.elsepinSettingsRows()
    }

    private func widgetDetail(_ change: BackupWidgetChange) -> String {
        if change.existing { return "Already saved · Keep current layout" }
        let layout = change.original
        var lines = ["\(layout.theme.title) · \(layout.arrangement.title)"]
        if change.name != layout.name { lines.insert("Save as “\(change.name)”", at: 0) }
        for (position, target) in zip(layout.arrangement.positions, change.targets) {
            lines.append("\(position) · \(target?.title ?? "Empty")")
        }
        return lines.joined(separator: "\n")
    }

    private func selected<ID: Hashable>(_ id: ID, in values: Binding<Set<ID>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(id) }, set: { flag in
            if flag { values.wrappedValue.insert(id) } else { values.wrappedValue.remove(id) }
        })
    }
    private func selectionButtons<ID: Hashable>(all: Set<ID>, values: Binding<Set<ID>>, name: String) -> some View {
        let selectAll = Button {
            values.wrappedValue = all
        } label: {
            Text("Select all \(name)").frame(minHeight: 44)
        }.disabled(all.isEmpty)
        let selectNone = Button {
            values.wrappedValue = []
        } label: {
            Text("Select none").frame(minHeight: 44)
        }.disabled(values.wrappedValue.isEmpty)
        return ViewThatFits(in: .horizontal) {
            HStack {
                selectAll
                Spacer()
                selectNone
            }
            VStack(alignment: .leading, spacing: 8) {
                selectAll
                selectNone
            }
        }.buttonStyle(.borderless)
    }
    private func apply() {
        guard library.isCurrentWorkspace, !DevModeController.shared.switching else {
            message = "The data workspace changed. Reopen the backup and review it again."; return
        }
        guard library.isReady || backup.trips.isEmpty else {
            message = "Wait for saved routes to finish loading, then review the import again."
            return
        }
        let context = current
        guard context == confirmedContext else {
            message = "Your library or settings changed while reviewing. Check the updated preview and confirm again."
            return
        }
        do {
            let plan = try BackupImportReview(backup: backup, current: context).plan(selection)
            guard !plan.needsStoppedSession(hasSession: session.hasSession, isBusy: session.isBusy) else {
                message = "Stop spoofing before applying changed settings, or uncheck Settings to import only library items."
                return
            }
            guard plan.count > 0 else { return }
            try session.checkLibrarySources(pins: !plan.places.isEmpty, areas: !plan.areas.isEmpty)
            let pins = try session.preparePinImport(plan.places)
            var saveWidgets: (() -> Void)?
            if !plan.widgets.isEmpty {
                guard library.isReady else {
                    message = "Wait for saved routes to finish loading or deselect My widgets."
                    return
                }
                guard var layouts = context.widgets else { throw BackupError.unreadableWidgets }
                var ids = HomeWidgetPublisher.loadPlaceIDs()
                for change in plan.widgets {
                    let restored = change.restored(placeIDs: &ids)
                    guard restored.keys.count == change.targets.count else { throw BackupError.invalid }
                    layouts.append(restored)
                }
                guard let commit = try? SavedWidgetStore.prepareSave(layouts, to: AppDataWorkspace.defaults) else {
                    throw BackupError.widgetCapacity
                }
                saveWidgets = {
                    HomeWidgetPublisher.savePlaceIDs(ids)
                    commit()
                }
            }
            guard try plan.mergeTripsAndAreas(localAreas: context.areas, workspace: AppDataWorkspace.shared.context,
                mergeTrips: library.merge, restoreAreas: session.restoreNamedAreas) else { message = library.error; return }
            try session.importLibraryPlaces(pins, settings: plan.preferences)
            if let settings = plan.preferences { planner.preferWalkingPaths = settings.preferWalkingPaths }
            var result = "Import complete. \(plan.summary)."
            if let saveWidgets {
                saveWidgets()
                if let notice = HomeWidgetPublisher.publish(places: session.savedPins, trips: library.trips) {
                    result += " " + notice
                }
                if plan.widgets.contains(where: { $0.emptyCount > 0 }) {
                    result += " Open Home Screen widgets → My widgets to repair empty tiles."
                }
            }
            if plan.settingKeys.contains(.saveRecentLocations), let warning = session.recentHistoryClearFailure {
                result += " " + warning
            }
            finished(result)
        } catch BackupError.unreadableAreas {
            message = BackupError.unreadableAreas.localizedDescription + " Deselect named areas to import other items."
        } catch BackupError.unreadablePins {
            message = BackupError.unreadablePins.localizedDescription + " Deselect pins to import other items."
        } catch { message = error.localizedDescription }
    }
}

private struct BackupImportCheckRow: View {
    let title: String
    let detail: String
    @Binding var isSelected: Bool
    var enabled = true
    var body: some View {
        Button { isSelected.toggle() } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: enabled && isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(enabled && isSelected ? Color.accentColor : Color.secondary)
                    .font(.title3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityElement(children: .combine)
        .accessibilityValue(enabled ? (isSelected ? "Selected for import" : "Not selected") : "No change")
        .accessibilityHint(enabled ? "Double tap to include or exclude this change." : "Your current item is kept.")
    }
}
