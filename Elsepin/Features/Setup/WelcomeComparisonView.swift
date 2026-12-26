import SwiftUI

enum WelcomeComparisonPriority: String, CaseIterable {
    case pricing, easeOfUse, advancedFeatures

    var summary: LocalizedStringKey {
        switch self {
        case .pricing: "The full Elsepin app is free, with no subscription."
        case .easeOfUse: "After installation and pairing, you can control Elsepin from your iPhone."
        case .advancedFeatures: "Elsepin lets you draw routes, set timed stops, and steer with a joystick."
        }
    }
}

struct WelcomeComparisonView: View {
    let priorities: Set<WelcomeComparisonPriority>
    private var selected: [WelcomeComparisonPriority] {
        WelcomeComparisonPriority.allCases.filter { priorities.contains($0) }
    }

    @Environment(\.elsepinVisualStyle) private var style
    @State private var showsAllFeatures = false

    private var accent: Color { ElsepinPalette.color(.accent, style: style) }
    private var ink: Color { ElsepinPalette.color(.text, style: style) }
    private var muted: Color { ElsepinPalette.color(.muted, style: style) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Compare location tools")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("welcome.comparison.title")
                ForEach(selected, id: \.rawValue) { priority in
                    Text(priority.summary)
                        .font(.subheadline)
                        .foregroundStyle(muted)
                        .accessibilityIdentifier("welcome.comparison.result." + priority.rawValue)
                }
                disclosure(showsAllFeatures ? "Show fewer features" : "Show all features",
                           expanded: showsAllFeatures, id: "more") {
                    showsAllFeatures.toggle()
                }
            }
            ForEach(ComparisonProduct.allCases) { product in
                productCard(product)
            }
            Text("USD prices checked December 10, 2026. Third-party signing costs may vary.")
                .font(.footnote)
                .foregroundStyle(muted)
                .accessibilityIdentifier("welcome.comparison.prices")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func productCard(_ product: ComparisonProduct) -> some View {
        let featured = product == .elsepin
        let card = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 11) {
            productHeader(product)
            VStack(alignment: .leading, spacing: 4) {
                Text(product.summary)
                    .font(.subheadline)
                    .accessibilityIdentifier("welcome.comparison.summary." + product.rawValue)
                Text(product.billing)
                    .font(.footnote)
                    .foregroundStyle(muted)
            }
            Divider().accessibilityHidden(true)
            productFeatures(product)
            externalLink(product.action, url: product.url, id: "plan." + product.rawValue,
                         foreground: featured ? ElsepinPalette.color(.onAccent, style: style) : accent,
                         background: featured ? accent : ink.opacity(0.06))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            card.fill(ElsepinPalette.color(.surface, style: style))
            if featured {
                card.fill(LinearGradient(colors: [accent.opacity(0.17), accent.opacity(0.05)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .overlay {
            card.strokeBorder(featured ? accent.opacity(0.65) : ink.opacity(0.14))
                .allowsHitTesting(false)
        }
    }

    private func productHeader(_ product: ComparisonProduct) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                productIdentity(product).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                price(product).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 6) {
                productIdentity(product)
                price(product)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(product.name). \(product.spokenPrice)."))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("welcome.comparison." + product.rawValue)
    }

    private func productIdentity(_ product: ComparisonProduct) -> some View {
        HStack(spacing: 9) {
            if product == .elsepin {
                ElsepinAppIconPreview(selection: ElsepinIconSelection(), size: 34)
            } else {
                Image(systemName: product == .vanish ? "mappin" : "map")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
            }
            Text(product.name).font(.headline)
        }
    }

    private func price(_ product: ComparisonProduct) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                priceAmount(product)
                priceTerm(product)
            }
            VStack(alignment: .leading, spacing: 2) {
                priceAmount(product)
                priceTerm(product)
            }
        }
    }

    private func priceAmount(_ product: ComparisonProduct) -> some View {
        Text(product.price)
            .font(.title2.bold().monospacedDigit())
            .foregroundStyle(product == .elsepin ? accent : ink)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func priceTerm(_ product: ComparisonProduct) -> some View {
        Text(product == .elsepin ? "full app" : "per year")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(muted)
    }

    @ViewBuilder private func productFeatures(_ product: ComparisonProduct) -> some View {
        if showsAllFeatures {
            ForEach(product.groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.title)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    checklist(group.features, product: product)
                }
            }
        } else {
            checklist(previewFeatures(product), product: product)
        }
    }

    private func previewFeatures(_ product: ComparisonProduct) -> [ComparisonFeature] {
        var seen = Set<String>()
        return selected.flatMap { product.preview(for: $0) }.filter { seen.insert($0.id).inserted }
    }

    private func checklist(_ features: [ComparisonFeature], product: ComparisonProduct) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(features) { feature in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text(feature.title)
                        .font(.subheadline)
                        .accessibilityIdentifier("welcome.comparison.feature." + product.rawValue + "." + feature.id)
                }
            }
        }
    }

    private func disclosure(_ title: LocalizedStringKey, expanded: Bool, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .foregroundStyle(accent)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("welcome.comparison." + id)
    }

    @ViewBuilder private func externalLink(_ title: LocalizedStringKey, url: String, id: String,
                                          foreground: Color? = nil, background: Color? = nil) -> some View {
        if let destination = URL(string: url) {
            Link(destination: destination) {
                HStack(spacing: 8) {
                    Text(title)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(foreground ?? accent)
                .padding(.horizontal, background == nil ? 0 : 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(background ?? .clear, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("welcome.comparison." + id)
        }
    }
}

private enum ComparisonProduct: String, CaseIterable, Identifiable {
    case elsepin, vanish, ghost

    var id: Self { self }

    var name: String {
        switch self {
        case .elsepin: "Elsepin"
        case .vanish: "Vanish Mobile"
        case .ghost: "Ghost Me"
        }
    }

    var price: String {
        switch self {
        case .elsepin: "$0"
        case .vanish: "$74.99"
        case .ghost: "$69.95"
        }
    }

    var spokenPrice: String {
        switch self {
        case .elsepin: "Zero dollars for the full app"
        case .vanish: "74 dollars and 99 cents billed yearly"
        case .ghost: "69 dollars and 95 cents billed yearly"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .elsepin: "Plan routes and move from your iPhone after installation and pairing."
        case .vanish: "Control location from your iPhone after a one-time Mac or PC installation."
        case .ghost: "Use a Mac or Windows PC to change your iPhone or iPad’s location."
        }
    }

    var billing: LocalizedStringKey {
        switch self {
        case .elsepin: "No Elsepin account or subscription."
        case .vanish: "Billed annually. Free test drive available."
        case .ghost: "Billed annually. $14.95 if billed monthly."
        }
    }

    var action: LocalizedStringKey {
        switch self {
        case .elsepin: "Read the Elsepin setup guide"
        case .vanish: "View Vanish plans"
        case .ghost: "View Ghost Me plans"
        }
    }

    var url: String {
        switch self {
        case .elsepin: "https://elsepin.onrender.com/guide.html#install"
        case .vanish: "https://getvanish.app/mobile"
        case .ghost: "https://www.getghostme.com/pricing"
        }
    }

    var groups: [ComparisonFeatureGroup] {
        switch self {
        case .elsepin: [.elsepinMovement, .elsepinPersonalization]
        case .vanish: [.vanishMobile]
        case .ghost: [.ghostSubscription]
        }
    }

    func preview(for priority: WelcomeComparisonPriority) -> [ComparisonFeature] {
        let ids: [String]
        switch (self, priority) {
        case (.elsepin, .pricing): ids = ["unlimited", "routes", "places"]
        case (.elsepin, .easeOfUse): ids = ["search", "places", "favorites"]
        case (.elsepin, .advancedFeatures): ids = ["routes", "drawing", "joystick"]
        case (.vanish, _): ids = ["unlimited", "routes", "places"]
        case (.ghost, _): ids = ["unlimited", "routes", "places"]
        }
        let features = groups.flatMap(\.features)
        return ids.compactMap { id in features.first { $0.id == id } }
    }
}

private struct ComparisonFeature: Identifiable {
    let id: String
    let title: LocalizedStringKey

    init(_ id: String, _ title: LocalizedStringKey) {
        self.id = id
        self.title = title
    }
}

private struct ComparisonFeatureGroup: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let features: [ComparisonFeature]

    static let elsepinMovement = Self(id: "movement", title: "Move your way", features: [
        .init("unlimited", "Unlimited location changes"),
        .init("routes", "Multi-stop routes with timed stops"),
        .init("speed", "Set a travel mode and speed for each leg"),
        .init("drawing", "Draw custom paths on the map"),
        .init("gpx", "Import and export GPX routes"),
        .init("joystick", "Steer manually with an on-screen joystick"),
        .init("pause", "Pause, resume, or stop a route"),
    ])

    static let elsepinPersonalization = Self(id: "personalization", title: "Make it yours", features: [
        .init("search", "Search places and addresses"),
        .init("places", "Save pins, routes, and named areas"),
        .init("favorites", "Keep favorite pins, routes, and areas together"),
        .init("backup", "Export and selectively restore your library"),
        .init("widgets", "Saved-place widgets on supported installations"),
        .init("activity", "Live Activities on supported installations"),
        .init("appearance", "Eight themes and thirteen app icons"),
    ])

    static let vanishMobile = Self(id: "mobile", title: "Included with the mobile plan", features: [
        .init("unlimited", "Unlimited location changes"),
        .init("routes", "Routes that follow real roads"),
        .init("speed", "Route speeds that can follow posted limits"),
        .init("schedule", "Scheduled location changes"),
        .init("places", "Saved bookmarks and location history"),
        .init("lock", "Location lock to keep a chosen position"),
        .init("desktop", "Mac and Windows apps included"),
        .init("support", "Priority support and future updates"),
    ])

    static let ghostSubscription = Self(id: "subscription", title: "Included with a subscription", features: [
        .init("unlimited", "Unlimited location changes"),
        .init("schedule", "Scheduled location changes"),
        .init("routes", "Multi-stop route planning"),
        .init("speed", "Adjustable route speeds"),
        .init("search", "Search for addresses and places"),
        .init("places", "Bookmark favorite locations"),
        .init("connection", "Connect by cable or Wi-Fi"),
        .init("awake", "Keeps your computer awake automatically"),
        .init("support", "Email support and setup guides"),
    ])
}
