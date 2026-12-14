import SwiftUI
import NetworkExtension

#if !targetEnvironment(simulator) || ELSEPIN_UI_TESTING
#error("Only the isolated, non-mocked simulator job may compile the probe.")
#endif

@main
struct VPNProbeApp: App {
    var body: some Scene {
        WindowGroup { ProbeView() }
    }
}

struct ProbeView: View {
    @State private var log = ""
    @State private var started = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Elsepin VPN", systemImage: "network").font(.title.bold())
            Text("iOS Simulator  ·  Activation test").foregroundStyle(.secondary)
            Text(log).font(.callout.monospaced())
            Divider()
            Text("This check uses iOS Network Extension. No pairing file or location command is involved.")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding(24).task { await run() }
    }

    private func record(_ message: String) {
        log += message + "\n"
        let url = URL.documentsDirectory.appendingPathComponent("probe.txt")
        try? log.write(to: url, atomically: true, encoding: .utf8)
    }

    // A separate host records the exact OS error at each stage. Uses the real
    // provider, production bundle discovery and the same protocol as the app.
    @MainActor private func run() async {
        guard !started, ProcessInfo.processInfo.arguments.contains("--probe-disposable-simulator") else { return }
        started = true
        guard let identifier = DevelopmentTunnelController.installedProvider else {
            record("RESULT missing-extension")
            return
        }
        record("Found embedded provider")
        var stage = "Read VPN settings"
        let manager = NETunnelProviderManager()
        var saved = false
        do {
            record(stage)
            let existing = try await NETunnelProviderManager.loadAllFromPreferences()
            guard existing.isEmpty else {
                record("RESULT unexpected-configuration")
                return
            }
            let config = NETunnelProviderProtocol()
            config.providerBundleIdentifier = identifier
            config.providerConfiguration = ["purpose": SigningCheckReceipt.purpose]
            config.serverAddress = "This iPhone"
            manager.protocolConfiguration = config
            manager.localizedDescription = "Elsepin · Simulator test"
            manager.isEnabled = true
            stage = "Save configuration"
            record(stage)
            try await manager.saveToPreferences()
            saved = true
            stage = "Reload configuration"
            record(stage)
            try await manager.loadFromPreferences()
            guard let session = manager.connection as? NETunnelProviderSession else {
                record("RESULT no-session")
                try? await manager.removeFromPreferences()
                return
            }
            stage = "Start tunnel"
            record(stage)
            let attempt = UUID().uuidString
            try session.startTunnel(options: ["attempt": attempt as NSString, "mode": "local" as NSString])
            for _ in 0..<80 {
                if session.status == .connected { break }
                try await Task.sleep(for: .milliseconds(250))
            }
            if session.status == .connected {
                stage = "Verify provider response"
                record(stage)
                let nonce = UUID().uuidString
                let answer: Data? = try await withCheckedThrowingContinuation { continuation in
                    do {
                        try session.sendProviderMessage(Data(nonce.utf8)) { continuation.resume(returning: $0) }
                    } catch { continuation.resume(throwing: error) }
                }
                let good = answer == Data("\(nonce)|\(attempt)|local".utf8) && session.status == .connected
                record(good ? "RESULT provider-verified" : "RESULT invalid-response")
            } else {
                record("Status \(session.status.rawValue)")
                record("RESULT not-connected")
            }
        } catch {
            let failure = error as NSError
            record("\(failure.domain) (\(failure.code))")
            record("RESULT blocked at \(stage)")
        }
        if saved {
            manager.connection.stopVPNTunnel()
            try? await manager.removeFromPreferences()
        }
    }
}
