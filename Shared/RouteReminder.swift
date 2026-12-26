import Foundation

/// Only permission and availability queries belong here. Do not race a
/// notification write against a timer. A late add can still schedule an alert.
enum ReminderAlertCheck {
    struct NoResponse: Error {}

    @MainActor
    static func read<Value>(timeout: Duration = .seconds(7),
                            isActive: @escaping @MainActor () -> Bool,
                            _ query: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        // A missing system callback can outlive cancellation. A task group
        // would wait for it even after the timeout, trapping the editor.
        let (answers, reply) = AsyncStream<Result<Value, Error>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let lookup = Task { @MainActor in
            do {
                try Task.checkCancellation()
                let value = try await query()
                if !Task.isCancelled { reply.yield(.success(value)) }
            } catch { reply.yield(.failure(error)) }
        }
        let timer = Task { @MainActor in
            repeat {
                do { try await Task.sleep(for: timeout) } catch { return }
            } while !isActive() // Give the person time to answer a system prompt.
            reply.yield(.failure(NoResponse()))
        }
        defer {
            reply.finish()
            lookup.cancel()
            timer.cancel()
        }
        for await answer in answers {
            try Task.checkCancellation()
            return try answer.get()
        }
        throw CancellationError()
    }
}

/// Timing and opaque IDs only. No place names, locations or movement actions.
struct RouteReminder: Identifiable, Equatable, Codable, Sendable {
    static let prefix = "elsepin.route.reminder."
    static let title = "Route reminder"
    static let message = "Open Elsepin to check your connection and review your saved route."
    let id: UUID
    let routeID: UUID
    let date: Date
    let arrival: Arrival?
    /// Empty means once. For Arrive by, weekdays refer to the arrival.
    let weekdays: Set<Int>
    private let targetMinute: Int
    var isEnabled = true

    // Notifications cross a process boundary. Send a plain JSON string,
    // and keep reading binary JSON from previously scheduled requests.
    func notificationMetadata() throws -> String {
        String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
    }

    static func fromNotification(_ value: Any?, identifier: String) -> Self? {
        let data: Data
        switch value {
        case let text as String: data = Data(text.utf8)
        case let legacy as Data: data = legacy
        default: return nil
        }
        guard let item = try? JSONDecoder().decode(Self.self, from: data),
              item.isEnabled, item.routeID == routeID(in: identifier),
              item.weekdays.allSatisfy({ (1...7).contains($0) }),
              (0..<1440).contains(item.targetMinute),
              item.requestIDs.contains(identifier) else { return nil }
        return item
    }

    struct Arrival: Equatable, Codable, Sendable {
        static let preparationRange = 0...120
        let date: Date
        let preparationMinutes: Int

        init?(date: Date, preparationMinutes: Int) {
            guard date.timeIntervalSince1970.isFinite, Self.preparationRange.contains(preparationMinutes) else { return nil }
            self.date = RouteReminder.minute(date)
            self.preparationMinutes = preparationMinutes
        }

        // Original one-time calendar requests stored just these two fields.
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

    /// Keep the original single-ID format for existing reminders. Each new
    /// reminder gets its own ID, with a suffix for each weekly trigger.
    var identifier: String {
        Self.identifier(for: routeID) + (id == routeID ? "" : "." + id.uuidString)
    }
    static func identifier(for id: UUID) -> String { prefix + id.uuidString }

    static func routeID(in identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let parts = identifier.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), let route = UUID(uuidString: String(parts[0])) else { return nil }
        if parts.count == 1 { return route }
        if parts.count == 2, UUID(uuidString: String(parts[1])) != nil { return route }
        if parts.count == 3, UUID(uuidString: String(parts[1])) == nil { return nil }
        guard let last = parts.last, last.count == 1, let day = Int(last), (1...7).contains(day) else { return nil }
        return route
    }

    /// One repeating request per chosen weekday, or one daily request for all seven.
    /// Shift the weekday as well as the clock for arrivals near midnight. Keep
    /// local wall times through DST and travel. One-shots remain absolute dates.
    var weeklyTriggers: [String: DateComponents] {
        guard !weekdays.isEmpty else { return [:] }
        let lead = arrival.map { Int($0.date.timeIntervalSince(date) / 60) } ?? 0
        let minute = (targetMinute - lead % 10080 + 10080) % 10080
        var components = DateComponents(hour: minute % 1440 / 60, minute: minute % 60)
        if weekdays.count == 7 { return [identifier: components] }
        var triggers: [String: DateComponents] = [:]
        for day in weekdays {
            components.weekday = (day - 1 + minute / 1440) % 7 + 1
            triggers[identifier + ".\(day)"] = components
        }
        return triggers
    }

    var requestIDs: Set<String> {
        weekdays.isEmpty ? [identifier] : Set(weeklyTriggers.keys)
    }

    func nextDate(after now: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return nil }
        if weekdays.isEmpty { return date > now ? date : nil }
        return weeklyTriggers.values.compactMap {
            calendar.nextDate(after: now, matching: $0, matchingPolicy: .nextTime)
        }.min()
    }

    func targetDate(calendar: Calendar = .current) -> Date {
        let target = arrival?.date ?? date
        guard !weekdays.isEmpty else { return target }
        return calendar.date(bySettingHour: targetMinute / 60, minute: targetMinute % 60, second: 0, of: target) ?? target
    }

    /// Reserve room for session alerts. A replacement may reuse its own slots,
    /// never the slots belonging to another reminder on the same route.
    static let pendingBudget = 64 - 13
    static func canSchedule(_ requests: Set<String>, replacing old: Set<String>, among pending: [String]) -> Bool {
        let current = Set(pending)
        let final = current.subtracting(old).union(requests)
        return final.lazy.filter { routeID(in: $0) != nil }.count <= pendingBudget
            && current.union(requests).count <= 64
    }

    private static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }

    /// Never roll an expired one-shot into tomorrow. A weekly choice is a
    /// time of day and may already have passed this week.
    init?(id: UUID, routeID: UUID? = nil, selected: Date, now: Date, arrival: Arrival? = nil,
          weekdays: Set<Int> = [], calendar: Calendar = .current) {
        let minute = Self.minute(selected)
        guard minute.timeIntervalSince1970.isFinite, !weekdays.isEmpty || minute > now,
              weekdays.allSatisfy({ (1...7).contains($0) }) else { return nil }
        self.id = id
        self.routeID = routeID ?? id
        date = minute
        self.arrival = arrival
        self.weekdays = weekdays
        let target = arrival?.date ?? minute
        targetMinute = calendar.component(.hour, from: target) * 60 + calendar.component(.minute, from: target)
    }

    init?(id: UUID, routeID: UUID? = nil, arrival: Arrival, duration: TimeInterval, now: Date,
          weekdays: Set<Int> = [], calendar: Calendar = .current) {
        guard let date = arrival.reminderDate(duration: duration) else { return nil }
        self.init(id: id, routeID: routeID, selected: date, now: now, arrival: arrival, weekdays: weekdays, calendar: calendar)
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
