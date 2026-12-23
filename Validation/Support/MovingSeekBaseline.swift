#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Moving seek measurements are simulator only")
#endif
import Foundation

@MainActor
enum MovingSeekBaseline {
    // Reading a constant must not send every simulated write back to the
    // map's main actor before the adapter can start its latency timer.
    nonisolated static let enabled = ProcessInfo.processInfo.environment["ELSEPIN_MOVING_SEEK_BASELINE"] == "1"
    private static let release = RouteWakeSignal()
    private static var armed = false
    private static var commandNumber = 0

    static func interceptWrite() async {
        guard armed else { return }
        commandNumber += 1
        let command = commandNumber
        if command <= 3 {
            await release.wait(after: UInt64(command - 1), timeout: 15)
        }
    }

    private static func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while !condition() && ProcessInfo.processInfo.systemUptime < deadline && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    static func run(session: SpoofSession, pairing: PairingStore) async -> String {
        let route = ValidationFixture.route
        session.changeTravelMode(.drive)
        session.setSpeedMPH(85, for: .drive)
        guard session.followRoute(route, pairing: pairing, smoothing: false),
              await waitUntil({ (session.journey?.travelledMetres ?? 0) > 30 && session.isSpoofing }) else {
            return "route did not advance"
        }
        let start = ProcessInfo.processInfo.systemUptime
        var snapshots = [[Double]]()
        func sample() {
            let confirmed = session.simulated.map { RoutePoint($0).distance(to: route.track.points[0]) } ?? -1
            snapshots.append([ProcessInfo.processInfo.systemUptime - start,
                              session.journey?.travelledMetres ?? -1, confirmed,
                              session.routeJumping ? 1 : 0, session.routePaused ? 1 : 0])
        }

        armed = true
        defer { armed = false; release.signal() }
        guard await waitUntil({ commandNumber == 1 }) else { return "missing in-flight movement" }
        sample()
        let jump = RouteSeek(routeID: route.id, metres: 0, expiresAt: Date().addingTimeInterval(15))
        guard session.seekRoute(jump, pairing: pairing) else { return "moving jump rejected" }
        try? await Task.sleep(for: .milliseconds(500))
        sample() // Jump queued. No new acknowledgement.
        release.signal()
        guard await waitUntil({ commandNumber == 2 }) else { return "missing jump write" }
        try? await Task.sleep(for: .milliseconds(500))
        sample() // Older movement acknowledged. Jump still pending.
        release.signal()
        guard await waitUntil({ commandNumber == 3 }) else { return "route did not resume" }
        sample() // Jump acknowledged. First resumed movement still pending.
        release.signal()
        guard await waitUntil({ (session.journey?.travelledMetres ?? 0) > 0.05 }) else { return "no resumed movement" }
        sample()
        guard let data = try? JSONEncoder().encode(snapshots) else { return "unreadable measurements" }
        return String(decoding: data, as: UTF8.self)
    }
}
