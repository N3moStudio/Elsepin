import XCTest
@testable import SessionPresentation

final class TripFeaturesTests: XCTestCase {
    private let a = RoutePoint(latitude: 0, longitude: 0)
    private let b = RoutePoint(latitude: 0, longitude: 0.01)
    private let c = RoutePoint(latitude: 0.01, longitude: 0.01)

    func testTeleportUndoExpiresAndRejectsStaleLocations() throws {
        let start = ContinuousClock.now, session = UUID()
        XCTAssertEqual(TeleportUndo.choices, [5, 10, 15, 30])
        XCTAssertTrue(AppResetRules.settingKeys.contains(TeleportUndo.key))
        for seconds in [0, 5, 10, 15, 30, 31] {
            let undo = try XCTUnwrap(TeleportUndo(session: session, from: a, to: b, seconds: seconds, now: start))
            let duration = [5,10,15,30].contains(seconds) ? seconds : 5
            let deadline = start.advanced(by: .seconds(duration))
            XCTAssertTrue(undo.available(session: session, point: b, now: deadline.advanced(by: .milliseconds(-1))))
            XCTAssertFalse(undo.available(session: session, point: b, now: deadline))
            XCTAssertFalse(undo.available(session: UUID(), point: b, now: start))
            XCTAssertFalse(undo.available(session: session, point: c, now: start))
            XCTAssertFalse(undo.available(session: session, point: nil, now: start))
        }
        XCTAssertNil(TeleportUndo(session: session, from: a, to: a, seconds: 10))
        XCTAssertNil(TeleportUndo(session: session, from: a, to: .init(latitude: 95, longitude: 0), seconds: 10))
    }

    func testReconnectRequiresInterruptedSessionAndNeverSupersedesClearOrRecovery() {
        for phase in [SessionPhase.idle, .connecting, .reconnecting, .active, .stopping, .unverified, .disconnected] {
            for flags in 0..<16 {
                let allowed = phase.allowsReconnect(hasSession: flags & 1 != 0, pendingClear: flags & 2 != 0,
                                                    restoredTrip: flags & 4 != 0, hasTarget: flags & 8 != 0)
                XCTAssertEqual(allowed, flags == 9 && [.unverified, .disconnected].contains(phase))
                XCTAssertFalse(phase.allowsReconnect(hasSession: flags & 1 != 0, pendingClear: flags & 2 != 0,
                                                     restoredTrip: flags & 4 != 0, hasTarget: flags & 8 != 0,
                                                     oneShotAccepted: true))
            }
        }
    }

    func testOpeningASavedTripReturnsOnlyItsCurrentValidatedTrack() throws {
        var trip = fixtureTrip()
        trip.points = [a, a, b, c]
        trip.stops = []
        trip.instructions = []
        let path = try XCTUnwrap(trip.validatedTrack)
        XCTAssertEqual(path.points, [a, b, c])
        trip.stops = [RouteStop(name: "Beyond finish", metres: path.length + 100, waitSeconds: 2)]
        XCTAssertNil(trip.validatedTrack)
        XCTAssertFalse(trip.isValid)
    }

    func testAccelerationAndBrakingAreBounded() {
        let first = RouteMotion.step(speed: 0, target: 15, remaining: 1000, mode: .eBike, smooth: true)
        XCTAssertEqual(first.speed, 0.65, accuracy: 0.0001)
        XCTAssertEqual(first.metres, 0.1625, accuracy: 0.0001)
        let slower = RouteMotion.step(speed: 15, target: 1, remaining: 1000, mode: .eBike, smooth: true)
        XCTAssertEqual(slower.speed, 14.1, accuracy: 0.0001)
    }
    func testCruiseNeverRandomlyOverspeedsAndInstantOptionIsExact() {
        let step = RouteMotion.step(speed: 10, target: 10, remaining: 1000, mode: .drive, smooth: true)
        XCTAssertEqual(step.speed, 10)
        XCTAssertEqual(step.metres, 5)
        let instant = RouteMotion.step(speed: 0, target: 10, remaining: 1000, mode: .drive, smooth: false)
        XCTAssertEqual(instant.metres, 5)
        XCTAssertEqual(instant.speed, 10)
    }
    func testMotionCannotOvershootStopOrCatchUpSuspendedTime() {
        let step = RouteMotion.step(speed: 30, target: 0, remaining: 0.1, mode: .drive, smooth: true, seconds: 300)
        XCTAssertEqual(step.metres, 0.1)
        XCTAssertEqual(step.speed, 0)
        let delayed = RouteMotion.step(speed: 10, target: 10, remaining: 1000, mode: .drive, smooth: true, seconds: 300)
        XCTAssertEqual(delayed.metres, 5)
        XCTAssertEqual(RouteMotion.step(speed: .nan, target: 10, remaining: 1000, mode: .drive, smooth: true).metres, 0)
    }
    func testCornerAndDestinationLowerTargetSpeed() throws {
        let track = try XCTUnwrap(RouteTrack([a, b, c]))
        let motion = RouteMotion(track: track)
        let corner = track.cumulative[1]
        XCTAssertLessThan(motion.target(cruise: 15, position: corner - 3, stopAt: track.length, mode: .eBike), 12)
        XCTAssertLessThan(motion.target(cruise: 15, position: track.length - 1, stopAt: track.length, mode: .eBike), 2)
        XCTAssertEqual(motion.target(cruise: 15, position: 0, stopAt: track.length, mode: .eBike), 15)
    }
    func testSmoothPlaybackActuallyReachesDestination() throws {
        let track = try XCTUnwrap(RouteTrack([a, b, c]))
        let motion = RouteMotion(track: track)
        var position = 0.0, speed = 0.0
        for _ in 0..<6000 {
            let target = motion.target(cruise: 10, position: position, stopAt: track.length, mode: .eBike, speed: speed)
            let step = RouteMotion.step(speed: speed, target: target, remaining: track.length - position, mode: .eBike, smooth: true)
            position += step.metres
            speed = step.speed
            if position == track.length { break }
        }
        XCTAssertEqual(position, track.length, accuracy: 0.001)
        XCTAssertEqual(speed, 0)
    }
    func testStopsDoNotResetOnRepeatedArrivalAndCountOnlyBoundedTicks() {
        let stop = RouteStop(name: "Cafe", metres: 100, waitSeconds: 60)
        var progress = RouteStopProgress()
        progress.arrive(stop)
        progress.tick(0.5)
        progress.arrive(stop)
        XCTAssertEqual(progress.remainingSeconds, 59.5)
        progress.tick(300)
        XCTAssertEqual(progress.remainingSeconds, 59)
        progress.tick(.nan)
        XCTAssertEqual(progress.remainingSeconds, 59)
    }
    func testRetiredStopPreservesGeometryAndDoesNotCreateAnUnrequestedWait() throws {
        let id = UUID()
        let json = #"{"id":"\#(id)","name":"Gate","metres":10,"waitSeconds":60,"signal":"enabled"}"#
        let stop = try JSONDecoder().decode(RouteStop.self, from: Data(json.utf8))
        XCTAssertEqual(stop, RouteStop(id: id, name: "Gate", metres: 10, waitSeconds: 0))
        let draft = json.replacingOccurrences(of: #""metres":10"#, with: #""point":{"latitude":37,"longitude":-122}"#)
        let waypoint = try JSONDecoder().decode(TripWaypoint.self, from: Data(draft.utf8))
        XCTAssertEqual(waypoint.waitSeconds, 0)
        XCTAssertEqual(waypoint.id, id)
        let checkpoint = #"{"completed":[],"currentID":"\#(id)","remainingSeconds":8,"signalWaits":["\#(id)",12]}"#
        let state = try JSONDecoder().decode(RouteStopProgress.self, from: Data(checkpoint.utf8))
        XCTAssertTrue(state.isValid(for: [stop], at: 10))
        XCTAssertEqual(state.completed, [id])
        XCTAssertNil(state.currentID)
        for data in try [JSONEncoder().encode(stop), JSONEncoder().encode(waypoint), JSONEncoder().encode(state)] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("signal"))
        }
        let corrupt = json.replacingOccurrences(of: "60,", with: "-1,")
        XCTAssertThrowsError(try JSONDecoder().decode(RouteStop.self, from: Data(corrupt.utf8)))
    }

    func testLegacyCheckpointPreservesAnActiveManualWait() throws {
        let stop = RouteStop(name: "Break", metres: 20, waitSeconds: 45)
        let checkpoint = #"{"completed":[],"currentID":"\#(stop.id)","remainingSeconds":37,"signalWaits":["\#(UUID())",0]}"#
        let state = try JSONDecoder().decode(RouteStopProgress.self, from: Data(checkpoint.utf8))
        XCTAssertTrue(state.isValid(for: [stop], at: 20))
        XCTAssertEqual(state.remainingWait(in: [stop]), 37)
        XCTAssertEqual(state.currentID, stop.id)
    }

    func testFixedStopAndProgressDecodeWithoutSignalFields() throws {
        let id = UUID()
        let oldStop = #"{"id":"\#(id.uuidString)","name":"Cafe","metres":10,"waitSeconds":15}"#
        let stop = try JSONDecoder().decode(RouteStop.self, from: Data(oldStop.utf8))
        XCTAssertEqual(stop.waitSeconds, 15)
        let oldProgress = #"{"completed":[],"currentID":"\#(id.uuidString)","remainingSeconds":3}"#
        let progress = try JSONDecoder().decode(RouteStopProgress.self, from: Data(oldProgress.utf8))
        XCTAssertTrue(progress.isValid(for: [stop], at: 10))
        XCTAssertEqual(progress.remainingWait(in: [stop]), 3)
    }

    func testContinueNowCompletesExactlyOneStop() {
        let first = RouteStop(name: "A", metres: 100, waitSeconds: 60)
        let second = RouteStop(name: "B", metres: 200, waitSeconds: 120)
        var progress = RouteStopProgress()
        progress.arrive(first)
        progress.finish()
        XCTAssertEqual(progress.next(in: [first, second])?.id, second.id)
        XCTAssertNil(progress.currentID)
        XCTAssertEqual(progress.remainingWait(in: [first, second]), 120)
    }
    func testSubMinuteStopsFinishAtTheirExactDuration() {
        for seconds in [1.0, 15, 30, 59, 60, 90] {
            let stop = RouteStop(name: "Short stop", metres: 100, waitSeconds: seconds)
            var progress = RouteStopProgress()
            progress.arrive(stop)
            for _ in 0..<(Int(seconds * 2) - 1) { progress.tick(0.5) }
            XCTAssertEqual(progress.remainingSeconds, 0.5)
            XCTAssertEqual(progress.currentID, stop.id)
            progress.tick(0.5)
            XCTAssertEqual(progress.remainingSeconds, 0)
            XCTAssertNil(progress.next(in: [stop]))
        }
    }
    func testShortStopsSurviveSavingAndDurationLabelsKeepSeconds() throws {
        var original = trip()
        original.stops[0].waitSeconds = 15
        let restored = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(original))
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.stops[0].waitSeconds, 15)
        XCTAssertEqual(StopDuration.label(0), "Pass through")
        XCTAssertEqual(StopDuration.label(15), "15 sec")
        XCTAssertEqual(StopDuration.label(90), "1 min 30 sec")
        XCTAssertEqual(StopDuration.normalized(-1), 0)
        XCTAssertEqual(StopDuration.normalized(.nan), 0)
        XCTAssertEqual(StopDuration.normalized(5000), 5000)
        XCTAssertEqual(StopDuration.normalized(86_401), 86_400)
    }
    func testFullDayStopSurvivesSavingRecoveryAndAwakeCountdown() throws {
        var original = trip()
        original.stops[0].waitSeconds = 86_400
        let restored = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(original))
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.stops, original.stops)
        var progress = RouteStopProgress()
        progress.arrive(restored.stops[0])
        progress.tick(10_000) // Suspension cannot silently consume hours.
        XCTAssertEqual(progress.remainingSeconds, 86_399.5)
        let recovered = try JSONDecoder().decode(RouteStopProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertEqual(recovered, progress)
        XCTAssertTrue(recovered.isValid(for: restored.stops, at: 100))
        for _ in 0..<172_798 { progress.tick(0.5) }
        XCTAssertEqual(progress.remainingSeconds, 0.5)
        progress.tick(0.5)
        XCTAssertNil(progress.next(in: restored.stops))
    }
    func testZeroWaitAndCompletedStopsDoNotLoopForever() {
        let stop = RouteStop(name: "Pass", metres: 100, waitSeconds: 0)
        var progress = RouteStopProgress()
        progress.arrive(stop)
        progress.arrive(stop)
        XCTAssertNil(progress.next(in: [stop]))
        XCTAssertNil(progress.currentID)
    }
    func testSeekSkipsEarlierStopsAndRewindsFutureStops() {
        let stops = [RouteStop(name: "A", metres: 100, waitSeconds: 60), RouteStop(name: "B", metres: 200, waitSeconds: 60)]
        var progress = RouteStopProgress()
        progress.seek(to: 200, stops: stops)
        XCTAssertEqual(progress.next(in: stops)?.id, stops[1].id)
        progress.seek(to: 50, stops: stops)
        XCTAssertEqual(progress.next(in: stops)?.id, stops[0].id)
        progress.seek(to: 300, stops: stops)
        XCTAssertNil(progress.next(in: stops))
    }
    func testUndoRestoresWaitSnapshotAndExpires() {
        let stop = RouteStop(name: "Cafe", metres: 100, waitSeconds: 60)
        let id = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
        var progress = RouteStopProgress()
        progress.arrive(stop)
        progress.tick(0.5)
        let undo = RouteJumpUndo(routeID: id, metres: 100, wasPaused: true, stops: progress,
                                 playbackStops: [stop], expiresAt: now.addingTimeInterval(15))
        progress.seek(to: 500, stops: [stop])
        XCTAssertEqual(undo.stops.remainingSeconds, 59.5)
        progress.restore(undo, in: [stop])
        XCTAssertEqual(progress, undo.stops)
        XCTAssertTrue(undo.wasPaused)
        XCTAssertTrue(undo.isValid(routeID: id, now: now.addingTimeInterval(14)))
        XCTAssertFalse(undo.isValid(routeID: id, now: now.addingTimeInterval(15)))
        XCTAssertFalse(undo.isValid(routeID: UUID(), now: now))
        XCTAssertFalse(undo.isValid(routeID: nil, now: now))
    }
    private func trip() -> SavedTrip {
        SavedTrip(name: "Home via cafe", mode: .eBike, speedMPH: 35, smoothMovement: true,
                  originName: "Start", destinationName: "Home", points: [a, b, c],
                  source: .walkingForCycling(fallback: true), instructions: [],
                  stops: [RouteStop(name: "Cafe", metres: 100, waitSeconds: 120)], calculatedAt: Date())
    }
    func testMovementTitleReflectsActualLegsWithoutRewritingTheBaseMode() throws {
        var value = trip()
        XCTAssertEqual(value.movementTitle, "E-bike")
        let length = try XCTUnwrap(value.validatedTrack).length
        let drive = RouteTravelSection(id: UUID(), startMetres: 0, endMetres: length, mode: .drive, speedMPH: 90)
        value.travelSections = [drive]
        XCTAssertTrue(value.isValid)
        XCTAssertEqual(value.movementTitle, "Drive")
        var first = drive
        first.endMetres = 100
        var second = RouteTravelSection(id: UUID(), startMetres: 100, endMetres: length, mode: .drive, speedMPH: 31)
        value.travelSections = [first, second]
        XCTAssertTrue(value.isValid)
        XCTAssertEqual(value.movementTitle, "Drive")
        second.mode = .walk
        second.speedMPH = 3
        value.travelSections = [first, second]
        XCTAssertTrue(value.isValid)
        XCTAssertEqual(value.movementTitle, "Mixed")
        let restored = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(restored, value)
        XCTAssertEqual(restored.mode, .eBike)
        XCTAssertEqual(restored.movementTitle, "Mixed")
    }

    func testSavedTripRoundTripsGeometryModeSpeedProvenanceAndStops() throws {
        let original = trip()
        XCTAssertTrue(original.isValid)
        let restored = try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(restored, original)
        XCTAssertTrue(restored.isValid)
    }
    func testSavedTripRejectsUnknownVersionInvalidGeometryAndSpeed() {
        var value = trip()
        value.version = 2
        XCTAssertFalse(value.isValid)
        value = trip(); value.points = [a, a]
        XCTAssertFalse(value.isValid)
        value = trip(); value.speedMPH = .nan
        XCTAssertFalse(value.isValid)
        value = trip(); value.speedMPH = 36
        XCTAssertFalse(value.isValid)
    }
    func testSavedTripRejectsUnorderedDuplicateOrOutOfBoundsStops() {
        var value = trip()
        value.stops.append(RouteStop(name: "Earlier", metres: 50, waitSeconds: 60))
        XCTAssertFalse(value.isValid)
        value = trip(); value.stops.append(value.stops[0])
        XCTAssertFalse(value.isValid)
        value = trip(); value.stops[0].metres = 100_000
        XCTAssertFalse(value.isValid)
        value = trip(); value.stops[0].waitSeconds = -1
        XCTAssertFalse(value.isValid)
    }
    func testActivePayloadRequiresFreshEvidenceEvenWithMissingOrWrongExpiry() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var state = SessionSnapshot(phase: .active, startedAt: now, lastConfirmedAt: now,
                                    expiresAt: nil, place: nil, lowPower: false)
        XCTAssertEqual(state.presentedPhase(at: now.addingTimeInterval(12)), .unverified)
        state.expiresAt = now.addingTimeInterval(3600)
        XCTAssertEqual(state.presentedPhase(at: now.addingTimeInterval(60)), .unverified)
        state.lastConfirmedAt = nil
        XCTAssertEqual(state.presentedPhase(at: now), .unverified)
        state.lastConfirmedAt = now.addingTimeInterval(1)
        XCTAssertEqual(state.presentedPhase(at: now), .unverified)
    }
}
