import Foundation
import XCTest
@testable import SessionPresentation

final class RouteReminderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_008)
    private let id = UUID()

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
        XCTAssertFalse(RouteReminder.canSchedule(id, among: pending))
        let fewer = Array(pending.dropLast())
        XCTAssertTrue(RouteReminder.canSchedule(id, among: fewer + ["locus.session.reminder"]))
        XCTAssertTrue(RouteReminder.canSchedule(id, among: fewer + [RouteReminder.identifier(for: id)]))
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
