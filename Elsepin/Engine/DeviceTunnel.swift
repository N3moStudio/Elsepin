import Foundation
import Combine
import CryptoKit
import Security
import ElsepinRouteIndexC

enum TunnelConfig {
    /// LocalDevVPN / SideStore-style loopback tunnel endpoint.
    static let defaultIP = DevelopmentProvider.loopbackIP
    static let defaultsKey = "locus.targetDeviceIP"

    static let methods = ProviderRouting(defaults: .standard, supportsBuiltIn: builtInAvailable,
                                         needsRecovery: SessionLifetime.shared.previousLocationMayRemain)
    static var builtInAvailable: Bool {
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        return DevelopmentTunnelController.installedProvider != nil
        #else
        return false
        #endif
    }
    static var regularProvider: DevelopmentProvider { methods.regular }
    static var provider: DevelopmentProvider { methods.active }
    static var targetIP: String {
        address(for: provider, wifiInterface: DirectWiFiEndpoint.selectedInterface) ?? ""
    }

    static var builtInReady: Bool {
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        return BuiltInVPNAccess.isReady && LocalDevVPN.hasBuiltInAddress
        #else
        return false
        #endif
    }

    static func address(for provider: DevelopmentProvider, wifiInterface: String?) -> String? {
        provider.targetAddress(localDevVPN: externalIP, directWiFi: DirectWiFiEndpoint.address(on: wifiInterface),
                               builtInReady: builtInReady)
    }

    /// Also called on the native queues immediately before connecting to
    /// ensure a delayed request never dials a stale Wi-Fi or VPN address.
    static func canOpen(_ address: String, using provider: DevelopmentProvider, wifiInterface: String?) -> Bool {
        if provider == .directWiFi && LocalDevVPN.hasActiveIPv4Tunnel { return false }
        if provider.external && provider != self.provider { return false }
        if provider == .clashMi && !LocalDevVPN.hasClashRoute { return false }
        if provider == .wireGuard && !LocalDevVPN.hasWireGuardAddress { return false }
        return !address.isEmpty && address == self.address(for: provider, wifiInterface: wifiInterface)
    }

    static var externalIP: String {
        let stored = UserDefaults.standard.string(forKey: defaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let stored, !stored.isEmpty else { return defaultIP }
        return LocalVPNRoute.endpoint(stored)
    }

    static func setTargetIP(_ value: String) {
        guard provider == .localDevVPN else { return }
        UserDefaults.standard.set(LocalVPNRoute.endpoint(value), forKey: defaultsKey)
    }
}


/// The app never reads the user's WireGuard installation or exports its own
/// server private key. One independent profile per installation, kept outside
/// the settings, library, backup and diagnostic paths.
enum PhoneLink {
    // Zero is a no-op for transports that do not use our local peer.
    static func beginPairing(using provider: DevelopmentProvider) -> UInt64? {
        guard provider == .wireGuard else { return 0 }
        let handle = ep_phone_link_begin()
        return handle == 0 ? nil : handle
    }

    static func endPairing(_ handle: UInt64) {
        if handle != 0 { ep_phone_link_end(handle) }
    }

    enum Failure: Error { case unavailable, invalid }
    private struct Identity {
        typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
        let server: PrivateKey
        let client: PrivateKey
    }

    private static func identity(create: Bool) throws -> Identity {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Elsepin") + ".phone-link",
            kSecAttrAccount as String: "local-tunnel-v1",
            kSecAttrSynchronizable as String: false
        ]
        var lookup = query
        lookup[kSecReturnData as String] = true
        var item: CFTypeRef?
        let result = SecItemCopyMatching(lookup as CFDictionary, &item)
        if result == errSecSuccess {
            guard let bytes = item as? Data, bytes.count == 64 else { throw Failure.invalid }
            return try Identity(server: .init(rawRepresentation: bytes.prefix(32)),
                                client: .init(rawRepresentation: bytes.suffix(32)))
        }
        guard create, result == errSecItemNotFound else { throw Failure.unavailable }
        let pair = Identity(server: .init(), client: .init())
        var entry = query
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        entry[kSecValueData as String] = pair.server.rawRepresentation + pair.client.rawRepresentation
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw Failure.unavailable }
        return pair
    }

    static var hasIdentity: Bool { (try? identity(create: false)) != nil }

    static func profile() throws -> Data {
        let keys = try identity(create: true)
        let content = DevelopmentProvider.profile(
            clientKey: keys.client.rawRepresentation.base64EncodedString(),
            peerKey: keys.server.publicKey.rawRepresentation.base64EncodedString())
        return Data(content.utf8)
    }

    // Keep helper teardown ordered with a fast provider switch back to WireGuard.
    private static let queue = DispatchQueue(label: "com.n3mostudio.shift.phone-link", qos: .userInitiated)

    /// Called before a fresh service, including a clear after relaunch.
    static func prepare(for address: String, using provider: DevelopmentProvider) -> SetupIssue? {
        guard provider == .wireGuard else { return nil }
        return queue.sync { start(for: address) }
    }

    private static func start(for address: String) -> SetupIssue? {
        guard TunnelConfig.provider == .wireGuard,
              address == DevelopmentProvider.deviceIP else { return .configurationChanged }
        guard LocalDevVPN.hasWireGuardAddress else { return .wireGuardRoute }
        guard let keys = try? identity(create: false) else { return .wireGuardProfile }
        let ready = keys.server.rawRepresentation.withUnsafeBytes { server in
            keys.client.publicKey.rawRepresentation.withUnsafeBytes { client in
                ep_phone_link_start(server.bindMemory(to: UInt8.self).baseAddress,
                                    client.bindMemory(to: UInt8.self).baseAddress) == 1
            }
        }
        return ready ? nil : .wireGuardHelper
    }

    static func disconnect() {
        queue.async {
            if TunnelConfig.provider != .wireGuard { ep_phone_link_stop() }
        }
    }
}

/// UI coordination only. Regular persistence is restricted to a current,
/// authenticated, explicitly regular check. Recovery survives process death.
@MainActor
final class ConnectionMethods: ObservableObject {
    static let shared = ConnectionMethods()
    @Published private(set) var active = TunnelConfig.provider
    @Published private(set) var lastVerification: (SetupConfiguration, Date)?
    var revision: UUID { TunnelConfig.methods.revision }

    @discardableResult func select(_ method: DevelopmentProvider) -> Bool {
        guard TunnelConfig.methods.select(method) else { return false }
        changed()
        return true
    }

    @discardableResult func beginCellular() -> Bool {
        guard TunnelConfig.provider == .localDevVPN else { return false }
        return select(.localDevVPN)
    }

    func cancelSelection(_ revision: UUID) {
        TunnelConfig.methods.cancelSelection(revision: revision)
        if active != TunnelConfig.provider { changed() }
    }

    @discardableResult func verified(_ configuration: SetupConfiguration, revision: UUID) -> Bool {
        guard TunnelConfig.methods.verifyRegular(configuration.provider, revision: revision) else { return false }
        active = TunnelConfig.provider
        lastVerification = (configuration, Date())
        return true
    }

    func captureForRecovery(_ original: DevelopmentProvider? = nil) {
        TunnelConfig.methods.captureForRecovery(original)
        active = TunnelConfig.provider
        lastVerification = nil
    }
    func finishRecovery() {
        TunnelConfig.methods.finishRecovery()
        changed()
    }
    func reset() { finishRecovery() }
    func invalidateCheck() { if lastVerification != nil { lastVerification = nil } }
    private func changed() {
        active = TunnelConfig.provider
        lastVerification = nil
        if active != .wireGuard { PhoneLink.disconnect() }
    }
}
