import SwiftUI
import WidgetKit

@MainActor
final class SessionPreferences: ObservableObject {
    static let shared = SessionPreferences()
    @Published var mapPower: DisplayEnergyPolicy.MapPower {
        didSet { defaults.set(mapPower.rawValue, forKey: DisplayEnergyPolicy.MapPower.key) }
    }
    @Published var newRouteDefaults: NewRouteDefaults {
        didSet {
            defaults.set(newRouteDefaults.path?.rawValue, forKey: NewRouteDefaults.pathKey)
            defaults.set(newRouteDefaults.movement?.rawValue, forKey: NewRouteDefaults.movementKey)
        }
    }
    @Published var speedUnit: SpeedUnit { didSet { defaults.set(speedUnit.rawValue, forKey: "shift.speedUnit") } }
    @Published var turnJumpLeadSeconds: Int {
        didSet {
            let value = TurnJumpLead.bounded(turnJumpLeadSeconds)
            if value != turnJumpLeadSeconds { turnJumpLeadSeconds = value }
            defaults.set(value, forKey: TurnJumpLead.defaultsKey)
        }
    }
    @Published var liveActivities: Bool { didSet { save(liveActivities, "liveActivities") } }
    @Published var hideLocation: Bool {
        didSet {
            save(hideLocation, "hideLocation")
            if injectedDefaults == nil, hideLocation != oldValue { HomeWidgetPublisher.refreshLockScreenPrivacy() }
        }
    }
    @Published var hideIslandLocation: Bool { didSet { save(hideIslandLocation, "hideIslandLocation") } }
    @Published var lockScreenProgress: Bool { didSet { save(lockScreenProgress, "lockScreenProgress") } }
    @Published var islandProgress: Bool { didSet { save(islandProgress, "islandProgress") } }
    @Published var islandTimer: Bool { didSet { save(islandTimer, "islandTimer") } }
    @Published var showFindMyStatus: Bool { didSet { save(showFindMyStatus, "showFindMyStatus") } }
    @Published var showLife360Status: Bool { didSet { save(showLife360Status, "showLife360Status") } }
    @Published var showSavedPinsOnMap: Bool { didSet { save(showSavedPinsOnMap, "showSavedPinsOnMap") } }
    @Published var showNamedAreasOnMap: Bool { didSet { save(showNamedAreasOnMap, "showNamedAreasOnMap") } }
    @Published var showVPNShortcut: Bool { didSet { save(showVPNShortcut, "showVPNShortcut") } }
    @Published var mapInterface: MapInterfacePreferences {
        didSet {
            guard mapInterface != oldValue, let data = try? JSONEncoder().encode(mapInterface) else { return }
            defaults.set(data, forKey: MapInterfacePreferences.defaultsKey)
        }
    }
    @Published var heldLocationSymbol: MapLocationSymbol {
        didSet { defaults.set(heldLocationSymbol.rawValue, forKey: MapLocationSymbol.Usage.held.rawValue) }
    }
    @Published var movingLocationSymbol: MapLocationSymbol {
        didSet { defaults.set(movingLocationSymbol.rawValue, forKey: MapLocationSymbol.Usage.moving.rawValue) }
    }
    @Published var mapPinSize: Double {
        didSet {
            let value = MapPinSize.bounded(mapPinSize)
            if value != mapPinSize { mapPinSize = value }
            defaults.set(value, forKey: "locus.mapPinSize")
        }
    }
    @Published var stopPauseFinish: StopPauseFinish {
        didSet {
            if oldValue != stopPauseFinish { defaults.set(stopPauseFinish.rawValue, forKey: StopPauseFinish.key) }
        }
    }
    @Published var material: AppearanceMaterial {
        didSet {
            guard material != oldValue,
                  let data = try? JSONEncoder().encode(AppearanceOverrides(material: material)) else { return }
            defaults.set(data, forKey: AppearanceOverrides.defaultsKey)
        }
    }
    var glassPanel: Bool { material == .glass }
    @Published var interfaceScale: InterfaceScale {
        didSet {
            let defaults = self.defaults
            guard interfaceScale != InterfaceScale.stored(in: defaults) else { return }
            defaults.set(interfaceScale.rawValue, forKey: InterfaceScale.defaultsKey)
        }
    }
    @Published var connectionAlerts: Bool { didSet { save(connectionAlerts, "connectionAlerts") } }
    @Published var connectionCheckSeconds: Int {
        willSet {
            // A queued writer can reach admission before SwiftUI observes the stepper.
            if injectedDefaults == nil, newValue < connectionCheckSeconds {
                SessionLifetime.shared.limitHeartbeat(to: newValue)
            }
        }
        didSet {
            let bounded = SessionTiming.checkSeconds(connectionCheckSeconds)
            if bounded != connectionCheckSeconds { connectionCheckSeconds = bounded }
            defaults.set(bounded, forKey: "shift.connectionCheckSeconds")
        }
    }
    @Published var reminderMinutes: Int {
        didSet {
            let minutes = SessionSafety.checkInMinutes(reminderMinutes)
            if minutes != reminderMinutes { reminderMinutes = minutes }
            save(minutes, "reminderMinutes")
        }
    }
    @Published var nextAutoStopMinutes: Int {
        didSet { SessionSafety.setNextLimit(nextAutoStopMinutes, in: defaults) }
    }
    @Published var appearance: String { didSet { save(appearance, "appearance") } }
    @Published var appLockEnabled: Bool {
        didSet {
            save(appLockEnabled, "appLockEnabled")
            if injectedDefaults == nil, appLockEnabled != oldValue { HomeWidgetPublisher.refreshLockScreenPrivacy() }
        }
    }
    @Published var hideInAppSwitcher: Bool { didSet { save(hideInAppSwitcher, "hideInAppSwitcher") } }
    @Published var saveRecentLocations: Bool { didSet { save(saveRecentLocations, "saveRecentLocations") } }
    @Published var recentHistoryRetention: RecentHistoryRetention { didSet { save(recentHistoryRetention.rawValue, "recentHistoryRetention") } }
    @Published var panelShortcuts: [PanelShortcut] {
        didSet {
            let normalized = PanelShortcut.normalized(panelShortcuts)
            if panelShortcuts != normalized { panelShortcuts = normalized }
            save(normalized.map(\.rawValue), "panelShortcuts")
        }
    }
    @Published var visualStyle: ElsepinVisualStyle {
        didSet {
            guard visualStyle != oldValue else { return }
            defaults.set(visualStyle.rawValue, forKey: ElsepinAppearanceSelection.styleKey)
            publishAppearance()
        }
    }
    @Published private(set) var iconSelection: ElsepinIconSelection
    private let injectedDefaults: UserDefaults?
    private var defaults: UserDefaults { injectedDefaults ?? AppDataWorkspace.defaults }
    private var deviceDefaults: UserDefaults { injectedDefaults ?? .standard }

    func confirmIcon(_ selection: ElsepinIconSelection) {
        guard iconSelection != selection else { return }
        iconSelection = selection
        deviceDefaults.set(selection.id, forKey: ElsepinAppearanceSelection.iconKey)
        publishAppearance()
    }

    func publishAppearance() {
        guard !AppDataWorkspace.shared.isDemo else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let container = WidgetLibrary.containerURL,
              let data = try? encoder.encode(ElsepinAppearanceSelection(style: visualStyle, icon: iconSelection)) else { return }
        let destination = container.appendingPathComponent("ShiftAppearance.json")
        guard (try? Data(contentsOf: destination)) != data else { return }
        do {
            try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            WidgetCenter.shared.reloadAllTimelines()
        } catch { /* In-app choices still persist when shared widget storage is unavailable. */ }
    }

    init(defaults suppliedDefaults: UserDefaults? = nil) {
        self.injectedDefaults = suppliedDefaults
        let defaults = suppliedDefaults ?? AppDataWorkspace.defaults
        let device = suppliedDefaults ?? UserDefaults.standard
        mapPower = DisplayEnergyPolicy.MapPower(rawValue: defaults.integer(forKey: DisplayEnergyPolicy.MapPower.key)) ?? .followPhone
        newRouteDefaults = NewRouteDefaults(
            path: defaults.string(forKey: NewRouteDefaults.pathKey).flatMap(RouteNetwork.init(rawValue:)),
            movement: defaults.string(forKey: NewRouteDefaults.movementKey).flatMap(TravelMode.init(rawValue:)))
        speedUnit = SpeedUnit(rawValue: defaults.string(forKey: "shift.speedUnit") ?? "") ?? .mph
        turnJumpLeadSeconds = TurnJumpLead.stored(in: defaults)
        let branding = ElsepinAppearanceSelection(defaults: defaults)
        visualStyle = branding.style
        iconSelection = ElsepinAppearanceSelection(defaults: device).icon
        stopPauseFinish = StopPauseFinish.stored(in: defaults)
        material = AppearanceOverrides.stored(in: defaults).material
        interfaceScale = InterfaceScale.stored(in: defaults)
        connectionCheckSeconds = SessionTiming.checkSeconds(defaults.object(forKey: "shift.connectionCheckSeconds") as? Int ?? SessionTiming.defaultCheckSeconds)
        panelShortcuts = PanelShortcut.normalized((defaults.stringArray(forKey: "locus.panelShortcuts") ?? []).compactMap(PanelShortcut.init(rawValue:)))
        defaults.register(defaults: [
            "locus.liveActivities": true, "locus.hideLocation": false,
            "locus.hideIslandLocation": false,
            "locus.connectionAlerts": true, "locus.reminderMinutes": 60,
            "locus.appearance": "theme", "locus.lockScreenProgress": true,
            "locus.islandProgress": true, "locus.islandTimer": true,
            "locus.showFindMyStatus": false, "locus.showLife360Status": false,
            "locus.showSavedPinsOnMap": true, "locus.showNamedAreasOnMap": true,
            "locus.appLockEnabled": false, "locus.hideInAppSwitcher": false,
            "locus.saveRecentLocations": true, "locus.recentHistoryRetention": RecentHistoryRetention.forever.rawValue
        ])
        liveActivities = defaults.bool(forKey: "locus.liveActivities")
        hideLocation = defaults.bool(forKey: "locus.hideLocation")
        hideIslandLocation = defaults.bool(forKey: "locus.hideIslandLocation")
        lockScreenProgress = defaults.bool(forKey: "locus.lockScreenProgress")
        islandProgress = defaults.bool(forKey: "locus.islandProgress")
        islandTimer = defaults.bool(forKey: "locus.islandTimer")
        showFindMyStatus = defaults.bool(forKey: "locus.showFindMyStatus")
        showLife360Status = defaults.bool(forKey: "locus.showLife360Status")
        showSavedPinsOnMap = defaults.bool(forKey: "locus.showSavedPinsOnMap")
        showNamedAreasOnMap = defaults.bool(forKey: "locus.showNamedAreasOnMap")
        showVPNShortcut = defaults.bool(forKey: "locus.showVPNShortcut")
        mapInterface = defaults.data(forKey: MapInterfacePreferences.defaultsKey)
            .flatMap { try? JSONDecoder().decode(MapInterfacePreferences.self, from: $0) } ?? MapInterfacePreferences()
        heldLocationSymbol = MapLocationSymbol.stored(.held, in: defaults)
        movingLocationSymbol = MapLocationSymbol.stored(.moving, in: defaults)
        mapPinSize = MapPinSize.bounded((defaults.object(forKey: "locus.mapPinSize") as? Double) ?? MapPinSize.defaultValue)
        connectionAlerts = defaults.bool(forKey: "locus.connectionAlerts")
        reminderMinutes = SessionSafety.checkInMinutes(defaults.integer(forKey: "locus.reminderMinutes"))
        nextAutoStopMinutes = SessionSafety.nextLimit(in: defaults)
        // Legacy color preferences remain readable in backups; themes now own color mode.
        appearance = "theme"
        appLockEnabled = device.bool(forKey: "locus.appLockEnabled")
        hideInAppSwitcher = device.bool(forKey: "locus.hideInAppSwitcher")
        saveRecentLocations = defaults.bool(forKey: "locus.saveRecentLocations")
        recentHistoryRetention = RecentHistoryRetention(rawValue: defaults.string(forKey: "locus.recentHistoryRetention") ?? "") ?? .forever
    }

    var colorScheme: ColorScheme? {
        let resolved = visualStyle.defaultAppearance
        return resolved == "dark" ? .dark : resolved == "light" ? .light : nil
    }

    /// Rehydrate the live object after the reset policy removes preference keys.
    func reloadAfterReset() {
        let fresh = SessionPreferences(defaults: injectedDefaults)
        mapPower = fresh.mapPower
        newRouteDefaults = fresh.newRouteDefaults
        speedUnit = fresh.speedUnit
        turnJumpLeadSeconds = fresh.turnJumpLeadSeconds
        liveActivities = fresh.liveActivities; hideLocation = fresh.hideLocation
        hideIslandLocation = fresh.hideIslandLocation; lockScreenProgress = fresh.lockScreenProgress
        islandProgress = fresh.islandProgress; islandTimer = fresh.islandTimer
        showFindMyStatus = fresh.showFindMyStatus; showLife360Status = fresh.showLife360Status
        showSavedPinsOnMap = fresh.showSavedPinsOnMap; showNamedAreasOnMap = fresh.showNamedAreasOnMap
        heldLocationSymbol = fresh.heldLocationSymbol
        movingLocationSymbol = fresh.movingLocationSymbol
        mapPinSize = fresh.mapPinSize
        connectionAlerts = fresh.connectionAlerts
        interfaceScale = fresh.interfaceScale
        mapInterface = fresh.mapInterface
        showVPNShortcut = fresh.showVPNShortcut
        connectionCheckSeconds = fresh.connectionCheckSeconds; reminderMinutes = fresh.reminderMinutes
        nextAutoStopMinutes = fresh.nextAutoStopMinutes
        appearance = fresh.appearance; appLockEnabled = fresh.appLockEnabled
        hideInAppSwitcher = fresh.hideInAppSwitcher; saveRecentLocations = fresh.saveRecentLocations
        recentHistoryRetention = fresh.recentHistoryRetention; panelShortcuts = fresh.panelShortcuts
        stopPauseFinish = fresh.stopPauseFinish
        material = fresh.material
        visualStyle = fresh.visualStyle
        publishAppearance()
    }

    private func save(_ value: Any, _ key: String) {
        DeveloperLogStore.shared.record("preference_changed", ["preference": key, "value": String(describing: value)])
        let target = ["appLockEnabled", "hideInAppSwitcher"].contains(key) ? deviceDefaults : defaults
        target.set(value, forKey: "locus.\(key)")
    }
}
