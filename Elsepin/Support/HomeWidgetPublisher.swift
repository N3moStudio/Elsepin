import Foundation
import WidgetKit

@MainActor
enum HomeWidgetPublisher {
    static let unavailableMessage = "Elsepin can’t share shortcuts with widgets. Check Settings → Connection → Connection Doctor → Extensions & signing. Changing your VPN won’t affect this."
    private static var reportedMissingAccess = false
    private static let placeIDsKey = "locus.widget.placeIDs"
    static var available: Bool { container != nil }
    private static var container: URL? { WidgetLibrary.containerURL }
    static func resetSharedData() throws {
        // A build without an accessible app group cannot have written this data.
        guard let container else { return }
        let file = container.appendingPathComponent(WidgetLibrary.filename)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func loadPlaceIDs() -> WidgetPlaceIDMap {
        WidgetPlaceIDMap(AppDataWorkspace.defaults.dictionary(forKey: placeIDsKey) as? [String: String] ?? [:])
    }
    static func savePlaceIDs(_ ids: WidgetPlaceIDMap) {
        if ids.hasChanges { AppDataWorkspace.defaults.set(ids.values, forKey: placeIDsKey) }
    }
    static func placeID(_ place: SavedPlace) -> UUID {
        var ids = loadPlaceIDs()
        let id = ids.id(for: place.id)
        savePlaceIDs(ids)
        return id
    }
    /// Keep configured widget shortcuts attached when an editor moves a pin.
    /// Call only after collision validation and before publishing the new list.
    static func relocatePlaceID(from oldID: String, to newID: String) {
        guard oldID != newID else { return }
        var ids = loadPlaceIDs()
        ids.relocate(from: oldID, to: newID)
        savePlaceIDs(ids)
    }
    static func place(for id: UUID, among places: [SavedPlace]) -> SavedPlace? {
        let ids = loadPlaceIDs().values
        return places.first { ids[$0.id] == id.uuidString }
    }
    static func choices(places: [SavedPlace], trips: [SavedTrip]) -> [WidgetLibraryItem] {
        var ids = loadPlaceIDs()
        let all = choices(places: places, trips: trips, ids: &ids)
        savePlaceIDs(ids)
        return all
    }
    private static func choices(places: [SavedPlace], trips: [SavedTrip],
                                ids: inout WidgetPlaceIDMap) -> [WidgetLibraryItem] {
        places.map { WidgetLibraryItem(id: ids.id(for: $0.id), title: $0.displayName, kind: "place") } +
            trips.map { WidgetLibraryItem(id: $0.id, title: $0.name, kind: "trip") }
    }
    @discardableResult
    static func publish(places: [SavedPlace], trips: [SavedTrip]) -> String? {
        guard !AppDataWorkspace.shared.isDemo else { return nil }
        var ids = loadPlaceIDs()
        ids.retain(Set(places.map(\.id)))
        guard let container else {
            savePlaceIDs(ids)
            if !reportedMissingAccess {
                reportedMissingAccess = true
                DeveloperLogStore.shared.record("widget_storage_unavailable", ["shared_container": "missing"])
            }
            return unavailableMessage
        }
        let all = choices(places: places, trips: trips, ids: &ids)
        savePlaceIDs(ids)
        let selected = AppDataWorkspace.defaults.stringArray(forKey: "locus.widget.selected")
        let items = selected.map { ids in ids.compactMap { id in all.first { $0.id.uuidString == id } } } ?? Array(all.prefix(4))
        let primary = AppDataWorkspace.defaults.string(forKey: "locus.widget.primary").flatMap(UUID.init(uuidString:))
        let snapshot = WidgetLibrary(items: Array(items.prefix(4)), primaryID: primary, availableItems: all,
                                     themeName: AppDataWorkspace.defaults.string(forKey: HomeWidgetTheme.key),
                                     layoutName: AppDataWorkspace.defaults.string(forKey: HomeWidgetLayout.key),
                                     lockScreenNamesAllowed: lockScreenNamesAllowed,
                                     presets: try? SavedWidgetStore.load(from: AppDataWorkspace.defaults))
        guard snapshot.valid else { return "Couldn't prepare the widget's saved items." }
        return write(snapshot, to: container)
    }

    private static var lockScreenNamesAllowed: Bool {
        !AppDataWorkspace.defaults.bool(forKey: "locus.hideLocation") &&
            !UserDefaults.standard.bool(forKey: "locus.appLockEnabled")
    }

    /// A privacy toggle should take effect even when no saved place changes.
    static func refreshLockScreenPrivacy() {
        guard !AppDataWorkspace.shared.isDemo, let container, var snapshot = WidgetLibrary.read(),
              snapshot.lockScreenNamesAllowed != lockScreenNamesAllowed else { return }
        snapshot.lockScreenNamesAllowed = lockScreenNamesAllowed
        if write(snapshot, to: container) != nil, snapshot.lockScreenNamesAllowed == false {
            // Never knowingly keep a stale name-visible snapshot after a failed privacy write.
            try? resetSharedData()
        }
    }

    private static func write(_ snapshot: WidgetLibrary, to container: URL) -> String? {
        do {
            // Keep identical snapshots byte-for-byte stable across app launches.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            guard data.count <= WidgetLibrary.maximumBytes else { return "The widget library is too large to share." }
            let file = container.appendingPathComponent(WidgetLibrary.filename)
            let oldData: Data?
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= WidgetLibrary.maximumBytes {
                oldData = try? Data(contentsOf: file)
            } else {
                oldData = nil
            }
            guard oldData != data else { return nil }
            let old = oldData.flatMap { try? JSONDecoder().decode(WidgetLibrary.self, from: $0) }
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            for kind in snapshot.affectedWidgetKinds(since: old) {
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
            }
            return nil
        } catch { return "Couldn't update the Home Screen widgets. Open Elsepin and try again." }
    }
}
