#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("This fixture is for the isolated simulator app only")
#endif
import SwiftUI

struct ValidationJoystickTrayProbe: ViewModifier {
    let point: RoutePoint?
    @State private var acceptedPointChanges = 0

    func body(content: Content) -> some View {
        if ValidationFixture.scenario == "held-location" {
            content
                .onChange(of: point) { previous, latest in
                    if previous != nil, latest != nil { acceptedPointChanges += 1 }
                }
                .overlay(alignment: .topLeading) {
                    Text(String(acceptedPointChanges))
                        .foregroundStyle(.clear)
                        .accessibilityIdentifier("validation.joystickTrayPointChanges")
                        .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}

struct ValidationJoystickPresets: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @State private var status = "Checking joystick speeds"
    @State private var measurementValue = ""
    @State private var showsDirections = false

    var body: some View {
        VStack {
            if showsDirections { JoystickPad(onChange: session.updateJoystick) }
            Text(status).accessibilityValue(measurementValue)
        }.task {
            session.changeTravelMode(.walk)
            session.setSpeedMPH(2, for: .walk)
            session.setUsualSpeedMPH(4, for: .walk)
            guard session.teleport(to: ValidationFixture.points[0], pairing: pairing) else { return }
            for _ in 0..<100 where session.effectivePhase != .active || session.isBusy {
                try? await Task.sleep(for: .milliseconds(75))
            }
            guard session.startJoystick(pairing: pairing) == nil,
                  session.speedMPH(for: .walk) == 4 else { return }
            session.setSpeedMPH(3, for: .walk)
            if ProcessInfo.processInfo.arguments.contains("--joystick-nudge") {
                await measureNudge()
                return
            }
            guard session.speedMPH(for: .walk) == 3, session.usualSpeedMPH(for: .walk) == 4 else { return }
            guard let walking = await measure(speed: 3, tolerance: 0.15, heading: 90,
                stick: CGVector(dx: 0, dy: -1), direction: .east) else { return }
            session.setUsualSpeedMPH(5, for: .walk)
            guard session.speedMPH(for: .walk) == 5 else { return }
            session.setUsualSpeedMPH(89, for: .drive)
            session.changeTravelMode(.drive)
            guard session.speedMPH(for: .drive) == 89 else { return }
            session.setSpeedMPH(85, for: .drive)
            guard session.speedMPH(for: .drive) == 85,
                  let driving = await measure(speed: 85, tolerance: 3, heading: 90,
                    stick: CGVector(dx: 1, dy: 0), direction: .south) else { return }
            session.setSpeedMPH(90, for: .drive)
            guard session.speedMPH(for: .drive) == 90, session.usualSpeedMPH(for: .drive) == 89 else { return }
            guard let maximum = await measure(speed: 90, tolerance: 5, heading: 0,
                stick: CGVector(dx: 0, dy: -1), direction: .north) else { return }
            session.setSpeedMPH(201, for: .drive)
            guard session.speedMPH(for: .drive) == 90 else { return }
            session.changeTravelMode(.walk)
            guard session.speedMPH(for: .walk) == 5 else { return }
            session.changeTravelMode(.drive)
            guard session.speedMPH(for: .drive) == 89 else { return }
            session.setSpeedMPH(85, for: .drive)
            session.stopJoystick()
            guard session.startJoystick(pairing: pairing) == nil,
                  session.speedMPH(for: .drive) == 89 else { return }
            guard let data = try? JSONEncoder().encode([walking, driving, maximum]) else {
                status = "Joystick measurement encoding failed"
                return
            }
            measurementValue = String(decoding: data, as: UTF8.self)
            status = "Joystick presets passed"
        }
    }

    private func measureNudge() async {
        session.updateJoystickMapHeading(90)
        guard let origin = LocationEngine.confirmedPlaybackWrites().last else { return }
        status = "Waiting for direction"
        showsDirections = true
        // Ignore stationary refreshes both before and after the movement.
        func movements() -> [LocationEngine.PlaybackWrite] {
            let writes = LocationEngine.confirmedPlaybackWrites()
            return zip(writes, writes.dropFirst()).compactMap { previous, current in
                previous.latitude != current.latitude || previous.longitude != current.longitude ? current : nil
            }
        }
        for _ in 0..<200 {
            if !movements().isEmpty { break }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        // Observe three more ordinary intervals to catch a repeating joystick.
        do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
        let writes = movements()
        guard let first = writes.first else { status = "No step accepted"; return }
        let start = RoutePoint(latitude: origin.latitude, longitude: origin.longitude)
        let end = RoutePoint(latitude: first.latitude, longitude: first.longitude)
        let east = end.longitude > start.longitude && abs(end.latitude - start.latitude) < 1e-9
        measurementValue = "\(writes.count),\(east),\(start.distance(to: end))"
        status = "Joystick nudge measured"
    }

    private func measure(speed: Double, tolerance: Double, heading: Double, stick: CGVector,
                         direction: Direction) async -> Measurement? {
        let before = LocationEngine.confirmedPlaybackWrites().count
        session.updateJoystickMapHeading(heading)
        session.updateJoystick(vector: stick)
        var writes: [LocationEngine.PlaybackWrite] = []
        for _ in 0..<100 {
            writes = Array(LocationEngine.confirmedPlaybackWrites().dropFirst(before))
            if writes.count >= 12 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        session.updateJoystick(vector: .zero)
        let trace = writes.map {
            PlaybackAudit.Write(point: RoutePoint(latitude: $0.latitude, longitude: $0.longitude),
                                sent: $0.startedAt, accepted: $0.confirmedAt)
        }
        guard let first = trace.first, let last = trace.last, trace.count >= 12 else {
            status = "Joystick movement at \(speed) mph did not complete twelve commands"
            return nil
        }
        guard let audit = PlaybackAudit(trace) else {
            status = "Invalid joystick trace at \(speed) mph"
            return nil
        }
        // The stick advances at dispatch. Alternating adapter delays affect the confirmed pace.
        guard abs(audit.sentMPH - speed) <= tolerance, direction.matches(from: first.point, to: last.point) else {
            status = "Joystick at \(speed) mph sent \(audit.sentMPH) mph or moved along an unexpected axis"
            return nil
        }
        // Allow an in-flight write to settle before checking for further movement.
        try? await Task.sleep(for: .milliseconds(300))
        let settled = LocationEngine.confirmedPlaybackWrites().count
        try? await Task.sleep(for: .milliseconds(400))
        guard LocationEngine.confirmedPlaybackWrites().count == settled else {
            status = "Joystick kept moving after release at \(speed) mph"
            return nil
        }
        return Measurement(targetMPH: speed, acceptedMPH: audit.acceptedMPH, acceptedWriteCount: trace.count,
            acceptedWritesPerSecond: audit.acceptedWritesPerSecond,
            medianWriteIntervalMilliseconds: audit.medianWriteIntervalMilliseconds,
            medianAdapterLatencyMilliseconds: audit.medianAdapterLatencyMilliseconds,
            headingDegrees: heading, stickRight: Double(stick.dx), stickDown: Double(stick.dy))
    }

    private enum Direction {
        case north, east, south

        func matches(from start: RoutePoint, to end: RoutePoint) -> Bool {
            switch self {
            case .north: return end.latitude > start.latitude && abs(end.longitude - start.longitude) < 0.000001
            case .east: return end.longitude > start.longitude && abs(end.latitude - start.latitude) < 0.000001
            case .south: return end.latitude < start.latitude && abs(end.longitude - start.longitude) < 0.000001
            }
        }
    }

    private struct Measurement: Encodable {
        let targetMPH: Double
        let acceptedMPH: Double
        let acceptedWriteCount: Int
        let acceptedWritesPerSecond: Double
        let medianWriteIntervalMilliseconds: Double
        let medianAdapterLatencyMilliseconds: Double
        let headingDegrees: Double
        let stickRight: Double
        let stickDown: Double
    }
}
