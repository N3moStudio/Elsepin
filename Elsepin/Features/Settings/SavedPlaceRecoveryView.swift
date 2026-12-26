import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct SavedPlaceRecoveryView: View {
    @EnvironmentObject private var session: SpoofSession
    @State private var message: String?
    @State private var confirmation: RecoveryAction?
    @State private var exporting = false
    @State private var document = SavedPlaceRecoveryDocument()

    var body: some View {
        List {
            if let message {
                Section { Text(message).font(.footnote).textSelection(.enabled) }
                    .elsepinSettingsRows()
            }
            savedPlaces
            recentPlaces
        }
        .elsepinSettingsScreen()
        .loggedNavigationTitle("Saved place recovery")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Elsepin-Saved-Place-Recovery.json") { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .alert(confirmation?.title ?? "Recovery action", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        )) {
            if let confirmation {
                if confirmation.isDestructive {
                    Button(confirmation.buttonTitle, role: .destructive) { perform(confirmation) }
                } else {
                    Button(confirmation.buttonTitle) { perform(confirmation) }
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(confirmation?.detail ?? "")
        }
    }

    @ViewBuilder private var savedPlaces: some View {
        if session.savedPinRecoveryCount > 0 {
            let multiple = session.savedPinRecoveryCount > 1
            Section {
                Button("Export saved-place recovery copies") {
                    if let data = session.savedPinRecoveryExport { document.data = data; exporting = true }
                }.accessibilityIdentifier("recovery.export")
                if let copy = session.savedPinRecovery {
                    placeRows(copy.places)
                    Button("Restore saved places") { confirmation = .restoreSaved(copy) }
                        .frame(minHeight: 44)
                } else {
                    Text("These saved places can’t be restored. You can still export the original data.")
                        .elsepinSupportingText(.footnote)
                }
                Button(multiple ? "Discard all saved-place recovery copies" : "Discard saved-place recovery copy",
                       role: .destructive) {
                    confirmation = .discardSaved(AppDataWorkspace.shared.context.generation, multiple: multiple)
                }
                .tint(ElsepinTheme.danger)
                .frame(minHeight: 44)
            } header: {
                Text("Saved places")
            } footer: {
                Text("Discard removes all saved-place recovery copies and any unreadable original. Your readable saved places stay unchanged.")
            }.elsepinSettingsRows()
        }
    }

    @ViewBuilder private var recentPlaces: some View {
        if session.recentPinRecoveryCount > 0 {
            let multiple = session.recentPinRecoveryCount > 1
            Section {
                Button("Export recent-location recovery copies") {
                    if let data = session.recentPinRecoveryExport { document.data = data; exporting = true }
                }
                if let copy = session.recentPinRecovery {
                    placeRows(copy.places)
                    if session.preferences.saveRecentLocations {
                        if copy.places.isEmpty {
                            Text("No locations in this copy meet your history limits. Your current history stays unchanged.")
                                .elsepinSupportingText(.footnote)
                        } else {
                            Button("Restore recent locations") { confirmation = .restoreRecent(copy) }
                                .frame(minHeight: 44)
                        }
                    } else {
                        Text("Recent locations are turned off in Privacy, so restoring is unavailable. Turn that setting on first if you want to keep them.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("The preserved recent-location copy could not be read. Current recent locations are unchanged.")
                        .elsepinSupportingText(.footnote)
                }
                Button(multiple ? "Discard all recent-location recovery copies" : "Discard recent-location recovery copy",
                       role: .destructive) {
                    confirmation = .discardRecent(AppDataWorkspace.shared.context.generation, multiple: multiple)
                }
                .tint(ElsepinTheme.danger)
                .frame(minHeight: 44)
            } header: {
                Text("Recent locations")
            } footer: {
                Text("Recent locations stay on this device and are excluded from backups. Discard removes all recent-location recovery copies and any unreadable original.")
            }.elsepinSettingsRows()
        }
    }

    private func placeRows(_ places: [SavedPlace]) -> some View {
        ForEach(Array(places.enumerated()), id: \.offset) { entry in
            let place = entry.element
            VStack(alignment: .leading, spacing: 4) {
                Text(place.displayName)
                Text(verbatim: String(format: "%.5f, %.5f", place.latitude, place.longitude))
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(minHeight: 44)
        }
    }

    private func perform(_ action: RecoveryAction) {
        switch action {
        case .restoreSaved(let copy):
            message = session.restoreSavedPinRecovery(copy)
                ? "Saved places restored from the recovery copy."
                : "Couldn’t restore the selected copy. Review the available copies and try again."
        case .restoreRecent(let copy):
            message = session.restoreRecentPinRecovery(copy)
                ? "Recent locations restored using your history limits. The full recovery copy is still available to export."
                : "Couldn’t restore the selected copy. Review the available copies and your Privacy settings."
        case .discardSaved(let workspace, let multiple):
            guard AppDataWorkspace.shared.context.generation == workspace else { return }
            session.discardSavedPinRecovery()
            message = multiple ? "All saved-place recovery copies discarded. Your current library is unchanged."
                               : "Saved-place recovery copy discarded. Your current library is unchanged."
        case .discardRecent(let workspace, let multiple):
            guard AppDataWorkspace.shared.context.generation == workspace else { return }
            session.discardRecentPinRecovery()
            message = multiple ? "All recent-location recovery copies discarded. Current recent locations are unchanged."
                               : "Recent-location recovery copy discarded. Current recent locations are unchanged."
        }
    }
}

private enum RecoveryAction {
    case restoreSaved(SavedPlace.Recovery), restoreRecent(SavedPlace.Recovery)
    case discardSaved(UUID, multiple: Bool), discardRecent(UUID, multiple: Bool)

    var title: String {
        switch self {
        case .restoreSaved, .restoreRecent: return "Restore from recovery copy?"
        case .discardSaved(_, true): return "Discard all saved-place recovery copies?"
        case .discardRecent(_, true): return "Discard all recent-location recovery copies?"
        case .discardSaved(_, false), .discardRecent(_, false): return "Discard recovery copy?"
        }
    }

    var buttonTitle: String {
        switch self {
        case .restoreSaved, .restoreRecent: return "Restore"
        case .discardSaved, .discardRecent: return "Discard"
        }
    }

    var detail: String {
        switch self {
        case .restoreSaved:
            return "This replaces the current saved-place library with the readable copy. Other recovery copies stay available to export."
        case .restoreRecent:
            return "This replaces recent locations using your current history limits. The full recovery copy stays available to export."
        case .discardSaved:
            return "This removes all saved-place recovery copies and any unreadable original. Readable saved places stay unchanged. Export a copy first if you want to keep it."
        case .discardRecent:
            return "This removes all recent-location recovery copies and any unreadable original. Readable recent locations stay unchanged."
        }
    }

    var isDestructive: Bool {
        switch self {
        case .discardSaved, .discardRecent: return true
        case .restoreSaved, .restoreRecent: return false
        }
    }
}

private struct SavedPlaceRecoveryDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()
    init() {}
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
