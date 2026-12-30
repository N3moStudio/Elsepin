#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Backup fixtures are simulator tests only")
#endif
import SwiftUI
import UIKit

/// The real exporter and importer own all backup writes/restores. This fixture
/// supplies disposable settings, changes them on request, and observes disk data.
struct ValidationBackupHarness: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var library: TripLibrary
    @StateObject private var planner = RoutePlanner()
    @State private var showing = false
    @State private var started = false
    @State private var snapshot = "{}"
    @State private var sessionRefusedEdit = false
    @State private var sessionRefusedRestore = false

    static var observedExportURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ValidationSettingsExport.json")
    }

    private static var malformedBackupURL: URL {
        observedExportURL.deletingLastPathComponent().appendingPathComponent("Malformed-Validation-Backup.json")
    }

    static func prepareMalformedBackup() throws {
        let file = malformedBackupURL
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"format\":\"Shift library\",\"version\":".utf8).write(to: file, options: .atomic)
    }

    private struct ObservedExport: Decodable {
        let filename: String
        let folder: String
        let text: String
    }

    private func observedExport() throws -> ObservedExport? {
        let url = Self.observedExportURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(ObservedExport.self, from: Data(contentsOf: url))
    }

    private func refresh() {
        do {
            let reloaded = TripLibrary()
            var result: [String: Any] = [
                "settings": try JSONSerialization.jsonObject(with: JSONEncoder().encode(session.backupPreferences)),
                "tripCount": reloaded.trips.count, "pinCount": session.savedPins.count
            ]
            if reloaded.error == nil { result["readableTripCount"] = reloaded.trips.count }
            if ValidationFixture.scenario == "backup-settings" {
                if ProcessInfo.processInfo.arguments.contains("--fresh-local-library-export") {
                    for name in ["Elsepin-Library.json", "Elsepin-Library 2.json"] {
                        let file = URL.documentsDirectory.appendingPathComponent(name)
                        guard FileManager.default.fileExists(atPath: file.path) else { continue }
                        let data = try Data(contentsOf: file)
                        let backup = try LibraryBackup.decode(data)
                        result[name] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(backup.preferences))
                        result[name + ".bytes"] = data.base64EncodedString()
                    }
                }
                let identifier = Bundle.main.bundleIdentifier!
                let active = UserDefaults.standard.persistentDomain(forName: identifier) ?? [:]
                let plist = URL.libraryDirectory.appending(path: "Preferences/\(identifier).plist")
                let bytes = try? Data(contentsOf: plist)
                let disk = bytes.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
                func values(_ domain: [String: Any]) -> [String: Any] {
                    ["speedPresets": domain[UsualSpeedRules.preferenceKey] as? [String: Double] ?? [:],
                     "smoothMovement": domain["locus.smoothMovement"] ?? NSNull(),
                     "pinArchiveBytes": (domain["locus.favorites"] as? Data)?.count ?? 0,
                     "legacyHistoryBytes": (domain["locus.recentRoutes"] as? Data)?.count ?? 0]
                }
                result["defaultsEvidence"] = ["active": values(active), "disk": values(disk ?? [:]),
                    "diskPlistBytes": bytes?.count ?? 0, "processID": ProcessInfo.processInfo.processIdentifier] as [String: Any]
            }
            if ["backup-unreadable-trips", "backup-late-trip-corruption"].contains(ValidationFixture.scenario) {
                result["originalKept"] = try Data(contentsOf: AppDataWorkspace.file("Trips.json")) == ValidationFixture.unreadableTrips
            }
            if let key = ValidationFixture.unreadableListKey {
                let file = URL.documentsDirectory.appendingPathComponent(BackupExportScope.everything.filename)
                let settings = URL.documentsDirectory.appendingPathComponent(BackupExportScope.settings.filename)
                result["originalKept"] = AppDataWorkspace.defaults.data(forKey: key) == ValidationFixture.unreadableList
                result["previousBackup"] = try Data(contentsOf: file).base64EncodedString()
                result["settingsExported"] = try LibraryBackup.decode(Data(contentsOf: settings)).preferences == session.backupPreferences
                result["areaCount"] = session.namedAreas.count
                result["editBlocked"] = sessionRefusedEdit
                result["restoreBlocked"] = sessionRefusedRestore
            }
            if let export = try observedExport() {
                let data = Data(export.text.utf8)
                let backup = try LibraryBackup.decode(data)
                result["export"] = try JSONSerialization.jsonObject(with: data)
                result["valid"] = backup.isValid
                result["file"] = export.filename
                result["folder"] = export.folder
            }
            snapshot = String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self)
        } catch { snapshot = "ERROR: \(error.localizedDescription)" }
    }

    var body: some View {
        NavigationStack {
            List {
                Button("Import and export") { showing = true }
                if let key = ValidationFixture.unreadableListKey {
                    Button("Try saving and restoring") {
                        let fixture = DevModeDataset.make(at: Date()).backup
                        let previous = session.lastError
                        if key == StoredAreas.storageKey, let area = fixture.areas?.first {
                            sessionRefusedEdit = !session.replaceNamedAreas([area])
                            sessionRefusedRestore = !session.restoreDeletedArea(area)
                        } else if let pin = fixture.places.first {
                            sessionRefusedEdit = !session.savePin(name: pin.name, coordinate: pin.savedPlace.coordinate)
                            sessionRefusedRestore = !session.restoreFavorites([pin])
                        }
                        session.lastError = previous
                    }
                }
                if ValidationFixture.scenario == "backup-late-trip-corruption" {
                    Button("Corrupt trips after opening library") {
                        guard library.trips.count == 1 else { snapshot = "ERROR: The initial route did not load"; return }
                        do {
                            try ValidationFixture.unreadableTrips.write(to: AppDataWorkspace.file("Trips.json"), options: .atomic)
                            refresh()
                        } catch { snapshot = "ERROR: \(error.localizedDescription)" }
                    }
                }
                Button("Change disposable settings") {
                    session.setUsualSpeedMPH(6, for: .walk)
                    session.setUsualSpeedMPH(1, for: .drive)
                    session.smoothMovement = false
                    preferences.mapPinSize = 22
                    preferences.showSavedPinsOnMap = false
                    refresh()
                }
                Button("Read settings and export") { refresh() }
                Button("Copy exported backup text") {
                    do {
                        guard let export = try observedExport() else { snapshot = "ERROR: No actual export to copy"; return }
                        UIPasteboard.general.string = export.text
                    } catch { snapshot = "ERROR: \(error.localizedDescription)" }
                }
                if ValidationFixture.scenario == "backup-settings" {
                    ValidationFixtureExporter(files: [Self.malformedBackupURL])
                }
                Text(snapshot).font(.system(size: 7)).lineLimit(1)
                    .accessibilityIdentifier("validation.backupSnapshot")
            }.navigationTitle("Backup validation")
            .navigationDestination(isPresented: $showing) {
                // Match Settings' real navigation. A second modal shell around
                // the system document UI is not part of the production flow.
                LibraryBackupView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Close backup test") { showing = false }
                    } }
            }
        }
        // Navigation destinations share the stack's environment. Installing
        // this only on its first screen leaves the pushed review without it.
        // Production RootView supplies its planner above navigation as well.
        .environmentObject(planner)
        .task {
            guard !started else { return }; started = true
            if !ProcessInfo.processInfo.arguments.contains("--preserve-backup-test-data") {
                session.setUsualSpeedMPH(4.5, for: .walk)
                session.setUsualSpeedMPH(90, for: .drive)
                session.smoothMovement = true
                preferences.mapPinSize = 52
                preferences.showSavedPinsOnMap = true
                preferences.speedUnit = .mph
            }
            if ValidationFixture.scenario == "backup-history-warning" {
                preferences.saveRecentLocations = true
                preferences.recentHistoryRetention = .forever
                var incoming = session.backupPreferences
                incoming.display?.saveRecentLocations = false
                incoming.display?.recentHistoryRetention = .oneDay
                let backup = LibraryBackup(places: [], trips: [], preferences: incoming).selecting([.settings])
                do { UIPasteboard.general.string = try String(decoding: backup.encoded(), as: UTF8.self) }
                catch { preconditionFailure("Could not prepare the history review fixture: \(error)") }
            }
            refresh()
        }
    }
}
