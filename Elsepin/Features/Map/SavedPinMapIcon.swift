import SwiftUI

extension SavedPlaceTint {
    var swatch: Color {
        switch self {
        case .mint: return ElsepinTheme.accent
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .orange: return .orange
        case .red: return .red
        }
    }

    fileprivate var pinInk: Color {
        switch self {
        case .mint: return ElsepinTheme.onAccent
        case .blue, .purple: return Color(uiColor: .systemBackground)
        case .pink, .orange, .red: return .black
        }
    }
}

/// The symbol remains centered on its coordinate; revealing the label never
/// shifts the pin. Tapping selects a preview; only Teleport sends a location.
struct SavedPinMapIcon: View {
    let pin: SavedPlace
    let selected: Bool
    // MapKit hosts/recycles annotation content outside the normal view ancestry.
    // Pass presentation values explicitly: EnvironmentObject can be absent there
    // and traps while a pin reappears after zooming or starting a route (build 76).
    let pinSize: Double
    let labelBackground: Color
    let preparesLocation: Bool
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            Group {
                if let emoji = pin.emoji, PinAppearance.isSingleEmoji(emoji) { Text(emoji) }
                else if pin.symbol == .pin {
                    // Color the pin itself so a route line can't fill its cutout.
                    Image(systemName: "mappin.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(pin.tint.pinInk, pin.tint.swatch)
                } else { Image(systemName: pin.symbol.rawValue) }
            }
                .font(.system(size: pinSize, weight: .medium, design: .rounded))
                .foregroundStyle(pin.tint.swatch)
                .frame(width: MapPinHitArea.savedIconSide(symbolSize: pinSize),
                       height: MapPinHitArea.savedIconSide(symbolSize: pinSize))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(pin.displayName)
            .accessibilityHint(preparesLocation ? "Shows the name and selects this pin. Tap Teleport to move." : "Shows or hides the name without changing your route.")
            .overlay(alignment: .top) {
                if selected {
                    Text(pin.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(labelBackground, in: Capsule())
                        .frame(maxWidth: 160).fixedSize(horizontal: true, vertical: true)
                        .offset(y: -30).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}
