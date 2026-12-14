import Foundation

/// The Lock Screen never infers whether a connection is live from a saved pin.
/// Only the active, freshness-checked Live Activity displays moving progress.
struct LockShortcut: Equatable {
    static let kind = "ElsepinLockShortcut"
    enum Target: Equatable {
        case session, missing, place, routeStart, route

        var symbol: String {
            switch self {
            case .session: return "antenna.radiowaves.left.and.right"
            case .missing: return "questionmark.circle"
            case .place: return "mappin"
            case .routeStart: return "flag"
            case .route: return "point.topleft.down.curvedto.point.bottomright.up"
            }
        }

        var title: String {
            switch self {
            case .session: return "Session details"
            case .missing: return "Choose a location"
            case .place: return "Preview pin"
            case .routeStart: return "Preview start"
            case .route: return "Review route"
            }
        }
    }

    let target: Target
    let name: String?
    let url: URL?

    init(library: WidgetLibrary?, destinationID: String?, useStartPin: Bool, showName: Bool) {
        guard let destinationID else {
            target = .session
            name = nil
            url = URL(string: "shift://session")
            return
        }
        guard let pin = library?.pinDestination(id: destinationID) else {
            target = .missing
            name = nil
            url = nil
            return
        }
        target = pin.isRoute ? (useStartPin ? .routeStart : .route) : .place
        name = showName && library?.lockScreenNamesAllowed == true ? pin.title : nil
        url = target == .route ? pin.item.url : pin.url
    }

    func visibleName(redacted: Bool, dimmed: Bool) -> String? {
        redacted || dimmed ? nil : name
    }
}

extension WidgetLibrary {
    /// Changes to Home Screen colors never spend the Lock Screen refresh budget.
    func affectedWidgetKinds(since old: Self?) -> [String] {
        guard let old else { return ["LocusFavorite", "LocusLibrary", "ShiftLocation", LockShortcut.kind, SavedWidget.kind] }
        let namesChanged = (old.availableItems ?? old.items) != (availableItems ?? items)
        var kinds: [String] = []
        if old.primary != primary || old.theme != theme { kinds.append("LocusFavorite") }
        if old.items != items || old.theme != theme || old.layout != layout { kinds.append("LocusLibrary") }
        if namesChanged || old.theme != theme { kinds.append("ShiftLocation") }
        if namesChanged || old.lockScreenNamesAllowed != lockScreenNamesAllowed { kinds.append(LockShortcut.kind) }
        if (old.presets ?? []) != (presets ?? []) ||
            (namesChanged && (presets ?? []).contains { $0.slots(in: old) != $0.slots(in: self) }) {
            kinds.append(SavedWidget.kind)
        }
        return kinds
    }
}

/// Derive everything from the current ActivityKit update. No polling, timer or
/// additional activity payload. Keep the last percent for confirmed arrival.
struct ActivityRouteProgress: Equatable {
    let phase: JourneyState
    let fraction: Double
    let remainingMetres: Double
    let arrival: Date?

    var percent: Int { phase == .arrived ? 100 : min(99, Int((fraction * 100).rounded())) }
    var symbol: String {
        switch phase {
        case .paused, .pausing: return "pause.fill"
        case .waiting: return "clock.fill"
        case .arrived: return "flag.fill"
        case .stopping: return "stop.fill"
        case .interrupted: return "exclamationmark"
        case .seeking: return "arrow.right"
        case .moving: return "location.fill"
        }
    }

    init?(state: SessionSnapshot, onIsland: Bool, at now: Date, systemIsStale: Bool) {
        guard state.pairing == nil,
              let trip = state.visibleJourney(onIsland: onIsland, at: now, systemIsStale: systemIsStale),
              trip.progress.isFinite, (0...1).contains(trip.progress),
              trip.remainingMetres.isFinite, trip.remainingMetres >= 0 else { return nil }
        phase = trip.state
        fraction = trip.state == .arrived ? 1 : trip.progress
        remainingMetres = trip.remainingMetres
        if trip.state == .moving, let eta = trip.estimatedArrival,
           eta.timeIntervalSinceReferenceDate.isFinite, eta > now {
            arrival = eta
        } else {
            arrival = nil
        }
    }
}

#if os(iOS)
import SwiftUI
import WidgetKit

/// The system owns Lock Screen tint and vibrancy. Do not draw the Home Screen
/// background or save a second set of color preferences for these accessories.
struct LockShortcutView: View {
    let shortcut: LockShortcut
    let family: WidgetFamily
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let target = shortcut.target
        let name = shortcut.visibleName(redacted: redaction.contains(.privacy), dimmed: dimmed)
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: target.symbol).font(.title3.weight(.semibold))
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel("Elsepin, \(target.title)")
        case .accessoryInline:
            if let name {
                Label(name, systemImage: target.symbol).privacySensitive()
            } else {
                Label(target.title, systemImage: target.symbol)
            }
        default:
            VStack(alignment: .leading, spacing: 3) {
                Label("Elsepin", systemImage: target.symbol)
                    .font(.caption.weight(.medium)).widgetAccentable()
                if let name {
                    Text(verbatim: name).font(.headline).lineLimit(1).privacySensitive()
                    Text(target.title).font(.caption2).lineLimit(1)
                } else {
                    Text(target.title).font(.headline).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
#endif
