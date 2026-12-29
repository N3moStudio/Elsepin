import Foundation
import XCTest
@testable import SessionPresentation

final class TripResumePolicyTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private let now = Date(timeIntervalSince1970: 1000)
    override func setUp() {
        suite = "TripResumePolicyTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }
    private func checkpoint() -> TripCheckpoint {
        TripCheckpoint(trip: fixtureTrip(), metres: 10, stops: RouteStopProgress(),
                       confirmedAt: now, savedAt: now, arrival: .stay)
    }
    func testLegacyCheckpointDoesNotInventAutomaticPermission() {
        XCTAssertFalse(TripResumePolicy(defaults: defaults).isEligible(checkpoint(), now: now))
    }
    func testRepeatedCheckpointsWriteIntentOnlyOnTransitions() throws {
        let observed = try XCTUnwrap(ObservedRecoveryDefaults(suiteName: suite))
        let policy = TripResumePolicy(defaults: observed)
        for _ in 0..<30 { policy.setAllowed(true) }
        XCTAssertEqual(observed.intentWrites, [true])
        policy.setAllowed(false)
        XCTAssertFalse(policy.isEligible(checkpoint(), now: now))
        for _ in 0..<30 { policy.setAllowed(false) }
        XCTAssertEqual(observed.intentWrites, [true, false])
        policy.setAllowed(true)
        XCTAssertTrue(policy.takeAttempt(checkpoint(), now: now, foreground: true, wifi: true, paired: true, busy: false))
        policy.setAllowed(true)
        XCTAssertEqual(observed.intentWrites, [true, false, true, false, true])
    }
    func testRecoveryRequiresOneSettledPointFromThePreviousProcess() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        XCTAssertNil(policy.consumeSettledExit(), "Without an exit callback, another write might have reached the device")
        let point = RoutePoint(latitude: 34, longitude: -118)
        policy.recordSettledExit(point)
        let reopened = TripResumePolicy(defaults: defaults)
        XCTAssertEqual(reopened.consumeSettledExit(), point)
        XCTAssertNil(reopened.consumeSettledExit())
    }

    func testRunningRouteCanClaimOnlyOneAttemptAcrossRelaunch() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        XCTAssertTrue(policy.takeAttempt(checkpoint(), now: now, foreground: true, wifi: true, paired: true, busy: false))
        XCTAssertFalse(TripResumePolicy(defaults: defaults).isEligible(checkpoint(), now: now))
    }
    func testUnavailablePrerequisitesDoNotConsumeSavedIntent() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        for values in [(false, true, true, false), (true, false, true, false),
                       (true, true, false, false), (true, true, true, true)] {
            XCTAssertFalse(policy.takeAttempt(checkpoint(), now: now, foreground: values.0,
                                             wifi: values.1, paired: values.2, busy: values.3))
            XCTAssertTrue(policy.isEligible(checkpoint(), now: now))
        }
    }
    func testPausedOrExplicitlyStoppedTripCannotResume() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        policy.setAllowed(false)
        XCTAssertFalse(TripResumePolicy(defaults: defaults).isEligible(checkpoint(), now: now))
    }
    func testMissingInvalidFutureAndStaleCheckpointsCannotResume() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        XCTAssertFalse(policy.isEligible(nil, now: now))
        var invalid = checkpoint(); invalid.metres = -1
        XCTAssertFalse(policy.isEligible(invalid, now: now))
        XCTAssertFalse(policy.isEligible(checkpoint(), now: now.addingTimeInterval(-1)))
        XCTAssertFalse(policy.isEligible(checkpoint(), now: now.addingTimeInterval(86401)))
    }
    func testCachedEligibilityRechecksChangedTripAndProgressBeforeConsumingIntent() {
        let saved = checkpoint()
        var validation = TripCheckpoint.ValidationCache()
        XCTAssertTrue(validation.accepts(saved))
        let policy = TripResumePolicy(defaults: defaults, validation: validation)
        policy.setAllowed(true)
        let changes: [(inout TripCheckpoint) -> Void] = [
            { $0.trip.name = "" },
            { $0.trip.points[1] = $0.trip.points[0] },
            { $0.metres = -1 },
            { $0.stops.arrive(RouteStop(name: "Unknown", metres: 0, waitSeconds: 5)) },
            { $0.manualDriveMPH = 40 },
            { $0.roadLimits = RoadSpeedProfile(date: 20260101, zones: [
                .init(start: 0, end: 1e8, metresPerSecond: 10)
            ]) }
        ]
        for change in changes {
            var bad = saved
            change(&bad)
            XCTAssertFalse(policy.takeAttempt(bad, now: now, foreground: true, wifi: true, paired: true, busy: false))
            XCTAssertTrue(policy.isEligible(saved, now: now))
        }
        XCTAssertFalse(policy.isEligible(saved, now: now.addingTimeInterval(86401)))
        XCTAssertTrue(policy.takeAttempt(saved, now: now, foreground: true, wifi: true, paired: true, busy: false))
        XCTAssertFalse(policy.isEligible(saved, now: now))
    }

    func testConfirmedPlaybackMayCreateNewRecoveryIntentAfterAttempt() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        XCTAssertTrue(policy.takeAttempt(checkpoint(), now: now, foreground: true, wifi: true, paired: true, busy: false))
        policy.setAllowed(true)
        XCTAssertTrue(TripResumePolicy(defaults: defaults).isEligible(checkpoint(), now: now))
    }
    func testResettingSettingsRevokesAutomaticIntentWithoutErasingCheckpointAvailability() {
        let policy = TripResumePolicy(defaults: defaults)
        policy.setAllowed(true)
        defaults.set(true, forKey: "locus.checkpointAvailable")
        AppResetRules.clearPreferences(in: defaults, scope: .settings)
        XCTAssertFalse(policy.isEligible(checkpoint(), now: now))
        XCTAssertTrue(defaults.bool(forKey: "locus.checkpointAvailable"))
    }
}

private final class ObservedRecoveryDefaults: UserDefaults, @unchecked Sendable {
    private(set) var intentWrites: [Bool] = []

    override func set(_ value: Bool, forKey defaultName: String) {
        if defaultName == "locus.tripRecoveryAutoResume" { intentWrites.append(value) }
        super.set(value, forKey: defaultName)
    }
}
