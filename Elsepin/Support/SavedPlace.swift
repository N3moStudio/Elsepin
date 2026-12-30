import CoreLocation
import CryptoKit
import Foundation

extension SavedPlace {
    // The place ID contains coordinates. Only its opaque ordering key is stored.
    var favoriteOrderID: String {
        "pin:" + Data(SHA256.hash(data: Data(id.utf8))).base64EncodedString()
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func load(key: String) -> [SavedPlace] {
        switch archive(key).load() {
        case .loaded(let places): return places
        case .missing, .unreadable: return []
        }
    }

    static func save(_ places: [SavedPlace], key: String) {
        _ = archive(key).save(places)
    }

    static func loadRecents(retention: RecentHistoryRetention, saveEnabled: Bool, now: Date = Date()) -> [SavedPlace] {
        updateRecents(nil, retention: retention, saveEnabled: saveEnabled, now: now)
    }

    @discardableResult
    static func saveRecents(_ places: [SavedPlace], retention: RecentHistoryRetention, saveEnabled: Bool, now: Date = Date()) -> [SavedPlace] {
        updateRecents(places, retention: retention, saveEnabled: saveEnabled, now: now)
    }

    private static func updateRecents(_ replacement: [SavedPlace]?, retention: RecentHistoryRetention,
                                      saveEnabled: Bool, now: Date) -> [SavedPlace] {
        let defaults = AppDataWorkspace.defaults
        let list = RecoverableJSONList<SavedPlace>(key: "locus.recents", store: defaults)
        guard saveEnabled else {
            defaults.removeObject(forKey: list.key)
            list.discardRecovery()
            return []
        }
        return list.applyingRetention(to: replacement) { places in
            Array(places.lazy.filter {
                $0.coordinate.isValidForRecovery && retention.keeps(visitedAt: $0.visitedAt, now: now)
            }.prefix(20))
        }
    }

    static func hasRecovery(key: String) -> Bool {
        archive(key).hasRecovery
    }

    struct Recovery {
        fileprivate let workspace: UUID
        fileprivate let copy: RecoverableJSONList<SavedPlace>.RecoveryCopy
        var places: [SavedPlace] { copy.values }
    }

    static func recovery(key: String) -> Recovery? {
        let workspace = AppDataWorkspace.shared.context
        let archive = Self.archive(key, store: workspace.defaults)
        guard let copy = archive.recoveryCopy(prepare: { StoredPins.isValid($0) ? $0 : nil }) else { return nil }
        return Recovery(workspace: workspace.generation, copy: copy)
    }

    static func restoreRecovery(_ recovery: Recovery, key: String) -> [SavedPlace]? {
        let workspace = AppDataWorkspace.shared.context
        guard workspace.generation == recovery.workspace else { return nil }
        return archive(key, store: workspace.defaults).restoreRecovery(recovery.copy)
    }

    static func recentRecovery(retention: RecentHistoryRetention, now: Date = Date()) -> Recovery? {
        let workspace = AppDataWorkspace.shared.context
        let archive = RecoverableJSONList<SavedPlace>(key: "locus.recents", store: workspace.defaults)
        guard let copy = archive.recoveryCopy(prepare: { keptRecoveryRecents($0, retention: retention, now: now) }) else { return nil }
        return Recovery(workspace: workspace.generation, copy: copy)
    }

    static func restoreRecentRecovery(_ recovery: Recovery, retention: RecentHistoryRetention, now: Date = Date()) -> [SavedPlace]? {
        let workspace = AppDataWorkspace.shared.context
        guard workspace.generation == recovery.workspace else { return nil }
        let archive = RecoverableJSONList<SavedPlace>(key: "locus.recents", store: workspace.defaults)
        return archive.restoreFilteredRecovery(recovery.copy) {
            keptRecoveryRecents($0, retention: retention, now: now)
        }
    }

    private static func keptRecoveryRecents(_ places: [SavedPlace], retention: RecentHistoryRetention, now: Date) -> [SavedPlace] {
        var seen = Set<String>()
        return Array(places.filter {
            $0.coordinate.isValidForRecovery && retention.keeps(visitedAt: $0.visitedAt, now: now)
                && seen.insert($0.id).inserted
        }.prefix(20))
    }

    static func discardRecovery(key: String) {
        archive(key).discardRecovery { key != StoredPins.storageKey || StoredPins.isValid($0) }
    }

    static func exportRecovery(key: String) -> Data? { archive(key).exportRecovery() }
    static func recoveryCopyCount(key: String) -> Int { archive(key).recoveryCopies.count }

    private static func archive(_ key: String, store: UserDefaults = AppDataWorkspace.defaults) -> RecoverableJSONList<SavedPlace> {
        if key == StoredPins.storageKey { return StoredPins.recoveryArchive(in: store) }
        return RecoverableJSONList(key: key, store: store)
    }
}

private extension CLLocationCoordinate2D {
    var isValidForRecovery: Bool {
        latitude.isFinite && longitude.isFinite && CLLocationCoordinate2DIsValid(self)
    }
}
