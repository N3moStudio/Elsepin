import Foundation

/// The paired iPhone's two TCP endpoints share one local /32 route.
enum LocalPhonePackets {
    static let client = "10.77.43.2"
    static let service = "10.77.43.1"
    static let mtu = 1280

    private static let addresses = Data([10, 77, 43, 2, 10, 77, 43, 1])
    private static let servicePort = 49152

    /// Both halves originate on the phone, so the input IP addresses stay
    /// the same and the TCP service port switches sides for a response.
    static func reply(to packet: Data) -> Data? {
        guard (40...mtu).contains(packet.count) else { return nil }
        let start = packet.startIndex
        func word(_ offset: Int) -> Int {
            Int(packet[start + offset]) << 8 | Int(packet[start + offset + 1])
        }

        // Require a complete unfragmented IPv4 packet without IP options.
        guard packet[start] == 0x45, word(2) == packet.count,
              word(6) & 0xbfff == 0, packet[start + 9] == 6,
              packet[(start + 12)..<(start + 20)] == addresses else { return nil }
        let tcpHeader = Int(packet[start + 32] >> 4) * 4
        guard tcpHeader >= 20, 20 + tcpHeader <= packet.count else { return nil }

        let source = word(20)
        let destination = word(22)
        guard source == servicePort || destination == servicePort else { return nil }
        let clientPort = source == servicePort ? destination : source
        guard clientPort >= 16000, clientPort != servicePort else { return nil }

        // Only the last octets differ. Swapping the two addresses preserves
        // the IPv4 and TCP pseudo-header sums, including any TCP options.
        var reply = packet
        reply.swapAt(start + 15, start + 19)
        return reply
    }
}
