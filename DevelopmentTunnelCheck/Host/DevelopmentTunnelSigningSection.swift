import Foundation
import NetworkExtension
import SwiftUI

@MainActor
struct DevelopmentTunnelSigningSection: View {
    let canStart: () -> Bool
    @ObservedObject var controller: DevelopmentTunnelController
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var connection: SetupConnectionModel
    var inChecklist = false
    @State private var confirmStart = false
    @State private var confirmLocal = false
    @State private var checkWhenReady = false

    // A lost connection must be recoverable before a pending Stop can clear.
    // During a session, reconnect the selected provider only. Never switch it.
    private var reconnect: Bool {
        (session.hasSession || session.clearUnconfirmed) && !session.isBusy && TunnelConfig.provider == .builtIn
    }
    private var canConnect: Bool { canStart() || reconnect }
    private var busy: Bool {
        controller.activity != .idle || connection.nativeCheckOutstanding ||
            DevelopmentTunnelController.installedProvider == nil
    }
    private var activeElsewhere: Bool {
        !controller.isInUse && LocalDevVPN.hasActiveIPv4Tunnel
    }
    private var verified: Bool {
        controller.localReady && TunnelConfig.provider == .builtIn &&
        connection.canFinish(pairing: pairing, session: session)
    }
    private func beginLocalCheck() {
        guard canStart(), scenePhase == .active, pairing.hasPairingFile,
              connection.wifiAvailable == true, controller.localReady, !busy else { return }
        checkWhenReady = false
        connection.startBuiltInCheck(pairing: pairing, session: session)
    }

    var body: some View {
        List {
            localSection
            signingSection
        }
        .onAppear {
            controller.refresh()
            if !inChecklist { connection.startMonitoring() }
        }
        .onDisappear {
            checkWhenReady = false
            if inChecklist { connection.cancelCheck() }
            else { connection.leftForeground() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                controller.refresh()
                if !inChecklist { connection.startMonitoring() }
                if checkWhenReady { beginLocalCheck() }
            } else if !inChecklist && phase == .background {
                connection.leftForeground()
            }
        }
        .onChange(of: controller.localReady) { _, ready in
            if ready && checkWhenReady { beginLocalCheck() }
        }
        .onChange(of: controller.activity) { _, state in
            if state == .idle && checkWhenReady { beginLocalCheck() }
        }
        .onChange(of: connection.wifiAvailable) { _, _ in
            if checkWhenReady { beginLocalCheck() }
        }
        .onChange(of: pairing.revision) { _, _ in connection.pairingDidChange() }
    }

    private var localSection: some View {
        Section {
            LabeledContent("Elsepin VPN", value: controller.statusText)
                .accessibilityIdentifier("developmentTunnel.systemStatus")
            if let detail = controller.detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            if controller.activity == .starting {
                Button("Cancel connection") {
                    checkWhenReady = false
                    controller.disconnect()
                }.elsepinRowAction()
            } else if controller.canDisconnect {
                if controller.localReady {
                    if reconnect {
                        Text("Reconnected. Return to the map to retry Stop if needed.")
                    } else if verified {
                        Label("Paired service verified", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if connection.checking {
                        Button("Cancel check") { connection.cancelCheck() }.elsepinRowAction()
                    } else if !pairing.hasPairingFile {
                        Text("Pair this iPhone in the setup checklist, then return to verify the connection.")
                    } else if connection.wifiAvailable != true {
                        Text("Join Wi-Fi to verify the paired service.")
                    } else {
                        Button("Check and use Elsepin VPN", action: beginLocalCheck)
                            .elsepinRowAction().disabled(!canStart() || busy)
                            .accessibilityIdentifier("developmentTunnel.verifyLocal")
                    }
                    if let issue = connection.issue {
                        Text(issue.title).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button("Disconnect") {
                    checkWhenReady = false
                    controller.disconnect()
                }.elsepinRowAction().disabled(!canStart() || busy)
            } else if !controller.isInUse {
                Button(reconnect ? "Reconnect Elsepin VPN" : "Connect Elsepin VPN") { confirmLocal = true }
                    .elsepinRowAction().disabled(!canConnect || busy || activeElsewhere)
                    .accessibilityIdentifier("developmentTunnel.connectLocal")
            }
        } header: {
            Text("This iPhone · Experimental")
        } footer: {
            if reconnect {
                Text("Reconnecting keeps your current session and provider.")
            } else if !canStart() {
                Text("Stop the active session before changing connections.")
            } else if activeElsewhere {
                Text("Disconnect your other VPN before starting Elsepin VPN.")
            } else {
                Text("The local tunnel uses this iPhone only. Elsepin switches to it after the paired service responds. Checking leaves your location unchanged.")
            }
        }.elsepinSettingsRows()
        .alert("Connect Elsepin VPN?", isPresented: $confirmLocal) {
            Button(reconnect ? "Reconnect" : "Connect and check") {
                guard canConnect, !controller.isInUse, !activeElsewhere else { return }
                checkWhenReady = !reconnect
                controller.connect(local: true) { canConnect && !LocalDevVPN.hasActiveIPv4Tunnel }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("iOS may ask to add a VPN and switch off another one. This experimental connection stays on until disconnected. Local routing may be unavailable on your iOS version.")
        }
    }

    private var signingSection: some View {
        Section {
            LabeledContent("VPN extension", value: DevelopmentTunnelController.installedProvider == nil ? "Missing" : "Installed")
            if !controller.isInUse {
                Button("Connect for one minute") { confirmStart = true }.elsepinRowAction()
                    .disabled(!canStart() || busy || activeElsewhere)
                    .accessibilityIdentifier("developmentTunnel.connect")
            }
            if controller.hasConfiguration {
                Button("Remove test configuration") { controller.removeConfiguration() }.elsepinRowAction(destructive: true)
                    .disabled(busy || controller.isInUse || !canStart())
            }
        } header: {
            Text("Signing check")
        } footer: {
            Text("The optional one-minute check tests whether iOS can run the signed extension. It ends automatically and carries no traffic.")
        }
        .elsepinSettingsRows()
        .alert("Connect Elsepin’s test VPN?", isPresented: $confirmStart) {
            Button("Connect test VPN") {
                checkWhenReady = false
                controller.connect { canStart() && !LocalDevVPN.hasActiveIPv4Tunnel }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("iOS may ask to add a VPN or switch off another one. The test ends after one minute.")
        }
    }
}
