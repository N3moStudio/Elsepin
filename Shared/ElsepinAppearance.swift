import Foundation

/// Interface style and Home Screen artwork deliberately have separate storage.
enum ElsepinVisualStyle: String, CaseIterable, Identifiable, Sendable {
    case glacier, afterhours, porcelain, ion, ember, bloom, blueprint, titanium, sand
    static let defaultStyle = ElsepinVisualStyle.porcelain
    /// Keep the historical replacement for retired themes when opening an older backup.
    static let retiredStyles: [String: ElsepinVisualStyle] = ["abyss": .bloom]
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var detail: String {
        switch self {
        case .glacier: return "Ice blue & silver"
        case .afterhours: return "Ink & violet"
        case .porcelain: return "Chalk & graphite"
        case .ion: return "Citron & graphite"
        case .ember: return "Copper & charcoal"
        case .bloom: return "Petal pink & berry"
        case .blueprint: return "Paper & cobalt"
        case .titanium: return "Platinum & ink"
        case .sand: return "Warm ivory & walnut"
        }
    }
    var cornerRadius: Double { self == .afterhours ? 28 : (self == .porcelain || self == .sand) ? 13 : 20 }
    init(storedValue: String?) { self = storedValue.flatMap(Self.resolve) ?? Self.defaultStyle }
    /// Returns nil only for names this version has never known.
    static func resolve(_ raw: String) -> Self? { Self(rawValue: raw) ?? retiredStyles[raw] }

    enum Ink: CaseIterable { case accent, onAccent, secondary, canvas, surface, text, muted }
    func hex(_ ink: Ink, dark: Bool) -> Int {
        let light: [Int], night: [Int]
        switch self {
        case .glacier:
            light = [0x255BA4, 0xFFFFFF, 0x3D6594, 0xF2F6FB, 0xFFFFFF, 0x17283B, 0x53667D]
            night = [0xB5D9FF, 0x10243D, 0xACCCF0, 0x111923, 0x1B2633, 0xEFF5FC, 0xA7BACF]
        case .afterhours:
            light = [0x7142A9, 0xFFFFFF, 0x67528F, 0xF4F1FA, 0xFFFFFF, 0x252037, 0x665879]
            night = [0xD1B4FF, 0x271440, 0xBFB0E4, 0x12101B, 0x211D2F, 0xF4EFFF, 0xB8ACCB]
        case .porcelain:
            light = [0x323B3F, 0xFFFFFF, 0x526777, 0xF6F5F2, 0xFFFFFF, 0x202221, 0x60635D]
            night = [0xDBE4E9, 0x20272A, 0xB7C7D1, 0x171715, 0x242421, 0xF3F3EB, 0xB9BCB0]
        case .ion:
            light = [0x516700, 0xFFFFFF, 0x53603B, 0xF4F7EC, 0xFFFFFF, 0x202719, 0x58634C]
            night = [0xD7FF4F, 0x182000, 0xBECD98, 0x10170D, 0x20291C, 0xF4F8E9, 0xB8C4A6]
        case .ember:
            light = [0xA74416, 0xFFFFFF, 0x79523E, 0xFCF4EE, 0xFFFFFF, 0x302019, 0x735A4D]
            night = [0xFF9C68, 0x321B0E, 0xDDB49D, 0x21150F, 0x33231B, 0xFFF2E9, 0xD1B8AA]
        case .bloom:
            light = [0x902755, 0xFFF9FB, 0x75475E, 0xF6EEEB, 0xFFFAF7, 0x30212B, 0x6C5261]
            night = [0xECA8CC, 0x35152A, 0xD7AFC4, 0x21191E, 0x31252C, 0xFFF2F8, 0xCDB1BF]
        case .blueprint:
            light = [0x2151C7, 0xFFFFFF, 0x415C8C, 0xEDF2FF, 0xFFFFFF, 0x132747, 0x526582]
            night = [0xA8C4FF, 0x10275C, 0xB2C4E6, 0x111B30, 0x202F4A, 0xF0F5FF, 0xB6C5DF]
        case .titanium:
            light = [0x475465, 0xFFFFFF, 0x536174, 0xF1F3F6, 0xFFFFFF, 0x222830, 0x5D6877]
            night = [0xD4DCE8, 0x202731, 0xBBC8DA, 0x15171B, 0x242830, 0xF2F5FA, 0xB6C0CE]
        case .sand:
            light = [0x804A29, 0xFFFFFF, 0x775334, 0xF3EDE1, 0xFFFCF6, 0x362B22, 0x705E4C]
            night = [0xEBC3A0, 0x382110, 0xD6C1A7, 0x1D1914, 0x302820, 0xFCF4E6, 0xCBBBA7]
        }
        let index: Int
        switch ink { case .accent: index = 0; case .onAccent: index = 1; case .secondary: index = 2
        case .canvas: index = 3; case .surface: index = 4; case .text: index = 5; case .muted: index = 6 }
        return (dark ? night : light)[index]
    }
}

/// Lenient on read so backups and widget snapshots from retired themes still load.
extension ElsepinVisualStyle: Codable {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let style = Self.resolve(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown theme"))
        }
        self = style
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum ElsepinIconDesign: String, CaseIterable, Codable, Identifiable, Sendable {
    case glacier, afterhours, porcelain
    case ionJumpgate, titaniumJumpgate, prismJumpgate, emberSwitchpath
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ionJumpgate: return "Ion Jumpgate"
        case .titaniumJumpgate: return "Titanium Jumpgate"
        case .prismJumpgate: return "Prism Jumpgate"
        case .emberSwitchpath: return "Ember Switchpath"
        default: return rawValue.capitalized
        }
    }
    // Asset identifiers must not depend on a localized display title.
    var assetStem: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var finishes: [ElsepinIconFinish] {
        switch self {
        case .glacier, .afterhours, .porcelain: return ElsepinIconFinish.allCases
        case .ionJumpgate, .titaniumJumpgate, .prismJumpgate, .emberSwitchpath: return [.standard]
        }
    }
    static let originals: [Self] = [.glacier, .afterhours, .porcelain]
    static let additions: [Self] = [.ionJumpgate, .titaniumJumpgate, .prismJumpgate, .emberSwitchpath]
}

enum ElsepinIconFinish: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard, dark, tinted
    var id: String { rawValue }
    var title: String { self == .standard ? "Default" : rawValue.capitalized }
}

struct ElsepinIconSelection: Codable, Equatable, Hashable, Identifiable, Sendable {
    var design: ElsepinIconDesign = .prismJumpgate
    var finish: ElsepinIconFinish = .standard
    var id: String { design.rawValue + "." + finish.rawValue }
    var assetName: String {
        if design == .glacier && finish == .standard { return "AppIcon" }
        return "AppIcon" + design.assetStem + (finish == .standard ? "" : finish.title)
    }
    var alternateName: String? { self == Self() ? nil : assetName }
    var previewName: String { "ShiftIcon-" + design.assetStem + "-" + finish.title }
    var title: String { design.finishes.count == 1 ? design.title : design.title + " · " + finish.title }
    static var all: [Self] {
        ElsepinIconDesign.allCases.flatMap { design in design.finishes.map { Self(design: design, finish: $0) } }
    }
    // UIKit's completion and SpringBoard's installed-name read can arrive in either order.
    func changeSucceeded(reportedError: Bool, installedName: String?) -> Bool {
        !reportedError || Self.installed(named: installedName) == self
    }

    static func installed(named name: String?) -> Self? {
        guard let name else { return Self() }
        return all.first { $0.assetName == name }
    }
}

/// SpringBoard can apply an icon before UIKit calls back, or while its alert
/// makes the scene inactive. Never require both signals or resubmit a change.
struct ElsepinIconChange {
    enum Outcome { case waiting, applied, failed }
    let id = UUID()
    let choice: ElsepinIconSelection
    let started: TimeInterval
    var reportedError: Bool?

    func outcome(installedName: String?, active: Bool, now: TimeInterval) -> Outcome {
        let elapsed = now - started
        let timedOut = elapsed >= 6
        guard active || timedOut else { return .waiting }
        if ElsepinIconSelection.installed(named: installedName) == choice { return .applied }
        // Allow time for the installed name to converge on a sideloaded app,
        // even when iOS reports a transient error or still returns the old name.
        guard timedOut || (reportedError != nil && elapsed >= 2) else { return .waiting }
        return choice.changeSucceeded(reportedError: reportedError ?? true, installedName: installedName)
            ? .applied : .failed
    }
}

struct ElsepinAppearanceSelection: Codable, Equatable, Sendable {
    var style: ElsepinVisualStyle = ElsepinVisualStyle.defaultStyle
    var icon: ElsepinIconSelection = .init()
    static let styleKey = "shift.visualStyle"
    static let iconKey = "shift.appIcon"
    init(style: ElsepinVisualStyle = ElsepinVisualStyle.defaultStyle, icon: ElsepinIconSelection = .init()) {
        self.style = style; self.icon = icon
    }
    init(defaults: UserDefaults) {
        style = ElsepinVisualStyle(storedValue: defaults.string(forKey: Self.styleKey))
        icon = defaults.string(forKey: Self.iconKey).flatMap { value in ElsepinIconSelection.all.first { $0.id == value } } ?? .init()
    }
}
