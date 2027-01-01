import Foundation
#if canImport(Darwin)
import Darwin

/// A bounded TCP round trip to the configured local developer endpoint. Unlike
/// a VPN icon/interface hint, success means that endpoint accepted a connection.
/// It does NOT prove simulation or what Find My/Life360 reports. Engine queue only.
enum DeveloperTunnelProbe {
    static func reaches(_ ip: String, port: UInt16 = 49152, provider: DevelopmentProvider = .localDevVPN) -> Bool {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        guard ip.withCString({ inet_pton(AF_INET, $0, &address.sin_addr) }) == 1 else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return false }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        // WireGuard may need its first handshake and a TCP retransmission.
        // Keep the shorter deadline on paths that do not need a new peer.
        let timeout: Int32 = provider == .wireGuard ? 2_750 : 750
        guard poll(&descriptor, 1, timeout) > 0 else { return false }
        var socketError: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &length) == 0 && socketError == 0
    }
}
#endif

#if canImport(Glibc)
import Glibc
#endif

/// A route hint for the LocalDevVPN status row only. Pairing and the developer
/// service still require their own checks. See Locus 1.0.3 (MIT), bd0c1c3.
enum LocalVPNRoute {
    /// LocalDevVPN can display its peer as an IPv4 host route, e.g. 10.7.0.1/32.
    /// Leave malformed input invalid so it cannot silently select another host.
    static func endpoint(_ input: String) -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let slash = value.firstIndex(of: "/") else { return value }
        let prefix = value[value.index(after: slash)...]
        guard let bits = UInt8(prefix), bits <= 32, String(bits) == prefix else { return value }
        let host = String(value[..<slash])
        return address(host) != nil ? host : value
    }

    private static func address(_ host: String) -> in_addr? {
        var result = in_addr()
        guard !host.utf8.contains(0),
              host.withCString({ inet_pton(AF_INET, $0, &result) }) == 1,
              result.s_addr != 0 else { return nil }
        return result
    }

    /// Current helpers can give the VPN a different subnet from the peer.
    /// Prefer the actual source selected for the peer. Fall back to old
    /// address matching only when the OS provides no usable route hint.
    static func matches(peer: String, vpnAddresses: [String],
                        source: (String) -> String? = sourceAddress) -> Bool {
        guard !vpnAddresses.isEmpty, let remote = address(peer) else { return false }
        if let selected = source(peer) { return vpnAddresses.contains(selected) }
        let subnet = UInt32(bigEndian: remote.s_addr) >> 8
        return vpnAddresses.contains { candidate in
            guard let local = address(candidate) else { return false }
            return UInt32(bigEndian: local.s_addr) >> 8 == subnet
        }
    }

    /// LocalDevVPN currently assigns 10.7.1.1 for the 10.7.0.1 peer.
    /// During startup the interface can appear before iOS selects a source.
    /// Never substitute this hint for a known conflicting route or a probe.
    static func localInterface(peer: String, vpnAddresses: [String],
                               source: (String) -> String? = sourceAddress) -> Bool {
        guard peer == DevelopmentProvider.loopbackIP else {
            return matches(peer: peer, vpnAddresses: vpnAddresses, source: source)
        }
        guard !vpnAddresses.isEmpty else { return false }
        if let selected = source(peer) {
            return selected.hasPrefix("10.7.") && address(selected) != nil && vpnAddresses.contains(selected)
        }
        return vpnAddresses.contains { $0.hasPrefix("10.7.") && address($0) != nil }
    }

    /// A stale profile may leave its interface present while another VPN
    /// handles this destination. A missing OS hint is inconclusive.
    static func wireGuardActive(addresses: [String], source: (String) -> String? = sourceAddress) -> Bool {
        guard addresses.contains(DevelopmentProvider.clientIP) else { return false }
        guard let selected = source(DevelopmentProvider.deviceIP) else { return true }
        return selected == DevelopmentProvider.clientIP
    }

    /// An unbound UDP socket selects a local address without sending a packet.
    /// No DNS lookup, pairing data or ongoing background listener is involved.
    static func sourceAddress(for peer: String) -> String? {
        guard let destination = address(peer) else { return nil }
        var socketAddress = sockaddr_in()
        #if canImport(Darwin)
        socketAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        #else
        let fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #endif
        guard fd >= 0 else { return nil }
        defer { _ = close(fd) }
        socketAddress.sin_family = sa_family_t(AF_INET)
        socketAddress.sin_port = UInt16(49152).bigEndian
        socketAddress.sin_addr = destination
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafePointer(to: &socketAddress) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) }
        }
        guard result == 0 else { return nil }

        var local = sockaddr_in()
        var length = size
        let status = withUnsafeMutablePointer(to: &local) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard status == 0, local.sin_family == sa_family_t(AF_INET), local.sin_addr.s_addr != 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &local.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buffer)
    }
}
