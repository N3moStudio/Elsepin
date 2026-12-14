#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Live Activity fixtures must never compile into a device app")
#endif
import ActivityKit
import SwiftUI
import UIKit

/// The app supplies synthetic content only. SpringBoard renders the installed
/// extension, and no session, pairing service or notification is started.
struct ValidationLiveActivityHarness: View {
    @State private var owner = UUID()
    @State private var status = "Preparing activity fixture"
    @State private var ready = false
    @State private var routeUpdates: Task<Void, Never>?
    @State private var routeBackgroundTask = UIBackgroundTaskIdentifier.invalid

    var body: some View {
        VStack(spacing: 18) {
            Text(status).accessibilityIdentifier("activity.fixture.status")
            Button("Show pairing") { Task { await publish(pairing: true) } }.disabled(!ready)
            Button("Show route") { Task { await publish(pairing: false) } }.disabled(!ready)
            Button("End activity") { Task { await reset() } }
        }.task { await reset() }
    }

    @MainActor private func reset() async {
        ready = false
        stopRouteUpdates()
        SessionActivityController.shared.endPairing(owner: owner)
        SessionActivityController.shared.sync(id: owner, snapshot: nil)
        for _ in 0..<50 {
            let live = Activity<ElsepinActivityAttributes>.activities.contains { $0.activityState == .active || $0.activityState == .stale }
            if !live {
                owner = UUID()
                status = "Activity fixture ready"
                ready = true
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        status = "The previous test activity is still present"
    }

    @MainActor private func publish(pairing: Bool) async {
        ready = false
        let controller = SessionActivityController.shared
        let now = Date()
        stopRouteUpdates()
        if pairing {
            controller.beginPairing(owner: owner, state: PairingActivity(stage: .waiting, now: now),
                                    style: ElsepinVisualStyle.bloom.rawValue, icon: ElsepinIconSelection().design.rawValue)
            controller.updatePairing(owner: owner, state: PairingActivity(stage: .code, code: "001234", now: now))
        } else {
            startRouteUpdates(startedAt: now)
        }
        // ActivityKit acceptance is only the prerequisite for the external UI test.
        for _ in 0..<50 {
            if let issue = controller.availabilityIssue {
                status = issue
                return
            }
            if Activity<ElsepinActivityAttributes>.activities.contains(where: {
                $0.attributes.sessionID == owner && (pairing ? $0.content.state.pairing?.stage == .code : $0.content.state.journey?.state == .moving)
            }) {
                status = "ActivityKit accepted"
                ready = true
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        status = "ActivityKit did not accept the fixture"
    }

    /// A moving route supplies fresh confirmations. A single snapshot expires
    /// during a busy simulator's Home transition and would correctly show
    /// "Status unverified" while XCTest is still trying to expand the Island.
    @MainActor private func startRouteUpdates(startedAt: Date) {
        let id = owner
        @MainActor func confirm() {
            let now = Date()
            let journey = JourneyActivity(state: .moving, progress: 0.42, remainingMetres: 960, estimatedArrival: nil)
            let snapshot = SessionSnapshot(phase: .active, startedAt: startedAt, lastConfirmedAt: now,
                expiresAt: now.addingTimeInterval(SessionTiming.evidenceLifetime(checkSeconds: 15)), lowPower: false,
                journey: journey, connectionCheckSeconds: 15, visualStyle: ElsepinVisualStyle.ion.rawValue)
            SessionActivityController.shared.sync(id: id, snapshot: snapshot)
        }
        confirm()
        routeBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Synthetic route confirmations") {
            Task { @MainActor in
                if id == owner { stopRouteUpdates() }
            }
        }
        routeUpdates = Task { @MainActor in
            for _ in 0..<12 {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard !Task.isCancelled, owner == id else { return }
                confirm()
            }
            stopRouteUpdates()
        }
    }

    @MainActor private func stopRouteUpdates() {
        routeUpdates?.cancel()
        routeUpdates = nil
        if routeBackgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(routeBackgroundTask)
            routeBackgroundTask = .invalid
        }
    }
}
