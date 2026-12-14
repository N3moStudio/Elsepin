import XCTest
@testable import SessionPresentation
#if canImport(Darwin)
import Darwin
#endif

final class ConnectionProbeTests: XCTestCase {
    func testShorterCadenceExpiresCachedProbeAtSelectedBoundary() {
        for seconds in 3...15 {
            let lifetime = Double(min(seconds, 10))
            XCTAssertFalse(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "a", previousEndpoint: "a",
                checkedAt: 100, now: 100 + lifetime - 0.01, interval: Double(seconds)))
            XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "a", previousEndpoint: "a",
                checkedAt: 100, now: 100 + lifetime, interval: Double(seconds)))
        }
    }

    func testInvalidTimingNeverReusesConnectionEvidence() {
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "a", previousEndpoint: "a",
            checkedAt: 100, now: .nan))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "a", previousEndpoint: "a",
            checkedAt: 100, now: 101, interval: .infinity))
    }

    func testOnlyContinuousCommandsReuseRecentSameEndpointEvidence() {
        XCTAssertFalse(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "10.7.0.1", previousEndpoint: "10.7.0.1", checkedAt: 100, now: 101))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: true, endpoint: "10.7.0.1", previousEndpoint: "10.7.0.1", checkedAt: 100, now: 101))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "10.7.0.2", previousEndpoint: "10.7.0.1", checkedAt: 100, now: 101))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "10.7.0.1", previousEndpoint: "10.7.0.1", checkedAt: 100, now: 110))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "10.7.0.1", previousEndpoint: "10.7.0.1", checkedAt: 100, now: 99))
        XCTAssertTrue(ConnectionProbePolicy.needsProbe(explicit: false, endpoint: "10.7.0.1", previousEndpoint: nil, checkedAt: nil, now: 101))
    }
    #if canImport(Darwin)
    func testProbeRequiresActualListeningEndpoint() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(listener, 0)
        guard listener >= 0 else { return }
        var open = true
        defer { if open { close(listener) } }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(listener, 1), 0)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &size) }
        }
        XCTAssertEqual(named, 0)
        let port = UInt16(bigEndian: address.sin_port)
        XCTAssertTrue(DeveloperTunnelProbe.reaches("127.0.0.1", port: port))
        close(listener); open = false
        let start = Date()
        XCTAssertFalse(DeveloperTunnelProbe.reaches("127.0.0.1", port: port))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertFalse(DeveloperTunnelProbe.reaches("invalid address", port: port))
    }
    #endif
}

final class LocalVPNRouteTests: XCTestCase {
    func testCurrentTunnelUsesDifferentClientAndPeerSubnets() {
        let peer = LocalVPNRoute.endpoint(" 10.7.0.1/32\n")
        XCTAssertEqual(peer, "10.7.0.1")
        XCTAssertTrue(LocalVPNRoute.matches(peer: peer, vpnAddresses: ["10.7.1.1"]) { target in
            XCTAssertEqual(target, "10.7.0.1")
            return "10.7.1.1"
        })
    }

    func testLegacyFallbackIsLimitedToMatchingSubnet() {
        for ip in ["10.7.0.1", "10.7.0.2"] {
            XCTAssertTrue(LocalVPNRoute.matches(peer: "10.7.0.1", vpnAddresses: [ip]) { _ in nil })
        }
        XCTAssertFalse(LocalVPNRoute.matches(peer: "10.7.0.1", vpnAddresses: ["10.7.1.1"]) { _ in nil })
        XCTAssertFalse(LocalVPNRoute.matches(peer: "10.7.0.1", vpnAddresses: ["10.7.0.bad"]) { _ in nil })
    }

    func testKnownNonVPNRouteOverridesAnOldMatchingSubnet() {
        XCTAssertFalse(LocalVPNRoute.matches(peer: "10.7.0.1", vpnAddresses: ["10.7.0.2"]) { _ in "192.0.2.9" })
    }

    func testCustomPeerAndMultipleVPNs() {
        let host = LocalVPNRoute.endpoint("172.18.9.1/24")
        XCTAssertTrue(LocalVPNRoute.matches(peer: host, vpnAddresses: ["10.7.1.1", "172.23.1.1"]) { target in
            XCTAssertEqual(target, "172.18.9.1")
            return "172.23.1.1"
        })
    }

    func testNoSocketForMissingVPNOrInvalidHost() {
        XCTAssertFalse(LocalVPNRoute.matches(peer: "10.7.0.1", vpnAddresses: []) { _ in
            XCTFail("No VPN interface"); return nil
        })
        for bad in ["", "10.7.0.1/", "10.7.0.1/33", "10.7.0.1/32/0", "10.7.0.1/abc",
                    "10.7.0.999", "example.com/24", "0.0.0.0", "10.7.0.1\0bad"] {
            XCTAssertFalse(LocalVPNRoute.matches(peer: LocalVPNRoute.endpoint(bad), vpnAddresses: ["10.7.0.2"]) { _ in
                XCTFail("Invalid destination"); return nil
            })
        }
    }

    func testLocalSocketCanSelectLoopbackWithoutAService() {
        XCTAssertEqual(LocalVPNRoute.sourceAddress(for: "127.0.0.1"), "127.0.0.1")
        XCTAssertNil(LocalVPNRoute.sourceAddress(for: "invalid"))
    }
}
