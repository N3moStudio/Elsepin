import Foundation
import UserNotifications
import Combine
import UIKit

/// Retains a cold-launch tap until the map and privacy gate can consume it.
@MainActor
final class SessionNotificationNavigation: ObservableObject {
    static let shared = SessionNotificationNavigation()
    @Published var pendingSessionDetails = false
    @Published var pendingRouteReminder: UUID?
}

final class SessionNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SessionNotifications()
    static let reminderID = "locus.session.reminder"
    private static let limitID = "locus.session.limit"
    private static let reminderIDs = [reminderID, limitID] + (0..<10).map { "\(reminderID).\($0)" }
    static let connectionID = "locus.session.connection"
    @MainActor private var pairingCleanup: AnyCancellable?
    @MainActor private var safetyScheduleID = UUID()

    @MainActor
    func install() {
        UNUserNotificationCenter.current().delegate = self
        guard pairingCleanup == nil else { return }
        PairingPINNotifications.shared.removeStaleNotifications()
        pairingCleanup = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { _ in
            Task { @MainActor in PairingPINNotifications.shared.removeStaleNotifications() }
        }
    }

    func requestPermission() async -> Bool {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        DeveloperLogStore.shared.record("notification_permission_result", ["allowed": String(allowed)])
        return allowed
    }

    func warn(title: String, message: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        content.sound = .default
        addLogged(UNNotificationRequest(
            identifier: Self.connectionID, content: content, trigger: nil))
    }

    /// No background timer or notification action performs a location write.
    /// A finite session can have at most ten half-hour slots. Schedule only
    /// those before the boundary so stale check-ins cannot outlive a limit.
    @MainActor func scheduleSafety(_ schedule: SessionSafety) {
        let id = UUID()
        safetyScheduleID = id
        if schedule.deadline == nil {
            // Preserve the system's repeating interval on relaunch. Replacing
            // the request every time the app opens can postpone it indefinitely.
            Task { @MainActor in
                let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                let matches = pending.contains { request in
                    guard request.identifier == Self.reminderID,
                          let trigger = request.trigger as? UNTimeIntervalNotificationTrigger else { return false }
                    return trigger.repeats && trigger.timeInterval == schedule.spacing &&
                        request.content.userInfo["sessionStart"] as? Double == schedule.start.timeIntervalSince1970
                }
                guard self.safetyScheduleID == id, !matches else { return }
                self.replaceSafetyNotifications(schedule)
            }
        } else {
            replaceSafetyNotifications(schedule)
        }
    }

    @MainActor private func replaceSafetyNotifications(_ schedule: SessionSafety) {
        cancelReminder()
        let now = Date()
        let content = UNMutableNotificationContent()
        content.title = "Check your Elsepin session"
        content.userInfo = ["sessionStart": schedule.start.timeIntervalSince1970]
        content.body = "Open Elsepin to review your location session."
        content.sound = .default
        if let end = schedule.deadline {
            guard end > now else { return }
            for (index, date) in schedule.pendingCheckIns(at: now).enumerated() {
                addLogged(UNNotificationRequest(identifier: "\(Self.reminderID).\(index)", content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)), repeats: false)))
            }
            let limit = UNMutableNotificationContent()
            limit.title = "Session limit reached"
            limit.body = "Open Elsepin to check that the location was cleared."
            limit.sound = .default
            addLogged(UNNotificationRequest(identifier: Self.limitID, content: limit,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSince(now)), repeats: false)))
        } else {
            addLogged(UNNotificationRequest(identifier: Self.reminderID, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: schedule.spacing, repeats: true)))
        }
    }

    @MainActor func cancelReminder() {
        safetyScheduleID = UUID()
        DeveloperLogStore.shared.record("reminder_cancel_requested")
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.reminderIDs)
        center.removeDeliveredNotifications(withIdentifiers: Self.reminderIDs)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let identifier = notification.request.identifier
        if let routeID = RouteReminder.routeID(in: identifier) {
            Task { @MainActor in
                RouteReminderStore.shared.delivered(routeID)
                completionHandler(AppDataWorkspace.shared.isDemo ? [] : [.banner, .sound])
            }
            return
        }
        if PairingPINNotification.matches(identifier) {
            DeveloperLogStore.shared.record("notification_foreground_delivery", ["id": identifier])
            Task { @MainActor in
                let notifications = PairingPINNotifications.shared
                if notifications.canPresent(identifier) {
                    completionHandler([.banner, .sound])
                } else {
                    notifications.clear(identifier)
                    completionHandler([])
                }
            }
            return
        }
        DeveloperLogStore.shared.record("notification_foreground_delivery", ["id": identifier,
            "title": notification.request.content.title, "body": notification.request.content.body])
        // Foreground sessions use the safety sheet. Do not also show a banner.
        let presentedInApp = identifier == Self.connectionID || Self.reminderIDs.contains(identifier)
        completionHandler(presentedInApp ? [] : [.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let routeID = RouteReminder.routeID(in: response.notification.request.identifier) {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                Task { @MainActor in
                    if !AppDataWorkspace.shared.isDemo {
                        SessionNotificationNavigation.shared.pendingRouteReminder = routeID
                    }
                }
            }
            completionHandler()
            return
        }
        DeveloperLogStore.shared.record("notification_response", ["id": response.notification.request.identifier,
            "action": response.actionIdentifier])
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           response.notification.request.identifier == Self.connectionID {
            Task { @MainActor in
                SessionNotificationNavigation.shared.pendingSessionDetails = true
            }
        }
        completionHandler()
    }

    private func addLogged(_ request: UNNotificationRequest) {
        DeveloperLogStore.shared.record("notification_requested", ["id": request.identifier,
            "title": request.content.title, "body": request.content.body, "scheduled": String(request.trigger != nil)])
        UNUserNotificationCenter.current().add(request) { error in
            var details = ["id": request.identifier, "result": error == nil ? "accepted_by_iOS_not_proof_seen" : "failed"]
            if let error = error as NSError? { details["error_domain"] = error.domain; details["error_code"] = String(error.code) }
            DeveloperLogStore.shared.record("notification_request_result", details)
        }
    }
}

/// Owns PIN notification display independently from ActivityKit and the pairing worker.
@MainActor
final class PairingPINNotifications {
    static let shared = PairingPINNotifications()
    private let center = UNUserNotificationCenter.current()
    private let clock = ContinuousClock()
    private var current: PairingPINNotification?
    private var expiry: Task<Void, Never>?

    func post(_ pin: String) -> String {
        if let current { clear(current.identifier) }
        let notification = PairingPINNotification(startedAt: clock.now)
        let identifier = notification.identifier
        current = notification
        expiry = Task {
            do { try await clock.sleep(until: notification.expiresAt, tolerance: .zero) }
            catch { return }
            clear(identifier)
        }

        let content = UNMutableNotificationContent()
        content.title = "Elsepin pairing code"
        content.body = pin
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        DeveloperLogStore.shared.record("notification_requested", ["id": identifier, "scheduled": "false"])
        center.add(request) { error in
            let accepted = error == nil
            DeveloperLogStore.shared.record("notification_request_result", [
                "id": identifier, "result": accepted ? "accepted_by_iOS_not_proof_seen" : "failed"
            ])
            Task { @MainActor in
                if !accepted || !self.canPresent(identifier) { self.clear(identifier) }
            }
        }
        return identifier
    }

    func canPresent(_ identifier: String) -> Bool {
        current?.canPresent(identifier, at: clock.now) == true
    }

    func clear(_ identifier: String) {
        if current?.identifier == identifier {
            current = nil
            expiry?.cancel()
            expiry = nil
        }
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    /// iOS can keep delivered local notifications while the app cannot run.
    /// On launch or resume, discard expired and abandoned PIN requests and alerts.
    func removeStaleNotifications() {
        if let current, !canPresent(current.identifier) { clear(current.identifier) }
        center.getPendingNotificationRequests { requests in
            let identifiers = requests.map(\.identifier)
            Task { @MainActor in self.clearStale(identifiers) }
        }
        center.getDeliveredNotifications { notifications in
            let identifiers = notifications.map(\.request.identifier)
            Task { @MainActor in self.clearStale(identifiers) }
        }
    }

    private func clearStale(_ identifiers: [String]) {
        for identifier in identifiers where PairingPINNotification.matches(identifier) && !canPresent(identifier) {
            clear(identifier)
        }
    }
}
