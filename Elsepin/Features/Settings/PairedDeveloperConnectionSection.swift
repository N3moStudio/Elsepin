import SwiftUI

struct PairedDeveloperConnectionSection: View {
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject private var methods = ConnectionMethods.shared
    private var provider: String { methods.active.rawValue }
    @ObservedObject var connection: SetupConnectionModel

    private var selected: Bool { provider == DevelopmentProvider.directWiFi.rawValue }
    private var sessionBlocked: Bool { session.hasSession || session.isBusy || !session.canChangeTunnelAddress }

    private var prerequisite: String? {
        if session.clearUnconfirmed { return SetupIssue.pendingClear.setupAction }
        if sessionBlocked { return "Stop the active session first." }
        if !pairing.hasPairingFile { return "Pair in Settings → Connection." }
        return connection.directWiFiBlockReason
    }

    private var serviceStatus: String {
        if let prerequisite { return prerequisite }
        switch connection.lifecycle.state {
        case .idle: return "Unchecked"
        case .checking: return "Checking…"
        case .verified: return "Paired service reached"
        case .failed(.directWiFiUnavailable): return "No reply over Wi-Fi"
        case .failed(.pairingRejected): return "Pairing failed"
        case .failed(.serviceUnavailable): return "Developer service unavailable"
        case .failed(let issue): return issue.title
        }
    }

    private func detail(for issue: SetupIssue) -> String {
        switch issue {
        case .pairingRejected: return "The endpoint answered, but the paired tunnel handshake failed."
        case .serviceUnavailable: return "The paired endpoint answered, but the developer service did not open."
        default: return issue.detail
        }
    }

    var body: some View {
        Section {
            LabeledContent("Teleport uses", value: provider)
                .accessibilityValue(provider)
                .accessibilityIdentifier("developmentTunnel.teleportPath")
            LabeledContent("Direct Wi-Fi", value: serviceStatus)
                .accessibilityValue(serviceStatus)
                .accessibilityIdentifier("developmentTunnel.service")
            if connection.checking {
                Button("Cancel check") { connection.cancelCheck() }.buttonStyle(ElsepinActionStyle(kind: .row))
            } else {
                Button(selected ? "Check direct Wi-Fi again" : "Check and use direct Wi-Fi") {
                    guard prerequisite == nil else { return }
                    connection.startDirectWiFiCheck(pairing: pairing, session: session)
                }
                .buttonStyle(ElsepinActionStyle(kind: .row))
                .disabled(prerequisite != nil || connection.nativeCheckOutstanding)
                .accessibilityIdentifier("developmentTunnel.checkService")
            }
            if selected {
                Button("Use LocalDevVPN for Teleport") {
                    guard !sessionBlocked, !connection.nativeCheckOutstanding else { return }
                    guard methods.select(.localDevVPN) else { return }
                    connection.transportDidChange()
                }.buttonStyle(ElsepinActionStyle(kind: .row)).disabled(sessionBlocked || connection.nativeCheckOutstanding)
            }
            if let issue = connection.issue {
                DisclosureGroup("Technical details") {
                    Text(detail(for: issue)).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Direct Wi-Fi (Experimental)")
        } footer: {
            if connection.directWiFiBlock == .wifiAddressUnavailable && pairing.hasPairingFile && !sessionBlocked {
                Text(SetupIssue.wifiAddressUnavailable.setupAction)
            } else if prerequisite == nil {
                if connection.issue == .directWiFiUnavailable {
                    Text("This iPhone may require a VPN. Try LocalDevVPN or WireGuard.")
                } else if connection.issue == .serviceUnavailable || connection.issue == .developerHandshakeFailed {
                    Text("Check Developer Mode in iPhone Settings.")
                } else if connection.issue == .pairingRejected {
                    Text("Check the saved pairing in Settings → Connection → Manage pairing.")
                } else if case .verified = connection.lifecycle.state, selected {
                    Text("No location was sent. Return to the map and tap Teleport.")
                } else {
                    Text("Turn off any VPN. Elsepin checks only this iPhone without moving it. A successful check selects direct Wi-Fi for Teleport and Stop.")
                }
            }
        }
        .elsepinSettingsRows()
        .onChange(of: pairing.revision) { _, _ in connection.pairingDidChange() }
        .onChange(of: sessionBlocked) { _, blocked in if blocked { connection.transportDidChange() } }
    }
}
