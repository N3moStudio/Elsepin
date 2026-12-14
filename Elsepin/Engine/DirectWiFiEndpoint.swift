import Darwin
import Foundation
import Network

enum DirectWiFiEndpoint {
    static var selectedInterface: String? {
        guard TunnelConfig.provider == .directWiFi else { return nil }
        return UserDefaults.standard.string(forKey: DevelopmentProvider.directInterfaceKey)
    }

    static func interface(on path: NWPath) -> String? {
        guard path.status == .satisfied, path.usesInterfaceType(.wifi) else { return nil }
        return path.availableInterfaces.first(where: { $0.type == .wifi })?.name
    }

    /// Recheck the interface type even after a relaunch. Only used on an engine
    /// queue for a fresh service, never for a live handle or on the UI thread.
    static func isCurrentWiFi(_ name: String?) -> Bool {
        guard let name else { return false }
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        let ready = DispatchSemaphore(value: 0)
        monitor.pathUpdateHandler = { _ in ready.signal() }
        monitor.start(queue: .global(qos: .userInitiated))
        defer { monitor.cancel() }
        return ready.wait(timeout: .now() + 1) == .success && interface(on: monitor.currentPath) == name
    }

    /// The interface name comes from the satisfied Wi-Fi NWPath. Resolve only
    /// an IPv4 address the OS currently assigns to that local interface.
    static func address(on name: String?) -> String? {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.directWiFiTest && name == "fixture-wifi" { return "192.0.2.40" }
        #endif
        guard let name, !name.isEmpty else { return nil }
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return nil }
        defer { freeifaddrs(first) }
        var entry: UnsafeMutablePointer<ifaddrs>? = first
        while let current = entry {
            let item = current.pointee
            entry = item.ifa_next
            guard String(cString: item.ifa_name) == name,
                  item.ifa_flags & UInt32(IFF_UP) != 0, item.ifa_flags & UInt32(IFF_RUNNING) != 0,
                  item.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let addr = item.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let value = String(cString: host)
                guard value != "0.0.0.0", !value.hasPrefix("127.") else { continue }
                return value
            }
        }
        return nil
    }
}
