import SwiftUI

/// Refract the SwiftUI artwork behind a control. The control itself stays sharp and interactive.
struct ElsepinLensStage<Artwork: View, Control: View>: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverPoint: CGPoint?
    @Environment(\.colorSchemeContrast) private var contrast
    private let artwork: Artwork
    private let control: Control

    init(@ViewBuilder artwork: () -> Artwork, @ViewBuilder control: () -> Control) {
        self.artwork = artwork()
        self.control = control()
    }

    private var usesLens: Bool {
        SurfaceMaterialPolicy.usesGlass(selected: preferences.glassPanel, reduceTransparency: reduceTransparency,
                                        increasedContrast: contrast == .increased, lowPower: session.lowPower,
                                        allowInLowPower: false)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear.accessibilityHidden(true)
            control
                .foregroundStyle(Color.primary)
                .background {
                    if !usesLens {
                        Capsule()
                            .fill(ElsepinPalette.color(.surface, style: preferences.visualStyle))
                            .overlay { Capsule().strokeBorder(Color.primary.opacity(0.55), lineWidth: 1) }
                            .allowsHitTesting(false)
                    }
                }
                .anchorPreference(key: LensBounds.self, value: .bounds) { $0 }
                .padding(12)
        }
        .backgroundPreferenceValue(LensBounds.self) { anchor in
            GeometryReader { geometry in
                let source = artwork.frame(width: geometry.size.width, height: geometry.size.height)
                if usesLens, let anchor {
                    let lens = geometry[anchor]
                    let fixedLight = CGPoint(x: lens.midX - 60, y: lens.midY - 80)
                    let light = reduceMotion ? fixedLight : (hoverPoint ?? fixedLight)
                    source.layerEffect(
                        ShaderLibrary.elsepinRefraction(.boundingRect, .float2(lens.origin), .float2(lens.size),
                                                        .float2(light)),
                        maxSampleOffset: CGSize(width: 115, height: 115)
                    )
                } else {
                    source
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipped()
        .onContinuousHover { phase in
            guard usesLens, !reduceMotion else { return }
            switch phase {
            case .active(let point): hoverPoint = point
            case .ended: hoverPoint = nil
            }
        }
    }
}

private struct LensBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}
