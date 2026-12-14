import Foundation
import XCTest
@testable import SessionPresentation

final class LocalPhonePacketsTests: XCTestCase {
    func testBothDirectionsPreservePortsPayloadAndChecksums() throws {
        XCTAssertEqual(LocalPhonePackets.client, "10.77.43.2")
        XCTAssertEqual(LocalPhonePackets.service, "10.77.43.1")
        for returning in [false, true] {
            for size in [40, 45, 1280] {
                let original = packet(size: size, returning: returning)
                let reply = try XCTUnwrap(LocalPhonePackets.reply(to: original))
                XCTAssertEqual(reply.prefix(12), original.prefix(12))
                XCTAssertEqual(reply[12..<20], Data([10, 77, 43, 1, 10, 77, 43, 2]))
                XCTAssertEqual(reply.dropFirst(20), original.dropFirst(20))
                XCTAssertEqual(checksum(Array(reply.prefix(20))), 0)
                XCTAssertEqual(checksum(tcpBytes(reply)), 0)
                XCTAssertNil(LocalPhonePackets.reply(to: reply))
            }
        }
    }

    func testAcceptsTcpOptionsAndNonzeroDataStartIndex() throws {
        var frame = Data([0, 0, 0])
        frame.append(packet(size: 44, options: true))
        let input = frame.dropFirst(3)
        let output = try XCTUnwrap(LocalPhonePackets.reply(to: input))
        XCTAssertEqual(output.dropFirst(20), input.dropFirst(20))
        XCTAssertEqual(output.dropFirst(12).prefix(8), Data([10, 77, 43, 1, 10, 77, 43, 2]))
    }

    func testRequiresOneServicePortAndOneClientPortInEitherDirection() {
        for returning in [false, true] {
            for port in [0, 53, 443, 15999, 49152] {
                XCTAssertNil(LocalPhonePackets.reply(to: packet(returning: returning, clientPort: port)))
            }
            for port in [16000, 32768, 49151, 49153, 65535] {
                XCTAssertNotNil(LocalPhonePackets.reply(to: packet(returning: returning, clientPort: port)))
            }
            var otherService = packet(returning: returning)
            write(49153, to: &otherService, at: returning ? 20 : 22)
            XCTAssertNil(LocalPhonePackets.reply(to: otherService))
        }
    }

    func testRejectsWrongAddressesMalformedHeadersAndOversizePackets() {
        let valid = packet()
        for count in 0..<40 {
            XCTAssertNil(LocalPhonePackets.reply(to: valid.prefix(count)))
        }
        XCTAssertNil(LocalPhonePackets.reply(to: packet(size: 1281)))
        let invalid: [(Int, UInt8)] = [
            (0, 0x65), (0, 0x46), (2, 1), (3, 39), (3, 41), (6, 0x80),
            (6, 0x20), (7, 1), (9, 17), (9, 1), (32, 0x40), (32, 0x60)
        ]
        for (offset, value) in invalid {
            var packet = valid
            packet[offset] = value
            XCTAssertNil(LocalPhonePackets.reply(to: packet), "offset \(offset), value \(value)")
        }
        for offset in 12..<20 {
            var packet = valid
            packet[offset] ^= 1
            XCTAssertNil(LocalPhonePackets.reply(to: packet))
        }
    }

    private func packet(size: Int = 40, returning: Bool = false, clientPort: Int = 52100,
                        options: Bool = false) -> Data {
        var packet = Data(repeating: 0, count: size)
        packet[0] = 0x45
        write(size, to: &packet, at: 2)
        packet[6] = 0x40
        packet[8] = 64
        packet[9] = 6
        packet[12..<20] = Data([10, 77, 43, 2, 10, 77, 43, 1])
        write(returning ? 49152 : clientPort, to: &packet, at: 20)
        write(returning ? clientPort : 49152, to: &packet, at: 22)
        packet[32] = options ? 0x60 : 0x50
        packet[33] = options ? 0x02 : 0x10
        packet[34] = 0x40
        for offset in 40..<size { packet[offset] = UInt8(truncatingIfNeeded: offset) }
        if options { packet[40..<44] = Data([2, 4, 4, 216]) }
        let ipv4 = checksum(Array(packet.prefix(20)))
        let tcp = checksum(tcpBytes(packet))
        write(ipv4, to: &packet, at: 10)
        write(tcp, to: &packet, at: 36)
        return packet
    }

    private func write(_ value: Int, to bytes: inout Data, at offset: Int) {
        bytes[offset] = UInt8(value >> 8)
        bytes[offset + 1] = UInt8(value & 0xff)
    }

    private func tcpBytes(_ packet: Data) -> [UInt8] {
        let length = packet.count - 20
        var bytes = Array(packet[12..<20])
        bytes += [0, 6, UInt8(length >> 8), UInt8(length & 0xff)]
        bytes += packet.dropFirst(20)
        return bytes
    }

    private func checksum(_ bytes: [UInt8]) -> Int {
        var sum = 0
        for (index, byte) in bytes.enumerated() {
            sum += index.isMultiple(of: 2) ? Int(byte) << 8 : Int(byte)
        }
        while sum > 0xffff { sum = (sum & 0xffff) + (sum >> 16) }
        return ~sum & 0xffff
    }
}
