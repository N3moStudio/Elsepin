#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Recovery measurements belong to the disposable validation host only")
#endif
import CoreLocation
import Foundation
import SwiftUI

/// Seed in a separate process so no fixture generation is included in the
/// measured initializer. Use the same checkpoint writer as a paused session.
@MainActor
final class ValidationRecoveryTrace {
    static var seeding: Bool { ValidationFixture.scenario == "home-recovery-seed" }

    static func seed(_ store: TripRecoveryStore) async {
        precondition(seeding && ValidationFixture.enabled &&
                     Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation")
        let points = (0..<100_000).map { index in
            RoutePoint(latitude: 40.768, longitude: -73.981 - Double(index) * 0.00015)
        }
        let stops = (0..<20).map { index in
            RouteStop(name: "Test stop \(index + 1)", metres: 30 + Double(index) * 50_000, waitSeconds: 60)
        }
        let zones = (0..<RoadSpeedProfile.maximumZones).map { index in
            let start = Double(index) * 30
            return RoadSpeedProfile.Zone(start: start, end: start + 30, metresPerSecond: index.isMultiple(of: 2) ? 8 : 12)
        }
        let now = Date()
        let trip = SavedTrip(name: "Test long drive", mode: .drive, speedMPH: 30, smoothMovement: false,
                             originName: "Test start", destinationName: "Test destination", points: points,
                             source: .apple(.driving), instructions: [], stops: stops, calculatedAt: now, savedAt: now)
        var progress = RouteStopProgress()
        progress.arrive(stops[0])
        progress.tick(0.5)
        let checkpoint = TripCheckpoint(trip: trip, metres: stops[0].metres, stops: progress,
                                        confirmedAt: now, savedAt: now, arrival: .stay,
                                        roadLimits: RoadSpeedProfile(date: 20260101, zones: zones),
                                        manualDriveMPH: 37)
        guard let track = trip.validatedTrack, SessionLifetime.shared.locationMayRemain() else {
            preconditionFailure("Could not prepare simulated interruption")
        }
        LastAcceptedLocation(point: track.point(at: checkpoint.metres), acceptedAt: now)
            .save(in: AppDataWorkspace.defaults)
        store.save(checkpoint, resumeAutomatically: false, pauseID: nil, force: true)
        await store.finishPendingWrites()
        precondition(store.error == nil && store.checkpoint == checkpoint)
    }

    private(set) static var active: ValidationRecoveryTrace?
    private(set) static var report: String?
    private let start = DispatchTime.now().uptimeNanoseconds
    private var elapsedUS: Int { Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000) }
    private var reading = -1
    private var decoded = -1
    private var accepted = -1
    private var bytes = 0
    private var readOnMain = -1

    func record(_ timing: (start: UInt64, decoded: UInt64, validated: UInt64, bytes: Int, onMain: Bool)) {
        reading = Int((timing.start - start) / 1_000)
        decoded = Int((timing.decoded - start) / 1_000)
        accepted = Int((timing.validated - start) / 1_000)
        bytes = timing.bytes
        readOnMain = timing.onMain ? 1 : 0
    }

    static func makeSession() -> SpoofSession {
        guard ValidationFixture.scenario == "hold-relaunch",
              ProcessInfo.processInfo.arguments.contains("--trace-recovery-launch") else { return SpoofSession() }
        active = ValidationRecoveryTrace()
        let session = SpoofSession()
        if !session.preparingRecovery { complete(session) }
        return session
    }

    // Time the whole session through the actual checkpoint restore. A missing or
    // invalid checkpoint must still fail the existing native evidence checks.
    static func complete(_ session: SpoofSession) {
        guard let trace = active else { return }
        let duration = trace.elapsedUS
        active = nil
        report = trace.evidence(session, duration: duration)
    }

    private func evidence(_ session: SpoofSession, duration: Int) -> String? {
        guard let checkpoint = session.recovery.checkpoint, let route = session.activeRoute,
              let progress = session.journey, let point = session.simulated else { return nil }
        let acceptedPoint = RoutePoint(point) == route.track.point(at: progress.travelledMetres)
            && progress.travelledMetres == checkpoint.metres && session.lastConfirmedAt == checkpoint.confirmedAt
        let paused = session.restoredRouteAwaitingConnection && session.reopenedWithoutConnection
            && !session.automaticRecoveryPending && progress.state == .paused
        let firstStop = session.currentStop?.id == route.stops.first?.id && session.stopProgress == checkpoint.stops
        let restoredMPH = route.manualDriveMPH == checkpoint.activeDriveMPH ? route.manualDriveMPH : nil
        let fields: [String: Int] = [
            "session_us": duration, "read_decode_us": decoded - reading, "validation_us": accepted - decoded,
            "read_on_main": readOnMain, "bytes": bytes, "points": route.track.points.count, "zones": route.roadLimits?.zones.count ?? 0,
            "stops": route.stops.count, "wait_ms": Int(exactly: session.stopProgress.remainingSeconds * 1000) ?? -1,
            "override_mph": Int(exactly: restoredMPH ?? -1) ?? -1, "accepted_position": acceptedPoint ? 1 : 0,
            "paused": paused ? 1 : 0, "first_stop": firstStop ? 1 : 0
        ]
        guard let data = try? JSONEncoder().encode(fields) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

struct ValidationRecoveryEvidence: ViewModifier {
    func body(content: Content) -> some View {
        if let report = ValidationRecoveryTrace.report {
            content.accessibilityValue(Text(verbatim: report))
        } else {
            content
        }
    }
}
