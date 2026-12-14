import Combine
import Foundation
import UserNotifications

/// iOS owns the pending reminders. Never put them in route documents, backups
/// or widget snapshots, and never poll for delivery while the app is asleep.
@MainActor
final class RouteReminderStore: ObservableObject {
    static let shared = RouteReminderStore()
    @Published private var pendingReminders: [UUID: RouteReminder] = [:]
    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    private let center = UNUserNotificationCenter.current()
    private var refreshID = UUID()
    private var saving: UUID?
    private var invalidated = false

    var denied: Bool { permission == .denied }
    func reminder(for id: UUID) -> RouteReminder? {
        guard !AppDataWorkspace.shared.isDemo, let item = pendingReminders[id], item.date > Date() else { return nil }
        return item
    }
    func date(for id: UUID) -> Date? { reminder(for: id)?.date }

    func refresh() async {
        guard !AppDataWorkspace.shared.isDemo else { return }
        let generation = AppDataWorkspace.shared.context.generation
        let token = UUID()
        refreshID = token
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        guard refreshID == token, generation == AppDataWorkspace.shared.context.generation else { return }
        var updated: [UUID: RouteReminder] = [:]
        let now = Date()
        for request in requests {
            guard let id = RouteReminder.routeID(in: request.identifier),
                  let trigger = request.trigger as? UNCalendarNotificationTrigger,
                  !trigger.repeats, let date = trigger.nextTriggerDate() else { continue }
            updated[id] = RouteReminder(id: id, selected: date, now: now,
                                        arrival: RouteReminder.Arrival(metadata: request.content.userInfo))
        }
        if pendingReminders != updated { pendingReminders = updated }
        if permission != settings.authorizationStatus { permission = settings.authorizationStatus }
    }

    /// iOS replaces a request with the same identifier. Keep the previous
    /// request until the replacement is accepted, even if permission fails.
    func schedule(_ reminder: RouteReminder, for trip: SavedTrip, in library: TripLibrary) async -> String? {
        guard saving == nil else { return "Another reminder is being saved. Try again." }
        let id = trip.id
        let workspace = AppDataWorkspace.shared.context
        func current() -> Bool {
            !invalidated && workspace.id == nil && workspace.generation == AppDataWorkspace.shared.context.generation
                && library.isCurrentWorkspace && library.isReady && reminder.id == id && library.trips.contains(trip)
        }
        invalidated = false
        guard current() else { return "The route changed. Reopen it to set a reminder." }
        guard reminder.date > Date() else { return "Choose a time in the future." }
        saving = id
        #if targetEnvironment(simulator)
        var operation = "authorization"
        #endif
        defer { saving = nil }
        do {
            let settings = await center.notificationSettings()
            guard current() else { return "The route changed. Try again." }
            if settings.authorizationStatus == .notDetermined {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            }
            let status = await center.notificationSettings().authorizationStatus
            guard current() else { return "The route changed. Try again." }
            permission = status
            guard status == .authorized || status == .provisional || status == .ephemeral else {
                return "Allow notifications in Settings and try again."
            }
            let pending = await center.pendingNotificationRequests()
            guard current() else { return "The route changed. Try again." }
            guard RouteReminder.canSchedule(id, among: pending.map(\.identifier)) else {
                return "Cancel a route reminder before adding another. Some space is reserved for session alerts."
            }
            guard reminder.date > Date() else { return "Choose a time in the future." }
            let content = UNMutableNotificationContent()
            content.title = RouteReminder.title
            content.body = RouteReminder.message
            if let arrival = reminder.arrival { content.userInfo = arrival.metadata }
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.triggerComponents, repeats: false)
            guard trigger.nextTriggerDate() != nil else { return "Choose a later time." }
            #if targetEnvironment(simulator)
            operation = "registration"
            #endif
            try await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
            guard current() else {
                center.removePendingNotificationRequests(withIdentifiers: [reminder.identifier])
                return "The route changed. No reminder was kept."
            }
            center.removeDeliveredNotifications(withIdentifiers: [reminder.identifier])
            refreshID = UUID()
            pendingReminders[id] = reminder
            return nil
        } catch {
            #if targetEnvironment(simulator)
            // Report only the failing stage and error code in test captures.
            let reason = error as NSError
            return "Reminder \(operation) failed (\(reason.domain) \(reason.code))."
            #else
            return "iOS couldn’t schedule this reminder. Try again."
            #endif
        }
    }

    func delivered(_ id: UUID) {
        refreshID = UUID()
        pendingReminders.removeValue(forKey: id)
    }

    /// A successful route delete or wipe clears only the matching IDs. A
    /// delayed save on the same route must not recreate a deleted reminder.
    func cancel(_ ids: Set<UUID>) {
        guard !AppDataWorkspace.shared.isDemo, !ids.isEmpty else { return }
        refreshID = UUID()
        if let saving, ids.contains(saving) { invalidated = true }
        let keys = ids.map(RouteReminder.identifier(for:))
        center.removePendingNotificationRequests(withIdentifiers: keys)
        center.removeDeliveredNotifications(withIdentifiers: keys)
        if let tap = SessionNotificationNavigation.shared.pendingRouteReminder, ids.contains(tap) {
            SessionNotificationNavigation.shared.pendingRouteReminder = nil
        }
        pendingReminders = pendingReminders.filter { !ids.contains($0.key) }
    }

    func clearLibrary(_ ids: Set<UUID>) {
        guard !AppDataWorkspace.shared.isDemo else { return }
        var all = ids.union(pendingReminders.keys)
        if let saving { all.insert(saving) }
        if let tap = SessionNotificationNavigation.shared.pendingRouteReminder { all.insert(tap) }
        cancel(all)
        // A reset can run before the routes file has loaded, or when damaged.
        // Remove orphaned system requests without touching session check-ins.
        let generation = AppDataWorkspace.shared.context.generation
        Task { @MainActor in
            let pending = await center.pendingNotificationRequests()
            let delivered = await center.deliveredNotifications()
            guard generation == AppDataWorkspace.shared.context.generation else { return }
            let orphans = (pending + delivered.map(\.request)).compactMap { RouteReminder.routeID(in: $0.identifier) }
            cancel(Set(orphans.filter { pendingReminders[$0] == nil && saving != $0 }))
        }
    }
}
