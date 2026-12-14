import Foundation

enum MapControlGroup: String, CaseIterable, Identifiable {
    case navigation = "Search and directions", tools = "Map tools", camera = "Camera"
    case jumps = "Jump controls", panel = "Route panel"
    var id: Self { self }
    var controls: [OptionalMapControl] { OptionalMapControl.allCases.filter { $0.group == self } }
}

enum OptionalMapControl: String, CaseIterable, Identifiable {
    case search, directions, edit, layers, draw, favorite, vpn, follow, overview
    case jump, jumpHint, details, progress, shortcuts
    var id: Self { self }
    var group: MapControlGroup {
        switch self {
        case .search, .directions: return .navigation
        case .edit, .layers, .draw, .favorite, .vpn: return .tools
        case .follow, .overview: return .camera
        case .jump, .jumpHint: return .jumps
        case .details, .progress, .shortcuts: return .panel
        }
    }
    var help: String {
        switch self {
        case .search: return "Opens place search before you start a route."
        case .directions: return "Shows the current step and opens turn directions during a route."
        case .edit: return "Opens the prepared route editor or the current trip details."
        case .layers: return "Opens map style, pins and other map options."
        case .draw: return "Opens the path drawing tools when no route is on the map."
        case .favorite: return "Shows a bookmark for the held location or route. Dropped pins have their own bookmark."
        case .vpn: return "Opens Development VPN when its map shortcut is enabled."
        case .follow: return "Centers the latest location. While following a route, tap to change orientation."
        case .overview: return "Fits a prepared or active route. Tap again to return to the previous detail view."
        case .jump: return "Choose a point on the active route. After a confirmed jump, Undo is available for ten seconds."
        case .jumpHint: return "Shows how to place the first jump marker when an active route is ready."
        case .details: return "Shows the route name and its actions during travel."
        case .progress: return "Shows distance remaining and route progress during travel."
        case .shortcuts: return "Shows the selected panel shortcuts above the tabs in their saved order."
        }
    }
    var title: String {
        switch self {
        case .search: return "Place search"
        case .directions: return "Turn directions"
        case .edit: return "Route editor"
        case .layers: return "Map options"
        case .draw: return "Draw a route"
        case .favorite: return "Favorite"
        case .vpn: return "VPN shortcut"
        case .follow: return "Follow and orientation"
        case .overview: return "Route overview"
        case .jump: return "Jump and undo"
        case .jumpHint: return "Jump hint"
        case .details: return "Route details"
        case .progress: return "Route progress"
        case .shortcuts: return "Panel shortcuts"
        }
    }
}

/// A separate choice from Liquid Glass | Solid. Simple is a guided map layout;
/// Advanced keeps the existing presets and custom controls.
enum MapViewMode: String, Codable, CaseIterable, Identifiable {
    case simple, advanced
    var id: Self { self }
    var title: String {
        switch self {
        case .simple: return "Simple"
        case .advanced: return "Advanced"
        }
    }
    var detail: String {
        switch self {
        case .simple: return "Simple keeps one search field, a recenter button and a short place card."
        case .advanced: return "Advanced keeps your saved layout, presets and map tools."
        }
    }
    /// A missing or unknown value keeps the existing layout. This is a
    /// conservative fallback, not a product claim.
    static func stored(_ raw: String?) -> Self {
        raw.flatMap(Self.init(rawValue:)) ?? .advanced
    }
    /// Simple exposes only the controls its four states need. It never edits a
    /// saved preset or the minimized choice.
    func permits(_ control: OptionalMapControl) -> Bool {
        switch self {
        case .advanced: return true
        case .simple: return [.search, .directions, .follow].contains(control)
        }
    }
}

struct MapLayoutPreset: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    // Unknown option IDs survive a round trip through an older app.
    var controls: Set<String>
    static let minimal = Self(id: "minimal", name: "Minimal", controls: [])
}

struct MapInterfacePreferences: Codable, Equatable {
    static let defaultsKey = "locus.mapInterface"
    var mode: MapViewMode = .advanced
    var showCoordinates = false
    var isMinimized = false
    var selectedID = MapLayoutPreset.minimal.id
    var presets: [MapLayoutPreset] = []

    var isSimple: Bool { mode == .simple }

    var selection: MapLayoutPreset {
        presets.first { $0.id == selectedID } ?? .minimal
    }
    func shows(_ control: OptionalMapControl) -> Bool {
        !isMinimized || selection.controls.contains(control.rawValue)
    }

    /// The single rule used by the map: the view mode, the saved preset and the
    /// current route context all agree before a control appears.
    func shows(_ control: OptionalMapControl, context: MapInterfaceContext, vpnShortcut: Bool) -> Bool {
        guard mode.permits(control), context.permits(control, vpnShortcut: vpnShortcut) else { return false }
        // Simple always shows its essential controls. It does not inherit a hidden
        // Advanced preset, and it never rewrites the saved preset or Minimize UI.
        return isSimple || shows(control)
    }
    mutating func addPreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let copy = MapLayoutPreset(id: UUID().uuidString, name: trimmed, controls: selection.controls)
        presets.append(copy)
        selectedID = copy.id
    }
    mutating func renameSelection(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = presets.firstIndex(where: { $0.id == selectedID }) else { return }
        presets[index].name = trimmed
    }
    mutating func deleteSelection() {
        presets.removeAll { $0.id == selectedID }
        selectedID = MapLayoutPreset.minimal.id
    }
    mutating func set(_ control: OptionalMapControl, visible: Bool) {
        guard selection.controls.contains(control.rawValue) != visible else { return }
        if selection.id == MapLayoutPreset.minimal.id { addPreset(named: "My layout") }
        guard let index = presets.firstIndex(where: { $0.id == selectedID }) else { return }
        if visible { presets[index].controls.insert(control.rawValue) }
        else { presets[index].controls.remove(control.rawValue) }
    }

    private enum CodingKeys: String, CodingKey { case mode, showCoordinates, isMinimized, selectedID, presets }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mode = MapViewMode.stored(try? values.decodeIfPresent(String.self, forKey: .mode))
        showCoordinates = try values.decodeIfPresent(Bool.self, forKey: .showCoordinates) ?? false
        isMinimized = try values.decodeIfPresent(Bool.self, forKey: .isMinimized) ?? false
        var ids: Set<String> = [MapLayoutPreset.minimal.id]
        let decoded = try values.decodeIfPresent([MapLayoutPreset].self, forKey: .presets) ?? []
        presets = decoded.filter { !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ids.insert($0.id).inserted }
        let requested = try? values.decode(String.self, forKey: .selectedID)
        selectedID = requested.flatMap { ids.contains($0) ? $0 : nil } ?? MapLayoutPreset.minimal.id
    }
}

enum MapInterfaceContext: String, CaseIterable, Identifiable {
    case idle = "Idle", prepared = "Prepared", running = "Running", paused = "Paused", recentJump = "Recent jump"
    var id: Self { self }
    var onRoute: Bool { self == .running || self == .paused || self == .recentJump }
    var action: String { self == .paused ? "Resume" : "Pause" }
    var actionIcon: String { self == .paused ? "play.fill" : "pause.fill" }

    func permits(_ control: OptionalMapControl, vpnShortcut: Bool) -> Bool {
        switch control {
        case .edit, .overview: return self != .idle
        case .search: return !onRoute
        case .draw: return self == .idle
        case .vpn: return vpnShortcut
        case .directions, .jump, .jumpHint, .details, .progress: return onRoute
        default: return true
        }
    }
}
