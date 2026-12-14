import ActivityKit
import Combine
import Foundation

@MainActor
final class SessionActivityController: ObservableObject {
    static let shared = SessionActivityController()
    @Published private(set) var issue: String?
    private typealias Request = SessionActivityRequest
    private var selection = SessionActivitySelection()
    private var pending: Request?
    private var draining = false
    private var endingIDs: Set<String> = []
    private var requestedActivity: Activity<ElsepinActivityAttributes>?
    private let hasWidgetExtension: Bool = {
        guard let directory = Bundle.main.builtInPlugInsURL,
              let plugins = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return false }
        return plugins.contains { url in
            let info = Bundle(url: url)?.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
            return info?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        }
    }()
    private init() {}

    var isAuthorized: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    var availabilityIssue: String? {
        if !hasWidgetExtension { return "This installation is missing Elsepin’s widget extension. Reinstall with app extensions included." }
        if !isAuthorized { return "Live Activities are disabled in iPhone Settings for Elsepin." }
        return issue
    }

    private var activities: [Activity<ElsepinActivityAttributes>] {
        let existing = Activity<ElsepinActivityAttributes>.activities
        // Keep the request's actual return value for the first PIN update.
        // Enumeration can lag a synchronous foreground request.
        guard let requestedActivity, !existing.contains(where: { $0.id == requestedActivity.id }),
              requestedActivity.activityState == .active || requestedActivity.activityState == .stale else { return existing }
        return existing + [requestedActivity]
    }

    /// One serial writer prevents a delayed 'active' update overtaking a stop or
    /// failure. Frequent movement updates are coalesced to the latest snapshot.
    func sync(id: UUID, snapshot: SessionSnapshot?) {
        selection.setSession(Request(id: id, snapshot: snapshot))
        enqueueCurrent()
    }

    /// Called from Start pairing while the app is still foregrounded. Activity
    /// creation is synchronous here; waiting for a PIN would be too late because
    /// the user is then in Settings. Reuse a live container rather than show two.
    func beginPairing(owner: UUID, state: PairingActivity, style: String, icon: String) {
        let existing = activities.first {
            !endingIDs.contains($0.id) && ($0.activityState == .active || $0.activityState == .stale)
        }
        let id = existing?.attributes.sessionID ?? owner
        let snapshot = SessionSnapshot(phase: .connecting, startedAt: state.updatedAt,
            expiresAt: state.visibleUntil, lowPower: false, visualStyle: style, iconDesign: icon, pairing: state)
        selection.beginPairing(owner: owner, request: Request(id: id, snapshot: snapshot))
        if existing == nil, isAuthorized {
            create(id: id, snapshot: snapshot)
            return
        }
        enqueueCurrent()
    }

    func updatePairing(owner: UUID, state: PairingActivity) {
        guard selection.updatePairing(owner: owner, state: state) else { return }
        enqueueCurrent()
    }

    func endPairing(owner: UUID) {
        guard selection.endPairing(owner: owner) else { return }
        enqueueCurrent()
    }

    private func enqueueCurrent() {
        pending = selection.current
        guard !draining else { return }
        draining = true
        Task {
            while let request = pending {
                pending = nil
                await apply(request)
            }
            draining = false
        }
    }

    private func apply(_ request: Request) async {
        let existing = activities
        for activity in existing where request.snapshot == nil || activity.attributes.sessionID != request.id {
            // A synchronous beginPairing may reuse this container while an older
            // end is suspended. Never apply another old write after suspension.
            guard request == selection.current else { return }
            endingIDs.insert(activity.id)
            var endingState = activity.content.state
            // Ending a system presentation on exit/disable is independent of
            // whether a native clear ever succeeded.
            endingState.phase = !SessionLifetime.shared.stopPending && SessionLifetime.shared.previousLocationMayRemain ? .unverified : .idle
            endingState.place = nil
            endingState.islandPlace = nil
            endingState.expiresAt = nil
            endingState.journey = nil
            endingState.remoteFindMy = nil
            endingState.remoteLife360 = nil
            endingState.pairing = nil
            await activity.end(ActivityContent(state: endingState, staleDate: nil), dismissalPolicy: .immediate)
            if requestedActivity?.id == activity.id { requestedActivity = nil }
            endingIDs.remove(activity.id)
        }
        guard request == selection.current else { return }
        guard var snapshot = request.snapshot else { issue = nil; return }
        if let pairing = snapshot.pairing, pairing.isExpired(at: Date()) {
            snapshot.pairing?.code = nil
        }
        // A queued payload may already have expired while an older write ended.
        snapshot.phase = snapshot.presentedPhase(at: Date())
        if snapshot.phase != .active { snapshot.journey = nil }
        guard isAuthorized else {
            issue = nil
            DeveloperLogStore.shared.record("live_activity_unavailable", ["reason": "not_authorized"])
            return
        }
        let content = ActivityContent(state: snapshot, staleDate: snapshot.expiresAt)
        if let activity = activities.first(where: {
            $0.attributes.sessionID == request.id && ($0.activityState == .active || $0.activityState == .stale)
        }) {
            // Compare the full evidence payload, including confirmation times
            // and expiry. Fresh acknowledgements must still extend staleDate.
            guard activity.content.state != snapshot || activity.content.staleDate != snapshot.expiresAt else {
                issue = nil
                return
            }
            await activity.update(content)
            DeveloperLogStore.shared.record("live_activity_update_finished", ["meaning": "API returned; not proof of onscreen rendering"])
            guard request == selection.current else { return }
            issue = nil
        } else {
            create(id: request.id, snapshot: snapshot)
        }
    }

    private func create(id: UUID, snapshot: SessionSnapshot) {
        do {
            requestedActivity = try Activity.request(attributes: ElsepinActivityAttributes(sessionID: id),
                content: ActivityContent(state: snapshot, staleDate: snapshot.expiresAt), pushType: nil)
            DeveloperLogStore.shared.record("live_activity_created")
            issue = nil
        } catch {
            DeveloperLogStore.shared.record("live_activity_request_failed", ["domain": (error as NSError).domain, "code": String((error as NSError).code)])
            issue = "iOS couldn’t start this Live Activity. Return to Elsepin to check its status."
        }
    }
}
