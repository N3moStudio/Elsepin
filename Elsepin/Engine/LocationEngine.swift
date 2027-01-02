import Foundation
import idevice

/// Stops later probe stages and ignores a late response. A synchronous vendor
/// call already in progress cannot be interrupted safely from another thread.
final class SetupConnectionCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

enum LocationEngineError: LocalizedError {
    case invalidIP
    case pairingRejected
    case pairingRead
    case tunnelCreate
    case remoteServer
    case simulationCreate
    case locationSet
    case locationClear
    case notActive
    case tunnelUnreachable
    case evidenceStorage

    var canRetryOpening: Bool {
        switch self {
        case .remoteServer, .tunnelUnreachable: return true
        default: return false
        }
    }

    var failedBeforeWrite: Bool {
        switch self {
        case .invalidIP, .pairingRejected, .pairingRead, .tunnelCreate, .remoteServer, .simulationCreate, .notActive, .tunnelUnreachable, .evidenceStorage: return true
        case .locationSet, .locationClear: return false
        }
    }

    var errorDescription: String? {
        switch (TunnelConfig.provider, self) {
        case (.directWiFi, .invalidIP), (.directWiFi, .tunnelUnreachable):
            return "Join Wi-Fi, turn off any VPN and check direct Wi-Fi again in Settings → Connection → Development tunnel."
        case (.directWiFi, .tunnelCreate), (.directWiFi, .remoteServer):
            return "The paired connection failed. Check Developer Mode and this iPhone’s pairing, then try again."
        case (.wireGuard, .tunnelCreate):
            return "Couldn’t open the paired service. Keep Wi-Fi and WireGuard on and run Connection Doctor."
        case (.wireGuard, .tunnelUnreachable):
            return "Turn on this install’s Elsepin profile in WireGuard. Open Connection Doctor to check the profile and local helper."
        case (.clashMi, .tunnelUnreachable), (.clashMi, .tunnelCreate):
            return "Connect the Elsepin profile in Clash Mi, then run Connection Doctor."
        case (.builtIn, .tunnelUnreachable), (.builtIn, .tunnelCreate):
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            return "Reconnect the built-in VPN in Settings → Connection → Development tunnel, then try again."
            #else
            return "The built-in VPN is unavailable in this build. Choose another connection in Settings → Connection → Development tunnel."
            #endif
        default: break
        }
        switch self {
        case .invalidIP: return "Check the Device IP shown in LocalDevVPN and enter it in Connection → Advanced."
        case .pairingRejected: return SetupIssue.pairingRejected.detail
        case .pairingRead: return "Could not read the RPPairing file. Generate one with idevice_pair in RPPairing mode."
        case .tunnelCreate: return "Could not open a new developer connection. Check your VPN and pairing in Connection. If cellular setup fails, try again on Wi-Fi."
        case .remoteServer: return "Connected to the tunnel but RemoteXPC handshake failed."
        case .simulationCreate: return "Could not open Apple’s location simulation service."
        case .locationSet: return "Failed to set simulated coordinates."
        case .locationClear: return "Failed to clear simulated location."
        case .notActive: return "No active simulation session."
        case .tunnelUnreachable: return "The developer connection is unreachable. Turn on your local tunnel and try again."
        case .evidenceStorage: return "Elsepin couldn't save recovery state. Check free storage and try again. No new location was sent."
        }
    }

    static func from(code: Int32) -> LocationEngineError {
        switch code {
        case 1: return .invalidIP
        case 2: return .pairingRead
        case 3: return .tunnelCreate
        case 9: return .remoteServer
        case 10: return .simulationCreate
        case 11: return .locationSet
        case 12: return .locationClear
        case 13: return .notActive
        case 14: return .evidenceStorage
        case 15: return .pairingRejected
        default: return .locationSet
        }
    }
}

/// Thin Swift wrapper around idevice’s DVT location simulation (injects into locationd).
enum LocationEngine {
    private static let queue = DispatchQueue(label: "com.n3mostudio.shift.location", qos: .userInitiated)
    private static let setupQueue = DispatchQueue(label: "com.n3mostudio.shift.setup-check", qos: .userInitiated)
    private static let setupLock = NSLock()
    private static var setupCheckRunning = false
    static var setupCheckIsRunning: Bool {
        setupLock.lock(); defer { setupLock.unlock() }
        return setupCheckRunning
    }

    private static var adapter: OpaquePointer?
    private static var handshake: OpaquePointer?
    private static var remoteServer: OpaquePointer?
    private static var locationSimulation: OpaquePointer?
    private static var channelOwner: UInt64 = 0
    private static var connectedContext: DeveloperSessionContext?

    private static let ok: Int32 = 0
    private static let invalidIP: Int32 = 1
    private static let pairingRead: Int32 = 2
    private static let tunnelCreate: Int32 = 3
    private static let remoteServerCode: Int32 = 9
    private static let simulationCreate: Int32 = 10
    private static let locationSet: Int32 = 11
    private static let locationClear: Int32 = 12
    private static let terminating: Int32 = 13
    private static let evidenceStorageCode: Int32 = 14

    private static func logError(_ error: UnsafeMutablePointer<IdeviceFfiError>, stage: String) {
        DeveloperLogStore.shared.record("engine_error", ["stage": stage,
            "code": String(error.pointee.code), "sub_code": String(error.pointee.sub_code)])
        // The vendor's free-form message may include connection details. Keep
        // numeric diagnostics only and never read pairing contents into the log.
    }

    // Only the location queue owns these handles. A prepared connection expires
    // if unused. A set or clear adopts it before the expiry block can run.
    private static var warmAttempt: UUID?
    static func discardPreparedConnection(_ id: UUID) {
        queue.async { if warmAttempt == id { cleanup() } }
    }

    /// Always open an independent connection. Only explicit cellular setup can
    /// keep it available for a later user command. A check never sets or clears.
    static func checkConnection(pairingPath: String, configuration: SetupConfiguration,
                                cancellation: SetupConnectionCancellation, retainCellular: UUID? = nil) async -> SetupIssue? {
        guard reserveSetupCheck() else { return .previousCheckRunning }
        return await withCheckedContinuation { continuation in
            let worker = retainCellular == nil ? setupQueue : queue
            worker.async {
                let issue = probeConnection(pairingPath: pairingPath, configuration: configuration,
                                            cancellation: cancellation, retainCellular: retainCellular)
                releaseSetupCheck()
                continuation.resume(returning: issue)
            }
        }
    }

    private static func reserveSetupCheck() -> Bool {
        setupLock.lock()
        defer { setupLock.unlock() }
        guard !setupCheckRunning else { return false }
        setupCheckRunning = true
        return true
    }

    private static func releaseSetupCheck() {
        setupLock.lock()
        setupCheckRunning = false
        setupLock.unlock()
    }

    private static func probeConnection(pairingPath: String, configuration: SetupConfiguration,
                                        cancellation: SetupConnectionCancellation, retainCellular: UUID?) -> SetupIssue? {
        let deviceIP = configuration.tunnelAddress
        let original = retainCellular == nil ? nil : DeveloperSessionContext(endpoint: deviceIP,
            pairingPath: pairingPath, provider: configuration.provider, wifiInterface: DirectWiFiEndpoint.selectedInterface)
        guard !cancellation.isCancelled else { return .cancelled }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(49152).bigEndian
        guard deviceIP.withCString({ inet_pton(AF_INET, $0, &address.sin_addr) }) == 1 else { return .invalidAddress }

        var pairingHandle: OpaquePointer?
        if let error = pairingPath.withCString({ rp_pairing_file_read($0, &pairingHandle) }) {
            idevice_error_free(error)
            return .pairingRequired
        }
        guard let pairingHandle else { return .pairingRequired }
        defer { rp_pairing_file_free(pairingHandle) }

        var probeAdapter: OpaquePointer?
        var probeHandshake: OpaquePointer?
        var probeOwner: UInt64 = 0
        var probeServer: OpaquePointer?
        defer {
            if let probeServer { remote_server_free(probeServer) }
            if let probeHandshake { rsd_handshake_free(probeHandshake) }
            if let probeAdapter { adapter_free(probeAdapter) }
            PhoneLink.endPairing(probeOwner)
        }
        guard !cancellation.isCancelled else { return .cancelled }
        if let issue = tunnelIssue(deviceIP, provider: configuration.provider, wifiInterface: configuration.wifiInterface,
                                   explicit: true) { return issue }
        guard !cancellation.isCancelled else { return .cancelled }
        guard TunnelConfig.canOpen(deviceIP, using: configuration.provider,
                                   wifiInterface: configuration.wifiInterface) else { return .configurationChanged }
        guard let owner = PhoneLink.beginPairing(using: configuration.provider) else { return .previousCheckRunning }
        probeOwner = owner
        let providerError = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                tunnel_create_rppairing($0, socklen_t(MemoryLayout<sockaddr_in>.stride), "ElsepinSetupCheck",
                    pairingHandle, nil, nil, &probeAdapter, &probeHandshake)
            }
        }
        if let providerError {
            let issue = SetupIssue.providerFailure(providerError.pointee.message.map { String(cString: $0) })
            idevice_error_free(providerError)
            return issue
        }
        guard !cancellation.isCancelled else { return .cancelled }
        if let error = remote_server_connect_rsd(probeAdapter, probeHandshake, &probeServer) {
            idevice_error_free(error)
            return .developerHandshakeFailed
        }
        guard !cancellation.isCancelled else { return .cancelled }
        guard probeServer != nil else { return .developerHandshakeFailed }
        var simulation: OpaquePointer?
        if let error = location_simulation_new(probeServer, &simulation) {
            idevice_error_free(error)
            return .serviceUnavailable
        }
        probeServer = nil // The simulation handle owns the remote server.
        guard let simulation else { return .serviceUnavailable }
        if let attempt = retainCellular {
            dispatchPrecondition(condition: .onQueue(queue))
            guard !cancellation.isCancelled, configuration.provider == .localDevVPN,
                  TunnelConfig.provider == .localDevVPN, deviceIP == TunnelConfig.targetIP,
                  let original, original == DeveloperSessionContext(endpoint: deviceIP, pairingPath: pairingPath,
                      provider: configuration.provider, wifiInterface: DirectWiFiEndpoint.selectedInterface),
                  SessionLifetime.shared.acceptsCommands, !SessionLifetime.shared.stopPending,
                  !SessionLifetime.shared.previousLocationMayRemain,
                  locationSimulation == nil || warmAttempt != nil else {
                location_simulation_free(simulation)
                return .configurationChanged
            }
            cleanup()
            adapter = probeAdapter
            handshake = probeHandshake
            channelOwner = probeOwner
            locationSimulation = simulation
            connectedContext = original
            probeAdapter = nil
            probeHandshake = nil
            probeOwner = 0
            warmAttempt = attempt
            queue.asyncAfter(deadline: .now() + CellularHandoff.lifetime) {
                if warmAttempt == attempt { cleanup() }
            }
        } else {
            location_simulation_free(simulation)
        }
        return nil
    }

    static func set(latitude: Double, longitude: Double, pairingPath: String, deviceIP: String,
                    writeToken: UUID, explicit: Bool = false,
                    update: SessionLifetime.ActiveUpdate? = nil) async -> Result<TimeInterval, LocationEngineError> {
        await withCheckedContinuation { continuation in
            queue.async {
                guard SessionLifetime.shared.acceptsWrite(writeToken) else {
                    continuation.resume(returning: .failure(.notActive))
                    return
                }
                let result = runCommand(pairingPath: pairingPath, deviceIP: deviceIP, explicit: explicit) {
                    switch SessionLifetime.shared.admitWriteForNativeSet(writeToken) {
                    case .admitted: return setLocked(latitude: latitude, longitude: longitude)
                    case .rejected: return terminating
                    case .evidenceStorage:
                        DeveloperLogStore.shared.record("engine_recovery_marker_failed")
                        cleanup()
                        return evidenceStorageCode
                    }
                }
                // Capture acceptance on the writer queue before resuming the UI.
                continuation.resume(returning: result.map { _ in
                    let uptime = ProcessInfo.processInfo.systemUptime
                    if update != nil {
                        _ = SessionLifetime.shared.finishRefresh(writeToken, acceptedAt: SessionLifetime.confirmationDate(at: uptime))
                    }
                    return uptime
                })
            }
        }
    }

    static func clear(pairingPath: String, deviceIP: String, token: UUID) async -> Result<Bool, LocationEngineError> {
        await withCheckedContinuation { continuation in
            queue.async {
                guard SessionLifetime.shared.acceptsClear(token) else {
                    continuation.resume(returning: .failure(.notActive))
                    return
                }
                // A canceled initial check never reached the native write.
                // Queue ordering proves this only when no durable write marker
                // exists. Never infer that a previous process cleared itself.
                guard SessionLifetime.shared.previousLocationMayRemain else {
                    cleanup()
                    DeveloperLogStore.shared.record("clear_not_needed", ["reason": "no_native_write_attempt"])
                    continuation.resume(returning: .success(false)); return
                }
                let result = runCommand(pairingPath: pairingPath, deviceIP: deviceIP, explicit: true) {
                    guard SessionLifetime.shared.acceptsClear(token) else { return terminating }
                    return clearLocked()
                }
                continuation.resume(returning: result.map { true })
            }
        }
    }

    static func prepareForTermination() {
        // The OS releases the handles on exit. Reopening, teardown and loss of
        // connectivity do not authorize a location command.
        _ = SessionLifetime.shared.beginTermination()
    }

    private static func cleanup() {
        warmAttempt = nil
        connectedContext = nil
        if let locationSimulation {
            location_simulation_free(locationSimulation)
            self.locationSimulation = nil
        }
        if let remoteServer {
            remote_server_free(remoteServer)
            self.remoteServer = nil
        }
        if let handshake {
            rsd_handshake_free(handshake)
            self.handshake = nil
        }
        if let adapter {
            adapter_free(adapter)
            self.adapter = nil
        }
        PhoneLink.endPairing(channelOwner)
        channelOwner = 0
    }

    private static func tunnelIssue(_ ip: String, provider: DevelopmentProvider,
                                    wifiInterface: String?, explicit: Bool) -> SetupIssue? {
        let now = ProcessInfo.processInfo.systemUptime
        let issue: SetupIssue?
        if provider == .directWiFi && !DirectWiFiEndpoint.isCurrentWiFi(wifiInterface) {
            issue = .directWiFiUnavailable
        } else if let failure = PhoneLink.prepare(for: ip, using: provider) {
            issue = failure
        } else if !TunnelConfig.canOpen(ip, using: provider, wifiInterface: wifiInterface) {
            issue = provider == .clashMi ? .clashRoute : .configurationChanged
        } else if !DeveloperTunnelProbe.reaches(ip, provider: provider) {
            issue = provider == .wireGuard ? .wireGuardNoReply : .tunnelUnavailable
        } else {
            issue = nil
        }
        DeveloperLogStore.shared.record("developer_endpoint_check", ["reachable": String(issue == nil),
            "provider": provider.rawValue, "stage": issue?.rawValue ?? "reached",
            "explicit": String(explicit), "duration_ms": String(Int((ProcessInfo.processInfo.systemUptime - now) * 1000))])
        return issue
    }

    private static func runCommand(pairingPath: String, deviceIP: String, explicit: Bool,
                                   perform: () -> Int32) -> Result<Void, LocationEngineError> {
        guard SessionLifetime.shared.acceptsCommands else { return .failure(.notActive) }
        warmAttempt = nil
        let connected = locationSimulation == nil ? nil : connectedContext
        let provider = TunnelConfig.provider
        let wifiInterface = DirectWiFiEndpoint.selectedInterface
        let requested = DeveloperSessionContext(endpoint: deviceIP, pairingPath: pairingPath, provider: provider,
                                                wifiInterface: wifiInterface)
        return DeveloperSessionCommand.run(requested: requested, connected: connected, discard: cleanup, open: {
            guard let requested else { return .failure(.pairingRead) }
            guard tunnelIssue(deviceIP, provider: provider, wifiInterface: wifiInterface, explicit: explicit) == nil
                else { return .failure(.tunnelUnreachable) }
            let code = connectLocked(context: requested)
            return code == ok ? .success(()) : .failure(.from(code: code))
        }, perform: {
            // The process can begin terminating during the handshake.
            guard SessionLifetime.shared.acceptsCommands else { return .failure(.notActive) }
            let code = perform()
            // Native acceptance is evidence for this command. It does not
            // confirm the location shown by another app.
            return code == ok ? .success(()) : .failure(.from(code: code))
        })
    }

    private static func setLocked(latitude: Double, longitude: Double) -> Int32 {
        guard let locationSimulation else { return simulationCreate }
        if let err = location_simulation_set(locationSimulation, latitude, longitude) {
            logError(err, stage: "set")
            idevice_error_free(err)
            cleanup()
            return locationSet
        }
        return ok
    }

    private static func connectLocked(context: DeveloperSessionContext) -> Int32 {
        let pairingPath = context.pairingPath
        let deviceIP = context.endpoint
        let started = ProcessInfo.processInfo.systemUptime
        DeveloperLogStore.shared.record("engine_opening_new_connection")
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(49152).bigEndian
        let inetResult = deviceIP.withCString { inet_pton(AF_INET, $0, &address.sin_addr) }
        guard inetResult == 1 else { return invalidIP }

        var pairingHandle: OpaquePointer?
        if let pairingError = pairingPath.withCString({ rp_pairing_file_read($0, &pairingHandle) }) {
            logError(pairingError, stage: "read_credentials")
            idevice_error_free(pairingError)
            return pairingRead
        }
        guard let pairingHandle else { return pairingRead }
        defer { rp_pairing_file_free(pairingHandle) }
        guard DeveloperSessionContext(endpoint: deviceIP, pairingPath: pairingPath, provider: context.provider,
                                      wifiInterface: context.wifiInterface) == context else { return pairingRead }
        guard context.provider == TunnelConfig.provider,
              context.wifiInterface == DirectWiFiEndpoint.selectedInterface,
              TunnelConfig.canOpen(deviceIP, using: context.provider, wifiInterface: context.wifiInterface)
            else { return tunnelCreate }
        guard let owner = PhoneLink.beginPairing(using: context.provider) else { return tunnelCreate }
        channelOwner = owner
        let providerError = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                tunnel_create_rppairing(
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.stride),
                    "ElsepinLocation",
                    pairingHandle,
                    nil,
                    nil,
                    &adapter,
                    &handshake
                )
            }
        }
        if let providerError {
            let issue = SetupIssue.providerFailure(providerError.pointee.message.map { String(cString: $0) })
            idevice_error_free(providerError)
            cleanup()
            return issue == .pairingRejected ? 15 : tunnelCreate
        }

        if let remoteServerError = remote_server_connect_rsd(adapter, handshake, &remoteServer) {
            logError(remoteServerError, stage: "remote_handshake")
            idevice_error_free(remoteServerError)
            cleanup()
            return remoteServerCode
        }

        if let simError = location_simulation_new(remoteServer, &locationSimulation) {
            logError(simError, stage: "open_simulation")
            idevice_error_free(simError)
            cleanup()
            return simulationCreate
        }
        // location_simulation_new consumes/owns remote server lifecycle alongside handle
        remoteServer = nil
        guard locationSimulation != nil else {
            cleanup()
            return simulationCreate
        }
        connectedContext = context

        DeveloperLogStore.shared.record("engine_handshake_completed", [
            "duration_ms": String(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))])

        return ok
    }

    private static func clearLocked() -> Int32 {
        guard let locationSimulation else { return locationClear }
        let err = location_simulation_clear(locationSimulation)
        cleanup()
        if let err {
            logError(err, stage: "clear")
            idevice_error_free(err)
            return locationClear
        }
        return ok
    }
}
