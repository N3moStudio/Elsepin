import SwiftUI

struct ElsepinCanvas: View {
    @Environment(\.elsepinVisualStyle) private var style
    var body: some View { ElsepinPalette.color(.canvas, style: style).ignoresSafeArea() }
}

struct ElsepinScreen: ViewModifier {
    @Environment(\.interfaceScale) private var scale
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { ElsepinCanvas() }
            .listStyle(.insetGrouped)
            .listRowSpacing(8)
            .listSectionSpacing(20 + scale.extraTextSpacing)
            .environment(\.defaultMinListRowHeight, 52)
    }
}

private struct ElsepinTitle: ViewModifier {
    @Environment(\.elsepinVisualStyle) private var style
    let role: Font.TextStyle
    let fallbackWeight: Font.Weight

    @ViewBuilder func body(content: Content) -> some View {
        if style == .bloom {
            content.font(.system(role, weight: .semibold))
                .tracking(role == .largeTitle ? -0.7 : -0.25)
                .lineSpacing(1)
        } else {
            content.font(.system(role, weight: fallbackWeight))
        }
    }
}

private struct ElsepinSupportingText: ViewModifier {
    let font: Font
    @Environment(\.elsepinVisualStyle) private var style

    @ViewBuilder func body(content: Content) -> some View {
        content.font(font)
            .lineSpacing(style == .bloom ? 2 : 0)
            .foregroundStyle(ElsepinPalette.color(.muted, style: style))
    }
}

extension View {
    func elsepinTitle(_ role: Font.TextStyle = .title2, fallbackWeight: Font.Weight = .bold) -> some View {
        modifier(ElsepinTitle(role: role, fallbackWeight: fallbackWeight))
    }
    func elsepinSupportingText(_ font: Font = .subheadline) -> some View {
        modifier(ElsepinSupportingText(font: font))
    }
}

struct ElsepinRowIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.body.weight(.medium))
            .foregroundStyle(ElsepinTheme.accent)
            .frame(width: 38, height: 38)
            .background(ElsepinTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct ElsepinActionStyle: ButtonStyle {
    @Environment(\.elsepinVisualStyle) private var style
    enum Kind: Equatable { case primary, secondary, destructive, row }
    var kind: Kind = .primary
    // Pilot on the map's action buttons before extending this behavior elsewhere.
    var immediatePress: Bool = false
    var compact: Bool = false
    var cornerRadius: CGFloat? = nil
    var horizontalPadding: CGFloat = 13
    var fullWidth = false
    var overMap = false
    var disabledRowOpacity: Double = 0.4
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var foreground: Color { kind == .primary ? ElsepinTheme.onAccent : kind == .destructive ? ElsepinTheme.danger : .primary }
    private var background: Color { kind == .primary ? ElsepinTheme.accent : kind == .destructive ? ElsepinTheme.danger.opacity(0.09) : Color.primary.opacity(0.07) }
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let radius = (style == .bloom ? cornerRadius : nil) ?? CGFloat(style.cornerRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let surface = configuration.label
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: fullWidth ? .leading : .center)
            .padding(.horizontal, horizontalPadding).frame(minHeight: compact ? 44 : 48)
            .foregroundStyle(foreground)
            .background(background, in: shape)
            .background {
                if overMap {
                    shape.fill(ElsepinPalette.color(.surface, style: style).opacity(0.76))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        if kind == .row {
            configuration.label
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .opacity(enabled ? (configuration.isPressed ? 0.62 : 1) : disabledRowOpacity)
        } else if immediatePress {
            let pressed = enabled && configuration.isPressed
            surface
                .opacity(enabled ? 1 : 0.40)
                // Touch-down is immediate. Only visual feedback settles on release;
                // changing labels, enabled state and action execution are not delayed.
                .animation(pressed || reduceMotion || !enabled ? nil : .spring(response: 0.24, dampingFraction: 1)) { content in
                    content
                        .opacity(pressed ? 0.78 : 1)
                        .scaleEffect(pressed && !reduceMotion ? 0.975 : 1)
                }
                .transaction { transaction in
                    if reduceMotion || !enabled {
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                }
        } else {
            surface
                .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.40)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: configuration.isPressed)
        }
    }
}

extension View {
    func elsepinRowAction(destructive: Bool = false) -> some View {
        buttonStyle(ElsepinActionStyle(kind: destructive ? .destructive : .secondary,
            immediatePress: true, compact: true, fullWidth: true))
    }

    func elsepinScreen() -> some View { modifier(ElsepinScreen()) }
}

// Content uses opaque surfaces; glass is reserved for floating map controls.
struct ElsepinSettingsCanvas: View {
    var body: some View { ElsepinCanvas().allowsHitTesting(false).accessibilityHidden(true) }
}

struct ElsepinSettingsScreen: ViewModifier {
    @Environment(\.interfaceScale) private var scale
    @Environment(\.elsepinVisualStyle) private var style
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { ElsepinSettingsCanvas() }
            .listStyle(.insetGrouped)
            .listRowSpacing(0)
            .listSectionSpacing((style == .porcelain ? 28 : 24) + scale.extraTextSpacing)
            .environment(\.defaultMinListRowHeight, 56)
            .tint(ElsepinTheme.accent)
    }
}

private struct ElsepinSettingsRowSurface: View {
    @Environment(\.elsepinVisualStyle) private var style
    var body: some View { ElsepinPalette.color(.surface, style: style) }
}

extension View {
    func elsepinSettingsScreen() -> some View { modifier(ElsepinSettingsScreen()) }
    func elsepinSettingsRows() -> some View {
        listRowBackground(ElsepinSettingsRowSurface())
            .listRowSeparatorTint(Color.primary.opacity(0.10))
    }
}

struct ElsepinSettingsCard<Content: View>: View {
    @Environment(\.elsepinVisualStyle) private var style
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous))
    }
}

struct ElsepinSettingsIcon: View {
    @Environment(\.elsepinVisualStyle) private var style
    let symbol: String
    var color: Color = ElsepinTheme.accent
    var body: some View {
        let fillShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Image(systemName: symbol).font(.system(size: 18, weight: style == .bloom ? .medium : .semibold))
            .foregroundStyle(color)
            .frame(width: 38, height: 38)
            .background(color.opacity(0.10), in: fillShape)
            .overlay { fillShape.strokeBorder(color.opacity(0.12), lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}

struct ElsepinSettingsPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.68 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct ElsepinAcknowledgmentsView: View {
    private var notices: String {
        guard let url = Bundle.main.url(forResource: "OpenSourceNotices", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "The bundled notices could not be opened. The full copyright and license notices are also included with the source."
        }
        return text
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ElsepinSignature()
                Text("Built on open source").font(.title2.weight(.bold))
                Text(notices).font(.footnote).textSelection(.enabled)
            }.frame(maxWidth: 700, alignment: .leading).padding(24).frame(maxWidth: .infinity)
        }.background { ElsepinCanvas() }
            .loggedNavigationTitle("Acknowledgments").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ElsepinEditorEmbeddedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var elsepinEditorEmbedded: Bool {
        get { self[ElsepinEditorEmbeddedKey.self] }
        set { self[ElsepinEditorEmbeddedKey.self] = newValue }
    }
}

/// Editors can be pushed in a route workflow or opened independently in Library.
struct ElsepinEditorContainer<Content: View>: View {
    @Environment(\.elsepinEditorEmbedded) private var embedded
    @ViewBuilder var content: () -> Content
    var body: some View {
        // Native Back also owns interactive edge-pop. Never hide it in a pushed editor.
        if embedded { content() }
        else { NavigationStack { content().environment(\.elsepinEditorEmbedded, true) } }
    }
}
