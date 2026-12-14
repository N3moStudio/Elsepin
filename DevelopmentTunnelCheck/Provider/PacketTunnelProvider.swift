import Foundation
import NetworkExtension

/// Private, opt-in iPhone experiment. No default route, upstream server, DNS,
/// general-purpose forwarding, payload logging or automatic VPN startup.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label: "com.n3mostudio.shift.tunnelcheck.lifecycle")
    private var currentAttempt: UUID?
    private var ready = false
    private var localService = false
    private var expiry: DispatchWorkItem?

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let raw = options?["attempt"] as? String, let attempt = UUID(uuidString: raw),
              let configuration = protocolConfiguration as? NETunnelProviderProtocol,
              configuration.providerConfiguration?["purpose"] as? String == SigningCheckReceipt.purpose,
              let mode = options?["mode"] as? String, mode == "local" || mode == "test" else {
            completionHandler(NSError(domain: SigningCheckReceipt.purpose, code: 2))
            return
        }
        queue.async {
            guard self.currentAttempt == nil else {
                completionHandler(NSError(domain: SigningCheckReceipt.purpose, code: 3))
                return
            }
            self.currentAttempt = attempt
            self.localService = mode == "local"
            if let receipt = SigningCheckReceipt.url {
                try? Data(attempt.uuidString.utf8).write(to: receipt, options: .atomic)
            }
            let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
            if self.localService {
                let single = "255.255.255.255"
                let ipv4 = NEIPv4Settings(addresses: [LocalPhonePackets.client], subnetMasks: [single])
                ipv4.includedRoutes = [NEIPv4Route(destinationAddress: LocalPhonePackets.service, subnetMask: single)]
                settings.ipv4Settings = ipv4
                settings.mtu = 1280
            }
            self.setTunnelNetworkSettings(settings) { error in
                self.queue.async {
                    guard self.currentAttempt == attempt else {
                        completionHandler(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
                        return
                    }
                    if let error {
                        self.reset()
                        completionHandler(error)
                        return
                    }
                    self.ready = true
                    if self.localService {
                        self.read(attempt)
                    } else {
                        let expiry = DispatchWorkItem { [weak self] in
                            guard let self, self.currentAttempt == attempt else { return }
                            self.reset()
                            self.cancelTunnelWithError(nil)
                        }
                        self.expiry = expiry
                        self.queue.asyncAfter(deadline: .now() + 60, execute: expiry)
                    }
                    completionHandler(nil)
                }
            }
        }
    }

    /// A fresh response proves which mode the running extension actually entered.
    /// It cannot attest to pairing or to a location command.
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        queue.async {
            guard self.ready, let attempt = self.currentAttempt, messageData.count == 36,
                  UUID(uuidString: String(decoding: messageData, as: UTF8.self)) != nil else {
                completionHandler?(nil)
                return
            }
            let mode = self.localService ? "local" : "test"
            completionHandler?(messageData + Data("|\(attempt.uuidString)|\(mode)".utf8))
        }
    }

    private func read(_ attempt: UUID) {
        packetFlow.readPackets { [weak self] packets, families in
            guard let self else { return }
            self.queue.async {
                guard self.currentAttempt == attempt, self.ready, self.localService else { return }
                var replies: [Data] = []
                for (packet, family) in zip(packets, families) where family.int32Value == AF_INET {
                    if let reply = LocalPhonePackets.reply(to: packet) { replies.append(reply) }
                }
                if !replies.isEmpty {
                    let protocols = Array(repeating: NSNumber(value: AF_INET), count: replies.count)
                    guard self.packetFlow.writePackets(replies, withProtocols: protocols) else {
                        self.reset()
                        self.cancelTunnelWithError(NSError(domain: SigningCheckReceipt.purpose, code: 4))
                        return
                    }
                }
                self.read(attempt)
            }
        }
    }

    private func reset() {
        expiry?.cancel()
        expiry = nil
        currentAttempt = nil
        ready = false
        localService = false
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async {
            self.reset()
            completionHandler()
        }
    }
}
