import Darwin
import Foundation
import UIKit

enum LocalDevVPN {
    static let appStoreURL = URL(string: "https://apps.apple.com/us/app/localdevvpn/id6755608044")!
    static let detectURL = URL(string: "localdevvpn://")!

    /// Starts the tunnel, then returns to Elsepin via `shift://`.
    static let enableURL = URL(string: "localdevvpn://enable?scheme=shift")!

    static var isInstalled: Bool {
        UIApplication.shared.canOpenURL(detectURL)
    }

    /// These are bootstrap prerequisites only. A matching interface is never
    /// evidence of a working paired service or needed to reuse a live handle.
    static var hasWireGuardAddress: Bool { ipv4InterfaceAddresses().contains(DevelopmentProvider.clientIP) }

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

    static var hasMatchingInterface: Bool {
        switch TunnelConfig.provider {
        case .directWiFi: return false
        case .builtIn: return hasBuiltInAddress
        case .wireGuard: return hasWireGuardAddress
        case .localDevVPN:
            return LocalVPNRoute.matches(peer: TunnelConfig.externalIP,
                                         vpnAddresses: ipv4InterfaceAddresses(includeOtherVPNs: true))
        }
    }

    static func openInstalled() {
        UIApplication.shared.open(enableURL)
    }

    static func openAppStore() {
        UIApplication.shared.open(appStoreURL)
    }

    /// Open LocalDevVPN to connect if installed; otherwise App Store.
    static func openOrInstall() {
        if isInstalled {
            openInstalled()
        } else {
            openAppStore()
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
