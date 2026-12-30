import Foundation

enum SetupStage: Int, CaseIterable {
    case wifi, vpn, pairing, connection, ready
}

/// Fixed messages keep native pairing errors, file paths, and credentials out
/// of first-run help and any diagnostic summary made from these categories.
enum SetupIssue: String, Equatable {
    case checkingWiFi, wifiRequired, vpnRequired, vpnConflict, pairingRequired, activeSession, pendingClear
    case invalidAddress, pairingRejected, tunnelUnavailable, serviceUnavailable
    case wireGuardProfile, wireGuardRoute, wireGuardHelper, wireGuardNoReply, clashRoute
    case wifiAddressUnavailable, directWiFiUnavailable, developerHandshakeFailed
    case timedOut, cancelled, previousCheckRunning, verificationExpired, configurationChanged

    // The native provider also opens the transport and the temporary TLS
    // channel. Only an explicit credential rejection warrants re-pairing.
    static func providerFailure(_ diagnostic: String?) -> Self {
        guard let diagnostic else { return .developerHandshakeFailed }
        let rejection = ["PairVerifyFailed", "PairingRejected"]
        for name in rejection {
            if diagnostic == name || diagnostic.hasPrefix(name + "(")
                || diagnostic == "RemotePairingError(" + name + ")"
                || diagnostic.hasPrefix("RemotePairingError(" + name + "(") {
                return .pairingRejected
            }
        }
        return .developerHandshakeFailed
    }

    var step: SetupStage {
        switch self {
        case .checkingWiFi, .wifiRequired, .wifiAddressUnavailable: return .wifi
        case .vpnRequired, .vpnConflict, .invalidAddress, .tunnelUnavailable,
             .wireGuardProfile, .wireGuardRoute, .wireGuardHelper, .wireGuardNoReply, .clashRoute: return .vpn
        case .pairingRequired, .pairingRejected: return .pairing
        default: return .connection
        }
    }

    var title: String {
        switch self {
        case .wireGuardProfile: return "WireGuard profile unavailable"
        case .wireGuardRoute: return "WireGuard route missing"
        case .wireGuardHelper: return "Local helper couldn’t start"
        case .wireGuardNoReply: return "No reply through WireGuard"
        case .clashRoute: return "Clash Mi loopback unavailable"
        case .checkingWiFi: return "Checking Wi-Fi"
        case .wifiRequired: return "Connect to Wi-Fi first"
        case .wifiAddressUnavailable: return "No Wi-Fi IPv4 address"
        case .directWiFiUnavailable: return "Direct Wi-Fi didn’t answer"
        case .developerHandshakeFailed: return "Couldn’t finish connecting"
        case .vpnRequired: return "Local tunnel not detected"
        case .vpnConflict: return "Disconnect the VPN first"
        case .pairingRequired: return "Pair this iPhone"
        case .activeSession: return "A location session already exists"
        case .pendingClear: return "Clear unconfirmed"
        case .invalidAddress: return "Check the tunnel address"
        case .pairingRejected: return "Pairing needs attention"
        case .tunnelUnavailable: return "Couldn’t reach the local tunnel"
        case .serviceUnavailable: return "Couldn’t open the developer service"
        case .timedOut: return "The connection check took too long"
        case .cancelled: return "Check cancelled"
        case .previousCheckRunning: return "The previous check is finishing"
        case .verificationExpired: return "Run a fresh connection check"
        case .configurationChanged: return "Setup changed — check again"
        }
    }

    var detail: String {
        switch self {
        case .wireGuardProfile, .wireGuardRoute, .wireGuardHelper, .wireGuardNoReply, .clashRoute, .pendingClear:
            return setupAction
        case .checkingWiFi: return "Wait for the Wi-Fi check, then continue."
        case .wifiRequired: return "In iPhone Settings, open Wi-Fi and join a network. A Wi-Fi hotspot can also work. With a saved pairing, you can also connect your local VPN and retry."
        case .wifiAddressUnavailable: return "Direct Wi-Fi needs an IPv4 address on this iPhone. Check the network or join another one."
        case .directWiFiUnavailable: return "Elsepin couldn’t reach the paired service at this iPhone’s own Wi-Fi address. Some iPhones may require a VPN."
        case .developerHandshakeFailed: return "Keep your saved pairing. Check Wi-Fi and Developer Mode, then retry the connection."
        case .vpnConflict: return "Turn off the VPN on this iPhone before checking direct Wi-Fi."
        case .vpnRequired: return "Turn on your selected local tunnel, then return to Elsepin."
        case .pairingRequired: return "Create a pairing on this iPhone or import its RPPairing file."
        case .activeSession: return "Return to the map and use Stop spoofing before testing setup. If Stop needs a connection, reconnect there first."
        case .invalidAddress: return "In Elsepin Settings, check the selected tunnel’s device address."
        case .pairingRejected: return "Use a pairing file made for this iPhone. If needed, pair again, then repeat the connection check."
        case .tunnelUnavailable: return "Keep Wi-Fi connected, reconnect your local tunnel, then try again. Check the Tunnel IP in Elsepin Settings if you changed it."
        case .serviceUnavailable: return "Check Developer Mode in iPhone Settings. If it still fails, pair this iPhone again."
        case .timedOut: return "Check Wi-Fi and your selected connection. No location was sent. A pending network call may need a moment to finish before another check can start."
        case .cancelled: return "No location was sent. A pending network call may need a moment to finish before another check can start."
        case .previousCheckRunning: return "Wait a moment before trying again. You can leave setup; this check does not send or clear a location."
        case .verificationExpired: return "The earlier check has expired. Keep Wi-Fi connected and check your selected connection again."
        case .configurationChanged: return "The pairing or connection changed. Run a new connection check using the current setup."
        }
    }

    /// First-run recovery needs an action, not another explanation of setup.
    var setupAction: String {
        switch self {
        case .wireGuardProfile: return "Unlock this iPhone. If this persists, save a new Elsepin.conf and import it in WireGuard. Keep your iPhone pairing."
        case .wireGuardRoute: return "Disconnect other VPNs. Turn on this install’s Elsepin profile in WireGuard and check again."
        case .wireGuardHelper: return "Close other copies of Elsepin, reopen this one and check again. Keep your pairing."
        case .wireGuardNoReply: return "Reconnect WireGuard and check again on Wi-Fi. If it still fails, import Elsepin.conf from this installation. Keep your iPhone pairing."
        case .clashRoute: return "Select the Elsepin profile in Clash Mi, connect it and check again."
        case .checkingWiFi: return "Wait a moment."
        case .wifiRequired: return "Open Settings → Wi-Fi and join a network, then return to Elsepin."
        case .wifiAddressUnavailable: return "Join a Wi-Fi network that assigns an IPv4 address."
        case .directWiFiUnavailable: return "Check Wi-Fi and try again, or choose a VPN connection."
        case .developerHandshakeFailed: return "Keep your saved pairing. Check Wi-Fi and Developer Mode, then retry."
        case .vpnConflict: return "Turn off the VPN to try direct Wi-Fi."
        case .vpnRequired, .tunnelUnavailable: return "Reconnect your tunnel, then try again."
        case .pairingRequired: return "Pair this iPhone or import its pairing file."
        case .activeSession: return "Stop your session on the map first."
        case .pendingClear: return "On the map, tap Retry clear before checking setup."
        case .invalidAddress: return "Match the Tunnel IP in Elsepin Settings to your local tunnel."
        case .pairingRejected: return "Import this iPhone’s pairing file or pair again."
        case .serviceUnavailable: return "Enable Developer Mode in iPhone Settings, then try again."
        case .timedOut: return "Check Wi-Fi and your selected connection."
        case .cancelled: return "Tap Try again when you’re ready to check the connection."
        case .previousCheckRunning: return "Wait for the current check to finish."
        case .verificationExpired, .configurationChanged: return "Check the connection again."
        }
    }
}

/// The connection remains under the user's control. Keep provider selection and
/// local endpoint separate from any pairing secrets or VPN private keys.
enum DevelopmentProvider: String, Equatable {
    case localDevVPN = "LocalDevVPN", wireGuard = "WireGuard", clashMi = "Clash Mi"
    case directWiFi = "Direct Wi-Fi", builtIn = "Elsepin VPN"
    static let builtInIP = "10.77.43.1"
    static let builtInClientIP = "10.77.43.2"
    /// Retain the exit and recheck for people already on Direct Wi-Fi.
    /// A standard install only offers external VPNs for new setups.
    static func showsDirectWiFi(selected: String) -> Bool {
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        return true
        #else
        return selected == Self.directWiFi.rawValue
        #endif
    }

    static let selectionKey = "elsepin.developmentProvider"
    static let directInterfaceKey = "elsepin.development.directWiFiInterface"
    static let loopbackIP = "10.7.0.1"
    var external: Bool { self == .localDevVPN || self == .wireGuard || self == .clashMi }

    /// A matching VPN can support a saved pairing even if Wi-Fi isn't the current
    /// path. The authenticated service still decides whether the phone is ready.
    func canCheckSavedPairing(wifi: Bool?, detected: Bool) -> Bool {
        wifi == true || (external && detected)
    }

    /// Static local file only. No remote subscription, pairing data or proxy.
    /// Mihomo's TUN can see traffic even though the sole rule is DIRECT.
    static let clashProfile = """
    mode: rule
    proxies: []
    rules:
      - MATCH,DIRECT
    tun:
      enable: true
      stack: gvisor
      auto-route: true
      loopback-address:
        - \(loopbackIP)

    """

    static let deviceIP = "10.77.42.1"
    static let clientIP = "10.77.42.2"
    static let localPort = 52183

    /// Only LocalDevVPN accepts an advanced address. An unavailable selected
    /// path must never fall through to another provider or its saved address.
    func targetAddress(localDevVPN: @autoclosure () -> String,
                       directWiFi: @autoclosure () -> String?,
                       builtInReady: @autoclosure () -> Bool = false) -> String? {
        switch self {
        case .localDevVPN: return localDevVPN()
        case .wireGuard: return Self.deviceIP
        case .clashMi: return Self.loopbackIP
        case .directWiFi: return directWiFi()
        case .builtIn: return builtInReady() ? Self.builtInIP : nil
        }
    }

    static func profile(clientKey: String, peerKey: String) -> String {
        """
        [Interface]
        PrivateKey = \(clientKey)
        Address = \(clientIP)/32
        MTU = 1280

        [Peer]
        PublicKey = \(peerKey)
        AllowedIPs = \(deviceIP)/32
        Endpoint = 127.0.0.1:\(localPort)

        """
    }

}

struct SetupConfiguration: Equatable {
    let pairingRevision: UUID
    let tunnelAddress: String
    var provider: DevelopmentProvider = .localDevVPN
    var wifiInterface: String?
}

/// A URL handler can open a helper. Only a completed paired service check
/// for the selected provider can mark setup verified.
enum LocalVPNSetup: Equatable {
    case select, launch, instructions, detected, check, verified

    static func resolve(selected: Bool, verified: Bool, detected: Bool, canLaunch: Bool,
                        paired: Bool) -> Self {
        guard selected else { return .select }
        if verified { return .verified }
        if detected { return .detected }
        if canLaunch { return .launch }
        return paired ? .check : .instructions
    }

    var label: String {
        switch self {
        case .select: return "Use LocalDevVPN"
        case .launch: return "Open LocalDevVPN"
        case .instructions: return "Connect in LocalDevVPN"
        case .detected: return "Tunnel detected"
        case .check: return "Tap to check the connection"
        case .verified: return "Verified"
        }
    }
}

enum SetupReadiness {
    static let verificationLifetime: TimeInterval = 60

    /// Only called for installs that have neither completed nor deferred setup.
    static func resumesChecklist(inProgress: Bool, savedStep: Int?, hasPairing: Bool, sessionInUse: Bool) -> Bool {
        inProgress || savedStep != nil || hasPairing || sessionInUse
    }

    static func prerequisite(wifiAvailable: Bool?, tunnelDetected: Bool, hasPairing: Bool,
                             hasSession: Bool, provider: DevelopmentProvider) -> SetupIssue? {
        if hasSession { return .activeSession }
        if hasPairing && provider.canCheckSavedPairing(wifi: wifiAvailable, detected: tunnelDetected) { return nil }
        guard let wifiAvailable else { return .checkingWiFi }
        guard wifiAvailable else { return .wifiRequired }
        // Interface enumeration is only a hint; the developer handshake is authoritative.
        guard hasPairing else { return .pairingRequired }
        return nil
    }
}

struct SetupCheckLifecycle: Equatable {
    enum State: Equatable {
        case idle, checking, verified(Date), failed(SetupIssue)
    }

    private(set) var state: State = .idle
    private(set) var attemptID: UUID?
    private(set) var configuration: SetupConfiguration?

    mutating func begin(configuration: SetupConfiguration? = nil) -> UUID {
        let id = UUID()
        attemptID = id
        state = .checking
        self.configuration = configuration
        return id
    }

    mutating func finish(_ id: UUID, issue: SetupIssue?, now: Date) {
        guard attemptID == id, state == .checking else { return }
        attemptID = nil
        state = issue.map { .failed($0) } ?? .verified(now)
        if issue != nil { configuration = nil }
    }

    mutating func invalidate(_ issue: SetupIssue) {
        attemptID = nil
        state = .failed(issue)
        configuration = nil
    }

    mutating func networkBecameAvailable() {
        if state == .failed(.wifiRequired) { state = .idle }
    }

    func isVerified(now: Date, prerequisite: SetupIssue?, configuration: SetupConfiguration? = nil) -> Bool {
        prerequisite == nil && self.configuration == configuration && hasFreshVerification(at: now)
    }

    func hasFreshVerification(at now: Date) -> Bool {
        guard case .verified(let date) = state else { return false }
        let age = now.timeIntervalSince(date)
        return age >= 0 && age < SetupReadiness.verificationLifetime
    }
}

/// Only official, successful main pushes qualify. Never follow a URL from a
/// response. Artifacts expire, so resolve the current IDs on explicit demand.
enum LocalDevVPNDownload {
    static let builds = URL(string: "https://github.com/jkcoxson/LocalDevVPN/actions/workflows/build.yml?query=branch%3Amain+event%3Apush+is%3Asuccess")!

    private struct Runs: Decodable {
        struct Run: Decodable {
            let id: Int64
            let event, head_branch, conclusion: String
        }
        let workflow_runs: [Run]
    }

    private struct Artifacts: Decodable {
        struct Artifact: Decodable {
            let id: Int64
            let name: String
            let expired: Bool
        }
        let artifacts: [Artifact]
    }

    static func runID(_ data: Data) throws -> Int64? {
        try JSONDecoder().decode(Runs.self, from: data).workflow_runs.first {
            $0.id > 0 && $0.event == "push" && $0.head_branch == "main" && $0.conclusion == "success"
        }?.id
    }

    static func downloadURL(runID: Int64, artifacts: Data) throws -> URL? {
        guard runID > 0, let file = try JSONDecoder().decode(Artifacts.self, from: artifacts).artifacts.first(where: {
            $0.id > 0 && !$0.expired && $0.name == "LocalDevVPN-IPA.ipa"
        }) else { return nil }
        return URL(string: "https://github.com/jkcoxson/LocalDevVPN/actions/runs/\(runID)/artifacts/\(file.id)")
    }
}
