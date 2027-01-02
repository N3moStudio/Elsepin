#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Validation adapters must never compile into a device app")
#endif
import Combine
import CoreFoundation
import Foundation
import UniformTypeIdentifiers

extension ValidationFixture {
    static var wireGuardSetup: Bool {
        enabled && (scenario == "home-wireguard-delay" || scenario == "home-wireguard-missing")
    }
    static var localVPNSetup: Bool { enabled && (scenario == "home-local-vpn-no-url" || wireGuardSetup) }
    static var cellularHandoff: Bool {
        enabled && scenario == "home-local-vpn-no-url" && ProcessInfo.processInfo.arguments.contains("--cellular-handoff")
    }
    /// Explicitly opt in only for the synthetic onboarding walkthrough.
    static var welcomePairing: Bool {
        enabled && firstLaunch && ProcessInfo.processInfo.arguments.contains("--welcome-pairing-fixture")
    }
    static let heartbeatCase: String? = {
        guard enabled, scenario == "held-location",
              let name = ProcessInfo.processInfo.environment["ELSEPIN_HELD_HEARTBEAT"],
              ["expired", "delayed"].contains(name) else { return nil }
        return name
    }()
}

// Hold only the first real monitor write. The actual expiry decision wakes it.
// A timeout can only produce failed evidence, never a successful shortcut.
@MainActor
enum ValidationHeldHeartbeat {
    private static let release = RouteWakeSignal()
    private static var held: UUID?
    private static var expectedStamp: Date?
    private static var sawExpiredEvidence = false
    private static var monitorDropped = false
    private static var refused = false

    static func hold(_ id: UUID) async {
        guard held == nil else { return }
        held = id
        expectedStamp = SessionLifetime.shared.pausedRefresh(id)?.confirmed
        await release.wait(after: 0, timeout: 25)
    }

    static func monitorFinished(id: UUID?, stale: Bool, dropped: Bool) {
        guard let held, held == id, release.revision == 0 else { return }
        sawExpiredEvidence = stale
        monitorDropped = dropped
        release.signal()
    }

    static func refusedAdmission(_ id: UUID) {
        if held == id { refused = true }
    }

    static func report(_ id: UUID, session: SpoofSession, attempts: Int,
                       sameEpoch: Bool, parentOpen: Bool) -> String? {
        guard held == id else { return nil }
        let originalStamp = expectedStamp != nil && expectedStamp == session.lastConfirmedAt
        return "heartbeat stale=\(sawExpiredEvidence) lost=\(monitorDropped) refused=\(refused)"
            + " attempts=\(attempts) accepted=\(LocationEngine.validationAcceptedWrites)"
            + " stamp=\(originalStamp) sameEpoch=\(sameEpoch) parentOpen=\(parentOpen)"
            + " phase=\(session.effectivePhase.rawValue)"
    }
}

/// Expose the release control only while the adapter is holding the write.
@MainActor
final class ValidationRouteSeekWrite: ObservableObject {
    @Published private(set) var pending = false
    private let signal = RouteWakeSignal()

    private var releaseOnCancel: Bool?
    private var holding: UUID?
    private var waitedAt: TimeInterval?
    private var cancelledAt: TimeInterval?

    // Allow normal arrival refreshes until the runner has checked the
    // outbound trip. Only the next real held write can be intercepted.
    func armDeparture(cancel: Bool) {
        guard releaseOnCancel == nil, signal.revision == 0 else { return }
        releaseOnCancel = cancel
    }

    func holdDeparture(_ id: UUID) async -> (TimeInterval?, TimeInterval?) {
        guard releaseOnCancel != nil, signal.revision == 0 else { return (nil, nil) }
        holding = id
        defer { holding = nil }
        await waitForRelease()
        return (waitedAt, cancelledAt)
    }

    func departureWaiting(on id: UUID?) {
        guard pending, let holding, id == holding, waitedAt == nil else { return }
        waitedAt = ProcessInfo.processInfo.systemUptime
        if releaseOnCancel == false { release() }
    }

    func departureCancelled() {
        guard pending, releaseOnCancel == true, waitedAt != nil, cancelledAt == nil else { return }
        cancelledAt = ProcessInfo.processInfo.systemUptime
        release()
    }

    func waitForRelease() async {
        guard signal.revision == 0 else { return }
        pending = true
        defer { pending = false }
        await signal.wait(after: 0)
    }

    func release() { signal.signal() }
}

/// No sockets, pairing records, location injection, or remote account access.
/// Only the separate validation app links this adapter; normal builds fail
/// closed without an idevice implementation rather than inventing success.
enum LocationEngine {
    static func discardPreparedConnection(_ id: UUID) {}
    private static let lock = NSLock()
    private static var acceptedWrites = 0
    static var validationAcceptedWrites: Int { lock.withLock { acceptedWrites } }
    private static var reconnectFailureSent = false
    private static var setupAttempts = 0
    private static var probeTrace: [String] = []
    static var validationProbeTrace: String { lock.withLock { probeTrace.joined(separator: ",") } }
    private static func transientSetupReply(retaining: Bool) -> SetupIssue? {
        lock.lock()
        defer { lock.unlock() }
        setupAttempts += 1
        if ValidationFixture.cellularHandoff {
            // Keep an ordered record as well as the notifications. The retry and
            // the post-restore check may both complete before XCTWaiter starts.
            let result = setupAttempts == 1 ? "unavailable" : "ok"
            probeTrace.append((retaining ? "prepare" : "fresh") + "-" + result)
            // Number the actual adapter calls, independent of the Shortcuts callback and UI.
            let event = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.cellular-probe-\(setupAttempts)" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), event, nil, nil, true)
        }
        if ValidationFixture.wireGuardSetup {
            if ValidationFixture.scenario == "home-wireguard-missing" { return .wireGuardProfile }
            return setupAttempts == 1 ? .wireGuardNoReply : nil
        }
        return setupAttempts == 1 ? .tunnelUnavailable : nil
    }
    @MainActor private static let welcomeCheck = RouteWakeSignal()
    @MainActor static func finishWelcomeCheck() { welcomeCheck.signal() }

    @MainActor private static let pendingClear = RouteWakeSignal()
    @MainActor static func releasePendingClear() { pendingClear.signal() }

    @MainActor private static let routeCameraWrite = RouteWakeSignal()
    @MainActor static let routeSeekWrite = ValidationRouteSeekWrite()
    struct PlaybackWrite: Encodable {
        let latitude: Double
        let longitude: Double
        let startedAt: TimeInterval
        let confirmedAt: TimeInterval
        let requestedLatencyMillis: Int
        var dispatchAt: TimeInterval?
        var departureWaitedAt: TimeInterval?
        var departureCancelledAt: TimeInterval?
    }
    private static var playbackWrites: [PlaybackWrite] = []
    private struct DwellDeparture: Encodable {
        let clockResetAt: TimeInterval
        let dispatchAt: TimeInterval
        let fromMetres: Double
        let targetMetres: Double
    }
    private static var dwellDeparture: DwellDeparture?

    static func recordDwellDeparture(clockResetAt: TimeInterval, dispatchAt: TimeInterval,
                                     fromMetres: Double, targetMetres: Double) {
        lock.lock()
        defer { lock.unlock() }
        dwellDeparture = DwellDeparture(clockResetAt: clockResetAt, dispatchAt: dispatchAt,
                                        fromMetres: fromMetres, targetMetres: targetMetres)
    }

    static func dwellDepartureTrace() -> String {
        lock.lock()
        let observation = dwellDeparture
        lock.unlock()
        guard let data = try? JSONEncoder().encode(observation) else { return "Trace encoding failed" }
        return String(decoding: data, as: UTF8.self)
    }

    static func confirmedPlaybackWrites() -> [PlaybackWrite] {
        lock.lock()
        defer { lock.unlock() }
        return playbackWrites
    }

    static func playbackTrace() -> String {
        guard let data = try? JSONEncoder().encode(confirmedPlaybackWrites()) else { return "Trace encoding failed" }
        return String(decoding: data, as: UTF8.self)
    }

    // Match the actual acknowledgement. A cancelled or superseded write
    // must never annotate a different command, including a keep-alive.
    static func recordPlaybackDispatch(at dispatchAt: TimeInterval, confirmedAt: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        guard let last = playbackWrites.indices.last,
              playbackWrites[last].confirmedAt == confirmedAt else { return }
        playbackWrites[last].dispatchAt = dispatchAt
    }

    private static func playbackLatencyMillis() -> Int {
        lock.lock(); defer { lock.unlock() }
        return playbackWrites.count.isMultiple(of: 2) ? 20 : 145
    }

    private static func recordPlaybackWrite(_ write: PlaybackWrite) {
        lock.lock(); defer { lock.unlock() }
        playbackWrites.append(write)
    }

    private static func shouldFailWrite(explicit: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if ValidationFixture.routeReconnect, acceptedWrites > 0, !explicit, !reconnectFailureSent {
            reconnectFailureSent = true
            return true
        }
        let fail = ValidationFixture.scenario == "failed" && acceptedWrites > 0
        if !fail {
            acceptedWrites += 1
            if ValidationFixture.cellularHandoff {
                let event = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.cellular-write-\(acceptedWrites)" as CFString)
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), event, nil, nil, true)
            }
        }
        return fail
    }
    @MainActor static func releaseRouteCameraWrite() { routeCameraWrite.signal() }

    static var setupCheckIsRunning: Bool { false }
    static func checkConnection(pairingPath: String, configuration: SetupConfiguration,
                                cancellation: SetupConnectionCancellation, retainCellular: UUID? = nil) async -> SetupIssue? {
        if ValidationFixture.localVPNSetup {
            let expected: DevelopmentProvider = ValidationFixture.wireGuardSetup ? .wireGuard : .localDevVPN
            guard configuration.provider == expected,
                  configuration.tunnelAddress == expected.targetAddress(localDevVPN: DevelopmentProvider.loopbackIP, directWiFi: nil)
            else { return .configurationChanged }
            return transientSetupReply(retaining: retainCellular != nil)
        }
        if ValidationFixture.welcomePairing {
            await welcomeCheck.wait(after: 0, timeout: 12)
            return await welcomeCheck.revision > 0 ? nil : .serviceUnavailable
        }
        if ValidationFixture.directWiFiTest {
            // This validation-only adapter uses reserved fixture addresses and opens no sockets.
            guard configuration.provider == .directWiFi, configuration.wifiInterface == "fixture-wifi",
                  configuration.tunnelAddress == "192.0.2.40" else { return .tunnelUnavailable }
            switch ValidationFixture.scenario {
            case "direct-wifi-accepted": return nil
            case "direct-wifi-no-reply": return .tunnelUnavailable
            case "direct-wifi-pairing-rejected": return .pairingRejected
            default: return .serviceUnavailable
            }
        }
        return .serviceUnavailable
    }
    static func set(latitude: Double, longitude: Double, pairingPath: String, deviceIP: String,
                    writeToken: UUID, explicit: Bool = false,
                    update: SessionLifetime.ActiveUpdate? = nil) async -> Result<TimeInterval, LocationEngineError> {
        guard ValidationFixture.enabled else { return .failure(.notActive) }
        if ValidationFixture.directWiFiTest && (TunnelConfig.provider != .directWiFi || deviceIP != "192.0.2.40") {
            return .failure(.tunnelUnreachable)
        }
        if ValidationFixture.scenario == "connecting" {
            try? await Task.sleep(for: .seconds(300))
            return .failure(.tunnelUnreachable)
        }
        if ValidationFixture.scenario == "route-camera", latitude > 40 {
            // Hold the first route write until the test verifies the camera.
            // Later route writes see the changed revision and proceed normally.
            await routeCameraWrite.wait(after: 0)
            guard !Task.isCancelled else { return .failure(.notActive) }
        }
        if ValidationFixture.scenario == "route-directions-step", latitude > 40.775,
           let outcome = ValidationFixture.routeSeekResult {
            // The test pauses close to the origin and selects the last step.
            // Withhold that one distant write while it inspects the real map.
            await routeSeekWrite.waitForRelease()
            guard !Task.isCancelled else { return .failure(.notActive) }
            if outcome == "fail" { return .failure(.tunnelUnreachable) }
        }
        if MovingSeekBaseline.enabled { await MovingSeekBaseline.interceptWrite() }
        let observePlayback = ValidationFixture.routePace || ValidationFixture.tightTurns || ValidationFixture.scenario == "joystick-presets"
        let latency = observePlayback ? playbackLatencyMillis() : 60
        let startedAt = ProcessInfo.processInfo.systemUptime
        // Hold only a repeat of the confirmed destination. The test must
        // tap Start next route while the actual refresh still owns the slot.
        var departure: (TimeInterval?, TimeInterval?) = (nil, nil)
        if ValidationFixture.routeChainOverlap, update == .held, let last = confirmedPlaybackWrites().last,
           abs(latitude - 40.7705) < 1e-8, abs(longitude + 73.9802) < 1e-8,
           last.latitude == latitude, last.longitude == longitude {
            departure = await routeSeekWrite.holdDeparture(writeToken)
            guard !Task.isCancelled else { return .failure(.notActive) }
        }
        try? await Task.sleep(for: .milliseconds(latency))
        // Fail after one accepted test command so recovery includes a location
        // that may remain, rather than the separate never-started case.
        if update == .held, ValidationFixture.heartbeatCase == "expired" { await ValidationHeldHeartbeat.hold(writeToken) }
        switch SessionLifetime.shared.admitWriteForNativeSet(writeToken) {
        case .admitted: break
        case .rejected:
            if update == .held, ValidationFixture.heartbeatCase != nil { await ValidationHeldHeartbeat.refusedAdmission(writeToken) }
            return .failure(.notActive)
        case .evidenceStorage:
            return .failure(.evidenceStorage)
        }
        if shouldFailWrite(explicit: explicit) { return .failure(.tunnelUnreachable) }
        let acceptedAt = ProcessInfo.processInfo.systemUptime
        if update != nil {
            _ = SessionLifetime.shared.finishRefresh(writeToken, acceptedAt: SessionLifetime.confirmationDate(at: acceptedAt))
            if update == .held, ValidationFixture.heartbeatCase == "delayed" { await ValidationHeldHeartbeat.hold(writeToken) }
        }
        if observePlayback {
            recordPlaybackWrite(PlaybackWrite(latitude: latitude, longitude: longitude,
                startedAt: startedAt, confirmedAt: acceptedAt, requestedLatencyMillis: latency,
                departureWaitedAt: departure.0, departureCancelledAt: departure.1))
        }
        return Result.success(acceptedAt) // TEST ONLY: UI command acceptance, not device spoofing.
    }
    static func clear(pairingPath: String, deviceIP: String, token: UUID) async -> Result<Bool, LocationEngineError> {
        guard ValidationFixture.enabled else { return .failure(.notActive) }
        if ValidationFixture.directWiFiTest && (TunnelConfig.provider != .directWiFi || deviceIP != "192.0.2.40") {
            return .failure(.tunnelUnreachable)
        }
        if ProcessInfo.processInfo.arguments.contains("--release-late-clear") {
            // The UI test releases this command only after Retry appears.
            // Leave the app's real Stop deadline and token checks intact.
            await pendingClear.wait(after: 0, timeout: 3 * SessionTiming.operationDeadline)
            guard await pendingClear.revision > 0, !Task.isCancelled else { return .failure(.notActive) }
        } else if ProcessInfo.processInfo.arguments.contains("--inspect-pending-clear") {
            let started = ContinuousClock.now
            await pendingClear.wait(after: 0, timeout: SessionTiming.operationDeadline)
            // A missed release fails the runner's acknowledgment check. Keep the
            // simulator alive so it can show the real unconfirmed-clear state.
            guard await pendingClear.revision > 0, !Task.isCancelled,
                  started.duration(to: .now) < .seconds(SessionTiming.operationDeadline),
                  SessionLifetime.shared.acceptsClear(token) else { return .failure(.notActive) }
            let reply = CFNotificationName(rawValue: "com.n3mostudio.elsepin.validation.clear-released" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), reply, nil, nil, true)
        } else if ProcessInfo.processInfo.arguments.contains("--wait-clear") {
            try? await Task.sleep(for: .seconds(9))
        }
        if ProcessInfo.processInfo.arguments.contains("--fail-clear") {
            return .failure(.tunnelUnreachable)
        }
        guard SessionLifetime.shared.acceptsClear(token) else { return .failure(.notActive) }
        return .success(SessionLifetime.shared.previousLocationMayRemain)
    }
    static func prepareForTermination() {}
}

@MainActor final class PairingStore: ObservableObject {
    let unreadable = false
    let canRestorePairing = false
    let hasRecoveryCopy = false
    let previousPairingRestored = false
    @Published private(set) var isPairingVerified = false
    func restorePreviousPairing() throws { throw PairingImportError.invalidContents }
    func verifiedPairing(_ checkedRevision: UUID) {
        if hasPairingFile && revision == checkedRevision { isPairingVerified = true }
    }
    func rejectedPairing(_ checkedRevision: UUID) {
        if revision == checkedRevision { isPairingVerified = false }
    }
    @Published private(set) var hasPairingFile = ValidationFixture.enabled && !ValidationFixture.firstLaunch
        && !ProcessInfo.processInfo.arguments.contains("--missing-pairing-fixture")
    @Published private(set) var revision = UUID()
    @Published var lastError: String?
    static let fileName = "NO-REAL-PAIRING-IN-UI-TESTS"
    static let supportedTypes: [UTType] = [.data]
    var pairingURL: URL { URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(Self.fileName) }
    var pairingPath: String { pairingURL.path }
    func refresh() {}
    fileprivate func finishFixturePairing() {
        guard ValidationFixture.welcomePairing else { return }
        isPairingVerified = false
        hasPairingFile = true
        revision = UUID()
    }
    func importPairing(from url: URL) throws { throw PairingImportError.invalidContents }
    func importPairingFromClipboard() throws { throw PairingImportError.invalidContents }
    func removePairing() throws { hasPairingFile = false; isPairingVerified = false; revision = UUID() }
}
enum PairingImportError: LocalizedError {
    case invalidContents
    var errorDescription: String? { "Real pairing is unavailable in the simulator validation app." }
}
@MainActor final class PairOnDeviceService: ObservableObject {
    enum Phase: Equatable {
        case idle, stopping, advertising, deviceConnected, awaitingPIN(String), succeeded, failed(String)
    }
    static var nativeWorkOutstanding: Bool { false }
    static func cancelCurrentAttempt() {}
    let retryingPairing = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var pin: String?
    @Published private(set) var debugPort: UInt16?
    var isBusy: Bool {
        switch phase {
        case .advertising, .deviceConnected, .awaitingPIN: return true
        default: return false
        }
    }
    func start(pairingStore: PairingStore, preferences: SessionPreferences) {
        phase = (ValidationFixture.welcomePairing || ProcessInfo.processInfo.arguments.contains("--missing-pairing-fixture")) ? .advertising : .failed("Real pairing requires a physical iPhone.")
    }
    func advanceFixture(pairingStore: PairingStore) {
        guard ValidationFixture.welcomePairing else { return }
        switch phase {
        case .advertising: phase = .deviceConnected
        case .deviceConnected: phase = .awaitingPIN("DEMO")
        case .awaitingPIN:
            pairingStore.finishFixturePairing()
            phase = .succeeded
        default: break
        }
    }
    func acknowledgeFailure() { phase = .idle }
    func resetToIdle() { phase = .idle }
}
