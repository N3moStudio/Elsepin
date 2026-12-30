import SwiftUI
import UIKit

/// The user runs their own shortcuts. A return can request a connection
/// check, but cannot establish a session, send a location or select a VPN.
struct CellularConnectionView: View {
    @ObservedObject var connection: SetupConnectionModel
    let useSavedPairing: Bool
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var privacy: AppPrivacyController
    @EnvironmentObject private var reset: AppResetController
    @ObservedObject private var demo = DevModeController.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage(CellularHandoff.recoveryKey, store: .standard) private var checkData = false
    @State private var confirmation: CellularHandoff.Action?
    @State private var phase = Phase.idle
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @State private var simulatedCancel = true
    #endif

    private enum Phase: Equatable {
        case idle, waiting(CellularHandoff), returned(CellularHandoff)
        case interrupted, unavailable, noTunnel, checking, restored

        var handoff: CellularHandoff? {
            switch self {
            case .waiting(let request), .returned(let request): return request
            default: return nil
            }
        }
    }

    private var foreground: Bool { scenePhase == .active && privacy.canOpenContent }
    private var blockedReason: String? {
        if demo.enabled || demo.switching || reset.isResetting { return "Return to your personal setup first." }
        if session.hasSession || session.clearUnconfirmed || session.restoredRouteAwaitingConnection ||
            session.preparingRecovery || session.isBusy || !session.canChangeTunnelAddress {
            return "Finish your session and confirm Stop before changing VPNs."
        }
        if !useSavedPairing || !pairing.hasPairingFile { return "Pair this iPhone first." }
        if TunnelConfig.provider != .localDevVPN || TunnelConfig.targetIP.isEmpty { return "Select LocalDevVPN first." }
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        if DevelopmentTunnelController.shared.isInUse { return "Disconnect Elsepin VPN first." }
        #endif
        if connection.checking || connection.nativeCheckOutstanding ||
            LocationEngine.setupCheckIsRunning || PairOnDeviceService.nativeWorkOutstanding {
            return "Wait for the current check to finish."
        }
        return nil
    }

    private var context: CellularHandoff.Context {
        .init(pairing: pairing.revision, workspace: AppDataWorkspace.shared.context.generation,
              generation: session.commandGeneration, address: TunnelConfig.targetIP)
    }
    // A successful clear request can precede the first fresh iPhone fix.
    private var awaitingClearFix: Bool { session.clearWasAccepted && session.postClearFix != .device }
    private var canStart: Bool { foreground && phase.handoff == nil && blockedReason == nil }
    private var returned: CellularHandoff? {
        guard foreground, case .returned(let request) = phase else { return nil }
        return request
    }

    private var message: String? {
        switch phase {
        case .idle: return checkData ? "Check Cellular Data" : blockedReason
        case .waiting: return "Waiting for Shortcuts…"
        case .returned: return "Checking LocalDevVPN…"
        case .interrupted: return "Check Cellular Data"
        case .unavailable: return "Couldn’t open Shortcuts"
        case .noTunnel: return "LocalDevVPN not detected"
        case .restored: return "Check your VPN"
        case .checking:
            if connection.checking { return connection.didRetry ? "Retrying…" : "Checking connection…" }
            if connection.tunnelDetected && connection.canFinish(pairing: pairing, session: session) {
                return "Connection verified"
            }
            return connection.issue?.title ?? "Check the connection again."
        }
    }

    var body: some View {
        List {
            Section {
                if let message {
                    Text(message).accessibilityIdentifier("cellular.status")
                }
                if phase.handoff != nil {
                    Button("Stop waiting") { phase = .interrupted }.elsepinRowAction()
                } else {
                    Button("Connect over cellular") { confirmation = .connect }
                        .elsepinRowAction().accessibilityIdentifier("cellular.connect").disabled(!canStart)
                    Button("Return to my VPN") { confirmation = .restore }
                        .elsepinRowAction().accessibilityIdentifier("cellular.restore")
                        .disabled(!canStart || awaitingClearFix)
                    if checkData {
                        Button("I checked Cellular Data", action: acknowledgeDataReminder)
                            .elsepinRowAction().accessibilityIdentifier("cellular.checked-data")
                            .accessibilityHint("Dismisses the reminder without checking the connection.")
                    }
                }
            } header: {
                Text("Experimental")
            } footer: {
                if checkData {
                    Text("Open Settings → Cellular and make sure Cellular Data is on.")
                } else if awaitingClearFix {
                    Text("Wait for a fresh iPhone location to confirm Stop before restoring your VPN.")
                } else if phase == .restored {
                    Text("Check that LocalDevVPN is off. Turn your usual VPN back on if needed.")
                } else if phase == .noTunnel {
                    Text("Open LocalDevVPN, connect, then check the connection in setup.")
                } else {
                    Text("Start with Cellular Data on. Keep LocalDevVPN connected until Elsepin confirms Stop.")
                }
            }.elsepinSettingsRows()
            Section {
                NavigationLink {
                    CellularShortcutSetup()
                } label: {
                    Label("Set up shortcuts", systemImage: "square.stack.3d.up")
                }
                .accessibilityIdentifier("cellular.instructions")
            } footer: {
                Text("Set up both shortcuts once. They can change Cellular Data and your VPN.")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Cellular").navigationBarTitleDisplayMode(.inline)
        .alert(confirmation == .connect ? "Run Elsepin Cellular?" : "Run Elsepin Restore?",
               isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
               presenting: confirmation) { action in
            Button("Continue") { start(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action == .connect
                 ? "This shortcut briefly turns off cellular data, starts LocalDevVPN and turns data back on. If interrupted, turn data back on in Settings."
                 : "This shortcut turns cellular data on and disconnects LocalDevVPN. It can restore your usual VPN if you set that up.")
        }
        .onOpenURL(perform: receive)
        .task(id: phase.handoff?.id) {
            guard let request = phase.handoff else { return }
            do { try await Task.sleep(for: .seconds(CellularHandoff.lifetime)) } catch { return }
            if phase.handoff == request { phase = .interrupted }
        }
        .task(id: returned) {
            if let request = returned { await verifyReturn(request) }
        }
        .onDisappear {
            if phase.handoff != nil { phase = .interrupted }
            if phase == .checking && connection.checking { connection.cancelCheck() }
        }
    }

    private func start(_ action: CellularHandoff.Action) {
        guard canStart, action != .restore || !awaitingClearFix else { return }
        let request = CellularHandoff(action: action, context: context)
        guard let url = request.url else { phase = .unavailable; return }
        connection.transportDidChange()
        phase = .waiting(request)
        let previousReminder = checkData
        checkData = true
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.cellularHandoff {
            let key = simulatedCancel ? "x-cancel" : "x-success"
            simulatedCancel = false
            if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == key })?.value,
               let callback = URL(string: value) { receive(callback) }
            return
        }
        #endif
        openURL(url) { accepted in
            guard !accepted, phase == .waiting(request) else { return }
            checkData = previousReminder
            phase = .unavailable
        }
    }

    private func acknowledgeDataReminder() {
        guard phase.handoff == nil else { return }
        checkData = false
        if phase == .interrupted { phase = .idle }
    }

    private func receive(_ url: URL) {
        guard case .waiting(let request) = phase, let result = request.outcome(for: url) else { return }
        phase = result == .success ? .returned(request) : .interrupted
    }

    // A URL may arrive before the scene activates or the user unlocks Elsepin.
    // Give the VPN interface a few seconds to appear. Wi-Fi alone cannot pass.
    private func verifyReturn(_ request: CellularHandoff) async {
        for attempt in 0...10 {
            guard !Task.isCancelled, returned == request else { return }
            guard blockedReason == nil, request.context == context, !request.expired() else {
                phase = .interrupted
                return
            }
            connection.refreshTunnel()
            if request.action == .restore {
                checkData = false
                phase = .restored
                return
            }
            if connection.tunnelDetected {
                checkData = false
                phase = .checking
                connection.startCheck(pairing: pairing, session: session)
                return
            }
            if attempt < 10 {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
        phase = .noTunnel
    }
}

private struct CellularShortcutSetup: View {
    @Environment(\.openURL) private var openURL
    @State private var copied: CellularHandoff.Action?
    @State private var createFailed = false

    var body: some View {
        List {
            Section {
                recipe(.connect, steps: "Set Cellular Data off.\nOpen the link below with Open URLs.\nWait 2 seconds.\nSet Cellular Data on.")
            } header: {
                Text("In Shortcuts, use these exact names")
            } footer: {
                Text("If your usual VPN reconnects automatically, first turn off On Demand and disconnect that VPN.")
            }.elsepinSettingsRows()
            Section {
                recipe(.restore, steps: "Set Cellular Data on.\nOpen the link below with Open URLs.\nWait 2 seconds.")
            } footer: {
                Text("To bring back your usual VPN, add Set VPN as the last action and turn On Demand back on for that VPN.")
            }.elsepinSettingsRows()
            Section {
                Button("Create a shortcut") {
                    guard let url = URL(string: "shortcuts://create-shortcut") else { return }
                    openURL(url) { createFailed = !$0 }
                }.elsepinRowAction().accessibilityIdentifier("cellular.create")
                if createFailed { Text("Open Shortcuts and tap + to start.") }
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Shortcut setup").navigationBarTitleDisplayMode(.inline)
    }

    private func recipe(_ action: CellularHandoff.Action, steps: String) -> some View {
        let link = "localdevvpn://\(action == .connect ? "enable" : "disable")?scheme=shortcuts"
        return VStack(alignment: .leading, spacing: 8) {
            Text(action.name).font(.headline).textSelection(.enabled)
            Text(steps).fixedSize(horizontal: false, vertical: true)
            Text(link).font(.footnote.monospaced()).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                UIPasteboard.general.setItems([["public.utf8-plain-text": link]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                copied = action
            } label: {
                Label(copied == action ? "Link copied" : "Copy link", systemImage: copied == action ? "checkmark" : "doc.on.doc")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(copied == action ? "Link copied" : "Copy link for \(action.name)")
        }
    }
}
