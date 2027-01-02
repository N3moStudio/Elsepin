import SwiftUI

/// The first three steps explain the map without issuing device commands.
/// For the remaining steps the user navigates the actual Settings directory.
enum SpotlightStep: Int, Identifiable, CaseIterable {
    case search = 1, place, travel, appearance, connection, safety
    var id: Int { rawValue }

    var destination: SettingsDestination? {
        switch self {
        case .appearance: .appearance
        case .connection: .connection
        case .safety: .sessionSafety
        default: nil
        }
    }

    // Settings destinations have a find screen and a detail screen.
    private var screens: Int { destination == nil ? 1 : 2 }
    static var screenCount: Int { allCases.reduce(0) { $0 + $1.screens } }
    func screenNumber(directory: Bool) -> Int {
        let prior = Self.allCases.prefix { $0 != self }.reduce(0) { $0 + $1.screens }
        return prior + (directory ? 1 : screens)
    }

    static var offerAfterWelcome: Bool {
        #if ELSEPIN_UI_TESTING
        ProcessInfo.processInfo.arguments.contains("--spotlight-tour")
        #else
        true
        #endif
    }
}

struct TourSearchBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct SpotlightCard: View {
    var step: SpotlightStep
    var title: String
    var message: String
    var actionTitle: String
    var skip: () -> Void
    var advance: () -> Void
    var directory = false
    private var number: Int { step.screenNumber(directory: directory) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Quick tour · \(number) of \(SpotlightStep.screenCount)").font(.subheadline.weight(.semibold))
                    .foregroundStyle(ElsepinTheme.accent)
                Spacer()
                Button("Skip tour", action: skip)
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("tour.skip")
            }
            HStack(spacing: 5) {
                ForEach(1...SpotlightStep.screenCount, id: \.self) { index in
                    Capsule().fill(index <= number ? ElsepinTheme.accent : Color.secondary.opacity(0.2))
                        .frame(height: 3)
                }
            }.padding(.bottom, 5).accessibilityHidden(true)
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("tour.step.\(step.rawValue)")
            Text(message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Button(action: advance) {
                Text(actionTitle).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true))
                .accessibilityIdentifier("tour.next")
                .padding(.top, 7)
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 16)
        .background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.2)) }
        .shadow(color: .black.opacity(0.32), radius: 18, y: 5)
        .frame(maxWidth: 460)
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

struct MapSpotlight: View {
    let step: SpotlightStep
    let search: Anchor<CGRect>?
    let skip: () -> Void
    let advance: () -> Void
    @EnvironmentObject private var preferences: SessionPreferences

    @EnvironmentObject private var session: SpoofSession
    private var simple: Bool { preferences.mapInterface.isSimple }

    var body: some View {
        GeometryReader { proxy in
            let rect = search.map { proxy[$0] }
            ZStack {
                Color.black.opacity(0.56).ignoresSafeArea()
                    .overlay {
                        if step == .search, let rect, rect.width > 0 {
                            RoundedRectangle(cornerRadius: 26)
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY).blendMode(.destinationOut)
                        }
                    }.compositingGroup()
                VStack(spacing: 0) {
                    if step == .search {
                        Color.clear.frame(height: min(proxy.size.height * 0.32, max(68, (rect?.maxY ?? 68) + 6)))
                    }
                    if step == .travel {
                        turnExample
                        Spacer(minLength: 0)
                    } else if step == .place {
                        Spacer(minLength: 0)
                    }
                    card
                    if step == .search {
                        Spacer(minLength: 0)
                    } else {
                        example
                        Color.clear.frame(height: min(82, proxy.size.height * 0.1))
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        let heading: String
        let message: String
        switch step {
        case .search:
            heading = "Find a place"
            message = session.hasSession
                ? "Your session continues during the tour. Skip to return to it. On the idle map, search or tap to drop a pin."
                : "Search for an address or tap the map to drop a pin. Tap ⓘ to connect or change methods. This tour won’t change your location."
        case .place:
            heading = "Choose how to get there"
            message = "Route here shows a preview. Teleport here moves you right away. Tap the bookmark, then Save to keep a pin. This example won’t move you."
        default:
            heading = "Follow your route"
            message = "The green check means your iPhone accepted the location. During a trip, tap the turn for directions or ••• for speed and route options."
        }
        return SpotlightCard(step: step, title: heading, message: message,
                             actionTitle: step == .travel ? "Open Settings" : "Next",
                             skip: skip, advance: advance)
    }

    private var turnExample: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.turn.up.left").font(.title2)
            VStack(alignment: .leading, spacing: 3) {
                Text("0.3 mi").font(.headline)
                Text("Left on Riverside Walk").font(.subheadline)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                .accessibilityLabel("Example of an accepted update")
                .accessibilityIdentifier("tour.updateAccepted")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 16).padding(.top, 8)
    }

    /// Never bind sample actions to a live pairing or planner.
    private var example: some View {
        VStack(alignment: .leading, spacing: 10) {
            if step == .place {
                PlaceCardContent(name: "Grand Central Terminal", coordinate: nil, saved: false,
                                 simple: simple, busy: false, save: {}, dismiss: {}, route: {}, teleport: {})
            } else {
                HStack {
                    Text("Hudson Greenway").font(.headline).lineLimit(1)
                    Spacer()
                    if !simple { Image(systemName: "chevron.down") }
                    Image(systemName: "ellipsis").font(.title3.bold()).frame(width: 44, height: 28)
                }
                Text(simple ? "1.0 mi  ·  21 min" : "1.0 mi  ·  21 min  ·  3.0 mph").font(.subheadline)
                if !simple { ProgressView(value: 0.35).tint(ElsepinTheme.accent) }
                HStack {
                    Button {} label: {
                        Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(ElsepinActionStyle(compact: true))
                    Label("Stop", systemImage: "stop.circle").foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 17)
        .frame(maxWidth: 424, alignment: .leading)
        .background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 27))
        .padding(.horizontal, 16)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct SettingsSpotlight: View {
    let step: SpotlightStep
    var directory: Bool
    var skip: () -> Void
    var advance: () -> Void
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession

    var body: some View {
        if let destination = step.destination {
            SpotlightCard(step: step,
                          title: directory ? "Open \(destination.title)" : heading,
                          message: directory ? instruction : detail,
                          actionTitle: directory ? "Open \(destination.title)" : step == .safety ? "Done" : "Next",
                          skip: skip, advance: advance, directory: directory)
                .background {
                    LinearGradient(colors: [.clear, .black.opacity(0.24), .black.opacity(0.36)],
                                   startPoint: .top, endPoint: .bottom)
                        .padding(.top, -32)
                        .allowsHitTesting(false)
                }
        }
    }

    private var instruction: String {
        switch step {
        case .appearance: "Tap Appearance at the top of Settings to find your map view."
        case .connection: "Tap Connection below Session safety to read your iPhone’s status."
        default: "Tap Session safety to set a time limit and choose how often to check in."
        }
    }

    private var heading: String {
        switch step {
        case .appearance: "Switch views anytime"
        case .connection: "Check your connection"
        default: "Set your limits"
        }
    }

    private var detail: String {
        switch step {
        case .appearance: return "Under Map view, choose Simple or Advanced. Your theme and saved layout stay the same."
        case .connection:
            if !pairing.hasPairingFile && !session.hasSession {
                return "Pair your iPhone here when you’re ready. During a session, Last location update shows when iOS last responded."
            }
            return "During a session, Last location update shows when iOS last responded. A saved pairing alone doesn’t mean your location is updating. With LocalDevVPN selected, tap Cellular (Experimental) to connect over mobile data."
        default: return "Auto-stop starts off. Check-ins remind you to stop or keep going. If a clear isn’t confirmed, reopen Elsepin and tap Retry clear."
        }
    }
}
