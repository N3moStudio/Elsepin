import Foundation

/// A backup stays compatible with Locus/Shift v1/v2. Selection is a separate,
/// temporary plan; unselected preferences are copied from the current device.
enum BackupSettingValue: Equatable {
    case boolean(Bool), text(String), number(Double), layout(MapInterfacePreferences)
    func matches(_ other: Self) -> Bool {
        if case .number(let a) = self, case .number(let b) = other { return abs(a - b) < 0.000000001 }
        return self == other
    }
}

enum BackupSettingGroup: String, CaseIterable, Identifiable {
    case appearanceAndMap = "Appearance & map"
    case movement = "Movement"
    case liveActivities = "Live Activities"
    case connection = "Connection & reminders"
    case history = "Recent history"
    var id: String { rawValue }
}

enum BackupSettingKey: String, CaseIterable, Identifiable {
    case mapInterface, showVPNShortcut
    case interfaceScale, mapPinSize, turnJumpLeadSeconds, stopPauseFinish
    case visualStyle, material, glassPanel, speedUnit, smoothMovement, preferWalkingPaths, shortcuts, walkSpeed, runSpeed, cycleSpeed, eBikeSpeed, driveSpeed, liveActivities, hideLocation, hideIslandLocation, lockScreenProgress, islandProgress, islandTimer, showFindMyStatus, showLife360Status, connectionAlerts, reminderMinutes, autoStopMinutes, connectionCheckSeconds, saveRecentLocations, recentHistoryRetention, mapStyle, showSavedPinsOnMap, showNamedAreasOnMap
    var id: String { rawValue }
    var group: BackupSettingGroup {
        switch self {
        case .visualStyle, .material, .stopPauseFinish, .glassPanel, .interfaceScale, .mapStyle, .showSavedPinsOnMap, .showNamedAreasOnMap, .mapPinSize, .mapInterface, .showVPNShortcut:
            return .appearanceAndMap
        case .speedUnit, .smoothMovement, .turnJumpLeadSeconds, .preferWalkingPaths, .shortcuts, .walkSpeed, .runSpeed, .cycleSpeed, .eBikeSpeed, .driveSpeed:
            return .movement
        case .liveActivities, .hideLocation, .hideIslandLocation, .lockScreenProgress, .islandProgress, .islandTimer, .showFindMyStatus, .showLife360Status:
            return .liveActivities
        case .connectionAlerts, .reminderMinutes, .autoStopMinutes, .connectionCheckSeconds:
            return .connection
        case .saveRecentLocations, .recentHistoryRetention:
            return .history
        }
    }
    var title: String {
        switch self {
        case .visualStyle: return "Theme"
        case .material: return "Surfaces"
        case .stopPauseFinish: return "Stop & Pause buttons"
        case .interfaceScale: return "Interface size"
        case .glassPanel: return "Liquid Glass (legacy setting)"
        case .speedUnit: return "Speed units"
        case .smoothMovement: return "Smooth movement"
        case .turnJumpLeadSeconds: return "Jump before a turn"
        case .preferWalkingPaths: return "Prefer walking paths"
        case .shortcuts: return "Panel shortcuts"
        case .walkSpeed: return "Walk preset"
        case .runSpeed: return "Run preset"
        case .cycleSpeed: return "Cycle preset"
        case .eBikeSpeed: return "E-bike preset"
        case .driveSpeed: return "Drive preset"
        case .liveActivities: return "Live Activities"
        case .hideLocation: return "Lock Screen: hide location name"
        case .hideIslandLocation: return "Dynamic Island: hide location name"
        case .lockScreenProgress: return "Lock Screen: route progress"
        case .islandProgress: return "Dynamic Island: route progress"
        case .islandTimer: return "Dynamic Island: update timer"
        case .showFindMyStatus: return "Find My iPhone status"
        case .showLife360Status: return "Life360 status"
        case .connectionAlerts: return "Connection warnings"
        case .reminderMinutes: return "Session check-in"
        case .autoStopMinutes: return "Auto-stop"
        case .connectionCheckSeconds: return "Connection check interval"
        case .saveRecentLocations: return "Save recent locations"
        case .recentHistoryRetention: return "History retention"
        case .mapInterface: return "Map view, coordinates and presets"
        case .showVPNShortcut: return "VPN shortcut on map"
        case .mapStyle: return "Map style"
        case .showSavedPinsOnMap: return "Pins on map"
        case .showNamedAreasOnMap: return "Areas on map"
        case .mapPinSize: return "Map pin size"
        }
    }
    func value(in p: BackupPreferences) -> BackupSettingValue? {
        switch self {
        case .visualStyle: return p.visualStyle.map { .text($0.title) }
        case .material: return p.material.map { .text($0.title) }
        case .stopPauseFinish: return p.stopPauseFinish.map { .text($0.title) }
        case .glassPanel: return nil // Legacy duplicate field.
        case .interfaceScale: return p.resolvedInterfaceScale.map { .text($0.title) }
        case .speedUnit: return p.speedUnit.map { .text($0.title) }
        case .smoothMovement: return .boolean(p.smoothMovement)
        case .turnJumpLeadSeconds: return p.turnJumpLeadSeconds.map { .text("\($0) seconds") }
        case .preferWalkingPaths: return .boolean(p.preferWalkingPaths)
        case .shortcuts: return .text(p.shortcuts.map(\.title).joined(separator: ", "))
        case .walkSpeed: return .number(UsualSpeedRules.value(for: .walk, stored: p.usualSpeeds))
        case .runSpeed: return .number(UsualSpeedRules.value(for: .run, stored: p.usualSpeeds))
        case .cycleSpeed: return .number(UsualSpeedRules.value(for: .cycle, stored: p.usualSpeeds))
        case .eBikeSpeed: return .number(UsualSpeedRules.value(for: .eBike, stored: p.usualSpeeds))
        case .driveSpeed: return .number(UsualSpeedRules.value(for: .drive, stored: p.usualSpeeds))
        case .liveActivities: return (p.display?.liveActivities).map { .boolean($0) }
        case .hideLocation: return (p.display?.hideLocation).map { .boolean($0) }
        case .hideIslandLocation: return (p.display?.hideIslandLocation).map { .boolean($0) }
        case .lockScreenProgress: return (p.display?.lockScreenProgress).map { .boolean($0) }
        case .islandProgress: return (p.display?.islandProgress).map { .boolean($0) }
        case .islandTimer: return (p.display?.islandTimer).map { .boolean($0) }
        case .showFindMyStatus: return (p.display?.showFindMyStatus).map { .boolean($0) }
        case .showLife360Status: return (p.display?.showLife360Status).map { .boolean($0) }
        case .connectionAlerts: return (p.display?.connectionAlerts).map { .boolean($0) }
        case .reminderMinutes: return p.display.map { .text("\(SessionSafety.checkInMinutes($0.reminderMinutes)) minutes") }
        case .autoStopMinutes: return nil // Legacy field is decodable but can never arm a session.
        case .connectionCheckSeconds: return (p.display?.connectionCheckSeconds).map { .text("\($0) seconds") }
        case .saveRecentLocations: return (p.display?.saveRecentLocations).map { .boolean($0) }
        case .recentHistoryRetention: return p.display.map { .text($0.recentHistoryRetention.title) }
        case .mapStyle: return p.display.map {
            let titles = ["Standard", "Satellite + names", "Satellite"]
            return .text(titles.indices.contains($0.mapStyle) ? titles[$0.mapStyle] : "Unknown")
        }
        case .showSavedPinsOnMap: return (p.display?.showSavedPinsOnMap).map { .boolean($0) }
        case .showNamedAreasOnMap: return (p.display?.showNamedAreasOnMap).map { .boolean($0) }
        case .mapInterface: return p.display?.mapInterface.map(BackupSettingValue.layout)
        case .showVPNShortcut: return p.display?.showVPNShortcut.map(BackupSettingValue.boolean)
        case .mapPinSize: return p.display?.mapPinSize.map { .text("\(Int($0)) points") }
        }
    }
    func matchesCurrentValue(_ incoming: BackupSettingValue, in p: BackupPreferences) -> Bool {
        value(in: p).map(incoming.matches) ?? false
    }
    func description(in p: BackupPreferences) -> String {
        switch value(in: p) {
        case .boolean(let flag): return flag ? "On" : "Off"
        case .text(let text): return text
        case .layout(let layout): return "\(layout.mode == .simple ? "Simple" : "Advanced") · Coordinates \(layout.showCoordinates ? "on" : "off") · Minimize UI \(layout.isMinimized ? "on" : "off") · \(layout.selection.name) · \(layout.presets.count) custom"
        case .number(let speed):
            let unit = p.speedUnit ?? .mph
            return unit.formatted(mph: speed)
        case nil: return "Not included"
        }
    }
    func applying(from incoming: BackupPreferences, to current: inout BackupPreferences) throws {
        guard value(in: incoming) != nil else { return }
        switch self {
        case .visualStyle: current.visualStyle = incoming.visualStyle
        case .material: current.material = incoming.material
        case .stopPauseFinish: current.stopPauseFinish = incoming.stopPauseFinish
        case .glassPanel: break
        case .interfaceScale: current.setInterfaceScale(incoming.resolvedInterfaceScale)
        case .speedUnit: current.speedUnit = incoming.speedUnit
        case .smoothMovement: current.smoothMovement = incoming.smoothMovement
        case .turnJumpLeadSeconds: current.turnJumpLeadSeconds = incoming.turnJumpLeadSeconds
        case .preferWalkingPaths: current.preferWalkingPaths = incoming.preferWalkingPaths
        case .shortcuts: current.shortcuts = incoming.shortcuts
        case .walkSpeed: current.usualSpeeds["walk"] = UsualSpeedRules.value(for: .walk, stored: incoming.usualSpeeds)
        case .runSpeed: current.usualSpeeds["run"] = UsualSpeedRules.value(for: .run, stored: incoming.usualSpeeds)
        case .cycleSpeed: current.usualSpeeds["cycle"] = UsualSpeedRules.value(for: .cycle, stored: incoming.usualSpeeds)
        case .eBikeSpeed: current.usualSpeeds["eBike"] = UsualSpeedRules.value(for: .eBike, stored: incoming.usualSpeeds)
        case .driveSpeed: current.usualSpeeds["drive"] = UsualSpeedRules.value(for: .drive, stored: incoming.usualSpeeds)
        default:
            guard let source = incoming.display, var target = current.display else { throw BackupError.invalid }
            switch self {
            case .mapInterface: target.mapInterface = source.mapInterface
            case .showVPNShortcut: target.showVPNShortcut = source.showVPNShortcut
            case .liveActivities: target.liveActivities = source.liveActivities
            case .hideLocation: target.hideLocation = source.hideLocation
            case .hideIslandLocation: target.hideIslandLocation = source.hideIslandLocation
            case .lockScreenProgress: target.lockScreenProgress = source.lockScreenProgress
            case .islandProgress: target.islandProgress = source.islandProgress
            case .islandTimer: target.islandTimer = source.islandTimer
            case .showFindMyStatus: target.showFindMyStatus = source.showFindMyStatus
            case .showLife360Status: target.showLife360Status = source.showLife360Status
            case .connectionAlerts: target.connectionAlerts = source.connectionAlerts
            case .reminderMinutes: target.reminderMinutes = SessionSafety.checkInMinutes(source.reminderMinutes)
            case .autoStopMinutes: break
            case .connectionCheckSeconds: target.connectionCheckSeconds = source.connectionCheckSeconds
            case .saveRecentLocations: target.saveRecentLocations = source.saveRecentLocations
            case .recentHistoryRetention: target.recentHistoryRetention = source.recentHistoryRetention
            case .mapStyle: target.mapStyle = source.mapStyle
            case .showSavedPinsOnMap: target.showSavedPinsOnMap = source.showSavedPinsOnMap
            case .showNamedAreasOnMap: target.showNamedAreasOnMap = source.showNamedAreasOnMap
            case .mapPinSize: target.mapPinSize = source.mapPinSize
            default: break
            }
            current.display = target
        }
    }
}

struct BackupSettingChange: Identifiable {
    let key: BackupSettingKey
    let before: String
    let after: String
    let changesValue: Bool
    var id: BackupSettingKey { key }
}

struct BackupImportContext: Equatable {
    var preferences: BackupPreferences
    var places: [BackupPlace]
    var trips: [SavedTrip]
    var areas: [NamedArea]
    // A failed read must never turn into permission to replace the store.
    var widgets: [SavedWidget]? = []
}

struct BackupImportSelection {
    var places: Set<String> = []
    var trips: Set<UUID> = []
    var areas: Set<UUID> = []
    var settings: Set<BackupSettingKey> = []
    var widgets: Set<UUID> = []
}

struct BackupWidgetChange: Identifiable {
    enum Target {
        case place(String, String)
        case trip(UUID, String)

        var title: String {
            switch self {
            case .place(_, let name), .trip(_, let name): return name
            }
        }
    }

    let original: SavedWidget
    let name: String
    let existing: Bool
    let targets: [Target?]
    var id: UUID { original.id }
    var emptyCount: Int { targets.filter { $0 == nil }.count }

    // Resolve pin IDs only against the destination workspace. Use a fresh,
    // unassigned key for a vacant tile, so adding an unchecked route later
    // cannot silently activate that tile. The existing on-device schema stays valid.
    func restored(placeIDs: inout WidgetPlaceIDMap) -> SavedWidget {
        var result = SavedWidget(id: id, name: name, theme: original.theme)
        for (key, target) in zip(original.keys, targets) {
            switch target {
            case .place(let place, let title):
                result.append(.init(id: placeIDs.id(for: place), title: title, kind: "place"))
            case .trip(let id, let title):
                result.append(.init(id: id, title: title, kind: "trip"))
            case nil:
                result.append(.init(id: UUID(), title: "", kind: key.hasPrefix("trip:") ? "trip" : "place"))
            }
        }
        result.arrange(original.arrangement)
        return result
    }
}

struct BackupImportPlan {
    var places: [BackupPlace]
    var trips: [SavedTrip]
    var areas: [NamedArea]
    var preferences: BackupPreferences?
    var settingKeys: Set<BackupSettingKey>
    var widgets: [BackupWidgetChange] = []
    var count: Int { places.count + trips.count + areas.count + settingKeys.count + widgets.count }
    func needsStoppedSession(hasSession: Bool, isBusy: Bool) -> Bool {
        !settingKeys.isEmpty && (hasSession || isBusy)
    }
    var historyRemovalNotice: String? {
        guard let display = preferences?.display else { return nil }
        if settingKeys.contains(.saveRecentLocations), !display.saveRecentLocations {
            return "Turning off history clears recent pins, recent routes, trip history and recent-pin recovery copies."
        }
        if settingKeys.contains(.recentHistoryRetention), display.recentHistoryRetention != .forever {
            return "Entries older than \(display.recentHistoryRetention.durationLabel) or without a valid date will be removed from recent locations and trip history."
        }
        return nil
    }
    var summary: String {
        var parts: [String] = []
        if !places.isEmpty { parts.append("\(places.count) \(places.count == 1 ? "pin" : "pins")") }
        if !trips.isEmpty { parts.append("\(trips.count) \(trips.count == 1 ? "route" : "routes")") }
        if !areas.isEmpty { parts.append("\(areas.count) \(areas.count == 1 ? "area" : "areas")") }
        if !widgets.isEmpty {
            parts.append("\(widgets.count) \(widgets.count == 1 ? "widget" : "widgets")")
            let empty = widgets.reduce(0) { $0 + $1.emptyCount }
            if empty > 0 { parts.append("\(empty) empty \(empty == 1 ? "tile" : "tiles")") }
        }
        if !settingKeys.isEmpty { parts.append("\(settingKeys.count) \(settingKeys.count == 1 ? "setting" : "settings")") }
        return parts.isEmpty ? "No changes selected" : parts.joined(separator: " · ")
    }
}

struct BackupImportReview {
    let backup: LibraryBackup
    let current: BackupImportContext
    let existingPlaces: Set<String>
    let existingTrips: Set<UUID>
    let existingAreas: Set<UUID>
    init(backup: LibraryBackup, current: BackupImportContext) {
        self.backup = backup; self.current = current
        existingPlaces = Set(current.places.map(\.id))
        existingTrips = Set(current.trips.map(\.id))
        existingAreas = Set(current.areas.map(\.id))
    }
    var changes: [BackupSettingChange] {
        guard let source = backup.preferences else { return [] }
        let rows: [BackupSettingChange] = BackupSettingKey.allCases.compactMap { key in
            guard let value = key.value(in: source) else { return nil }
            return BackupSettingChange(key: key, before: key.description(in: current.preferences),
                after: key.description(in: source), changesValue: !key.matchesCurrentValue(value, in: current.preferences))
        }
        return rows.filter(\.changesValue) + rows.filter { !$0.changesValue }
    }
    var changedSettings: Set<BackupSettingKey> { Set(changes.filter(\.changesValue).map(\.key)) }
    /// The selected overview describes the applied values, including units kept on
    /// this device. Neither this comparison nor `changes` compares app defaults.
    func settingChanges(in plan: BackupImportPlan) -> [BackupSettingChange] {
        guard let applied = plan.preferences else { return [] }
        return BackupSettingKey.allCases.filter { plan.settingKeys.contains($0) }.map { key in
            BackupSettingChange(key: key, before: key.description(in: current.preferences),
                after: key.description(in: applied), changesValue: true)
        }
    }
    var defaultSelection: BackupImportSelection {
        BackupImportSelection(places: Set(backup.places.map(\.id)).subtracting(existingPlaces),
            trips: Set(backup.trips.map(\.id)).subtracting(existingTrips),
            areas: Set((backup.areas ?? []).map(\.id)).subtracting(existingAreas))
    }

    func widgetChanges(_ selected: BackupImportSelection) -> [BackupWidgetChange] {
        guard let layouts = backup.widgets, let local = current.widgets else { return [] }
        let existing = Set(local.map(\.id))
        var targets: [String: BackupWidgetChange.Target] = [:]
        let pins = Dictionary(current.places.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        for pin in backup.places {
            guard let id = pin.widgetID else { continue }
            if let saved = pins[pin.id] {
                targets["place:\(id.uuidString)"] = .place(pin.id, saved)
            } else if selected.places.contains(pin.id) {
                targets["place:\(id.uuidString)"] = .place(pin.id, pin.name)
            }
        }
        for trip in backup.trips {
            let saved = current.trips.first { $0.id == trip.id }
            if saved != nil || selected.trips.contains(trip.id) {
                targets["trip:\(trip.id.uuidString)"] = .trip(trip.id, saved?.name ?? trip.name)
            }
        }
        func nameKey(_ value: String) -> String { value.folding(options: .caseInsensitive, locale: .current) }
        var taken = Set(local.map { nameKey($0.name) })
        var nextSuffix: [String: Int] = [:]
        return layouts.map { layout in
            let exists = existing.contains(layout.id)
            var name = layout.name
            if !exists && taken.contains(nameKey(name)) {
                // Keep the source identity so re-imports recognize the renamed layout.
                let stem = nameKey(layout.copyName(1))
                var suffix = nextSuffix[stem] ?? 1
                repeat {
                    name = layout.copyName(suffix)
                    suffix += 1
                } while taken.contains(nameKey(name))
                nextSuffix[stem] = suffix - 1
            }
            if !exists && selected.widgets.contains(layout.id) { taken.insert(nameKey(name)) }
            return BackupWidgetChange(original: layout, name: name, existing: exists,
                                      targets: layout.keys.map { targets[$0] })
        }
    }
    func plan(_ selected: BackupImportSelection) throws -> BackupImportPlan {
        // The immutable document was validated by BackupImportReader. Do not rebuild
        // route geometry on every checkbox change; validate persisted merges at commit.
        let places = backup.places.filter { selected.places.contains($0.id) && !existingPlaces.contains($0.id) }
        let trips = backup.trips.filter { selected.trips.contains($0.id) && !existingTrips.contains($0.id) }
        let areas = (backup.areas ?? []).filter { selected.areas.contains($0.id) && !existingAreas.contains($0.id) }
        let keys = selected.settings.intersection(changedSettings)
        var preferences: BackupPreferences?
        if !keys.isEmpty, let source = backup.preferences {
            var merged = current.preferences
            for key in keys { try key.applying(from: source, to: &merged) }
            guard merged.isValid else { throw BackupError.invalid }
            preferences = merged
        }
        // Check capacity only where this import adds items. Locally saved
        // routes can already exceed the aggregate point limit for backups.
        guard places.isEmpty || current.places.count + places.count <= 1000,
              areas.isEmpty || current.areas.count + areas.count <= 100,
              trips.isEmpty || (current.trips.count + trips.count <= 50 &&
                  current.trips.reduce(0, { $0 + $1.points.count }) + trips.reduce(0, { $0 + $1.points.count }) <= LibraryBackup.maximumTripPoints)
        else { throw BackupError.capacity }
        if !selected.widgets.isEmpty && current.widgets == nil { throw BackupError.unreadableWidgets }
        let widgets = selected.widgets.isEmpty ? [] : widgetChanges(selected).filter {
            !$0.existing && selected.widgets.contains($0.id)
        }
        return BackupImportPlan(places: places, trips: trips, areas: areas,
                                preferences: preferences, settingKeys: keys, widgets: widgets)
    }
}
