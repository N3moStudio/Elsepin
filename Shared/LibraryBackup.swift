import Foundation

struct SavedPlace: Identifiable, Codable, Equatable {
    var id: String { "\(latitude),\(longitude)" }
    var name: String
    var displayName: String { PlaceLabel.readable(name) }
    var latitude: Double
    var longitude: Double
    var visitedAt: Date? = nil
    var folder: String? = nil
    var icon: String? = nil
    var color: String? = nil
    var favorite: Bool? = nil
    var address: String? = nil
    var emoji: String? = nil
    var isFavorite: Bool { favorite ?? true }
    var symbol: SavedPlaceSymbol { icon.flatMap(SavedPlaceSymbol.init(rawValue:)) ?? .pin }
    var tint: SavedPlaceTint { color.flatMap(SavedPlaceTint.init(rawValue:)) ?? .mint }
    var backupPlace: BackupPlace { BackupPlace(name: name, latitude: latitude, longitude: longitude, folder: folder, icon: icon, color: color, favorite: favorite, address: address, emoji: emoji) }
}

struct BackupPlace: Codable, Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
    var folder: String?
    var icon: String? = nil
    var color: String? = nil
    // Missing in older backups: saved places were always favorites.
    var favorite: Bool? = nil
    var address: String? = nil
    var emoji: String? = nil
    // Only present for pins referenced by an opted-in layout. This identifier
    // joins records inside this file. Never install it as the local pin ID.
    var widgetID: UUID? = nil
    var isFavorite: Bool { favorite ?? true }
    var id: String { "\(latitude),\(longitude)" }
    var savedPlace: SavedPlace {
        SavedPlace(name: name, latitude: latitude, longitude: longitude, folder: folder, icon: icon,
                   color: color, favorite: favorite, address: address, emoji: emoji)
    }
    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120 &&
        RoutePoint(latitude: latitude, longitude: longitude).isValid &&
        (folder.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 60 } ?? true) &&
        (icon.map { $0.count <= 64 } ?? true) && (color.map { $0.count <= 32 } ?? true) &&
        (address.map { $0.count <= 300 } ?? true) && (emoji.map(PinAppearance.isSingleEmoji) ?? true)
    }
}

/// Deliberate allowlist: no pairing, tunnel address, lock state, recents or diagnostics.
struct BackupPreferences: Codable, Equatable {
    var usualSpeeds: [String: Double]
    var glassPanel: Bool
    var appearance: String
    var smoothMovement: Bool
    var preferWalkingPaths: Bool
    var shortcuts: [PanelShortcut]
    var display: BackupDisplayPreferences? = nil
    var speedUnit: SpeedUnit? = nil
    var visualStyle: ElsepinVisualStyle? = nil
    var material: AppearanceMaterial? = nil
    var stopPauseFinish: StopPauseFinish? = nil
    var font: AppearanceFont? = nil
    var textSize: AppearanceTextSize? = nil
    var interfaceScale: InterfaceScale? = nil
    var turnJumpLeadSeconds: Int? = nil
    // Older apps still decode the legacy interfaceScale value as Compact.
    var compactInterfaceScale: InterfaceScale? = nil

    var resolvedInterfaceScale: InterfaceScale? { compactInterfaceScale ?? interfaceScale }

    mutating func setInterfaceScale(_ scale: InterfaceScale?) {
        compactInterfaceScale = scale.flatMap { $0.compactSteps > 0 ? $0 : nil }
        interfaceScale = compactInterfaceScale == nil ? scale : .smallest
    }

    var isValid: Bool {
        (display?.isValid ?? true) && ["theme", "system", "light", "dark"].contains(appearance) &&
        (interfaceScale.map { $0.compactSteps == 0 } ?? true) &&
        (compactInterfaceScale.map { $0.compactSteps > 0 && interfaceScale == .smallest } ?? true) &&
        (turnJumpLeadSeconds.map(TurnJumpLead.range.contains) ?? true) &&
        (shortcuts == PanelShortcut.normalized(shortcuts) ||
            (shortcuts.contains(where: { !PanelShortcut.allCases.contains($0) }) &&
                shortcuts.count <= 3 && Set(shortcuts).count == shortcuts.count)) &&
        usualSpeeds.count <= TravelMode.allCases.count && usualSpeeds.allSatisfy { key, value in
            guard let mode = TravelMode(rawValue: key) else { return false }
            return value.isFinite && mode.speedRangeMPH.contains(value)
        }
    }
}

enum BackupCategory: String, Codable, CaseIterable, Identifiable {
    case places, trips, settings
    var id: String { rawValue }
    var title: String {
        switch self { case .places: return "Pins & named areas"; case .trips: return "Saved trips & routines"; case .settings: return "Settings" }
    }
}

struct BackupDisplayPreferences: Codable, Equatable {
    var liveActivities: Bool
    var hideLocation: Bool
    var hideIslandLocation: Bool
    var lockScreenProgress: Bool
    var islandProgress: Bool
    var islandTimer: Bool
    var connectionAlerts: Bool
    var reminderMinutes: Int
    var saveRecentLocations: Bool
    var recentHistoryRetention: RecentHistoryRetention
    var mapStyle: Int
    var connectionCheckSeconds: Int? = nil
    var showFindMyStatus: Bool? = nil
    var showLife360Status: Bool? = nil
    // Optional for older backups: absence preserves the phone's current choices.
    var showSavedPinsOnMap: Bool? = nil
    var showNamedAreasOnMap: Bool? = nil
    var mapPinSize: Double? = nil
    var mapPinVisibilityMiles: Double? = nil
    var mapInterface: MapInterfacePreferences? = nil
    var showVPNShortcut: Bool? = nil
    var autoStopMinutes: Int? = nil
    var isValid: Bool {
        ([0, 15].contains(reminderMinutes) || SessionSafety.checkInOptions.contains(reminderMinutes)) &&
            (autoStopMinutes.map { SessionSafety.autoStopOptions.contains($0) } ?? true) &&
            (0...2).contains(mapStyle) &&
            (connectionCheckSeconds.map { (3...15).contains($0) } ?? true) &&
            (mapPinSize.map { $0.isFinite && MapPinSize.range.contains($0) } ?? true) &&
            (mapPinVisibilityMiles.map { $0.isFinite && SavedPinVisibility.rangeMiles.contains($0) } ?? true)
    }
}

struct LibraryBackup: Codable {
    var format = "Shift library"
    var version = 2
    var createdAt = Date()
    var places: [BackupPlace]
    var trips: [SavedTrip]
    var preferences: BackupPreferences?
    var areas: [NamedArea]? = nil
    var categories: [BackupCategory]? = nil
    var widgets: [SavedWidget]? = nil
    var included: Set<BackupCategory> { Set(categories ?? BackupCategory.allCases) }

    mutating func includeWidgets(_ layouts: [SavedWidget], placeIDs: WidgetPlaceIDMap) {
        guard included.isSuperset(of: [.places, .trips]) else { return }
        widgets = layouts.isEmpty ? nil : layouts
        let keys = Set(layouts.flatMap(\.keys))
        for i in places.indices {
            let id = placeIDs.values[places[i].id].flatMap(UUID.init(uuidString:))
            places[i].widgetID = id.flatMap { keys.contains("place:\($0.uuidString)") ? $0 : nil }
        }
    }

    private var validWidgets: Bool {
        let ids = places.compactMap(\.widgetID)
        guard let widgets else { return ids.isEmpty }
        return included.isSuperset(of: [.places, .trips]) && Set(ids).count == ids.count &&
            (try? SavedWidgetStore.encoded(widgets)) != nil
    }

    func selecting(_ selection: Set<BackupCategory>) -> Self {
        var copy = self
        copy.version = 2
        copy.categories = BackupCategory.allCases.filter { selection.contains($0) }
        if !selection.contains(.places) { copy.places = []; copy.areas = nil }
        if !selection.contains(.trips) { copy.trips = [] }
        if !selection.contains(.settings) { copy.preferences = nil }
        if !selection.isSuperset(of: [.places, .trips]) {
            copy.widgets = nil
            for i in copy.places.indices { copy.places[i].widgetID = nil }
        }
        return copy
    }
    static let maximumBytes = 32 * 1024 * 1024
    static let maximumTripPoints = 500_000
    var isValid: Bool {
        ["Shift library", "Locus library"].contains(format) && [1, 2].contains(version) && !included.isEmpty &&
        (categories.map { Set($0).count == $0.count } ?? true) &&
        (included.contains(.settings) ? preferences?.isValid == true : preferences == nil) &&
        (included.contains(.places) || (places.isEmpty && (areas ?? []).isEmpty)) &&
        (included.contains(.trips) || trips.isEmpty) &&
        (areas ?? []).count <= 100 && (areas ?? []).allSatisfy(\.isValid) &&
        Set((areas ?? []).map(\.id)).count == (areas ?? []).count && createdAt.timeIntervalSince1970.isFinite && places.count <= 1000 && trips.count <= 50 &&
        places.allSatisfy(\.isValid) && trips.allSatisfy {
            $0.isValid && $0.originName.count <= 240 && $0.destinationName.count <= 240 &&
            $0.instructions.count <= 10_000 && $0.instructions.allSatisfy { $0.text.count <= 2000 }
        } &&
        Set(places.map(\.id)).count == places.count && Set(trips.map(\.id)).count == trips.count &&
        trips.reduce(0, { $0 + $1.points.count }) <= Self.maximumTripPoints && validWidgets
    }
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw BackupError.tooLarge }
        var value = try JSONDecoder().decode(Self.self, from: data)
        if let stored = value.preferences?.usualSpeeds {
            value.preferences?.usualSpeeds = UsualSpeedRules.migratingDriveSpeed(in: stored)
        }
        guard value.isValid else { throw BackupError.invalid }
        if let shortcuts = value.preferences?.shortcuts {
            value.preferences?.shortcuts = PanelShortcut.normalized(shortcuts)
        }
        return value
    }
    func encoded() throws -> Data {
        guard isValid else { throw BackupError.invalid }
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumBytes else { throw BackupError.tooLarge }
        return data
    }
}

enum BackupExportScope: String, CaseIterable, Identifiable {
    case everything, settings, library
    var id: String { rawValue }
    var title: String {
        switch self {
        case .settings: return "Settings"
        case .library: return "Saved pins, routes & areas"
        case .everything: return "Settings & library"
        }
    }
    var categories: Set<BackupCategory> {
        switch self { case .settings: return [.settings]; case .library: return [.places, .trips]; case .everything: return Set(BackupCategory.allCases) }
    }
    var filename: String {
        switch self { case .settings: return "Elsepin-Settings.json"; case .library: return "Elsepin-Routes-Areas.json"; case .everything: return "Elsepin-Library.json" }
    }
}

/// Files can stall on Replace in this app's own Documents folder. Only
/// offer an in-app replacement for a readable backup of the selected type.
struct PreparedBackupExport: Sendable {
    let data: Data
    let suggestedName: String
    private let destination: URL
    private let previous: Data?
    private let generation: UUID
    private let areaSource: StoredAreas?
    private let pinSource: StoredPins?

    var canReplace: Bool { previous != nil }

    init(_ backup: LibraryBackup, scope: BackupExportScope, workspace: AppDataWorkspace.Context,
         folder: URL, originalPins: StoredPins? = nil) throws {
        guard backup.included == scope.categories else { throw BackupError.invalid }
        areaSource = scope.categories.contains(.places) ? try StoredAreas.read(in: workspace, expecting: backup.areas ?? []) : nil
        // The asynchronous trip read can outlast a pin edit. Keep the exact
        // revision that supplied the export rows through replacement.
        if scope.categories.contains(.places), let originalPins {
            guard originalPins.matches(workspace) else { throw BackupError.unreadablePins }
            pinSource = originalPins
        } else {
            pinSource = scope.categories.contains(.places) ? try StoredPins.read(in: workspace) : nil
        }
        guard backup.trips.reduce(0, { $0 + $1.points.count }) <= LibraryBackup.maximumTripPoints else {
            throw BackupError.tooManyTripPoints
        }
        data = try backup.encoded()
        generation = workspace.generation
        let file = folder.appendingPathComponent(scope.filename)
        destination = file
        guard (try? FileManager.default.attributesOfItem(atPath: file.path)) != nil else {
            previous = nil
            suggestedName = scope.filename
            return
        }
        let stem = file.deletingPathExtension().lastPathComponent
        var number = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(stem) \(number).json").path) {
            number += 1
        }
        suggestedName = "\(stem) \(number).json"
        // A demo export must never replace a personal file.
        guard workspace.id == nil else { previous = nil; return }
        previous = try? ImportFileReadCoordinator().read(file) { url in
            let original = try Self.read(url, at: file)
            guard try LibraryBackup.decode(original).included == scope.categories else { throw BackupError.invalid }
            return original
        }
    }

    private static func read(_ url: URL, at destination: URL) throws -> Data {
        guard url.standardizedFileURL == destination.standardizedFileURL,
              try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular
        else { throw BackupError.exportFileChanged }
        return try BackupImportReader.localData(url)
    }

    func replace(in workspace: AppDataWorkspace = .shared) throws {
        guard let previous else { throw BackupError.exportFileChanged }
        func write(_ url: URL) throws {
            try Task.checkCancellation()
            guard try Self.read(url, at: destination) == previous else { throw BackupError.exportFileChanged }
            guard workspace.context.generation == generation else { throw BackupError.exportWorkspaceChanged }
            guard pinSource?.matches(workspace.context) != false else { throw BackupError.unreadablePins }
            guard areaSource?.matches(workspace.context) != false else { throw BackupError.unreadableAreas }
            // Do not remove the original first. Commit only the completely encoded file.
            try data.write(to: url, options: .atomic)
            guard try Self.read(url, at: destination) == data else { throw BackupError.exportNotVerified }
        }
        #if canImport(Darwin)
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &error) { url in
            result = Result { try write(url) }
        }
        if let error { throw error }
        guard let result else { throw BackupError.exportNotVerified }
        try result.get()
        #else
        try write(destination)
        #endif
    }
}

enum BackupError: LocalizedError {
    case invalid, tooLarge, capacity, exportFileChanged, exportNotVerified
    case overlappingArea(String), areaRestoreFailed, unreadableAreas, unreadablePins, tooManyTripPoints
    case unreadableTrips, missingTrips, exportWorkspaceChanged, unreadableWidgets, widgetCapacity
    var errorDescription: String? {
        switch self {
        case .exportFileChanged: return "The file changed. Check it in Files before exporting again."
        case .exportNotVerified: return "Couldn’t verify the saved file. Check it in Files before using it."
        case .invalid: return "This backup is damaged or uses a version Elsepin cannot read. Nothing was imported."
        case .tooLarge: return "This backup is too large. The limit is 32 MB."
        case .capacity: return "There isn't room for this backup. Elsepin supports 50 trips, 1,000 saved places, and 100 named areas. Nothing was imported."
        case .overlappingArea(let name): return NamedArea.overlapMessage(name) + " Uncheck the conflicting area and try again."
        case .areaRestoreFailed: return "Areas could not be saved. Your settings are unchanged. Any routes already added will be kept on retry."
        case .unreadableAreas: return "Saved areas couldn’t be verified. Your original data was kept."
        case .unreadablePins: return "Saved pins couldn’t be verified. Your original data was kept."
        case .tooManyTripPoints: return "Your routes exceed the 500,000-point backup limit. You can still export Settings or save individual routes as GPX."
        case .unreadableTrips: return "Export stopped. Saved trips couldn’t be read. Your original file was kept. You can export Settings."
        case .missingTrips: return "Export stopped. The saved-trip file is missing. You can export Settings."
        case .unreadableWidgets: return "Saved widgets couldn’t be read. Deselect My widgets to continue."
        case .widgetCapacity: return "The selected widgets won’t fit in My widgets. Select fewer layouts and try again."
        case .exportWorkspaceChanged: return "The data workspace changed. Reopen Import & export and try again."
        }
    }
}

/// A missing key is a new library. An unreadable value must never become
/// permission to save an empty list or overwrite a previous export.
struct StoredLibraryList<Item: Codable> {
    let values: [Item]
    private let key: String
    private let generation: UUID
    private let data: Data?

    private static func read(key: String, in workspace: AppDataWorkspace.Context) -> Self? {
        let raw = workspace.defaults.object(forKey: key)
        let values: [Item]
        if let raw {
            guard let data = raw as? Data, data.count <= LibraryBackup.maximumBytes,
                  let decoded = try? JSONDecoder().decode([Item].self, from: data) else { return nil }
            values = decoded
        } else {
            values = []
        }
        return Self(values: values, key: key, generation: workspace.generation, data: raw as? Data)
    }

    func matches(_ workspace: AppDataWorkspace.Context) -> Bool {
        guard workspace.generation == generation else { return false }
        let raw = workspace.defaults.object(forKey: key)
        guard let data else { return raw == nil }
        return raw as? Data == data
    }

    func replacing(with values: [Item]) throws -> Self {
        let data = try JSONEncoder().encode(values)
        guard data.count <= LibraryBackup.maximumBytes else { throw BackupError.tooLarge }
        return Self(values: values, key: key, generation: generation, data: data)
    }

    func save(replacing original: Self, in workspace: AppDataWorkspace.Context) -> Bool {
        guard let data, key == original.key, workspace.generation == generation, original.matches(workspace) else { return false }
        workspace.defaults.set(data, forKey: key)
        return true
    }
}

typealias StoredAreas = StoredLibraryList<NamedArea>
extension StoredLibraryList where Item == NamedArea {
    static var storageKey: String { "locus.namedAreas" }

    static func read(in workspace: AppDataWorkspace.Context, expecting expected: [NamedArea]? = nil) throws -> Self {
        // Pre-existing overlaps and stored names up to 120 characters remain
        // valid. Only check changed boundaries and names when saving.
        guard let list = read(key: storageKey, in: workspace), list.values.count <= 100,
              Set(list.values.map(\.id)).count == list.values.count, list.values.allSatisfy(\.isValid),
              expected == nil || expected == list.values else { throw BackupError.unreadableAreas }
        return list
    }
}

typealias StoredPins = StoredLibraryList<SavedPlace>
extension StoredLibraryList where Item == SavedPlace {
    static var storageKey: String { "locus.favorites" }

    static func isValid(_ places: [SavedPlace]) -> Bool {
        places.count <= 1_000 && Set(places.map(\.id)).count == places.count &&
            places.allSatisfy { RoutePoint(latitude: $0.latitude, longitude: $0.longitude).isValid }
    }

    static func read(in workspace: AppDataWorkspace.Context) throws -> Self {
        guard let list = read(key: storageKey, in: workspace), isValid(list.values) else {
            throw BackupError.unreadablePins
        }
        return list
    }

    static func recoveryArchive(in store: PersistedDataStore) -> RecoverableJSONList<SavedPlace> {
        RecoverableJSONList(key: storageKey, store: store, maximumBytes: LibraryBackup.maximumBytes)
    }

    /// Only a session load creates a recovery copy. Checking an export or
    /// checking a selection before importing must be read-only.
    static func loadForSession(in workspace: AppDataWorkspace.Context) -> Self? {
        if let pins = try? read(in: workspace) { return pins }
        if let data = workspace.defaults.data(forKey: storageKey) {
            recoveryArchive(in: workspace.defaults).preserve(data)
        }
        return nil
    }
}

extension BackupImportPlan {
    /// Validate both selections before writing. A failed trip write leaves saved areas alone.
    func mergeTripsAndAreas(localAreas: [NamedArea], workspace: AppDataWorkspace.Context,
                            mergeTrips: ([SavedTrip]) throws -> Bool,
                            restoreAreas: (PreparedAreaRestore) -> Bool) throws -> Bool {
        let restore = areas.isEmpty ? nil : try PreparedAreaRestore(local: localAreas, incoming: areas, workspace: workspace)
        if !trips.isEmpty, try !mergeTrips(trips) { return false }
        if let restore, !restoreAreas(restore) { throw BackupError.areaRestoreFailed }
        return true
    }
}

/// Restoring a saved area keeps its stored name. Only the editor applies the
/// shorter limit for newly typed names. Prepare the whole write before trips
/// are persisted, so a bad outline or name cannot leave a partial import.
struct PreparedAreaRestore {
    let result: StoredAreas
    private let original: StoredAreas

    init(local: [NamedArea], incoming: [NamedArea], workspace: AppDataWorkspace.Context) throws {
        guard Set(local.map(\.id)).count == local.count,
              Set(incoming.map(\.id)).count == incoming.count else { throw BackupError.invalid }
        original = try StoredAreas.read(in: workspace, expecting: local)
        result = try original.replacing(with: LibraryMerge.areas(local: local, incoming: incoming))
    }

    func commit(replacing current: [NamedArea], in workspace: AppDataWorkspace = .shared) -> Bool {
        original.values == current && result.save(replacing: original, in: workspace.context)
    }
}

enum LibraryMerge {
    static func areas(local: [NamedArea], incoming: [NamedArea]) throws -> [NamedArea] {
        var ids = Set(local.map(\.id))
        let result = local + incoming.filter { ids.insert($0.id).inserted }
        guard result.count <= 100, result.allSatisfy(\.isValid) else { throw BackupError.capacity }
        if let conflict = NamedArea.newConflict(in: result, replacing: local) { throw BackupError.overlappingArea(conflict.name) }
        return result
    }

    /// Keep local versions of matching entries. Reimporting never duplicates them.
    static func trips(local: [SavedTrip], incoming: [SavedTrip]) throws -> [SavedTrip] {
        var ids = Set(local.map(\.id))
        let result = local + incoming.filter { ids.insert($0.id).inserted }
        guard result.count <= 50, result.reduce(0, { $0 + $1.points.count }) <= LibraryBackup.maximumTripPoints else { throw BackupError.capacity }
        return result
    }
    static func places(local: [BackupPlace], incoming: [BackupPlace]) throws -> [BackupPlace] {
        var ids = Set(local.map(\.id))
        let result = local + incoming.filter { ids.insert($0.id).inserted }
        guard result.count <= 1000 else { throw BackupError.capacity }
        return result
    }
}
