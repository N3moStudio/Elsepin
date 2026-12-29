import Foundation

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
        trips.reduce(0, { $0 + $1.points.count }) <= 500_000 && validWidgets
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

    var canReplace: Bool { previous != nil }

    init(_ backup: LibraryBackup, scope: BackupExportScope, workspace: AppDataWorkspace.Context,
         folder: URL) throws {
        guard backup.included == scope.categories else { throw BackupError.invalid }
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
    case overlappingArea(String), areaRestoreFailed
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
        case .unreadableTrips: return "Export stopped. Saved trips couldn’t be read. Your original file was kept. You can export Settings."
        case .missingTrips: return "Export stopped. The saved-trip file is missing. You can export Settings."
        case .unreadableWidgets: return "Saved widgets couldn’t be read. Deselect My widgets to continue."
        case .widgetCapacity: return "The selected widgets won’t fit in My widgets. Select fewer layouts and try again."
        case .exportWorkspaceChanged: return "The data workspace changed. Reopen Import & export and try again."
        }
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
    let areas: [NamedArea]
    private let original: [NamedArea]
    private let destination: AppDataWorkspace.Context
    private let data: Data

    init(local: [NamedArea], incoming: [NamedArea], workspace: AppDataWorkspace.Context) throws {
        guard Set(local.map(\.id)).count == local.count,
              Set(incoming.map(\.id)).count == incoming.count else { throw BackupError.invalid }
        areas = try LibraryMerge.areas(local: local, incoming: incoming)
        data = try JSONEncoder().encode(areas)
        original = local
        destination = workspace
    }

    func commit(replacing current: [NamedArea], in workspace: AppDataWorkspace = .shared) -> Bool {
        guard destination.generation == workspace.context.generation, original == current else { return false }
        destination.defaults.set(data, forKey: "locus.namedAreas")
        return true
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
        guard result.count <= 50, result.reduce(0, { $0 + $1.points.count }) <= 500_000 else { throw BackupError.capacity }
        return result
    }
    static func places(local: [BackupPlace], incoming: [BackupPlace]) throws -> [BackupPlace] {
        var ids = Set(local.map(\.id))
        let result = local + incoming.filter { ids.insert($0.id).inserted }
        guard result.count <= 1000 else { throw BackupError.capacity }
        return result
    }
}
