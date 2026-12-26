import SwiftUI

enum PlaceAction: String {
    case showPin, planRoute, savePin, addStop

    var symbol: String {
        switch self {
        case .showPin: return "mappin.and.ellipse"
        case .planRoute: return "point.topleft.down.curvedto.point.bottomright.up"
        case .savePin: return "bookmark"
        case .addStop: return "plus.circle"
        }
    }
}

struct PlaceActionPanel: View {
    let name: String
    let address: String
    let isSaved: Bool
    var routeAllowsStop: Bool? = nil
    let onChoose: (PlaceAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinVisualStyle) private var style
    @Environment(\.interfaceScale) private var scale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contentHeight: CGFloat = 150

    // A nested sheet can scale a 44 pt control below 43 pt on screen.
    // Use the standard action size and take the extra space from outer padding.
    private let actionSize: CGFloat = 48

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8 + scale.extraTextSpacing) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3 + scale.extraTextSpacing) {
                        Text(name).elsepinTitle(.headline).accessibilityAddTraits(.isHeader)
                        if !address.isEmpty { Text(address).elsepinSupportingText(.footnote) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                            .frame(width: actionSize, height: actionSize).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close place actions")
                }
                Divider()
                if typeSize.isAccessibilitySize {
                    verticalActions
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { actions(horizontal: true) }
                        verticalActions
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10 + scale.extraTextSpacing)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = ceil($0) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
        .foregroundStyle(ElsepinPalette.color(.text, style: style))
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(contentHeight)])
        .presentationDragIndicator(.hidden)
        .presentationBackground {
            Color.clear.elsepinGlass(.regular, tint: ElsepinPalette.color(.surface, style: style).opacity(0.35), in: Rectangle())
        }
    }

    private var verticalActions: some View {
        VStack(alignment: .leading, spacing: scale.extraTextSpacing) { actions(horizontal: false) }
    }

    private func actions(horizontal: Bool) -> some View {
        let choices: [PlaceAction] = routeAllowsStop == nil ? [.showPin, .planRoute, .savePin] : [.addStop, .savePin]
        return ForEach(choices, id: \.self) { action in
            Button {
                onChoose(action)
            } label: {
                let layout = horizontal ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Image(systemName: action.symbol).font(.body.weight(.medium))
                        .foregroundStyle(ElsepinPalette.color(.accent, style: style)).accessibilityHidden(true)
                    Text(title(for: action)).font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: horizontal, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: actionSize, alignment: horizontal ? .center : .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint(action == .showPin ? "Preview on the map before teleporting" : "")
            .disabled(action == .addStop && routeAllowsStop == false)
            .accessibilityIdentifier("\(routeAllowsStop == nil ? "placeSearch" : "routeSearch").\(action.rawValue)")
        }
    }

    private func title(for action: PlaceAction) -> LocalizedStringKey {
        switch action {
        case .showPin: return "Show pin"
        case .planRoute: return "Plan route"
        case .savePin: return isSaved ? "Rename pin" : "Save pin"
        case .addStop: return "Add stop"
        }
    }
}
