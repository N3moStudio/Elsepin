import Darwin
import Foundation
import UIKit

enum LocalDevVPN {
    // A sideloaded helper may not register a URL scheme. This only controls
    // the shortcut for launching it, never availability of the local tunnel.
    private static let enableURL = URL(string: "localdevvpn://enable?scheme=shift")!

    @MainActor static var canLaunch: Bool { UIApplication.shared.canOpenURL(enableURL) }

    @MainActor static func open(onFailure: @escaping () -> Void) {
        UIApplication.shared.open(enableURL, options: [:]) { opened in
            if !opened { onFailure() }
        }
    }

    /// These are bootstrap prerequisites only. A matching interface is never
    /// evidence of a working paired service or needed to reuse a live handle.
    static var hasWireGuardAddress: Bool { LocalVPNRoute.wireGuardActive(addresses: ipv4InterfaceAddresses()) }

    static var hasBuiltInAddress: Bool { ipv4InterfaceAddresses().contains(DevelopmentProvider.builtInClientIP) }

    /// Best-effort conflict check for direct Wi-Fi. iOS does not expose
    /// another app's VPN configuration. Look across providers, independent
    /// of the selection that is still in effect while a check is running.
    static var hasActiveIPv4Tunnel: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.directWiFiTest { return false }
        #endif
        return !ipv4InterfaceAddresses(includeOtherVPNs: true).isEmpty
    }

    static var hasClashRoute: Bool {
        let addresses = ipv4InterfaceAddresses(includeOtherVPNs: true)
        guard !addresses.isEmpty, let chosen = LocalVPNRoute.sourceAddress(for: DevelopmentProvider.loopbackIP) else { return false }
        return addresses.contains(chosen)
    }

    static var hasMatchingInterface: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.cellularHandoff && TunnelConfig.provider == .localDevVPN { return true }
        #endif
        switch TunnelConfig.provider {
        case .directWiFi: return false
        case .builtIn: return hasBuiltInAddress
        case .wireGuard: return hasWireGuardAddress
        case .clashMi: return hasClashRoute
        case .localDevVPN:
            return LocalVPNRoute.localInterface(peer: TunnelConfig.externalIP,
                                         vpnAddresses: ipv4InterfaceAddresses(includeOtherVPNs: true))
        }
    }

    private static func ipv4InterfaceAddresses(includeOtherVPNs: Bool = false) -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var results: [String] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let interface = current.pointee
            let name = String(cString: interface.ifa_name)
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
               interface.ifa_flags & UInt32(IFF_UP) != 0,
               name.hasPrefix("utun") || (includeOtherVPNs && (name.hasPrefix("ipsec") || name.hasPrefix("ppp"))) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let nameLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                if getnameinfo(
                    address,
                    nameLen,
                    &host,
                    socklen_t(host.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    results.append(String(cString: host))
                }
            }
            ptr = interface.ifa_next
        }
        return results
    }
}

extension LocalDevVPNDownload {
    /// GitHub handles sign-in and delivery of the ZIP in the browser.
    static func currentArtifact() async throws -> URL? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        func fetch(_ path: String) async throws -> Data {
            let url = URL(string: "https://api.github.com/repos/jkcoxson/LocalDevVPN/actions/" + path)!
            let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 6))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
        let runs = try await fetch("workflows/build.yml/runs?branch=main&event=push&status=success&per_page=1")
        guard let run = try runID(runs) else { return nil }
        let files = try await fetch("runs/\(run)/artifacts")
        return try downloadURL(runID: run, artifacts: files)
    }
}
