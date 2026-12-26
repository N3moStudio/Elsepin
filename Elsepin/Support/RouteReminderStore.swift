import Combine
import Foundation
import UserNotifications
import UIKit

/// Enabled reminders live with their iOS requests. Only switched-off reminders
/// need local storage. Neither appears in route backups or widget snapshots.
@MainActor
final class RouteReminderStore: ObservableObject {
    static let shared = RouteReminderStore()
    @Published private var items: [UUID: RouteReminder] = [:]
    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    @Published private(set) var saving: UUID?
    private(set) var rejectedReminderID: UUID?
    private let center = UNUserNotificationCenter.current()
    private let pausedKey = "elsepin.route.reminders.paused.v1"
    private let metadataKey = "routeReminder.v1"
    private var refreshID = UUID()
    private var invalidated = false
    private var pendingCleanups = 0

    var denied: Bool { permission == .denied }

    func reminders(for routeID: UUID) -> [RouteReminder] {
        guard !AppDataWorkspace.shared.isDemo else { return [] }
        return items.values.filter { $0.routeID == routeID }
    }

    func date(for routeID: UUID, after now: Date = Date()) -> Date? {
        reminders(for: routeID).compactMap { $0.nextDate(after: now) }.min()
    }

    private func paused(in workspace: AppDataWorkspace.Context) -> [RouteReminder] {
        guard let data = workspace.defaults.data(forKey: pausedKey) else { return [] }
        return (try? JSONDecoder().decode([RouteReminder].self, from: data)) ?? []
    }

    private func writePaused(_ paused: [RouteReminder], in workspace: AppDataWorkspace.Context) {
        if paused.isEmpty { workspace.defaults.removeObject(forKey: pausedKey) }
        else if let data = try? JSONEncoder().encode(paused) { workspace.defaults.set(data, forKey: pausedKey) }
    }

    private func update(_ item: RouteReminder, deleting: Bool = false, in workspace: AppDataWorkspace.Context) {
        // The initial refresh may still be waiting for iOS. Preserve paused
        // reminders outside this edit even if they are not in memory yet.
        var paused = paused(in: workspace).filter { $0.id != item.id }
        if !deleting && !item.isEnabled { paused.append(item) }
        writePaused(paused, in: workspace)
        items[item.id] = deleting ? nil : item
    }

    func refresh() async {
        let workspace = AppDataWorkspace.shared.context
        guard workspace.id == nil, saving == nil, pendingCleanups == 0 else { return }
        let token = UUID()
        refreshID = token
        // A reminder saved with alerts off is local. Reopen it even while
        // the system service that prompted that choice is still unavailable.
        var cached = items
        for item in paused(in: workspace) where !item.isEnabled && cached[item.id] == nil {
            cached[item.id] = item
        }
        if cached != items { items = cached }
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        guard refreshID == token, workspace.generation == AppDataWorkspace.shared.context.generation else { return }
        var updated: [UUID: RouteReminder] = [:]
        let now = Date()
        for item in paused(in: workspace) where !item.isEnabled { updated[item.id] = item }
        for request in requests {
            guard let routeID = RouteReminder.routeID(in: request.identifier) else { continue }
            let info = request.content.userInfo
            if let item = RouteReminder.fromNotification(info[metadataKey], identifier: request.identifier),
               !item.weekdays.isEmpty || item.date > now {
                updated[item.id] = item
            } else if request.identifier == RouteReminder.identifier(for: routeID),
                      let trigger = request.trigger as? UNCalendarNotificationTrigger,
                      !trigger.repeats, let date = trigger.nextTriggerDate() {
                // Existing one-shot alerts retain their identifier and arrival metadata.
                updated[routeID] = RouteReminder(id: routeID, selected: date, now: now,
                                                 arrival: RouteReminder.Arrival(metadata: info))
            }
        }
        if items != updated { items = updated }
        if permission != settings.authorizationStatus { permission = settings.authorizationStatus }
    }

    private func requests(for reminder: RouteReminder) throws -> [UNNotificationRequest] {
        let content = UNMutableNotificationContent()
        content.title = RouteReminder.title
        content.body = RouteReminder.message
        content.userInfo = [metadataKey: try reminder.notificationMetadata()]
        content.sound = .default
        if reminder.weekdays.isEmpty {
            // One absolute instant. Avoid passing a calendar and time zone
            // through the notification service for a non-repeating trigger.
            let delay = reminder.date.timeIntervalSinceNow
            guard delay > 0 else { return [] }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            return [UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger)]
        }
        return reminder.weeklyTriggers.map { key, components in
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            return UNNotificationRequest(identifier: key, content: content, trigger: trigger)
        }
    }

    func save(_ reminder: RouteReminder, for trip: SavedTrip, in library: TripLibrary) async -> String? {
        guard saving == nil else { return "Another reminder is being saved. Try again." }
        let workspace = AppDataWorkspace.shared.context
        func current() -> Bool {
            !invalidated && workspace.id == nil && workspace.generation == AppDataWorkspace.shared.context.generation
                && library.isReady && reminder.routeID == trip.id && library.trips.contains(trip)
        }
        rejectedReminderID = nil
        invalidated = false
        let changed = "The route changed. Reopen it to set a reminder."
        guard current() else { return changed }
        let old = items[reminder.id]?.requestIDs ?? []
        if !reminder.isEnabled {
            removeRequests(old)
            update(reminder, in: workspace)
            return nil
        }
        guard reminder.nextDate(after: Date()) != nil else { return "Choose a time in the future." }
        refreshID = UUID()
        saving = trip.id
        defer { saving = nil }
        #if targetEnvironment(simulator)
        var operation = "authorization"
        #endif
        do {
            let (status, pending) = try await ReminderAlertCheck.read(
                isActive: { UIApplication.shared.applicationState == .active }
            ) { [center] () async throws -> (UNAuthorizationStatus, [UNNotificationRequest]) in
                var status = await center.notificationSettings().authorizationStatus
                try Task.checkCancellation()
                guard current() else { throw CancellationError() }
                if status == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                    try Task.checkCancellation()
                    status = await center.notificationSettings().authorizationStatus
                }
                try Task.checkCancellation()
                guard status == .authorized || status == .provisional || status == .ephemeral else {
                    return (status, [])
                }
                let pending = await center.pendingNotificationRequests()
                return (status, pending)
            }
            guard current() else { return changed }
            permission = status
            guard status == .authorized || status == .provisional || status == .ephemeral else {
                return "Allow notifications in Settings and try again."
            }
            let keys = reminder.requestIDs
            guard RouteReminder.canSchedule(keys, replacing: old, among: pending.map(\.identifier)) else {
                return "Turn off another reminder or choose fewer days. Some space is reserved for session alerts."
            }
            #if targetEnvironment(simulator)
            operation = "registration"
            #endif
            let proposed = try requests(for: reminder)
            guard !proposed.isEmpty else { return "Choose a later time." }
            // Add first. If one day fails, roll back only the requests touched
            // by this edit. Never recreate a reminder after a delete or reset.
            var added = Set<String>()
            do {
                for request in proposed {
                    try await center.add(request)
                    added.insert(request.identifier)
                    guard current() else { removeRequests(added); return changed }
                }
            } catch {
                removeRequests(added.subtracting(old))
                for request in pending where added.contains(request.identifier) && old.contains(request.identifier) {
                    guard current() else { break }
                    try? await center.add(request)
                    if invalidated { removeRequests([request.identifier]) }
                }
                throw error
            }
            removeRequests(old.subtracting(keys))
            center.removeDeliveredNotifications(withIdentifiers: Array(keys))
            update(reminder, in: workspace)
            return nil
        } catch is ReminderAlertCheck.NoResponse {
            guard current() else { return changed }
            rejectedReminderID = reminder.id
            return "iOS didn’t respond to the notification check. Your changes haven’t been saved."
        } catch {
            guard current() else { return changed }
            let reason = error as NSError
            // Some systems report authorization granted but reject the write.
            // Do not invent a successful alert or discard the user's timing.
            if reason.domain == UNErrorDomain && (reason.code == 2003 || reason.code == UNError.Code.notificationsNotAllowed.rawValue) {
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                print("REMINDER_REJECTED operation=\(operation) code=\(reason.code) permission=\(permission.rawValue)")
                #endif
                rejectedReminderID = reminder.id
                return "iOS didn’t allow the alert. Check notification settings and try again."
            }
            #if targetEnvironment(simulator)
            #if ELSEPIN_UI_TESTING
            return "Reminder \(operation) failed (\(reason.domain) \(reason.code)). \(reason.localizedDescription)"
            #else
            return "Reminder \(operation) failed (\(reason.domain) \(reason.code))."
            #endif
            #else
            return "iOS couldn’t schedule this reminder. Try again."
            #endif
        }
    }

    private func removeRequests(_ keys: Set<String>) {
        guard !keys.isEmpty else { return }
        refreshID = UUID()
        center.removePendingNotificationRequests(withIdentifiers: Array(keys))
        center.removeDeliveredNotifications(withIdentifiers: Array(keys))
    }

    func delete(_ reminder: RouteReminder, in library: TripLibrary) {
        let workspace = AppDataWorkspace.shared.context
        guard workspace.id == nil, library.isReady, saving == nil,
              let item = items[reminder.id], item.routeID == reminder.routeID else { return }
        removeRequests(item.requestIDs)
        update(item, deleting: true, in: workspace)
    }

    func delivered(_ routeID: UUID) {
        guard !AppDataWorkspace.shared.isDemo else { return }
        refreshID = UUID()
        items = items.filter { _, item in
            item.routeID != routeID || !item.isEnabled || !item.weekdays.isEmpty || item.date > Date()
        }
    }

    func cancel(_ ids: Set<UUID>) { cancel(ids, all: false) }
    func clearLibrary(_ ids: Set<UUID>) { cancel(ids, all: true) }

    /// Also scan iOS for requests delivered while asleep or before the first
    /// refresh, including a reset when the routes document could not load.
    private func cancel(_ ids: Set<UUID>, all: Bool) {
        let workspace = AppDataWorkspace.shared.context
        guard workspace.id == nil, all || !ids.isEmpty else { return }
        func matches(_ id: UUID) -> Bool { all || ids.contains(id) }
        refreshID = UUID()
        if let saving, matches(saving) { invalidated = true }
        if let tap = SessionNotificationNavigation.shared.pendingRouteReminder, matches(tap) {
            SessionNotificationNavigation.shared.pendingRouteReminder = nil
        }
        let removed = items.values.filter { matches($0.routeID) }
        removeRequests(Set(removed.flatMap(\.requestIDs)))
        items = items.filter { !matches($0.value.routeID) }
        writePaused(paused(in: workspace).filter { !matches($0.routeID) }, in: workspace)
        pendingCleanups += 1
        Task { @MainActor in
            defer { pendingCleanups -= 1 }
            let pending = await center.pendingNotificationRequests()
            let delivered = await center.deliveredNotifications()
            guard workspace.generation == AppDataWorkspace.shared.context.generation else { return }
            let known = Set(items.values.flatMap(\.requestIDs))
            let keys = (pending + delivered.map(\.request)).compactMap { request -> String? in
                guard let routeID = RouteReminder.routeID(in: request.identifier),
                      matches(routeID), routeID != saving, !known.contains(request.identifier) else { return nil }
                return request.identifier
            }
            removeRequests(Set(keys))
        }
    }
}
