import Foundation
import Combine
import NetworkExtension

/// The engine may open the fixed local service only after the owned extension
/// has answered a fresh challenge in local mode. A utun address alone is insufficient.
enum BuiltInVPNAccess {
    private static let lock = NSLock()
    private static var running: NETunnelProviderSession?
    static var isReady: Bool {
        lock.lock()
        let session = running
        lock.unlock()
        return session?.status == .connected
    }
    static func use(_ session: NETunnelProviderSession?) {
        lock.lock()
        running = session
        lock.unlock()
    }
}

@MainActor
final class DevelopmentTunnelController: ObservableObject {
    static let shared = DevelopmentTunnelController()

    enum Activity { case idle, loading, starting, removing }
    @Published private(set) var activity = Activity.idle
    @Published private(set) var status: NEVPNStatus?
    @Published private(set) var hasConfiguration = false
    @Published private(set) var configurationKnown = false
    @Published private(set) var detail: String?

    @Published private(set) var localReady = false
    @Published private(set) var testReady = false
    private var challenge: UUID?
    private var startedAttempt: UUID?
    private var requestedMode: String?
    private var proofFailed = false
    private var notification: AnyCancellable?
    private var manager: NETunnelProviderManager?
    private var operation: Task<Void, Never>?

    // Sideloading tools can rewrite bundle identifiers or strip extensions.
    // Select only our embedded provider. Never ask iOS to launch an unrelated app.
    nonisolated static let installedProvider: String? = {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        return Bundle.main.bundleIdentifier.map { $0 + SigningCheckReceipt.bundleSuffix }
        #else
        guard let plugins = Bundle.main.builtInPlugInsURL, let host = Bundle.main.bundleIdentifier,
              let bundle = Bundle(url: plugins.appendingPathComponent("ElsepinTunnelCheckProvider.appex")),
              let provider = bundle.bundleIdentifier, provider.hasPrefix(host + "."),
              let info = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
              info["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
        else { return nil }
        return provider
        #endif
    }()

    private init() {
        // Keep status current while the optional shield and Settings are hidden.
        notification = NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)
            .sink { [weak self] _ in Task { @MainActor in self?.updateStatus() } }
    }

    var canDisconnect: Bool {
        status == .connecting || status == .connected || status == .reasserting
    }
    var isInUse: Bool { canDisconnect || status == .disconnecting || activity == .starting }

    var statusText: String {
        if activity == .loading && status == nil { return "Checking…" }
        guard let status else { return configurationKnown && !hasConfiguration ? "Off" : "Unavailable" }
        switch status {
        case .invalid: return "Configuration unavailable"
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting…"
        case .connected:
            if localReady { return "Local tunnel ready" }
            if testReady { return "One-minute test" }
            return proofFailed ? "Extension unverified" : "Checking extension…"
        case .reasserting: return "Reconnecting…"
        case .disconnecting: return "Disconnecting…"
        @unknown default: return "Unknown"
        }
    }

    private func loadOwnedConfiguration() async throws -> NETunnelProviderManager? {
        guard let identifier = Self.installedProvider else { throw CheckError.configuration }
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        let owned = managers.filter { manager in
            guard let tunnel = manager.protocolConfiguration as? NETunnelProviderProtocol else { return false }
            return tunnel.providerBundleIdentifier == identifier
                && tunnel.providerConfiguration?["purpose"] as? String == SigningCheckReceipt.purpose
        }
        guard owned.count <= 1 else { throw CheckError.duplicates }
        return owned.first
    }

    private func use(_ manager: NETunnelProviderManager?) {
        resetProof()
        proofFailed = false
        self.manager = manager
        hasConfiguration = manager != nil
        configurationKnown = true
        updateStatus()
    }

    func updateStatus() {
        let previous = status
        let next = manager?.connection.status
        if previous != next { status = next }
        if next != .connected {
            resetProof()
            if previous == .connected { detail = "Tunnel closed." }
            if (next == .disconnected || next == .invalid) && activity != .starting {
                startedAttempt = nil
                requestedMode = nil
                proofFailed = false
            }
        } else if !localReady && !testReady && challenge == nil && !proofFailed,
                  let session = manager?.connection as? NETunnelProviderSession {
            verifyProvider(session)
        }
        if next == .disconnected, detail == "Disconnect requested." { detail = "Disconnected." }
    }

    private func resetProof() {
        challenge = nil
        if localReady { localReady = false }
        if testReady { testReady = false }
        BuiltInVPNAccess.use(nil)
    }

    private func verifyProvider(_ session: NETunnelProviderSession) {
        let nonce = UUID()
        challenge = nonce
        let failed = "The extension has not confirmed its mode. Disconnect and check the signing profiles."
        do {
            try session.sendProviderMessage(Data(nonce.uuidString.utf8)) { [weak self] data in
                Task { @MainActor in
                    guard let self, self.challenge == nonce, session.status == .connected else { return }
                    self.challenge = nil
                    let fields = data.flatMap { String(data: $0, encoding: .utf8) }?.split(separator: "|", omittingEmptySubsequences: false)
                    guard let fields, fields.count == 3, fields[0] == nonce.uuidString,
                          let attempt = UUID(uuidString: String(fields[1])),
                          self.startedAttempt == nil || self.startedAttempt == attempt,
                          self.requestedMode == nil || self.requestedMode == String(fields[2]) else {
                        self.proofFailed = true
                        self.detail = failed
                        return
                    }
                    if fields[2] == "local" {
                        BuiltInVPNAccess.use(session)
                        self.localReady = true
                        self.detail = "The extension answered. Verify the paired service before changing location."
                    } else if fields[2] == "test" {
                        self.testReady = true
                        self.detail = "iOS launched the signed extension. The one-minute test carries no traffic."
                    } else {
                        self.proofFailed = true
                        self.detail = failed
                    }
                }
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self, self.challenge == nonce else { return }
                self.challenge = nil
                self.proofFailed = true
                self.detail = failed
            }
        } catch {
            challenge = nil
            proofFailed = true
            detail = failed
        }
    }

    func refresh() {
        guard activity == .idle else { updateStatus(); return }
        if localReady, manager?.connection.status == .connected { return }
        activity = .loading
        Task {
            defer { activity = .idle }
            do { use(try await loadOwnedConfiguration()) }
            catch {
                use(nil)
                configurationKnown = false
                detail = errorMessage(error)
            }
        }
    }

    func connect(local: Bool = false, whileEligible eligible: @escaping @MainActor () -> Bool) {
        guard activity == .idle, !isInUse, eligible() else { return }
        activity = .starting
        detail = "Waiting for iOS VPN permission…"
        operation = Task {
            defer { operation = nil; activity = .idle; updateStatus() }
            var requestedStart = false
            var newlySaved: NETunnelProviderManager?
            var failureContext = "Couldn’t read the iOS VPN configuration."
            do {
                let existing = try await loadOwnedConfiguration()
                use(existing)
                try Task.checkCancellation()
                guard !canDisconnect, status != .disconnecting else {
                    detail = "iOS already has an active test connection."
                    return
                }
                guard eligible(), let id = Self.installedProvider else { throw CheckError.conflict }
                let config = existing ?? NETunnelProviderManager()
                if existing == nil {
                    let tunnel = NETunnelProviderProtocol()
                    tunnel.providerBundleIdentifier = id
                    tunnel.providerConfiguration = ["purpose": SigningCheckReceipt.purpose]
                    tunnel.serverAddress = "This iPhone"
                    config.protocolConfiguration = tunnel
                    config.localizedDescription = "Elsepin · Local development"
                }
                if existing == nil || !config.isEnabled {
                    config.isEnabled = true
                    failureContext = "iOS couldn’t save this VPN. Check VPN permission and the signed app profile."
                    try await config.saveToPreferences()
                    if existing == nil { newlySaved = config }
                    use(config)
                }
                failureContext = "Couldn’t reload the saved VPN. Reopen this test and try again."
                try await config.loadFromPreferences()
                use(config)
                try Task.checkCancellation()
                guard eligible() else { throw CheckError.conflict }
                guard let session = config.connection as? NETunnelProviderSession else { throw CheckError.configuration }
                let attempt = UUID()
                let expected = Data(attempt.uuidString.utf8)
                let receipt = SigningCheckReceipt.url
                failureContext = "iOS couldn’t start the VPN extension. Check its signed profile."
                startedAttempt = attempt
                requestedMode = local ? "local" : "test"
                proofFailed = false
                try session.startTunnel(options: [
                    "attempt": attempt.uuidString as NSString,
                    "mode": (local ? "local" : "test") as NSString
                ])
                requestedStart = true
                detail = "Waiting for the extension to start…"
                let clock = ContinuousClock()
                let deadline = clock.now.advanced(by: .seconds(20))
                var observedStart = false
                var enteredProvider = false
                repeat {
                    try Task.checkCancellation()
                    updateStatus()
                    if !enteredProvider, let receipt {
                        enteredProvider = (try? Data(contentsOf: receipt)) == expected
                    }
                    if status == .connected {
                        if (local ? localReady : testReady) { return }
                        if challenge == nil { break }
                    }
                    if status == .connecting || status == .reasserting { observedStart = true }
                    if (observedStart || enteredProvider) && (status == .disconnected || status == .invalid) { break }
                    try await Task.sleep(for: .milliseconds(300))
                } while clock.now < deadline
                proofFailed = true
                resetProof()
                session.stopVPNTunnel()
                detail = enteredProvider
                    ? "The signed extension launched, but iOS did not establish the test connection."
                    : "iOS never confirmed startup. Check VPN permission and extension signing."
            } catch is CancellationError {
                if requestedStart {
                    proofFailed = true
                    resetProof()
                    manager?.connection.stopVPNTunnel()
                }
                detail = "Connection test cancelled."
                if let newlySaved {
                    do { try await newlySaved.removeFromPreferences(); use(nil) }
                    catch { detail = "Connection test cancelled. Use Remove test configuration to finish cleanup." }
                }
            } catch {
                detail = errorMessage(error, fallback: failureContext)
            }
        }
    }

    func disconnect() {
        proofFailed = true
        resetProof()
        if activity == .starting { operation?.cancel() }
        if canDisconnect { manager?.connection.stopVPNTunnel() }
        if activity != .starting { detail = "Disconnect requested." }
    }

    func removeConfiguration() {
        guard activity == .idle, !isInUse else { return }
        activity = .removing
        Task {
            defer { activity = .idle }
            do {
                let owned = try await loadOwnedConfiguration()
                use(owned)
                guard !isInUse else { detail = "Disconnect the test VPN before removing it."; return }
                if let owned { try await owned.removeFromPreferences() }
                use(nil)
                if let receipt = SigningCheckReceipt.url { try? FileManager.default.removeItem(at: receipt) }
                detail = "Test configuration removed."
            } catch { detail = errorMessage(error) }
        }
    }

    private enum CheckError: Error { case duplicates, configuration, conflict }

    private func errorMessage(_ error: Error, fallback: String = "Check iOS VPN permission and extension signing.") -> String {
        if let check = error as? CheckError {
            switch check {
            case .duplicates: return "Multiple Elsepin test configurations exist. Remove the old test entries in iOS VPN settings, then reopen this page."
            case .configuration:
                if Self.installedProvider == nil {
                    return "The VPN extension is missing or its ID changed. Re-sign with app extensions enabled, or use WireGuard."
                }
                return "The VPN configuration is unavailable. Check the signed app and extension profiles."
            case .conflict: return "End your active Elsepin session and disconnect the other VPN before connecting."
            }
        }
        let nsError = error as NSError
        if nsError.domain == NEVPNErrorDomain {
            switch NEVPNError.Code(rawValue: nsError.code) {
            case .configurationStale: return "iOS changed the VPN configuration. Reopen this page and try again."
            case .configurationReadWriteFailed: return "iOS could not read or save the test configuration. Check VPN permission in Settings and try again."
            case .configurationDisabled: return "iOS disabled the test configuration. Try connecting again."
            default: break
            }
        }
        return fallback
    }
}
