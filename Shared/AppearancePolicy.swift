// Copyright (c) 2026 N3mo Studio
// SPDX-License-Identifier: MIT
import Foundation

/// Theme presets are presentation only. Never use them to recreate a map, route,
/// session or navigation stack. Stored raw values are part of backup compatibility.
enum AppearanceMaterial: String, Codable, CaseIterable, Sendable {
    case solid, glass

    // Keep the existing wire values for older backups.
    var title: String { self == .glass ? "Liquid Glass" : "Solid" }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        // All former theme defaults were solid. Normalize old defaults/backups
        // here so the picker and import preview never receive a hidden choice.
        guard let material = raw == "theme" ? Self.solid : Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown surface")
        }
        self = material
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// The legacy font and text-size fields remain readable in backups. Exports keep
/// the values older versions expect, independently of the new layout scale.
enum AppearanceFont: String, Codable, CaseIterable, Sendable { case theme, system, rounded, serif, monospaced }
enum AppearanceTextSize: String, Codable, CaseIterable, Sendable { case theme, compact, standard, large }

enum AppearanceFixed {
    static let font = AppearanceFont.rounded
    static let textSize = AppearanceTextSize.compact
}

enum InterfaceScale: Int, Codable, CaseIterable, Sendable {
    case ultraCompact = -2, extraCompact = -1
    case smallest = 0, small, standard, large, largest

    static let defaultsKey = "shift.interfaceScale"
    var compactSteps: Int { max(0, Self.smallest.rawValue - rawValue) }
    var usesCompactLayout: Bool { rawValue <= Self.smallest.rawValue }

    static func stored(in defaults: UserDefaults) -> Self {
        (defaults.object(forKey: defaultsKey) as? Int).flatMap(Self.init(rawValue:)) ?? .ultraCompact
    }

    var title: String {
        switch self {
        case .ultraCompact: return "Ultra compact"
        case .extraCompact: return "Extra compact"
        case .smallest: return "Compact"
        case .small: return "Small"
        case .standard: return "Standard"
        case .large: return "Large"
        case .largest: return "Largest"
        }
    }
}

/// The only user-adjustable surface choice is the material. Older stored `font` and
/// `textSize` values are ignored when decoding.
struct AppearanceOverrides: Codable, Equatable, Sendable {
    static let defaultsKey = "shift.appearanceOverrides.v1"
    var material = AppearanceMaterial.glass

    static func stored(in defaults: UserDefaults) -> Self {
        if let data = defaults.data(forKey: defaultsKey),
           let overrides = try? JSONDecoder().decode(Self.self, from: data) {
            return overrides
        }
        if let legacyGlass = defaults.object(forKey: "locus.glassPanel") as? Bool {
            return Self(material: legacyGlass ? .glass : .solid)
        }
        return Self()
    }

    func material(for style: ElsepinVisualStyle) -> AppearanceMaterial { material }
}

extension ElsepinVisualStyle {
    /// A theme selection sets the whole palette, not just a tint. Explicit user
    /// overrides are resolved separately and survive switching themes.
    var defaultAppearance: String {
        switch self {
        case .afterhours, .ion, .ember, .titanium: return "dark"
        case .porcelain, .bloom, .blueprint, .sand: return "light"
        case .glacier: return "system"
        }
    }
}
