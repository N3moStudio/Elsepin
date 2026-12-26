import Foundation
import XCTest
@testable import SessionPresentation

final class RouteReminderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_008)
    private let id = UUID()

    func testNotificationPayloadUsesTextAndReadsExistingBinaryReminders() throws {
        for days: Set<Int> in [[], [2, 6], Set(1...7)] {
            let reminder = try XCTUnwrap(RouteReminder(id: UUID(), routeID: id,
                selected: now.addingTimeInterval(3600), now: now, weekdays: days))
            let text = try reminder.notificationMetadata()
            XCTAssertTrue(JSONSerialization.isValidJSONObject(["routeReminder.v1": text]))
            let old = try JSONEncoder().encode(reminder)
            for key in reminder.requestIDs {
                XCTAssertEqual(RouteReminder.fromNotification(text, identifier: key), reminder)
                XCTAssertEqual(RouteReminder.fromNotification(old, identifier: key), reminder)
            }
            XCTAssertNil(RouteReminder.fromNotification(text, identifier: RouteReminder.identifier(for: id)))
            XCTAssertNil(RouteReminder.fromNotification("{}", identifier: reminder.identifier))
            XCTAssertNil(RouteReminder.fromNotification(nil, identifier: reminder.identifier))
        }
    }

    func testArrivalUsesSavedLegSpeedsAndCountsWaitsOnce() throws {
        let points = [RoutePoint(latitude: 0, longitude: 0), RoutePoint(latitude: 0, longitude: 0.01)]
        let track = try XCTUnwrap(RouteTrack(points))
        let half = track.length / 2
        let stop = RouteStop(name: "Transfer", metres: half, waitSeconds: 91)
        let legs = [
            RouteTravelSection(id: stop.id, startMetres: 0, endMetres: half, mode: .walk, speedMPH: 3),
            RouteTravelSection(id: RouteLegChoice.destinationID, startMetres: half, endMetres: track.length,
                               mode: .drive, speedMPH: 30)
        ]
        var trip = SavedTrip(name: "Test", mode: .walk, speedMPH: 4, smoothMovement: false,
            originName: "Start", destinationName: "End", points: points, source: .mixedModes,
            instructions: [], stops: [stop], calculatedAt: now, travelSections: legs)
        let estimate = try XCTUnwrap(RouteReminder.estimatedDuration(for: trip))
        XCTAssertEqual(estimate, half / legs[0].metresPerSecond + half / legs[1].metresPerSecond + 91, accuracy: 0.001)
        trip.smoothMovement = true
        let profile = RouteTimingProfile(track: track, mode: .walk, speed: SpeedConversion.metresPerSecond(mph: 4),
                                         smooth: true, stops: [stop], sections: legs)
        XCTAssertEqual(try XCTUnwrap(RouteReminder.estimatedDuration(for: trip)), profile.seconds + 91, accuracy: 0.001)
        trip.points = []
        XCTAssertNil(RouteReminder.estimatedDuration(for: trip))
    }

    func testArrivalRoundsEarlierIncludesPreparationAndRejectsPastTrigger() throws {
        let target = RouteReminder.suggestedDate(after: now, minutes: 10)
        let arrival = try XCTUnwrap(RouteReminder.Arrival(date: target.addingTimeInterval(15), preparationMinutes: 4))
        XCTAssertEqual(arrival.date, target)
        XCTAssertEqual(arrival.departure(duration: 300), target.addingTimeInterval(-300))
        XCTAssertEqual(arrival.departure(duration: 301), target.addingTimeInterval(-360))
        let reminder = try XCTUnwrap(RouteReminder(id: id, arrival: arrival, duration: 301, now: now))
        XCTAssertEqual(reminder.date, target.addingTimeInterval(-600))
        XCTAssertEqual(reminder.triggerComponents.date, reminder.date)
        XCTAssertNil(RouteReminder(id: id, arrival: arrival, duration: 301, now: reminder.date))
        XCTAssertNil(RouteReminder(id: id, arrival: arrival, duration: 361, now: now))
        for invalid in [0, -1, .infinity, Double.nan] {
            XCTAssertNil(RouteReminder(id: id, arrival: arrival, duration: invalid, now: now))
        }
    }

    func testArrivalEditingRestoresTargetAndRecalculatesWithoutChangingNotificationID() throws {
        let target = Date(timeIntervalSince1970: 1_800_057_600)
        let arrival = try XCTUnwrap(RouteReminder.Arrival(date: target, preparationMinutes: 0))
        let initial = try XCTUnwrap(RouteReminder(id: id, arrival: arrival, duration: 600, now: now))
        let metadata = try XCTUnwrap(initial.arrival?.metadata)
        XCTAssertEqual(metadata.count, 2)
        let restored = try XCTUnwrap(RouteReminder.Arrival(metadata: metadata))
        XCTAssertEqual(restored, arrival)
        let edited = try XCTUnwrap(RouteReminder(id: id, arrival: restored, duration: 900, now: now))
        XCTAssertEqual(initial.identifier, edited.identifier)
        XCTAssertEqual(edited.date, initial.date.addingTimeInterval(-300))
        XCTAssertEqual(edited.arrival?.date, target)
        let fixed = try XCTUnwrap(RouteReminder(id: id, selected: edited.date, now: now))
        XCTAssertEqual(fixed.identifier, initial.identifier)
        XCTAssertNil(fixed.arrival)
        XCTAssertNil(RouteReminder.Arrival(metadata: [:]))
        XCTAssertNil(RouteReminder.Arrival(date: target, preparationMinutes: -1))
        XCTAssertNil(RouteReminder.Arrival(date: target, preparationMinutes: 121))
    }

    func testEditingReplacesOnlyTheSameTripAndNeverAcceptsOtherNotificationIDs() throws {
        let a = try XCTUnwrap(RouteReminder(id: id, selected: now.addingTimeInterval(3600), now: now))
        let b = try XCTUnwrap(RouteReminder(id: id, selected: now.addingTimeInterval(7200), now: now))
        XCTAssertEqual(a.identifier, b.identifier)
        XCTAssertNotEqual(a.identifier, RouteReminder.identifier(for: UUID()))
        XCTAssertEqual(RouteReminder.routeID(in: b.identifier), id)
        XCTAssertNil(RouteReminder.routeID(in: "locus.session.reminder"))
        XCTAssertNil(RouteReminder.routeID(in: "other." + a.identifier))
        XCTAssertNil(RouteReminder.routeID(in: a.identifier + ".repeat"))
        XCTAssertNil(RouteReminder.routeID(in: RouteReminder.prefix))
    }

    func testDatePickerRequiresFutureMinuteAndPreservesInstantInTransit() throws {
        XCTAssertNil(RouteReminder(id: id, selected: now, now: now))
        XCTAssertNil(RouteReminder(id: id, selected: now.addingTimeInterval(8), now: now))
        XCTAssertNil(RouteReminder(id: id, selected: now.addingTimeInterval(-120), now: now))
        let date = RouteReminder.suggestedDate(after: now)
        let reminder = try XCTUnwrap(RouteReminder(id: id, selected: date, now: now))
        XCTAssertGreaterThanOrEqual(date.timeIntervalSince(now), 900)
        XCTAssertLessThan(date.timeIntervalSince(now), 960)
        XCTAssertEqual(reminder.triggerComponents.second, 0)
        XCTAssertEqual(reminder.triggerComponents.timeZone?.secondsFromGMT(), 0)
        XCTAssertEqual(reminder.triggerComponents.date, date)
    }

    func testRoomForSessionAlertsStillAllowsEditingAnExistingReminder() {
        let pending = (0..<RouteReminder.pendingBudget).map { _ in RouteReminder.identifier(for: UUID()) }
        XCTAssertFalse(RouteReminder.canSchedule([RouteReminder.identifier(for: id)], replacing: [], among: pending))
        let fewer = Array(pending.dropLast())
        XCTAssertTrue(RouteReminder.canSchedule([RouteReminder.identifier(for: id)], replacing: [], among: fewer + ["locus.session.reminder"]))
        XCTAssertTrue(RouteReminder.canSchedule([RouteReminder.identifier(for: id)], replacing: [], among: fewer + [RouteReminder.identifier(for: id)]))
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testRecurringArrivalMovesReminderToPreviousDayAndWrapsSunday() throws {
        let sunday = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 0, minute: 15)))
        let arrival = try XCTUnwrap(RouteReminder.Arrival(date: sunday, preparationMinutes: 5))
        let item = try XCTUnwrap(RouteReminder(id: UUID(), routeID: id, arrival: arrival, duration: 1201,
                                              now: sunday, weekdays: [1, 2], calendar: utc))
        let times = item.weeklyTriggers.values
        XCTAssertEqual(Set(times.compactMap(\.weekday)), [7, 1])
        XCTAssertTrue(times.allSatisfy { $0.hour == 23 && $0.minute == 49 && $0.timeZone == nil })
        let first = sunday.addingTimeInterval(86400 - 26 * 60)
        XCTAssertEqual(item.nextDate(after: sunday, calendar: utc), first)
        XCTAssertEqual(item.nextDate(after: first, calendar: utc), sunday.addingTimeInterval(7 * 86400 - 26 * 60))
        for key in item.requestIDs { XCTAssertEqual(RouteReminder.routeID(in: key), id) }
        XCTAssertEqual(try JSONDecoder().decode(RouteReminder.self, from: JSONEncoder().encode(item)), item)
    }

    func testWeeklyWallClockSurvivesTravelAndInactiveReminderRoundTrip() throws {
        let target = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9, minute: 30)))
        let daily = try XCTUnwrap(RouteReminder(id: UUID(), routeID: id, selected: target, now: target,
                                               weekdays: Set(1...7), calendar: utc))
        XCTAssertEqual(daily.requestIDs.count, 1)
        XCTAssertNil(daily.weeklyTriggers.values.first?.weekday)
        var east = utc
        east.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 3600))
        XCTAssertEqual(daily.nextDate(after: target, calendar: east), target.addingTimeInterval(23 * 3600))
        XCTAssertEqual(east.component(.hour, from: daily.targetDate(calendar: east)), 9)
        var paused = daily
        paused.isEnabled = false
        let restored = try JSONDecoder().decode(RouteReminder.self, from: JSONEncoder().encode(paused))
        XCTAssertNil(restored.nextDate(after: target, calendar: utc))
        XCTAssertEqual(restored, paused)
        XCTAssertNil(RouteReminder(id: UUID(), routeID: id, selected: target, now: target, weekdays: [0, 1]))
        XCTAssertNil(RouteReminder(id: UUID(), routeID: id, selected: target, now: target, weekdays: [8]))
    }

    func testSiblingsHaveSeparateRequestsAndEditsRespectNotificationBudget() throws {
        let date = RouteReminder.suggestedDate(after: now)
        let first = try XCTUnwrap(RouteReminder(id: UUID(), routeID: id, selected: date, now: now))
        let second = try XCTUnwrap(RouteReminder(id: UUID(), routeID: id, selected: date, now: now, weekdays: [2, 4]))
        let edit = try XCTUnwrap(RouteReminder(id: second.id, routeID: id, selected: date, now: now, weekdays: [4, 6]))
        XCTAssertTrue(first.requestIDs.isDisjoint(with: second.requestIDs))
        XCTAssertEqual(RouteReminder.routeID(in: first.identifier), id)
        XCTAssertNil(RouteReminder.routeID(in: first.identifier + ".8"))
        XCTAssertNil(RouteReminder.routeID(in: first.identifier + ".1.extra"))
        let others = (0..<(RouteReminder.pendingBudget - 3)).map { _ in RouteReminder.identifier(for: UUID()) }
        let pending = others + [first.identifier] + Array(second.requestIDs)
        XCTAssertFalse(RouteReminder.canSchedule(edit.requestIDs, replacing: [], among: pending))
        XCTAssertTrue(RouteReminder.canSchedule(edit.requestIDs, replacing: second.requestIDs, among: pending))
        XCTAssertFalse(RouteReminder.canSchedule(edit.requestIDs, replacing: [], among: pending + ["session"]))
        XCTAssertTrue(RouteReminder.canSchedule(second.requestIDs, replacing: [], among: others + [first.identifier]))
    }

    func testReadinessNeverBypassesPendingClearOrRouteConflict() {
        XCTAssertEqual(RouteReminder.readiness(clearUnconfirmed: true, occupied: true, paired: true, confirmed: true), .clearFirst)
        XCTAssertEqual(RouteReminder.readiness(clearUnconfirmed: false, occupied: true, paired: true, confirmed: true), .occupied)
        XCTAssertFalse(RouteReminder.Readiness.clearFirst.allowsPreview)
        XCTAssertFalse(RouteReminder.Readiness.occupied.allowsPreview)
        XCTAssertEqual(RouteReminder.readiness(clearUnconfirmed: false, occupied: false, paired: false, confirmed: true), .pairingNeeded)
        XCTAssertEqual(RouteReminder.readiness(clearUnconfirmed: false, occupied: false, paired: true, confirmed: false), .needsCheck)
        XCTAssertEqual(RouteReminder.readiness(clearUnconfirmed: false, occupied: false, paired: true, confirmed: true), .recentlyConfirmed)
        XCTAssertTrue(RouteReminder.Readiness.pairingNeeded.allowsPreview)
    }
}

final class ReminderAlertCheckTests: XCTestCase {
    @MainActor
    func testSuccessfulReadReturnsImmediatelyAndRejectionIsPreserved() async throws {
        let answer = try await ReminderAlertCheck.read(isActive: { true }) { ["existing"] }
        XCTAssertEqual(answer, ["existing"])
        struct Denied: Error {}
        do {
            _ = try await ReminderAlertCheck.read(isActive: { true }) { throw Denied() }
            XCTFail("A failed query must stay failed")
        } catch is Denied {}
    }

    @MainActor
    func testMissingCallbackReleasesEditorAndLateReplyCannotSave() async throws {
        var release: CheckedContinuation<String, Never>?
        var registrations = [String]()
        let finished = expectation(description: "The original system request eventually returned")
        do {
            let value = try await ReminderAlertCheck.read(timeout: .milliseconds(25), isActive: { true }) {
                defer { finished.fulfill() }
                return await withCheckedContinuation { release = $0 }
            }
            registrations.append(value)
            XCTFail("A stalled notification query must release the editor")
        } catch is ReminderAlertCheck.NoResponse {}
        let retry = try await ReminderAlertCheck.read(isActive: { true }) { "new" }
        registrations.append(retry)
        try XCTUnwrap(release).resume(returning: "stale")
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(registrations, ["new"])
    }

    @MainActor
    func testInactivePermissionSheetDoesNotCountAsRefusal() async throws {
        var checks = 0
        var ready: CheckedContinuation<Bool, Never>?
        let result = try await ReminderAlertCheck.read(timeout: .milliseconds(20), isActive: {
            checks += 1
            if checks == 2 { ready?.resume(returning: true) }
            return checks > 2
        }) {
            await withCheckedContinuation { ready = $0 }
        }
        XCTAssertTrue(result)
        XCTAssertEqual(checks, 2)
    }

    @MainActor
    func testCancellationBeforeRequestDoesNotAskForPermission() async {
        let read = Task { @MainActor in
            try await ReminderAlertCheck.read(isActive: { true }) {
                XCTFail("A cancelled operation must not ask for authorization")
                return true
            }
        }
        read.cancel()
        do {
            _ = try await read.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
    }
}
