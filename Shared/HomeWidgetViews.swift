#if os(iOS)
import SwiftUI
import WidgetKit

extension HomeWidgetTheme.Ink {
    func color(_ value: Int) -> Color {
        Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
              blue: Double(value & 255) / 255)
    }
}

/// The extension and the in-app preview render the same content at the
/// same margins. WidgetKit owns the outside corners and content insets.
struct HomeWidgetSurface: View {
    let theme: HomeWidgetTheme
    let style: ElsepinVisualStyle
    var illustration: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = theme.colors(app: style, dark: scheme == .dark)
        ZStack(alignment: .topTrailing) {
            ink.color(ink.canvas)
            if illustration {
                GeometryReader { proxy in
                    let large = proxy.size.height >= 245
                    WidgetStreetPattern(accent: ink.color(ink.accent))
                        .frame(width: large ? proxy.size.width : 134,
                               height: large ? min(166, proxy.size.height * 0.46) : 85)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: large ? .center : .topTrailing)
                        .offset(y: large ? -24 : 0)
                }.allowsHitTesting(false)
            }
        }
    }
}

struct WidgetStreetPattern: View {
    let accent: Color
    var body: some View {
        // A decorative street motif. It contains no real location.
        Canvas { context, size in
            context.scaleBy(x: size.width / 134, y: size.height / 85)
            func line(_ points: [CGPoint], opacity: Double, width: Double) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(accent.opacity(opacity)),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            line([.init(x: 5,y: 26), .init(x: 48,y: 3), .init(x: 103,y: 70),
                  .init(x: 160,y: 38)], opacity: 0.075, width: 3)
            line([.init(x: 43,y: 74), .init(x: 91,y: 30), .init(x: 77,y: -5)],
                 opacity: 0.075, width: 3)
            line([.init(x: 32,y: 46), .init(x: 56,y: 26), .init(x: 79,y: 50),
                  .init(x: 112,y: 29), .init(x: 144,y: 55)], opacity: 0.19, width: 3)
            context.fill(Path(ellipseIn: CGRect(x: 27, y: 41, width: 10, height: 10)),
                         with: .color(accent.opacity(0.22)))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum HomeWidgetContent {
    case favorite(WidgetLibraryItem?)
    case location(WidgetPinDestination?, configured: Bool)
    case locationName(WidgetPinDestination)
    case shortcuts([WidgetLibraryItem], layout: HomeWidgetLayout, available: Bool)

    // Resizing can preserve the small widget's intent. Keep the medium route
    // actions, and the setup and recovery prompts for unresolved destinations.
    func displayed(in family: WidgetFamily, nameOnly: Bool) -> Self {
        guard nameOnly, family == .systemSmall, case .location(let pin?, _) = self,
              !pin.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return self }
        return .locationName(pin)
    }

    var illustrated: Bool {
        switch self {
        case .shortcuts, .locationName: return false
        case .favorite, .location: return true
        }
    }
}

struct HomeWidgetCard: View {
    let content: HomeWidgetContent
    let theme: HomeWidgetTheme
    let style: ElsepinVisualStyle
    let family: WidgetFamily
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var ink: HomeWidgetTheme.Ink { theme.colors(app: style, dark: scheme == .dark) }
    private var fullColor: Bool { renderingMode == .fullColor }
    private var text: Color { fullColor ? ink.color(ink.text) : .primary }
    private var accent: Color { fullColor ? ink.color(ink.accent) : .primary }
    private let routeSymbol = "point.topleft.down.curvedto.point.bottomright.up"
    private let card = RoundedRectangle(cornerRadius: 13, style: .continuous)

    var body: some View {
        Group {
            switch content {
            case .favorite(let item):
                single(item, symbol: "star.fill", action: item?.kind == "trip" ? "Review route" : "Preview pin",
                       empty: "Choose a favorite")
            case .locationName(let pin):
                Text(verbatim: pin.title)
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3).minimumScaleFactor(0.75).truncationMode(.tail)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHint(pin.isRoute ? "Previews the start of this route." : "Previews this pin.")
                    .privacySensitive()
            case .location(let destination, let configured):
                if let pin = destination, pin.isRoute, (family == .systemMedium || family == .systemLarge), let url = pin.item.url {
                    route(pin, review: url)
                } else {
                    single(destination?.item, symbol: destination?.isRoute == true ? routeSymbol : "mappin",
                           action: destination?.isRoute == true ? "Preview start pin" : "Preview pin",
                           empty: configured ? "Location unavailable" : "Choose a location")
                }
            case .shortcuts(let items, let layout, let available):
                shortcuts(items, layout: layout, available: available)
            }
        }.foregroundStyle(text).buttonStyle(.plain)
    }

    private func single(_ item: WidgetLibraryItem?, symbol: String, action: String, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: symbol).font(.headline).foregroundStyle(accent).widgetAccentable()
                    .frame(width: 34, height: 34).background(accent.opacity(0.13), in: Circle())
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).opacity(0.7)
            }
            Spacer(minLength: 0)
            Text(item?.title ?? empty).font(.system(family == .systemLarge ? .title2 : .headline, design: .rounded).weight(.semibold))
                .lineLimit(2).truncationMode(.tail).privacySensitive()
            Text(item == nil ? (symbol == "star.fill" ? "Open Elsepin" : "Edit Widget") : action)
                .font(.caption).opacity(0.78).lineLimit(1)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func route(_ pin: WidgetPinDestination, review: URL) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Saved route", systemImage: routeSymbol).font(.caption.weight(.semibold)).foregroundStyle(accent)
            Spacer(minLength: 0)
            Text(pin.title).font(family == .systemLarge ? .title2.bold() : .headline).lineLimit(2).privacySensitive()
            if family == .systemLarge { Spacer().frame(height: 5) } else { Spacer(minLength: 0) }
            HStack(spacing: 8) {
                Link(destination: pin.url) {
                    Label("Start pin", systemImage: "mappin")
                        .frame(maxWidth: .infinity, minHeight: family == .systemLarge ? 48 : 44).background(accent.opacity(0.12), in: Capsule())
                }.accessibilityLabel("Preview starting pin").accessibilityIdentifier("widget.startPin")
                Link(destination: review) {
                    Label("Review route", systemImage: routeSymbol)
                        .frame(maxWidth: .infinity, minHeight: family == .systemLarge ? 48 : 44)
                        .foregroundStyle(fullColor ? ink.color(ink.onAccent) : text)
                        .background(fullColor ? accent : accent.opacity(0.2), in: Capsule())
                }.accessibilityIdentifier("widget.reviewRoute")
            }.font(.subheadline.weight(.semibold)).lineLimit(1)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func shortcuts(_ items: [WidgetLibraryItem], layout: HomeWidgetLayout, available: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Saved shortcuts", systemImage: "bookmark.fill").font(.subheadline.weight(.semibold))
                .foregroundStyle(accent).widgetAccentable()
            if items.isEmpty {
                Text(available ? "Select shortcuts in Settings → Home Screen widgets." : "Open Elsepin to check widget setup.")
                    .font(.subheadline).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if layout == .grid && items.count > 1 {
                HStack(spacing: 8) {
                    tile(items[0], grid: true)
                    tile(items[1], grid: true)
                }
                if items.count > 2 {
                    HStack(spacing: 8) {
                        tile(items[2], grid: true)
                        if items.count > 3 { tile(items[3], grid: true) }
                        else { Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true) }
                    }
                }
            } else {
                ForEach(items.prefix(layout.capacity(large: family == .systemLarge))) { item in
                    tile(item, grid: false)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func tile(_ item: WidgetLibraryItem, grid: Bool) -> some View {
        if let url = item.url {
            Link(destination: url) {
                HStack(spacing: 7) {
                    Image(systemName: item.kind == "place" ? "mappin" : routeSymbol)
                        .foregroundStyle(accent).widgetAccentable()
                    Text(item.title).privacySensitive().lineLimit(2).multilineTextAlignment(.leading)
                    if !grid {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption2).opacity(0.7)
                    }
                }.font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(accent.opacity(0.11), in: card)
                    .contentShape(Rectangle())
            }.accessibilityLabel(item.kind == "trip" ? "Review route, \(item.title)" : "Preview pin, \(item.title)")
        }
    }
}
#endif
