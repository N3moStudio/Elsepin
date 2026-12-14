import Foundation

/// A one-time, device-local invitation to review a route. The request carries
/// only its opaque route ID and timing. Place names never reach the Lock Screen.
struct RouteReminder: Identifiable, Equatable, Sendable {
    static let prefix = "elsepin.route.reminder."
    static let title = "Route reminder"
    static let message = "Open Elsepin to check your connection and review your saved route."
    let id: UUID
    let date: Date
    let arrival: Arrival?

    struct Arrival: Equatable, Sendable {
        static let preparationRange = 0...120
        let date: Date
        let preparationMinutes: Int

        init?(date: Date, preparationMinutes: Int) {
            guard date.timeIntervalSince1970.isFinite, Self.preparationRange.contains(preparationMinutes) else { return nil }
            self.date = RouteReminder.minute(date)
            self.preparationMinutes = preparationMinutes
        }

        // Restoring these two numbers from the pending request lets the editor
        // recalculate against the latest saved trip without a second data store.
        var metadata: [AnyHashable: Any] {
            ["arriveBy": date.timeIntervalSince1970, "preparationMinutes": preparationMinutes]
        }

        init?(metadata: [AnyHashable: Any]) {
            guard let timestamp = metadata["arriveBy"] as? Double,
                  let minutes = metadata["preparationMinutes"] as? Int else { return nil }
            self.init(date: Date(timeIntervalSince1970: timestamp), preparationMinutes: minutes)
        }

        func departure(duration: TimeInterval) -> Date? {
            guard duration.isFinite, duration > 0 else { return nil }
            // The picker and trigger have minute precision. Leave early enough
            // for a partial final minute, including when crossing midnight.
            return date.addingTimeInterval(-ceil(duration / 60) * 60)
        }

        func reminderDate(duration: TimeInterval) -> Date? {
            departure(duration: duration)?.addingTimeInterval(-Double(preparationMinutes) * 60)
        }
    }

    static func estimatedDuration(for trip: SavedTrip) -> TimeInterval? {
        guard let track = trip.validatedTrack else { return nil }
        let moving = RouteTimingProfile(track: track, mode: trip.mode,
            speed: SpeedConversion.metresPerSecond(mph: trip.speedMPH), smooth: trip.smoothMovement,
            stops: trip.stops, sections: trip.travelSections ?? [])
        let total = moving.seconds + trip.stops.reduce(0) { $0 + $1.waitSeconds }
        return total.isFinite && total > 0 ? total : nil
    }

    var identifier: String { Self.identifier(for: id) }
    static func identifier(for id: UUID) -> String { prefix + id.uuidString }
    static func routeID(in identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }

    /// Leave room for up to ten session check-ins, the time limit,
    /// a connection warning and a pairing notification on the same phone.
    static let pendingBudget = 64 - 13
    static func canSchedule(_ id: UUID, among pending: [String]) -> Bool {
        if pending.contains(identifier(for: id)) { return true }
        return pending.lazy.filter { routeID(in: $0) != nil }.count < pendingBudget
            && pending.count < 64
    }

    private static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }

    /// DatePicker edits minutes. Do not silently roll an expired time into tomorrow.
    init?(id: UUID, selected: Date, now: Date, arrival: Arrival? = nil) {
        let minute = Self.minute(selected)
        guard minute.timeIntervalSince1970.isFinite, minute > now else { return nil }
        self.id = id
        date = minute
        self.arrival = arrival
    }

    init?(id: UUID, arrival: Arrival, duration: TimeInterval, now: Date) {
        guard let date = arrival.reminderDate(duration: duration) else { return nil }
        self.init(id: id, selected: date, now: now, arrival: arrival)
    }

    static func suggestedDate(after now: Date, minutes: Int = 15) -> Date {
        let nextMinute = ceil(now.timeIntervalSince1970 / 60) * 60
        return Date(timeIntervalSince1970: nextMinute + Double(max(1, minutes)) * 60)
    }

    /// Preserve the chosen instant across daylight-saving changes and travel.
    var triggerComponents: DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
    }

    enum Readiness: Equatable {
        case clearFirst, occupied, pairingNeeded, needsCheck, recentlyConfirmed
        var allowsPreview: Bool { self != .clearFirst && self != .occupied }
        var message: String {
            switch self {
            case .clearFirst: return "Check the previous clear request before reviewing a route."
            case .occupied: return "Finish your current route or wait for the connection to settle."
            case .pairingNeeded: return "You can preview this route. Pair your iPhone before starting."
            case .needsCheck: return "Check your connection before starting."
            case .recentlyConfirmed: return "Your iPhone accepted the latest location update."
            }
        }
    }

    static func readiness(clearUnconfirmed: Bool, occupied: Bool, paired: Bool, confirmed: Bool) -> Readiness {
        if clearUnconfirmed { return .clearFirst }
        if occupied { return .occupied }
        if !paired { return .pairingNeeded }
        return confirmed ? .recentlyConfirmed : .needsCheck
    }
}
