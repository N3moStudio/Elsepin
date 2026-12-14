#if os(iOS)
import SwiftUI
import WidgetKit

/// The editor uses buttons in the same frames where WidgetKit uses preview links.
struct SavedWidgetCard: View {
    let widget: SavedWidget
    let library: WidgetLibrary
    let style: ElsepinVisualStyle
    let family: WidgetFamily
    var selected: Int? = nil
    var select: ((Int) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering
    private var ink: HomeWidgetTheme.Ink { widget.theme.colors(app: style, dark: scheme == .dark) }
    private var accent: Color { rendering == .fullColor ? ink.color(ink.accent) : .primary }
    private var text: Color { rendering == .fullColor ? ink.color(ink.text) : .primary }
    private let symbol = "point.topleft.down.curvedto.point.bottomright.up"

    var body: some View {
        let items = widget.slots(in: library)
        if items.count == 1, let first = items[0], let pin = WidgetPinDestination(first) {
            HomeWidgetCard(content: .location(pin, configured: true), theme: widget.theme, style: style, family: family)
                .allowsHitTesting(select == nil)
        } else {
            GeometryReader { bounds in
                let header = bounds.size.height >= 118 ? CGFloat(22) : 0
                let area = CGSize(width: bounds.size.width, height: max(0, bounds.size.height - header))
                let frames = widget.arrangement.frames(in: area)
                ZStack(alignment: .topLeading) {
                    if header > 0 {
                        Label(widget.name, systemImage: "square.grid.2x2.fill")
                            .labelStyle(.titleAndIcon).font(.caption.weight(.semibold))
                            .lineLimit(1).privacySensitive().foregroundStyle(accent).widgetAccentable()
                    }
                    ForEach(items.indices, id: \.self) { index in
                        if frames.indices.contains(index) {
                            let rect = frames[index]
                            tile(items[index], index: index, size: rect.size)
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY + header)
                        }
                    }
                }.frame(width: bounds.size.width, height: bounds.size.height, alignment: .topLeading)
            }.foregroundStyle(text).buttonStyle(.plain)
        }
    }

    @ViewBuilder private func tile(_ item: WidgetLibraryItem?, index: Int, size: CGSize) -> some View {
        let label = item?.title ?? "Unavailable"
        let isRoute = item?.kind == "trip"
        let position = widget.arrangement.positions[index]
        if let select {
            Button { select(index) } label: {
                tileLabel(item, index: index, size: size)
            }
            .accessibilityLabel("\(position), \(label)")
            .accessibilityHint(selected != nil ? "Swap with the selected tile." :
                (item == nil ? "Choose a replacement for this tile." : "Select this tile to swap it with another."))
            .accessibilityIdentifier("myWidget.slot.\(index)")
        } else if let url = item?.url {
            Link(destination: url) { tileLabel(item, index: index, size: size) }
                .accessibilityLabel(isRoute ? "Review route, \(label)" : "Preview pin, \(label)")
        } else {
            tileLabel(nil, index: index, size: size)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(position), unavailable. Edit this widget in Elsepin.")
        }
    }

    private func tileLabel(_ item: WidgetLibraryItem?, index: Int, size: CGSize) -> some View {
        let tall = size.height >= 88
        let active = selected == index
        let isRoute = item?.kind == "trip"
        let shape = RoundedRectangle(cornerRadius: tall ? 17 : 13, style: .continuous)
        let layout = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                          : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Image(systemName: item == nil ? "questionmark.circle" : isRoute ? symbol : "mappin")
                .font(tall ? .title3.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(accent).widgetAccentable()
                .frame(width: tall ? 31 : 17, height: tall ? 31 : 17)
                .background(accent.opacity(tall ? 0.12 : 0), in: Circle())
            if tall { Spacer(minLength: 0) }
            Text(item?.title ?? "Unavailable")
                .font(tall ? .headline : .subheadline.weight(.medium))
                .multilineTextAlignment(.leading).lineLimit(2).privacySensitive()
            if tall && size.height >= 122 {
                Text(item == nil ? "Edit in Elsepin" : isRoute ? "Review route" : "Preview pin")
                    .font(.caption).opacity(0.8).lineLimit(1)
            }
            if !tall && size.width > 215 { Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption2) }
        }
        .padding(.horizontal, tall ? 13 : 9).padding(.vertical, tall ? 11 : 3)
        .frame(width: size.width, height: size.height, alignment: tall ? .topLeading : .leading)
        .background {
            if size.height > 210 {
                WidgetStreetPattern(accent: accent)
                    .frame(width: size.width, height: size.width * 0.64)
                    .offset(y: -10)
            }
        }
        .clipShape(shape)
        .background(accent.opacity(active ? 0.24 : 0.11), in: shape)
        .overlay(shape.strokeBorder(accent, lineWidth: active ? 2.5 : 0))
        .contentShape(Rectangle())
    }
}
#endif
