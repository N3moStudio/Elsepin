#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI

/// The Island is always black. Resolve the theme to RGB before WidgetKit archives
/// the views, so their foreground colors need no app window or custom trait.
struct ActivityPalette {
    let style: ElsepinVisualStyle

    init(_ state: SessionSnapshot) {
        style = ElsepinVisualStyle(storedValue: state.visualStyle)
    }

    func color(_ ink: ElsepinVisualStyle.Ink) -> Color {
        let hex = style.hex(ink, dark: true)
        return Color(.sRGB, red: Double((hex >> 16) & 255) / 255,
                     green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    func status(_ phase: SessionPhase) -> Color {
        switch phase {
        case .disconnected: return Color(red: 1, green: 0.61, blue: 0.68)
        case .unverified, .reconnecting, .stopping: return Color(red: 0.96, green: 0.76, blue: 0.42)
        default: return color(.accent)
        }
    }
}

struct ActivityBrand: View {
    let state: SessionSnapshot

    var body: some View {
        let palette = ActivityPalette(state)
        HStack(spacing: 5) {
            ElsepinMark(design: ElsepinIconDesign(rawValue: state.iconDesign ?? "") ?? ElsepinIconSelection().design)
                .fill(palette.color(.accent)).frame(width: 17, height: 17).accessibilityHidden(true)
            Text("Elsepin").font(.subheadline.weight(.semibold)).foregroundStyle(palette.color(.text))
        }
    }
}

struct ActivityProgressRing: View {
    let route: ActivityRouteProgress
    let palette: ActivityPalette

    var body: some View {
        let accent = palette.color(.accent)
        ZStack {
            Circle().stroke(accent.opacity(0.25), lineWidth: 2)
            Circle().trim(from: 0, to: CGFloat(route.fraction))
                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: route.symbol).font(.system(size: 9, weight: .semibold))
                .foregroundStyle(palette.color(.text))
        }
        .frame(width: 18, height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(route.phase.title), \(route.percent)% complete")
    }
}

/// The Settings sample and the system extension use the same detail rows.
struct ActivityContentDetails: View {
    let state: SessionSnapshot
    let onIsland: Bool
    let systemIsStale: Bool
    let now: Date
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isLuminanceReduced) private var dimmed

    private var palette: ActivityPalette { ActivityPalette(state) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let pairing = state.pairing {
                if pairing.isExpired(at: now, systemIsStale: systemIsStale) {
                    Text("Check pairing in Elsepin").font(.headline)
                } else {
                    Text(pairing.title).font(.headline)
                    if let code = pairing.visibleCode(at: now, systemIsStale: systemIsStale) {
                        if dimmed || redaction.contains(.privacy) {
                            Text("Unlock to view the code").font(.subheadline)
                        } else {
                            Text(verbatim: code)
                                .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                                .tracking(3).lineLimit(1).minimumScaleFactor(0.65)
                                .foregroundStyle(palette.color(.accent))
                                .accessibilityLabel("Pairing code \(code.map(String.init).joined(separator: " "))")
                                .privacySensitive()
                        }
                    }
                    Text(pairing.instruction).font(.caption).foregroundStyle(palette.color(.muted))
                        .lineLimit(2)
                }
            } else {
                sessionDetails
            }
        }
        .foregroundStyle(palette.color(.text))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var sessionDetails: some View {
        let phase = state.presentedPhase(at: now, systemIsStale: systemIsStale)
        let journey = ActivityRouteProgress(state: state, onIsland: onIsland, at: now, systemIsStale: systemIsStale)
        let place = onIsland ? state.islandPlace : state.place
        HStack(spacing: 6) {
            Text(journey?.phase.title ?? phase.title)
                .font(.headline).lineLimit(2).foregroundStyle(palette.status(phase))
            if let journey {
                Spacer(minLength: 0)
                Text("\(journey.percent)%").font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(palette.color(.text))
                    .accessibilityLabel("\(journey.percent)% complete")
            }
        }
        if let place, phase == .active, !dimmed, !redaction.contains(.privacy),
           journey == nil || !textSize.isAccessibilitySize {
            Text(verbatim: place).font(.caption.weight(.semibold)).lineLimit(1).privacySensitive()
        }
        if let journey {
            HStack(spacing: 8) {
                Text("\(JourneyText.distance(journey.remainingMetres)) left")
                if let arrival = journey.arrival {
                    Spacer(minLength: 2)
                    Text("ETA \(arrival, style: .time)")
                }
            }.font(.caption.monospacedDigit()).lineLimit(1)
            ProgressView(value: journey.fraction).progressViewStyle(.linear).tint(palette.color(.accent))
                .accessibilityLabel("Route progress")
                .accessibilityValue("\(journey.percent)%")
        }
        if phase == .active {
            if state.remoteFindMy == nil && state.remoteLife360 == nil {
                Text(journey == nil ? "Other apps unchecked" : "Update sent · Other apps unchecked")
                    .font(.caption2).foregroundStyle(palette.color(.muted))
            }
        } else {
            Text(phase.explanation).font(.caption).lineLimit(2).foregroundStyle(palette.color(.muted))
        }
        ActivityServiceStatus(state: state, now: now, systemIsStale: systemIsStale, compact: textSize.isAccessibilitySize)
    }
}

struct ActivityServiceStatus: View {
    let state: SessionSnapshot
    let now: Date
    let systemIsStale: Bool
    var compact = false

    var body: some View {
        if compact {
            HStack(spacing: 2) { services }.font(.caption2)
        } else {
            VStack(alignment: .leading, spacing: 2) { services }.font(.caption2)
        }
    }

    @ViewBuilder private var services: some View {
        if let remote = state.remoteFindMy { row(remote, life360: false) }
        if let remote = state.remoteLife360 { row(remote, life360: true) }
    }

    @ViewBuilder private func row(_ remote: RemoteFindMyActivity, life360: Bool) -> some View {
        let status = remote.presented(at: now, systemIsStale: systemIsStale)
        let title = remote.title(at: now, systemIsStale: systemIsStale, life360: life360)
        let palette = ActivityPalette(state)
        let tint: Color = switch status {
        case .match: Color(red: 0.51, green: 0.84, blue: 0.64)
        case .different: palette.status(.disconnected)
        case .ready, .off, .paused: palette.color(.muted)
        default: palette.status(.unverified)
        }
        let symbol: String = switch (life360, status) {
        case (true, .match): "person.crop.circle.badge.checkmark"
        case (true, .different), (true, .old), (true, .blocked): "person.crop.circle.badge.exclamationmark"
        case (true, _): "person.crop.circle.badge.questionmark"
        case (false, .match): "checkmark.icloud"
        case (false, .different): "exclamationmark.icloud"
        case (false, .old): "clock.badge.exclamationmark"
        case (false, .signIn), (false, .pairing): "lock.icloud"
        default: "icloud"
        }
        if compact {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityLabel(title)
        } else {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                Text(title).foregroundStyle(palette.color(.text)).lineLimit(1).layoutPriority(1)
                if let date = remote.reportedAt {
                    Spacer(minLength: 2)
                    Text(date, style: .relative).lineLimit(1).foregroundStyle(palette.color(.muted))
                        .accessibilityLabel(Text("Location report age: ") + Text(date, style: .relative))
                }
            }
        }
    }
}
#endif
