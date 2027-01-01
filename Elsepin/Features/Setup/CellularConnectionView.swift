import SwiftUI
import UIKit

/// Only a separately confirmed pin action may move the device. Shortcuts
/// cannot supply a target, service verification, or an instruction to move.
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
    private enum Intent: Equatable {
        case connect, restore, dataOnly, teleport(UUID)

        var title: String {
            switch self {
            case .connect: return "Run Elsepin Cellular?"
            case .restore: return "Run Elsepin Restore?"
            case .dataOnly: return "Turn cellular data back on?"
            case .teleport: return "Teleport to the selected pin?"
            }
        }
    }
    @State private var confirmation: Intent?
    @State private var confirmedPin: UUID?
    @State private var stage: CellularStage = .prepare
    @State private var restoreMessage: String?
    @State private var settingPin = false
    @State private var dataOnly = false
    @State private var phase = Phase.idle
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @State private var simulatedCancel = true
    #endif

    private enum Phase: Equatable {
        case idle, waiting(CellularHandoff), returned(CellularHandoff)
        case interrupted, unavailable, checking, restored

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
        case .returned:
            if settingPin { return "Waiting for iPhone…" }
            if connection.checking { return connection.didRetry ? "Retrying…" : "Checking connection…" }
            return "Checking LocalDevVPN…"
        case .interrupted: return checkData ? "Check Cellular Data" : "Connection check interrupted"
        case .unavailable: return "Couldn’t open Shortcuts"
        case .restored: return restoreMessage ?? "Check your VPN"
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
                if (session.hasSession || session.clearUnconfirmed) && !session.isStopping {
                    ConnectionSessionActions(idPrefix: "cellular")
                }
                if phase.handoff != nil {
                    Button("Stop waiting") { interrupt() }.elsepinRowAction()
                } else {
                    Button("Connect over cellular") { confirmation = .connect }
                        .elsepinRowAction().accessibilityIdentifier("cellular.connect").disabled(!canStart)
                    if session.pinIsPreview && session.pin != nil && !session.hasSession {
                        Button("Teleport over cellular") { confirmation = .teleport(session.pinSelectionID) }
                            .elsepinRowAction().accessibilityIdentifier("cellular.teleport").disabled(!canStart || awaitingClearFix)
                    }
                    Button("Return to my VPN") { confirmation = .restore }
                        .elsepinRowAction().accessibilityIdentifier("cellular.restore")
                        .disabled(!canStart || awaitingClearFix)
                    if checkData {
                        Button("Turn cellular data back on") { confirmation = .dataOnly }
                            .elsepinRowAction().accessibilityIdentifier("cellular.data-only")
                            .disabled(!foreground || reset.isResetting || demo.switching || demo.enabled)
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
                } else if session.cellularPinAccepted || session.clearUnconfirmed {
                    Text("Reconnect LocalDevVPN before Stop or Retry clear. A pin may still be active.")
                } else {
                    Text("Start with Cellular Data on. For routes, stay connected until Stop finishes.")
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
                Text("Use Elsepin Cellular Connect. The older two shortcuts use different steps.")
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Cellular").navigationBarTitleDisplayMode(.inline)
        .alert(confirmation?.title ?? "",
               isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
               presenting: confirmation) { action in
            Button("Continue") { start(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            switch action {
            case .dataOnly:
                Text("Ask Shortcuts to turn data on without changing VPNs or sending a location.")
            case .teleport:
                Text("Briefly turn off mobile data, verify LocalDevVPN, then send the selected pin once. Restore data and your configured VPN afterward. If interrupted, turn data on in Settings.")
            case .connect:
                Text("Briefly turn off mobile data and check LocalDevVPN. Turn data back on and keep the local tunnel for routes. If interrupted, turn data on in Settings.")
            case .restore:
                Text("Turn mobile data on, disconnect LocalDevVPN and restore your usual VPN if configured.")
            }
        }
        .onOpenURL(perform: receive)
        .onChange(of: session.hasSession) { wasActive, active in
            if wasActive && !active && phase == .restored {
                restoreMessage = nil
                phase = .idle
            }
        }
        .task(id: phase.handoff?.id) {
            guard let request = phase.handoff else { return }
            do { try await Task.sleep(for: .seconds(CellularHandoff.lifetime)) } catch { return }
            if phase.handoff == request { interrupt() }
        }
        .task(id: returned) {
            if let request = returned { await verifyReturn(request) }
        }
        .onDisappear {
            if phase.handoff != nil { interrupt() }
            if phase == .checking && connection.checking { connection.cancelCheck() }
        }
    }

    private func interrupt() {
        if connection.checking { connection.cancelCheck() }
        confirmedPin = nil
        settingPin = false
        phase = .interrupted
    }

    private func start(_ action: Intent) {
        guard foreground, phase.handoff == nil, !demo.enabled, !demo.switching, !reset.isResetting else { return }
        dataOnly = action == .dataOnly
        if dataOnly {
            guard checkData else { return }
        } else if !canStart || (action != .connect && awaitingClearFix) { return }
        confirmedPin = nil
        restoreMessage = nil
        settingPin = false
        if case .teleport(let id) = action {
            guard session.pinIsPreview, session.pinSelectionID == id, session.pin != nil else { return }
            confirmedPin = id
        }
        launch(dataOnly ? .data : (action == .restore ? .restore : .prepare))
    }

    private func launch(_ next: CellularStage) {
        let request = CellularHandoff(action: next.action, context: context)
        guard let url = next.url(for: request) else { phase = .unavailable; return }
        stage = next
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
        if result == .success { phase = .returned(request) }
        else { interrupt() }
    }

    private func stillCurrent(_ request: CellularHandoff) -> Bool {
        !Task.isCancelled && returned == request && !request.expired() && request.context == context
            && !demo.enabled && !demo.switching && !reset.isResetting
            && TunnelConfig.provider == .localDevVPN
    }

    private func verifyReturn(_ request: CellularHandoff) async {
        guard stillCurrent(request) else {
            if returned == request { interrupt() }
            return
        }
        if stage == .restore {
            checkData = false
            confirmedPin = nil
            phase = .restored
            return
        }
        if stage == .data {
            if dataOnly {
                // This callback cannot establish whether iOS enabled data.
                phase = .interrupted
                return
            }
            checkData = false
        }
        guard blockedReason == nil else { interrupt(); return }
        let deadline = ProcessInfo.processInfo.systemUptime + CellularStage.readinessWindow
        repeat {
            guard stillCurrent(request) else { break }
            connection.refreshTunnel()
            if connection.tunnelDetected { break }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        } while ProcessInfo.processInfo.systemUptime < deadline

        guard stillCurrent(request), blockedReason == nil else {
            if returned == request { interrupt() }
            return
        }
        guard connection.tunnelDetected else {
            restoreMessage = "LocalDevVPN not detected"
            launch(.restore)
            return
        }

        // A matching interface only permits the authenticated service check.
        // The existing connection model owns cancellation and the native deadline.
        let retryUntil = ProcessInfo.processInfo.systemUptime + CellularStage.readinessWindow
        repeat {
            guard stillCurrent(request), blockedReason == nil, connection.tunnelDetected else { break }
            connection.startCheck(pairing: pairing, session: session)
            while connection.checking && stillCurrent(request) {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard stillCurrent(request), CellularStage.transient(connection.issue),
                  blockedReason == nil, ProcessInfo.processInfo.systemUptime < retryUntil else { break }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            connection.refreshTunnel()
        } while ProcessInfo.processInfo.systemUptime < retryUntil
        guard stillCurrent(request) else {
            if returned == request { interrupt() }
            return
        }
        guard !session.hasSession, !session.clearUnconfirmed, !session.isBusy, !session.isStopping else {
            interrupt()
            return
        }
        let verified = connection.tunnelDetected && connection.canFinish(pairing: pairing, session: session)
        let pin = session.pinIsPreview ? session.pinSelectionID : nil
        switch stage.afterCheck(verified: verified, issue: connection.issue,
                                confirmedPin: confirmedPin, currentPin: pin) {
        case .sendPin:
            guard let selection = confirmedPin, let coordinate = session.pin, blockedReason == nil,
                  confirmedPin == session.pinSelectionID, session.pinIsPreview else {
                interrupt()
                return
            }
            // Consume the explicit action before dispatch. Never replay on re-entry.
            confirmedPin = nil
            settingPin = true
            guard session.sendCellularPin(selection, pairing: pairing) else {
                settingPin = false
                restoreMessage = "Couldn’t start Teleport"
                if session.hasSession || session.clearUnconfirmed { interrupt() } else { launch(.restore) }
                return
            }
            let ticket = session.commandGeneration
            while session.isBusy && returned == request && ticket == session.commandGeneration && !request.expired() {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled, returned == request else { return }
            settingPin = false
            guard !request.expired(), ticket == session.commandGeneration,
                  request.context.pairing == pairing.revision,
                  request.context.workspace == context.workspace, request.context.address == context.address,
                  !demo.enabled, !demo.switching, !reset.isResetting,
                  TunnelConfig.provider == .localDevVPN, session.journey == nil, !session.isStopping else {
                interrupt()
                return
            }
            guard session.cellularPinAccepted, !session.clearUnconfirmed,
                  session.simulated.map({ RoutePoint($0) }) == RoutePoint(coordinate) else {
                // Never replay a failed write. If it may have reached the phone,
                // return data only and keep the local tunnel available for Stop.
                restoreMessage = "Pin not confirmed. Check your VPN."
                dataOnly = session.hasSession || session.clearUnconfirmed
                launch(dataOnly ? .data : .restore)
                return
            }
            restoreMessage = "Pin accepted. Check your VPN."
            launch(.restore)
        case .restoreData:
            launch(.data)
        case .restoreVPN, .failed:
            guard !session.hasSession, !session.clearUnconfirmed else { interrupt(); return }
            restoreMessage = connection.issue?.title ?? "Connection changed. Try again."
            launch(.restore)
        case .verified:
            phase = .checking
        }
    }

}

private struct CellularShortcutSetup: View {
    @Environment(\.openURL) private var openURL
    @State private var copied: CellularHandoff.Action?
    @State private var createFailed = false

    var body: some View {
        List {
            Section {
                Text("Turn off Connect On Demand for LocalDevVPN in iPhone VPN settings. Name one shortcut Elsepin Cellular Connect. Use If with Shortcut Input as Text. Run only the matching branch, then finish to return to Elsepin.")
            } header: { Text("In Shortcuts") }.elsepinSettingsRows()
            Section {
                recipe(.connect, steps: "If input is phase1, disconnect your usual VPN if needed. Turn Cellular Data off, open this URL, then wait 2 seconds. Leave data off until Elsepin returns.")
            } header: { Text("phase1") }.elsepinSettingsRows()
            Section {
                Text("If input is restore_cellular, turn Cellular Data on. Leave LocalDevVPN connected.")
            } header: { Text("restore_cellular") }.elsepinSettingsRows()
            Section {
                recipe(.restore, steps: "If input is restore_vpn, turn Cellular Data on. Disconnect LocalDevVPN, open this URL and wait 2 seconds.")
            } header: { Text("restore_vpn") } footer: {
                Text("If you use another VPN, disable its On Demand setting before disconnecting it in phase1 and set it off again before disconnecting LocalDevVPN, then restore On Demand at the end of restore_vpn. Otherwise skip those actions. For unknown input, turn data on only.")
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
            Text(action == .connect ? "Start LocalDevVPN" : "Disconnect LocalDevVPN").font(.headline)
            Text(steps).fixedSize(horizontal: false, vertical: true)
            Text(link).font(.footnote.monospaced()).foregroundStyle(.primary)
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
