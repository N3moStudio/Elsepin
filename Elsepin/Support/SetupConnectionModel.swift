import Combine
import Foundation
import Network

@MainActor
final class SetupConnectionModel: ObservableObject {
    @Published private(set) var wifiAvailable: Bool?
    @Published private(set) var wifiInterfaceName: String?
    @Published private(set) var directWiFiBlock: SetupIssue? = .checkingWiFi
    var directWiFiBlockReason: String? { directWiFiBlock == .checkingWiFi ? "Checking Wi-Fi…" : directWiFiBlock?.title }
    var directWiFiReady: Bool { directWiFiBlock == nil }
    @Published private(set) var tunnelDetected = false
    @Published private(set) var lifecycle = SetupCheckLifecycle() {
        didSet { DeveloperLogStore.shared.record("setup_check_state", ["state": String(describing: lifecycle.state)]) }
    }
    @Published private(set) var nativeCheckOutstanding = false
    @Published private(set) var didRetry = false

    private var monitor: NWPathMonitor?
    private var monitorID = UUID()
    private var refreshTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var cancellation: SetupConnectionCancellation?
    private var observedProvider: DevelopmentProvider?
    private var observedTunnelAddress: String?

    var canTrySavedPairing: Bool {
        TunnelConfig.provider.canCheckSavedPairing(wifi: wifiAvailable, detected: tunnelDetected)
    }

    var checking: Bool { lifecycle.state == .checking }
    var issue: SetupIssue? {
        if case .failed(let issue) = lifecycle.state { return issue }
        return nil
    }

    func startMonitoring(refreshPeriodically: Bool = true) {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.welcomePairing || ValidationFixture.localVPNSetup {
            wifiAvailable = !ValidationFixture.wireGuardSetup && !ValidationFixture.cellularHandoff
            refreshTunnel()
            return
        }
        #endif
        guard monitor == nil else {
            refreshTunnel()
            return
        }
        if wifiAvailable != nil { wifiAvailable = nil }
        let id = UUID()
        monitorID = id
        // A VPN interface is not evidence of Wi-Fi. Observe Wi-Fi separately.
        let observer = NWPathMonitor(requiredInterfaceType: .wifi)
        observer.pathUpdateHandler = { [weak self] path in
            var available = path.status == .satisfied && path.usesInterfaceType(.wifi)
            var name = DirectWiFiEndpoint.interface(on: path)
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if ValidationFixture.directWiFiTest {
                available = true
                name = "fixture-wifi"
            }
            #endif
            let wifi = (available, name)
            Task { @MainActor in
                guard let self, self.monitorID == id else { return }
                let (available, name) = wifi
                if self.wifiInterfaceName != name {
                    self.wifiInterfaceName = name
                    if self.lifecycle.configuration?.provider == .directWiFi {
                        self.invalidateIfNeeded(.configurationChanged)
                    }
                }
                if self.wifiAvailable != available { self.wifiAvailable = available }
                self.refreshTunnel()
            }
        }
        monitor = observer
        observer.start(queue: DispatchQueue(label: "com.n3mostudio.shift.setup-wifi"))
        refreshTunnel()
        // Connection Doctor checks once and relies on path change callbacks.
        guard refreshPeriodically else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                guard let self else { return }
                self.refreshTunnel()
                if case .verified(let date) = self.lifecycle.state,
                   Date().timeIntervalSince(date) >= SetupReadiness.verificationLifetime {
                    self.lifecycle.invalidate(.verificationExpired)
                }
            }
        }
    }

    func stopMonitoring() {
        monitorID = UUID()
        monitor?.cancel()
        monitor = nil
        refreshTask?.cancel()
        refreshTask = nil
        cancelCheck()
    }

    func refreshTunnel() {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.welcomePairing || ValidationFixture.localVPNSetup {
            tunnelDetected = true
            directWiFiBlock = .vpnConflict
            return
        }
        #endif
        let provider = TunnelConfig.provider
        let address = TunnelConfig.targetIP
        if observedProvider != provider || observedTunnelAddress != address {
            invalidateIfNeeded(.configurationChanged)
        }
        observedProvider = provider
        observedTunnelAddress = address
        let directIssue = directWiFiIssue
        if directWiFiBlock != directIssue {
            directWiFiBlock = directIssue
            if directIssue == nil, issue == .vpnConflict || issue == .wifiAddressUnavailable {
                lifecycle = SetupCheckLifecycle()
            }
        }
        // During a trial the previous provider still owns map commands.
        // Losing the candidate path must invalidate this attempt as well.
        if let candidate = lifecycle.configuration {
            if candidate.provider == .directWiFi, let directIssue {
                invalidateIfNeeded(directIssue)
            } else if candidate != configuration(provider: candidate.provider, revision: candidate.pairingRevision) {
                invalidateIfNeeded(.configurationChanged)
            }
        }
        let detected = LocalDevVPN.hasMatchingInterface
        if detected != tunnelDetected { tunnelDetected = detected }
        if !canTrySavedPairing && wifiAvailable == false {
            invalidateIfNeeded(.wifiRequired)
        } else if canTrySavedPairing && issue == .wifiRequired {
            lifecycle.networkBecameAvailable()
        }
    }

    func expireVerification(_ date: Date) {
        if lifecycle.state == .verified(date) { lifecycle.invalidate(.verificationExpired) }
    }

    func cancelCheck() {
        cancellation?.cancel()
        timeoutTask?.cancel()
        timeoutTask = nil
        if checking { lifecycle.invalidate(.cancelled) }
    }

    func leftForeground() {
        stopMonitoring()
        if case .verified = lifecycle.state { lifecycle.invalidate(.verificationExpired) }
    }

    func canFinish(pairing: PairingStore, session: SpoofSession, now: Date = Date()) -> Bool {
        let provider = TunnelConfig.provider
        guard provider != .directWiFi || DirectWiFiEndpoint.selectedInterface == wifiInterfaceName else { return false }
        return lifecycle.isVerified(now: now, prerequisite: prerequisite(provider: provider, pairing: pairing, session: session),
                                    configuration: configuration(provider: provider, revision: pairing.revision))
    }

    /// The expiry task and pairing observers may run after a view update.
    /// Recheck the success being displayed without starting another request.
    func doctorState(pairing: PairingStore, session: SpoofSession, now: Date = Date()) -> SetupCheckLifecycle.State {
        guard case .verified = lifecycle.state else { return lifecycle.state }
        guard lifecycle.hasFreshVerification(at: now) else { return .failed(.verificationExpired) }
        return canFinish(pairing: pairing, session: session, now: now) ? lifecycle.state : .failed(.configurationChanged)
    }

    func transportDidChange() { invalidateIfNeeded(.configurationChanged) }

    func pairingDidChange() {
        if issue == .pairingRejected || issue == .pairingRequired {
            lifecycle.invalidate(.configurationChanged)
        } else {
            invalidateIfNeeded(.configurationChanged)
        }
    }

    private var directWiFiIssue: SetupIssue? {
        guard let wifiAvailable else { return .checkingWiFi }
        guard wifiAvailable else { return .wifiRequired }
        guard DirectWiFiEndpoint.address(on: wifiInterfaceName) != nil else { return .wifiAddressUnavailable }
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        if DevelopmentTunnelController.shared.isInUse { return .vpnConflict }
        #endif
        return LocalDevVPN.hasActiveIPv4Tunnel ? .vpnConflict : nil
    }

    private func prerequisite(provider: DevelopmentProvider, pairing: PairingStore, session: SpoofSession) -> SetupIssue? {
        // Stop releases the local session before the iPhone confirms the clear.
        if session.clearUnconfirmed || session.clearVerificationPending { return .pendingClear }
        if let issue = SetupReadiness.prerequisite(wifiAvailable: wifiAvailable, tunnelDetected: tunnelDetected,
            hasPairing: pairing.hasPairingFile, hasSession: session.hasSession || session.isBusy || !session.canChangeTunnelAddress,
            provider: provider) {
            return issue
        }
        if provider == .directWiFi { return directWiFiIssue }
        if provider == .builtIn && !TunnelConfig.builtInReady { return .vpnRequired }
        return nil
    }

    private func configuration(provider: DevelopmentProvider, revision: UUID) -> SetupConfiguration? {
        let interface = provider == .directWiFi ? wifiInterfaceName : nil
        guard let address = TunnelConfig.address(for: provider, wifiInterface: interface) else { return nil }
        return SetupConfiguration(pairingRevision: revision, tunnelAddress: address, provider: provider, wifiInterface: interface)
    }

    func startCheck(pairing: PairingStore, session: SpoofSession, retainCellular: UUID? = nil) {
        beginCheck(provider: TunnelConfig.provider, pairing: pairing, session: session, retainCellular: retainCellular)
    }

    // Only an explicit regular-provider action can change the remembered
    // method. Cellular, repair and Doctor checks never enter this path.
    func startRegularCheck(pairing: PairingStore, session: SpoofSession) {
        beginCheck(provider: TunnelConfig.provider, pairing: pairing, session: session, regular: true)
    }

    func startDoctorCheck(pairing: PairingStore, session: SpoofSession) {
        guard !session.clearUnconfirmed, !session.restoredRouteAwaitingConnection else { return }
        beginCheck(provider: TunnelConfig.provider, pairing: pairing, session: session, diagnostic: true)
    }

    func startDirectWiFiCheck(pairing: PairingStore, session: SpoofSession) {
        beginCheck(provider: .directWiFi, pairing: pairing, session: session)
    }

    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    func startBuiltInCheck(pairing: PairingStore, session: SpoofSession) {
        beginCheck(provider: .builtIn, pairing: pairing, session: session)
    }
    #endif

    private func beginCheck(provider: DevelopmentProvider, pairing: PairingStore, session: SpoofSession,
                            diagnostic: Bool = false, regular: Bool = false, retainCellular: UUID? = nil) {
        DeveloperLogStore.shared.record("setup_check_tapped", ["provider": provider.rawValue, "doctor": String(diagnostic)])
        refreshTunnel()
        guard !nativeCheckOutstanding else {
            if checking { return } // A queued repeat tap must not invalidate a live attempt.
            lifecycle.invalidate(.previousCheckRunning)
            return
        }
        if didRetry { didRetry = false }
        if let issue = prerequisite(provider: provider, pairing: pairing, session: session) {
            lifecycle.invalidate(issue)
            return
        }
        guard let candidate = configuration(provider: provider, revision: pairing.revision) else {
            lifecycle.invalidate(.configurationChanged)
            return
        }
        if diagnostic, provider == .directWiFi, DirectWiFiEndpoint.selectedInterface != candidate.wifiInterface {
            lifecycle.invalidate(.configurationChanged)
            return
        }
        let revision = ConnectionMethods.shared.revision
        ConnectionMethods.shared.invalidateCheck()
        let id = lifecycle.begin(configuration: candidate)
        let token = SetupConnectionCancellation()
        cancellation = token
        nativeCheckOutstanding = true
        let path = pairing.pairingPath
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
            guard let self, self.lifecycle.attemptID == id else { return }
            token.cancel()
            self.lifecycle.invalidate(.timedOut)
        }
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.nativeCheckOutstanding = false
                self.timeoutTask?.cancel()
                self.timeoutTask = nil
                self.cancellation = nil
            }
            @MainActor func stillCurrent() -> Bool {
                !token.isCancelled && self.lifecycle.attemptID == id
            }
            @MainActor func sameConfiguration() -> Bool {
                guard revision == ConnectionMethods.shared.revision else { return false }
                let candidateMatches = self.configuration(provider: provider, revision: pairing.revision) == candidate
                guard diagnostic || provider.external else { return candidateMatches }
                return candidateMatches && TunnelConfig.provider == provider &&
                    (provider != .directWiFi || DirectWiFiEndpoint.selectedInterface == candidate.wifiInterface)
            }
            @MainActor func prerequisite() -> SetupIssue? {
                if diagnostic && session.restoredRouteAwaitingConnection {
                    return .activeSession
                }
                return self.prerequisite(provider: provider, pairing: pairing, session: session)
            }
            var resultIssue: SetupIssue?
            for attempt in 0...1 {
                guard stillCurrent() else { return }
                // A session or clear can start before even the first task dispatch.
                guard sameConfiguration() else { self.lifecycle.invalidate(.configurationChanged); return }
                if let problem = prerequisite() { self.lifecycle.invalidate(problem); return }
                // A cancellation or configuration change during the delay can prevent a retry.
                if attempt == 1 { self.didRetry = true }
                let nativeIssue = await LocationEngine.checkConnection(pairingPath: path,
                    configuration: candidate, cancellation: token, retainCellular: retainCellular)
                guard stillCurrent() else { return }
                self.refreshTunnel()
                guard stillCurrent() else { return }
                let issue: SetupIssue? = provider == .directWiFi && nativeIssue == .tunnelUnavailable
                    ? .directWiFiUnavailable : nativeIssue
                DeveloperLogStore.shared.record("setup_probe_result", ["provider": provider.rawValue,
                    "attempt": String(attempt + 1), "stage": issue?.rawValue ?? "verified"])
                let matching = sameConfiguration()
                let problem = prerequisite()
                resultIssue = matching ? (issue ?? problem) : .configurationChanged
                // A returned VPN may still be installing its route. Retry just
                // the transient failure once inside the original deadline.
                let retrySetup = ConnectionDoctor.shouldRetrySetup(issue, provider: provider)
                guard diagnostic || retrySetup, ConnectionDoctor.shouldRetry(issue, retries: attempt,
                    sameConfiguration: matching, prerequisite: problem) else { break }
                // Share the original deadline and cancellation token. A dismissed
                // screen or changed session can never schedule another handshake.
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            guard stillCurrent() else { return }
            guard sameConfiguration() else { self.lifecycle.invalidate(.configurationChanged); return }
            if resultIssue == nil { resultIssue = prerequisite() }
            if resultIssue == .pairingRejected { pairing.rejectedPairing(candidate.pairingRevision) }
            if resultIssue == nil {
                if regular {
                    guard ConnectionMethods.shared.verified(candidate, revision: revision) else {
                        self.lifecycle.invalidate(.configurationChanged)
                        return
                    }
                } else if !diagnostic && (provider == .directWiFi || provider == .builtIn) {
                    // The legacy diagnostic target can test an unselected built-in
                    // or Direct Wi-Fi path. Only a successful explicit check selects it.
                    self.observedProvider = provider
                    self.observedTunnelAddress = candidate.tunnelAddress
                    UserDefaults.standard.set(candidate.wifiInterface, forKey: DevelopmentProvider.directInterfaceKey)
                    UserDefaults.standard.set(provider.rawValue, forKey: DevelopmentProvider.selectionKey)
                    ConnectionMethods.shared.cancelSelection(revision)
                    PhoneLink.disconnect()
                }
                pairing.verifiedPairing(candidate.pairingRevision)
            }
            self.lifecycle.finish(id, issue: resultIssue, now: Date())
        }
    }

    private func invalidateIfNeeded(_ issue: SetupIssue) {
        switch lifecycle.state {
        case .checking, .verified:
            cancellation?.cancel()
            timeoutTask?.cancel()
            timeoutTask = nil
            lifecycle.invalidate(issue)
        case .idle, .failed: break
        }
    }
}
