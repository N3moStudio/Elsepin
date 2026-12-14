import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ElsepinActivityBundle: WidgetBundle {
    var body: some Widget {
        ElsepinLiveActivity()
        ElsepinSavedWidget()
        ElsepinLocationWidget()
        ElsepinFavoriteWidget()
        ElsepinLibraryWidget()
        ElsepinLockWidget()
    }
}

struct ElsepinLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ElsepinActivityAttributes.self) { context in
            let state = context.state
            let now = Date()
            let palette = ActivityPalette(state)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    ActivityBrand(state: state)
                    Spacer(minLength: 2)
                    if state.lowPower {
                        Image(systemName: "battery.25percent").foregroundStyle(.yellow)
                            .accessibilityLabel("Low Power Mode")
                    }
                    ActivityHeaderStatus(context: context, onIsland: false, now: now)
                }
                ActivityContentDetails(state: state, onIsland: false, systemIsStale: context.isStale, now: now)
            }
            .padding(14)
            .activityBackgroundTint(palette.color(.canvas))
            .activitySystemActionForegroundColor(palette.color(.text))
            .widgetURL(state.pairing == nil ? URL(string: "shift://session") : nil)
        } dynamicIsland: { context in
            let state = context.state
            let now = Date()
            let phase = state.presentedPhase(at: now, systemIsStale: context.isStale)
            let palette = ActivityPalette(state)
            let symbol = state.pairing == nil ? phase.symbol : "key.fill"
            let route = ActivityRouteProgress(state: state, onIsland: true, at: now, systemIsStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityBrand(state: state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.pairing == nil {
                        ActivityHeaderStatus(context: context, onIsland: true, now: now)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .top, spacing: 8) {
                        if state.pairing != nil {
                            Image(systemName: "key.fill")
                                .font(.headline).foregroundStyle(palette.color(.accent))
                                .fixedSize()
                                .accessibilityHidden(true)
                        }
                        ActivityContentDetails(state: state, onIsland: true, systemIsStale: context.isStale, now: now)
                    }
                    .padding(.horizontal, 5).padding(.bottom, 3)
                }
            } compactLeading: {
                if let route {
                    ActivityProgressRing(route: route, palette: palette)
                } else {
                    Image(systemName: symbol).foregroundStyle(palette.status(phase))
                }
            } compactTrailing: {
                if let pairing = state.pairing {
                    Text(pairing.visibleCode(at: now, systemIsStale: context.isStale) == nil ? "Pair" : "Code")
                        .font(.caption2.weight(.semibold)).foregroundStyle(palette.color(.text))
                        .accessibilityLabel("Elsepin pairing. Touch and hold for details.")
                } else if state.remoteFindMy != nil || state.remoteLife360 != nil {
                    ActivityServiceStatus(state: state, now: now, systemIsStale: context.isStale, compact: true)
                } else if let last = state.lastConfirmedAt, state.islandShowsTimer != false, phase == .active {
                    Text(last, style: .timer).monospacedDigit().font(.caption2)
                        .foregroundStyle(palette.color(.text)).frame(width: 44).lineLimit(1)
                        .accessibilityLabel("Time since last update")
                } else if let route {
                    Text("\(route.percent)%").font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(palette.color(.text))
                } else {
                    Image(systemName: phase.symbol).font(.caption2).foregroundStyle(palette.status(phase))
                }
            } minimal: {
                if state.pairing == nil && (state.remoteFindMy != nil || state.remoteLife360 != nil) {
                    ActivityServiceStatus(state: state, now: now, systemIsStale: context.isStale, compact: true)
                } else if let route {
                    ActivityProgressRing(route: route, palette: palette)
                } else {
                    Image(systemName: symbol).foregroundStyle(palette.status(phase))
                        .accessibilityLabel(state.pairing == nil ? phase.title : "Elsepin pairing")
                }
            }
            .widgetURL(state.pairing == nil ? URL(string: "shift://session") : nil)
            .keylineTint(palette.color(.accent))
        }
    }
}

private struct ActivityHeaderStatus: View {
    let context: ActivityViewContext<ElsepinActivityAttributes>
    let onIsland: Bool
    let now: Date

    var body: some View {
        let state = context.state
        let phase = state.presentedPhase(at: now, systemIsStale: context.isStale)
        let palette = ActivityPalette(state)
        if state.pairing != nil {
            Image(systemName: "key.fill").foregroundStyle(palette.color(.accent))
                .accessibilityLabel("Pairing")
        } else if let last = state.lastConfirmedAt, phase == .active, !onIsland || state.islandShowsTimer != false {
            Text("Sent \(last, style: .timer)")
                .font(.caption.monospacedDigit()).foregroundStyle(palette.color(.muted))
                .frame(width: 82, alignment: .trailing).lineLimit(1)
                .accessibilityLabel("Time since the last location update was sent")
        } else {
            Image(systemName: phase.symbol).foregroundStyle(palette.status(phase))
                .accessibilityLabel(phase.title)
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
#Preview("Expanded pairing and route", as: .dynamicIsland(.expanded), using: ElsepinActivityAttributes(sessionID: UUID())) {
    ElsepinLiveActivity()
} contentStates: {
    SessionSnapshot(phase: .connecting, startedAt: .now, lowPower: false,
                    pairing: PairingActivity(stage: .waiting, now: .now))
    SessionSnapshot(phase: .connecting, startedAt: .now, lowPower: false,
                    pairing: PairingActivity(stage: .code, code: "001234", now: .now))
    SessionSnapshot(phase: .active, startedAt: .now, lastConfirmedAt: .now, lowPower: false,
                    journey: JourneyActivity(state: .moving, progress: 0.42, remainingMetres: 960, estimatedArrival: nil),
                    visualStyle: ElsepinVisualStyle.ion.rawValue)
    SessionSnapshot(phase: .unverified, startedAt: .now, lowPower: false)
}
#endif
