import SwiftUI
import UIKit

struct ElsepinStyleTrait: UITraitDefinition {
    static let defaultValue = ElsepinVisualStyle.defaultStyle.rawValue
    static let affectsColorAppearance = true
}
private struct ElsepinVisualStyleKey: EnvironmentKey { static let defaultValue = ElsepinVisualStyle.defaultStyle }
extension ElsepinVisualStyleKey: UITraitBridgedEnvironmentKey {
    static func read(from traits: UITraitCollection) -> ElsepinVisualStyle {
        ElsepinVisualStyle(storedValue: traits[ElsepinStyleTrait.self])
    }
    static func write(to traits: inout UIMutableTraits, value: ElsepinVisualStyle) {
        traits[ElsepinStyleTrait.self] = value.rawValue
    }
}
private struct ElsepinIconDesignKey: EnvironmentKey { static let defaultValue = ElsepinIconDesign.glacier }
extension EnvironmentValues {
    var elsepinVisualStyle: ElsepinVisualStyle {
        get { self[ElsepinVisualStyleKey.self] }
        set { self[ElsepinVisualStyleKey.self] = newValue }
    }
    var elsepinIconDesign: ElsepinIconDesign {
        get { self[ElsepinIconDesignKey.self] }
        set { self[ElsepinIconDesignKey.self] = newValue }
    }
}

/// Monochrome counterparts of the independently selectable app icons.
struct ElsepinMark: Shape {
    var design: ElsepinIconDesign?
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let selected = design ?? .glacier
        switch selected {
        case .glacier:
            p.move(to: CGPoint(x: 3, y: 11)); p.addLine(to: CGPoint(x: 22, y: 2))
            p.addLine(to: CGPoint(x: 13, y: 21)); p.addLine(to: CGPoint(x: 11, y: 13)); p.closeSubpath()
        case .afterhours:
            let orbit = Path(ellipseIn: CGRect(x: 3, y: 7, width: 18, height: 10))
            p.addPath(orbit, transform: CGAffineTransform(translationX: 12, y: 12).rotated(by: -.pi / 4).translatedBy(x: -12, y: -12))
            p.addEllipse(in: CGRect(x: 9, y: 9, width: 6, height: 6))
            p.addEllipse(in: CGRect(x: 3, y: 3, width: 3, height: 3))
            p.addEllipse(in: CGRect(x: 18, y: 18, width: 3, height: 3))
        case .porcelain:
            p.move(to: CGPoint(x: 6, y: 18)); p.addLine(to: CGPoint(x: 18, y: 6))
            p.move(to: CGPoint(x: 8, y: 6)); p.addLine(to: CGPoint(x: 18, y: 6)); p.addLine(to: CGPoint(x: 18, y: 16))
        case .ionJumpgate, .titaniumJumpgate, .prismJumpgate:
            p.move(to: CGPoint(x: 12, y: 4)); p.addLine(to: CGPoint(x: 5, y: 10))
            p.addLine(to: CGPoint(x: 5, y: 15)); p.addLine(to: CGPoint(x: 7, y: 17))
            p.move(to: CGPoint(x: 12, y: 21)); p.addLine(to: CGPoint(x: 20, y: 14))
            p.addLine(to: CGPoint(x: 20, y: 10))
            p = p.strokedPath(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            p.addEllipse(in: CGRect(x: 14.5, y: 5.5, width: 4, height: 4))
        case .emberSwitchpath:
            p.move(to: CGPoint(x: 4, y: 19)); p.addLine(to: CGPoint(x: 11, y: 19))
            p.addLine(to: CGPoint(x: 11, y: 10)); p.addLine(to: CGPoint(x: 20, y: 10))
            p = p.strokedPath(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            p.addEllipse(in: CGRect(x: 18, y: 2, width: 4, height: 4))
        }
        if ElsepinIconDesign.originals.contains(selected) {
            p = p.strokedPath(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
        let scale = min(rect.width, rect.height) / 26
        return p.applying(CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(translationX: rect.midX - scale * 12, y: rect.midY - scale * 12)))
    }
}

/// Resolve environment values in an installed View, never in Shape.path(in:).
struct ElsepinAppMark: View {
    @Environment(\.elsepinIconDesign) private var inheritedDesign
    var design: ElsepinIconDesign?
    var body: some View { ElsepinMark(design: design ?? inheritedDesign).fill(.foreground) }
}

/// Native dynamic colors follow the window trait without recreating the map.
enum ElsepinPalette {
    static let accent = color(.accent)
    static let onAccent = color(.onAccent)
    static let secondary = color(.secondary)
    static let canvas = color(.canvas)
    static let surface = color(.surface)
    static let good = adaptive(0x237447, 0x83D7A2)
    static let warning = adaptive(0x8D5100, 0xF5C36B)
    static let danger = adaptive(0xB52243, 0xFF9AAD)
    static func color(_ ink: ElsepinVisualStyle.Ink, style: ElsepinVisualStyle? = nil, dark: Bool? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let selected = style ?? ElsepinVisualStyle(storedValue: traits[ElsepinStyleTrait.self])
            return uiColor(selected.hex(ink, dark: dark ?? (traits.userInterfaceStyle == .dark)))
        })
    }
    private static func uiColor(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { uiColor($0.userInterfaceStyle == .dark ? dark : light) })
    }
}

struct ElsepinSignature: View {
    var body: some View {
        Text("ELSEPIN").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(.secondary)
            .accessibilityLabel("Elsepin")
    }
}
struct ElsepinWidgetBrand: View {
    var design: ElsepinIconDesign?
    var body: some View {
        HStack(spacing: 7) {
            ElsepinAppMark(design: design).foregroundStyle(.primary).frame(width: 18, height: 18).accessibilityHidden(true)
            Text("Elsepin").font(.subheadline.weight(.semibold))
        }.accessibilityElement(children: .combine)
    }
}
enum ElsepinWidgetAppearance {
    static func read() -> ElsepinAppearanceSelection {
        guard let folder = WidgetLibrary.containerURL,
              let data = try? Data(contentsOf: folder.appendingPathComponent("ShiftAppearance.json")), data.count <= 4096,
              let appearance = try? JSONDecoder().decode(ElsepinAppearanceSelection.self, from: data) else {
            return ElsepinAppearanceSelection()
        }
        return appearance
    }
}
