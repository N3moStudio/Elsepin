// Used only by scripts/check_setup_model.sh. No real credentials or network operations.
import Foundation
protocol ObservableObject {}
@propertyWrapper struct Published<Value> {
    var wrappedValue: Value
}
struct FakePath {
    enum Status { case satisfied, unsatisfied }
    var status: Status
    func usesInterfaceType(_ type: NWPathMonitor.Kind) -> Bool { status == .satisfied }
}
class NWPathMonitor {
    static var wifi = false
    enum Kind { case wifi }
    init(requiredInterfaceType: Kind) {}
    var pathUpdateHandler: ((FakePath) -> Void)?
    func start(queue: DispatchQueue) { pathUpdateHandler?(.init(status: Self.wifi ? .satisfied : .unsatisfied)) }
    func cancel() {}
}
struct DeveloperLogStore {
    static let shared = Self()
    static var completedProbes = 0
    func record(_ key: String, _ values: [String:String]) {
        precondition(!values.values.contains("privatepairingpath"))
        if key == "setup_probe_result" { Self.completedProbes += 1 }
    }
}
enum SessionPhase { case active, connecting, reconnecting, idle }
enum PostClearFix { case simulated, device }
struct LocalDevVPN {
    static var hasMatchingInterface = true
    static var hasActiveIPv4Tunnel: Bool { hasMatchingInterface }
}
enum DirectWiFiEndpoint {
    static var selectedInterface: String? { "fixture" }
    static func interface(on path: FakePath) -> String? { path.status == .satisfied ? "fixture" : nil }
    static func address(on name: String?) -> String? { name != nil ? "192.0.2.10" : nil }
}
enum TunnelConfig {
    static var provider = DevelopmentProvider.wireGuard
    static var builtInReady = false
    static var targetIP: String { address(for: provider, wifiInterface: DirectWiFiEndpoint.selectedInterface) ?? "" }
    static func address(for p: DevelopmentProvider, wifiInterface: String?) -> String? {
        p.targetAddress(localDevVPN: "10.7.0.1", directWiFi: DirectWiFiEndpoint.address(on: wifiInterface))
    }
}
@MainActor final class ConnectionMethods {
    static let shared = ConnectionMethods()
    var revision = UUID()
    var remembered: DevelopmentProvider?
    func invalidateCheck() {}
    func cancelSelection(_ id: UUID) {}
    func verified(_ config: SetupConfiguration, revision: UUID) -> Bool {
        guard self.revision == revision else { return false }
        remembered = config.provider
        return true
    }
}
class PairingStore {
    var verified: UUID?
    func verifiedPairing(_ id: UUID) { precondition(id == revision); verified = id }
    func rejectedPairing(_ id: UUID) { precondition(id == revision); verified = nil }
    var hasPairingFile = true
    var pairingPath = "privatepairingpath"
    var revision = UUID()
}
class SpoofSession {
    var clearUnconfirmed = false
    var clearVerificationPending = false
    var restoredRouteAwaitingConnection = false
    var isBusy = false
    var hasSession = false
    var canChangeTunnelAddress = true
}
enum PhoneLink { static func disconnect() { fatalError() } }
class SetupConnectionCancellation { var isCancelled = false; func cancel() { isCancelled = true } }
enum LocationEngine {
    static func discardPreparedConnection(_ id: UUID) {}
    static var outcomes: [SetupIssue?] = []
    static var requests: [SetupConfiguration] = []
    @MainActor static var onStart: ((Int) -> Void)?
    @MainActor static func checkConnection(pairingPath: String, configuration: SetupConfiguration, cancellation: SetupConnectionCancellation, retainCellular: UUID? = nil) async -> SetupIssue? {
        precondition(configuration.provider == TunnelConfig.provider)
        precondition(!cancellation.isCancelled)
        requests.append(configuration)
        onStart?(requests.count)
        let response = outcomes.removeFirst()
        try? await Task.sleep(for: .milliseconds(10))
        return response
    }
}
@main struct Checks {
    @MainActor static var scenarios = 0
    enum Transition { case sessionBeforeDispatch, clearBeforeDispatch, clearDuringProbe, clearBeforeRetry }

    @MainActor static func wait(until ready: () -> Bool) async {
        for _ in 0..<600 {
            if ready() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        preconditionFailure("Timed out waiting for setup state")
    }

    @MainActor static func run(
        _ provider: DevelopmentProvider, wifi: Bool = false, detected: Bool = true,
        issue: SetupIssue? = nil, next: SetupIssue? = nil, paired: Bool = true,
        doctor: Bool = false, sessionActive: Bool = false, cancel: Bool = false,
        swap: Bool = false, forget: Bool = false, pendingClear: Bool = false,
        interrupted: Bool = false, transition: Transition? = nil, expect: SetupIssue? = nil, calls: Int = 1
    ) async {
        scenarios += 1
        NWPathMonitor.wifi = wifi
        LocalDevVPN.hasMatchingInterface = detected
        TunnelConfig.provider = provider
        let session = SpoofSession(), pairing = PairingStore(), model = SetupConnectionModel()
        pairing.hasPairingFile = paired
        session.hasSession = sessionActive
        session.clearUnconfirmed = pendingClear
        session.restoredRouteAwaitingConnection = interrupted
        LocationEngine.requests = []
        LocationEngine.outcomes = [issue, next]
        DeveloperLogStore.completedProbes = 0
        LocationEngine.onStart = { attempt in
            precondition(model.checking && model.didRetry == (attempt == 2), "Incorrect retry state at probe start")
            if transition == .clearDuringProbe { session.clearUnconfirmed = true }
        }
        defer { LocationEngine.onStart = nil }
        model.startMonitoring(refreshPeriodically: false)
        await wait { model.wifiAvailable == wifi }
        if doctor { model.startDoctorCheck(pairing: pairing, session: session) }
        else { model.startCheck(pairing: pairing, session: session) }
        if transition == .sessionBeforeDispatch { session.hasSession = true }
        if transition == .clearBeforeDispatch { session.clearUnconfirmed = true }
        if cancel || swap || forget || transition == .clearBeforeRetry {
            // Observe the first result independently of the UI's retry indicator.
            await wait { DeveloperLogStore.completedProbes == 1 }
            precondition(model.checking && !model.didRetry && LocationEngine.requests.count == 1,
                         "Waiting to retry must not count as a second attempt")
            if cancel { model.cancelCheck() }
            if swap { TunnelConfig.provider = .clashMi }
            if forget { pairing.revision = UUID() }
            if transition == .clearBeforeRetry { session.clearUnconfirmed = true }
        }
        await wait { !model.nativeCheckOutstanding }
        let name = "\(provider) \(String(describing: issue)) got \(model.lifecycle.state) \(LocationEngine.requests.count) attempts"
        print(name)
        precondition(!model.nativeCheckOutstanding && LocationEngine.requests.count == calls, name)
        precondition(model.didRetry == (calls == 2), name)
        precondition(model.issue == expect, name)
        precondition(pairing.hasPairingFile == paired)
        precondition(model.canFinish(pairing: pairing,session: session) == (expect == nil && calls > 0), name)
        if expect == nil && calls > 0 {
            // Render before the expiry task or the pairing observer has run.
            guard case .verified(let issued) = model.lifecycle.state else { preconditionFailure(name) }
            func shown(_ offset: TimeInterval) -> SetupCheckLifecycle.State {
                model.doctorState(pairing: pairing, session: session, now: issued.addingTimeInterval(offset))
            }
            precondition(shown(0) == .verified(issued) && shown(59.99) == .verified(issued), name)
            precondition(shown(60) == .failed(.verificationExpired), name)
            precondition(shown(65) == .failed(.verificationExpired), name)
            precondition(shown(-1) == .failed(.verificationExpired), name)
            session.clearUnconfirmed = true
            precondition(!model.canFinish(pairing: pairing, session: session, now: issued), name)
            session.clearUnconfirmed = false
            // A previous success cannot authorize a changed pairing or an expired session.
            precondition(!model.canFinish(pairing: pairing, session: session, now: Date().addingTimeInterval(65)))
            pairing.revision = UUID()
            precondition(!model.canFinish(pairing: pairing, session: session))
            precondition(shown(1) == .failed(.configurationChanged), name)
        } else {
            precondition(model.doctorState(pairing: pairing, session: session) == model.lifecycle.state, name)
        }
        precondition(LocationEngine.requests.count == calls, name)
        model.stopMonitoring()
    }

    @MainActor static func cellularHandoff() async {
        scenarios += 1
        TunnelConfig.provider = .localDevVPN
        NWPathMonitor.wifi = false
        LocalDevVPN.hasMatchingInterface = true
        LocationEngine.requests = []
        let session = SpoofSession(), pairing = PairingStore(), model = SetupConnectionModel()
        let configuration = SetupConfiguration(pairingRevision: pairing.revision, tunnelAddress: TunnelConfig.targetIP,
                                               provider: .localDevVPN)
        var requestedChecks = 0
        var verified: Bool { model.canFinish(pairing: pairing, session: session) }
        model.startMonitoring(refreshPeriodically: false)
        defer { model.stopMonitoring() }
        await wait { model.wifiAvailable == false }

        func check(returning issue: SetupIssue? = nil) async {
            requestedChecks += 1
            LocationEngine.outcomes = [issue]
            model.startCheck(pairing: pairing, session: session)
            precondition(model.checking && !verified)
            await wait { !model.nativeCheckOutstanding }
            precondition(LocationEngine.requests.count == requestedChecks)
            precondition(LocationEngine.requests.last == configuration)
        }

        func reconnectTunnel() {
            precondition(!model.canTrySavedPairing && !verified && model.issue == .wifiRequired)
            LocalDevVPN.hasMatchingInterface = true
            model.refreshTunnel()
            precondition(model.canTrySavedPairing && !verified && model.lifecycle.state == .idle)
            precondition(LocationEngine.requests.count == requestedChecks)
        }

        // A previously detected tunnel can disappear before the next monitor update.
        LocalDevVPN.hasMatchingInterface = false
        model.startCheck(pairing: pairing, session: session)
        reconnectTunnel()

        // Even a successful reply is stale if the tunnel vanished during the check.
        LocationEngine.onStart = { _ in LocalDevVPN.hasMatchingInterface = false }
        await check()
        LocationEngine.onStart = nil
        reconnectTunnel()

        await check(returning: .developerHandshakeFailed)
        precondition(model.issue == .developerHandshakeFailed && !verified && model.canTrySavedPairing)
        await check()
        precondition(verified)

        model.leftForeground()
        model.startMonitoring(refreshPeriodically: false)
        await wait { model.wifiAvailable == false }
        precondition(!verified && model.issue == .verificationExpired && LocationEngine.requests.count == requestedChecks)
        await check()
        precondition(verified)

        LocalDevVPN.hasMatchingInterface = false
        model.refreshTunnel()
        reconnectTunnel()
        await check()
        precondition(verified)

        // Restoring another VPN can leave an identical interface visible.
        model.transportDidChange()
        model.refreshTunnel()
        precondition(!verified && model.issue == .configurationChanged && LocationEngine.requests.count == requestedChecks)
        print("LocalDevVPN cellular handoff requires a fresh check after returning or changing VPNs")
    }

    @MainActor static func main() async {
        for provider in [DevelopmentProvider.clashMi,.localDevVPN,.wireGuard] {
            await run(provider)
            await run(provider,detected:false,expect:.wifiRequired,calls:0)
            await run(provider,wifi:true,detected:false)
            await run(provider,paired:false,expect:.wifiRequired,calls:0)
            await run(provider,sessionActive:true,expect:.activeSession,calls:0)
            await run(provider,doctor:true,pendingClear:true,calls:0)
            await run(provider,pendingClear:true,expect:.pendingClear,calls:0)
        }
        await run(.directWiFi, wifi:true, detected:false, pendingClear:true, expect:.pendingClear, calls:0)
        await run(.wireGuard, transition:.sessionBeforeDispatch, expect:.activeSession, calls:0)
        await run(.wireGuard, transition:.clearBeforeDispatch, expect:.pendingClear, calls:0)
        await run(.wireGuard, transition:.clearDuringProbe, expect:.pendingClear)
        await run(.wireGuard, issue:.wireGuardRoute, transition:.clearBeforeRetry, expect:.pendingClear)
        // A saved route alone does not prevent deliberate repair in setup.
        await run(.wireGuard, interrupted:true)
        await run(.directWiFi,expect:.wifiRequired,calls:0)
        for issue in [SetupIssue.wireGuardProfile, .wireGuardHelper, .pairingRejected, .developerHandshakeFailed] {
            await run(.wireGuard,issue:issue,doctor:true,expect:issue)
        }
        await run(.wireGuard,issue:.wireGuardNoReply,calls:2)
        await run(.clashMi,issue:.clashRoute,calls:2)
        await run(.localDevVPN,issue:.tunnelUnavailable,calls:2)
        await run(.wireGuard,issue:.wireGuardRoute,cancel:true,expect:.cancelled)
        await run(.wireGuard,issue:.serviceUnavailable,doctor:true,cancel:true,expect:.cancelled)
        await run(.wireGuard,issue:.wireGuardNoReply,swap:true,expect:.configurationChanged)
        await run(.wireGuard,issue:.wireGuardRoute,forget:true,expect:.configurationChanged)
        await run(.wireGuard, doctor: true, interrupted: true, calls: 0)
        await run(.wireGuard, issue: .wireGuardNoReply, next: .wireGuardNoReply, expect: .wireGuardNoReply, calls: 2)
        await run(.wireGuard, issue: .wireGuardNoReply, next: .pairingRejected, expect: .pairingRejected, calls: 2)
        await run(.wireGuard, issue: .serviceUnavailable, expect: .serviceUnavailable)
        await run(.wireGuard, issue: .serviceUnavailable, doctor: true, calls: 2)
        await run(.wireGuard, issue: .timedOut, doctor: true, expect: .timedOut)
        await run(.wireGuard, wifi: true, paired: false, expect: .pairingRequired, calls: 0)
        await run(.wireGuard, wifi: true, issue: .tunnelUnavailable, calls: 2)
        await run(.localDevVPN, wifi: true, issue: .pairingRejected, expect: .pairingRejected)
        await run(.clashMi, issue: .clashRoute, next: .clashRoute, expect: .clashRoute, calls: 2)
        await cellularHandoff()
        print("All \(scenarios) connection model cases passed")
    }
}
