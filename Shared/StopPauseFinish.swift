import Foundation

/// The finish applies only to the two live route controls. Neither a theme
/// change nor an upgrade from Map surfaces opts a user into glass buttons.
enum StopPauseFinish: String, CaseIterable, Codable {
    case solid, glass
    static let key = "shift.route.stopPauseFinish"
    var title: String { self == .glass ? "Liquid Glass" : "Solid" }

    static func stored(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .solid
    }

    /// A temporary accessibility or OS fallback must not overwrite the choice.
    func resolved(supportsGlass: Bool, reduceTransparency: Bool, increasedContrast: Bool) -> Self {
        supportsGlass && !reduceTransparency && !increasedContrast ? self : .solid
    }
}
