#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Route Undo evidence is simulator only")
#endif
import Foundation
import SwiftUI

/// Keep the real ten-second Undo window. Insert the stops through the same
/// session commands as Route details, without spending the window navigating
/// two editors in XCTest. All seeks, Undo and playback controls are UI taps.
@MainActor
struct ValidationUndoEvidence: View {
    static let enabled = ProcessInfo.processInfo.environment["ELSEPIN_TEST_UNDO_LIVE_EDITS"] == "1"
    @ObservedObject private var session: SpoofSession
    @ObservedObject private var write = LocationEngine.routeSeekWrite
    @State private var editError: String?

    init(session: SpoofSession) { self.session = session }

    var body: some View {
        Text("Route evidence")
            .foregroundStyle(.clear).allowsHitTesting(false)
            .accessibilityIdentifier("validation.undoState")
            .accessibilityValue(report)
            .onChange(of: session.jumpUndo?.expiresAt) { _, _ in
                guard ValidationFixture.routeSeekResult == "accept-after-pan", editError == nil,
                      let undo = session.jumpUndo, let route = session.activeRoute,
                      let journey = session.journey else { return }
                guard session.routePaused, journey.state == .paused, session.canUndoJump else {
                    editError = "Jump did not settle while paused"
                    return
                }
                let position = journey.travelledMetres
                let length = route.track.length
                if position > undo.metres {
                    // This stop is already present in the next Undo snapshot.
                    editError = session.addRouteStop(routeID: route.id, name: "Later",
                        fraction: (position + (length - position) * 0.75) / length, wait: 120)
                } else {
                    // A new nonzero wait between the two acknowledged points.
                    editError = session.addRouteStop(routeID: route.id, name: "Earlier",
                        fraction: (position + undo.metres) * 0.5 / length, wait: 60)
                    guard editError == nil, let added = session.activeRoute?.stops.first,
                          added.name == "Earlier", added.waitSeconds == 60 else {
                        editError = editError ?? "Missing inserted one-minute stop"
                        return
                    }
                    editError = session.changeUpcomingWait(routeID: route.id, stopID: added.id, seconds: 90)
                }
            }
    }

    private var report: String {
        if let editError { return "Error: " + editError }
        guard let route = session.activeRoute, let journey = session.journey, let point = session.simulated else {
            guard !write.pending, !session.hasSession, !session.isStopping, !session.clearUnconfirmed,
                  !session.routeJumping, !session.routeActive, session.jumpUndo == nil, session.stopResult != nil,
                  session.activeRoute == nil, session.journey == nil, session.simulated == nil else { return "Pending" }
            return "Stopped"
        }
        struct Snapshot: Encodable {
            let metres, markerError, mph: Double
            let state: String
            let paused, canUndo: Bool
            let stops: [RouteStop]
            let completed: Set<UUID>
            let current, next: UUID?
        }
        let progress = session.stopProgress
        let expected = route.track.point(at: journey.travelledMetres)
        let sample = Snapshot(metres: journey.travelledMetres, markerError: RoutePoint(point).distance(to: expected),
            mph: session.speedMPH(for: session.travelMode), state: journey.state.rawValue,
            paused: session.routePaused, canUndo: session.canUndoJump, stops: route.stops,
            completed: progress.completed, current: progress.currentID, next: progress.next(in: route.playbackStops)?.id)
        guard let data = try? JSONEncoder().encode(sample) else { return "Error: Unreadable session state" }
        return String(decoding: data, as: UTF8.self)
    }
}
