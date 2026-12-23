import Foundation

/// Lifetime of one notification submission, including time spent suspended.
struct PairingPINNotification {
    static let legacyIdentifier = "locus.pairing.pin"
    static let lifetime: Duration = .seconds(5 * 60)
    let identifier: String
    let expiresAt: ContinuousClock.Instant

    init(startedAt: ContinuousClock.Instant, id: UUID = UUID()) {
        identifier = "\(Self.legacyIdentifier).\(id.uuidString)"
        expiresAt = startedAt.advanced(by: Self.lifetime)
    }

    static func matches(_ identifier: String) -> Bool {
        identifier == legacyIdentifier || identifier.hasPrefix(legacyIdentifier + ".")
    }

    func canPresent(_ identifier: String, at now: ContinuousClock.Instant) -> Bool {
        self.identifier == identifier && now < expiresAt
    }
}

/// Main-actor owned by the native adapter. Kept independent of Network/idevice
/// so cancellation ordering and file-replacement decisions can be regression tested.
struct PairingAttemptState {
    private(set) var cancelled = false
    private(set) var finished = false
    private var listeningPort: UInt16?
    private var wakeRequested = false
    private let allowsSRPRetry: Bool
    private var queuedSRPRetry = false

    init(allowsSRPRetry: Bool = true) {
        self.allowsSRPRetry = allowsSRPRetry
    }

    var acceptsCallbacks: Bool { !cancelled && !finished && !queuedSRPRetry }

    static func isSRPAuthenticationFailure(code: Int32, subCode: Int32, message: String) -> Bool {
        // idevice's FFI reports RemotePairing / SrpAuthFailed as 103 / 6.
        (code == 103 && subCode == 6) || message == "RemotePairing(SrpAuthFailed)"
    }

    // One shared retry budget. A disconnect before a code exists cannot
    // install a pairing or reuse the previous connection.
    mutating func queueRetryBeforeCode(connected: Bool, hasCode: Bool) -> Bool {
        guard connected, !hasCode else { return false }
        return queueSRPRetry()
    }

    mutating func queueSRPRetry() -> Bool {
        guard acceptsCallbacks, allowsSRPRetry else { return false }
        queuedSRPRetry = true
        return true
    }

    func canRestartAfterCleanup(startingRevision: UUID, currentRevision: UUID) -> Bool {
        queuedSRPRetry && finished && !cancelled && startingRevision == currentRevision
    }

    mutating func listening(on port: UInt16) -> UInt16? {
        guard !finished, port != 0 else { return nil }
        listeningPort = port
        return cancellationPort()
    }

    mutating func cancel() -> UInt16? {
        guard !finished else { return nil }
        cancelled = true
        return cancellationPort()
    }

    mutating func finish() {
        finished = true
        listeningPort = nil
    }

    func canInstall(startingRevision: UUID, currentRevision: UUID) -> Bool {
        acceptsCallbacks && startingRevision == currentRevision
    }

    private mutating func cancellationPort() -> UInt16? {
        guard cancelled, !finished, !wakeRequested, let listeningPort else { return nil }
        wakeRequested = true
        return listeningPort
    }
}
