import SwiftUI
import UIKit

// Present above the List. Sections can be recycled when a status row
// changes, including while the new sheet is animating into view.
@MainActor final class ConnectionNavigation: ObservableObject {
    enum Sheet: Hashable, Identifiable {
        case methods(DevelopmentProvider?), cellular, manage
        var id: Self { self }
    }
    @Published var sheet: Sheet?
    @Published var doctor = false
    let connection = SetupConnectionModel()
}

struct ConnectionDestinations: ViewModifier {
    @ObservedObject var navigation: ConnectionNavigation
    var routePreview = false

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $navigation.doctor) { ConnectionDoctorView() }
            .sheet(item: $navigation.sheet, onDismiss: { navigation.connection.refreshTunnel() }) { destination in
                switch destination {
                case .methods(let initial):
                    MethodPicker(connection: navigation.connection, initial: initial, routePreview: routePreview)
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                case .cellular:
                    NavigationStack { SavedCellularSettings(routePreview: routePreview) }
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                case .manage:
                    ManagePairingSheet()
                }
            }
    }
}

private struct DoctorButton: View {
    let navigation: ConnectionNavigation
    var body: some View {
        Button { navigation.doctor = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "stethoscope")
                Text("Connection Doctor").minimumScaleFactor(0.9)
            }.frame(maxWidth: .infinity)
        }.accessibilityIdentifier("connection.doctor")
    }
}

struct ThisPhoneOverview: View {
    let navigation: ConnectionNavigation
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dynamicTypeSize) private var typeSize

    private var summary: String {
        if pairing.unreadable { return "Pairing needs attention" }
        if !pairing.hasPairingFile { return "No pairing saved" }
        return pairing.isPairingVerified ? "Pairing verified" : "Pairing file saved"
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 22) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15)
                            .fill(LinearGradient(colors: [.indigo, .blue.opacity(0.45), .cyan.opacity(0.3)],
                                                 startPoint: .topTrailing, endPoint: .bottomLeading))
                            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.primary, lineWidth: 2))
                        ElsepinMapIcon(selection: preferences.iconSelection, size: 31)
                        Capsule().fill(Color.black).frame(width: 21, height: 6).offset(y: -49)
                    }.frame(width: 57, height: 116).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("This iPhone").font(.title2.bold())
                        Text(session.statusTitle).font(.subheadline)
                        Label(summary, systemImage: pairing.isPairingVerified ? "checkmark.circle" : "key")
                            .font(.footnote).foregroundStyle(pairing.isPairingVerified ? Color.green : Color.secondary)
                    }
                }.padding(.leading, 10).fixedSize(horizontal: false, vertical: true)
                let layout = typeSize > .large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    DoctorButton(navigation: navigation)
                    Button { navigation.sheet = .manage } label: {
                        Label("Manage pairing", systemImage: "key").frame(maxWidth: .infinity)
                    }.accessibilityIdentifier("connection.managePairing")
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary, horizontalPadding: 6))
            }.padding(.vertical, 5)
                .background(alignment: .topLeading) {
                    RadialGradient(colors: [.blue.opacity(0.13), .clear], center: .topLeading,
                                   startRadius: 15, endRadius: 195).padding(-25)
                }
        }.elsepinSettingsRows()
    }
}

/// Shared by the ordinary Settings surface and the map's connection sheet.
/// Entry context affects explanatory copy only. It cannot authorize movement.
struct ConnectionMethodSection: View {
    let navigation: ConnectionNavigation
    var map: Bool
    var title: String? = nil
    init(navigation: ConnectionNavigation, map: Bool, title: String? = nil) {
        self.navigation = navigation
        self.map = map
        self.title = title
        self.connection = navigation.connection
    }
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var connection: SetupConnectionModel
    @ObservedObject private var methods = ConnectionMethods.shared
    @State private var launchFailed = false
    @State private var visible = false
    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    @ObservedObject private var builtIn = DevelopmentTunnelController.shared
    @State private var connectRequested = false
    @State private var stoppedWaiting = false
    #endif
    private var provider: DevelopmentProvider { methods.active }
    private var blocked: Bool {
        session.hasSession || session.clearUnconfirmed || session.clearVerificationPending ||
        session.isBusy || !session.canChangeTunnelAddress || session.isStopping
    }
    private var locked: Bool {
        blocked || connection.nativeCheckOutstanding || LocationEngine.setupCheckIsRunning ||
            PairOnDeviceService.nativeWorkOutstanding
    }
    private var verified: Bool {
        guard let (candidate, date) = methods.lastVerification, !blocked,
              candidate.provider == provider, candidate.pairingRevision == pairing.revision,
              candidate.tunnelAddress == TunnelConfig.targetIP, pairing.hasPairingFile,
              Date().timeIntervalSince(date) >= 0, Date().timeIntervalSince(date) < SetupReadiness.verificationLifetime
        else { return false }
        return provider == .builtIn ? TunnelConfig.builtInReady : connection.tunnelDetected
    }
    private var canOpen: Bool {
        guard !launchFailed else { return false }
        switch provider {
        case .localDevVPN: return LocalDevVPN.canLaunch
        case .clashMi: return UIApplication.shared.canOpenURL(URL(string: "clashmi://")!)
        default: return false
        }
    }
    private var hint: String {
        if verified { return "Your paired iPhone responded." }
        if let issue = connection.issue { return issue.setupAction }
        if provider == .localDevVPN && canOpen { return "Opening LocalDevVPN requests a connection." }
        if provider == .builtIn { return "Connect Elsepin VPN, then check this iPhone." }
        if provider == .directWiFi { return "Choose a connection method." }
        if connection.tunnelDetected { return "Tap Check connection to verify this iPhone." }
        if provider == .localDevVPN { return "Open LocalDevVPN from your Home Screen and turn it on." }
        if !canOpen { return "Open \(provider.rawValue) from your Home Screen and turn on the Elsepin profile." }
        return "Turn on the Elsepin profile, then return here."
    }

    var body: some View {
        Group {
            if map {
                Section {
                    HStack(alignment: .top, spacing: 13) {
                        ProviderIcon(method: provider)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verified ? "Connection verified" : (title ?? "Not connected")).font(.headline)
                            Text(hint).elsepinSupportingText()
                        }
                    }
                }.listRowBackground(Color.clear)
            }
            Section {
                if provider == .builtIn && !TunnelConfig.builtInAvailable {
                    Text("Elsepin VPN unavailable").font(.headline)
                    Text("This installation doesn’t support Elsepin VPN. Choose another way to connect.")
                    Button("Choose another method") { presentPicker() }.disabled(locked)
                } else {
                    methodButton
                    VStack(spacing: 12) {
                        ConnectionReadings(connection: connection, provider: provider, verified: verified)
                        if provider == .builtIn {
                            builtInControls
                        } else if provider.external {
                            externalControls
                        }
                        if !map, let issue = connection.issue, !blocked {
                            Text(issue.setupAction).elsepinSupportingText(.footnote)
                        }
                    }.padding(.vertical, 4)
                }
            } header: {
                if !map { SettingsSectionHeading("Connection method") }
            }.elsepinSettingsRows()
            .onAppear {
                visible = true
                if scene == .active { connection.startMonitoring() }
                #if ELSEPIN_TUNNEL_SIGNING_CHECK
                builtIn.refresh()
                #endif
            }
            .onDisappear { visible = false; connection.stopMonitoring() }
            .onChange(of: scene) { _, next in
                if next == .active && visible { connection.startMonitoring() }
                if next == .background { connection.leftForeground(); methods.invalidateCheck() }
            }
            .onChange(of: provider) { _, _ in launchFailed = false; connection.refreshTunnel() }
            .onChange(of: pairing.revision) { _, _ in connection.pairingDidChange(); methods.invalidateCheck() }
            .onChange(of: connection.tunnelDetected) { _, detected in if !detected { methods.invalidateCheck() } }
            .task(id: methods.lastVerification?.1) {
                guard let date = methods.lastVerification?.1 else { return }
                let delay = max(0, SetupReadiness.verificationLifetime - Date().timeIntervalSince(date))
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                if methods.lastVerification?.1 == date { methods.invalidateCheck() }
            }

            if map {
                Section {
                    let layout = typeSize > .large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        DoctorButton(navigation: navigation)
                        if provider == .localDevVPN { cellularLink }
                    }.buttonStyle(ElsepinActionStyle(kind: .secondary, horizontalPadding: 6))
                    if !pairing.hasPairingFile || connection.issue == .pairingRejected {
                        Button("Manage pairing") { navigation.sheet = .manage }.accessibilityIdentifier("connection.managePairing")
                    }
                }.listRowBackground(Color.clear)
            } else if provider == .localDevVPN {
                Section { cellularLink }.elsepinSettingsRows()
            }
        }
    }

    private func presentPicker(setup: Bool = false) {
        guard !locked else { return }
        navigation.sheet = .methods(setup ? provider : nil)
    }

    private var methodButton: some View {
        Button { presentPicker() } label: {
            HStack {
                if map { Text("Method").foregroundStyle(.secondary); Spacer() }
                ProviderIcon(method: provider)
                Text(provider == .directWiFi ? "Choose method" : provider.rawValue)
                    .font(.body.weight(.semibold)).foregroundStyle(map ? Color.accentColor : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if provider == .builtIn { Text("Experimental").font(.caption).foregroundStyle(.teal) }
                if !map { Spacer() }
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }
        }.buttonStyle(ElsepinActionStyle(kind: .row)).disabled(locked)
            .accessibilityIdentifier("connection.method")
    }

    private var cellularLink: some View {
        Button { navigation.sheet = .cellular } label: {
            HStack {
                Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 2) {
                    if map { Text("Experimental").font(.caption).foregroundStyle(.blue) }
                    Text(map ? "Cellular" : "Cellular (Experimental)")
                    if !map { Text("Uses LocalDevVPN").elsepinSupportingText(.footnote) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !map { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary) }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityIdentifier("connection.cellular")
    }

    @ViewBuilder private var externalControls: some View {
        if !blocked {
            let includeOpen = map && canOpen
            ProviderActionRow(paired: includeOpen && !typeSize.isAccessibilitySize) {
                if includeOpen {
                    Button {
                        if provider == .localDevVPN { LocalDevVPN.open { launchFailed = true } }
                        else { UIApplication.shared.open(URL(string: "clashmi://")!) { if !$0 { launchFailed = true } } }
                    } label: {
                        HStack(spacing: 3) {
                            Text(provider.rawValue)
                            Image(systemName: "arrow.up.right")
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .secondary, horizontalPadding: 4))
                    .accessibilityLabel("Open \(provider.rawValue)").disabled(locked)
                }
                RegularCheckButton(connection: connection, disabled: locked)
            }
            if connection.checking {
                Button("Stop waiting") { connection.cancelCheck() }.frame(minHeight: 44)
            }
            if !map {
                Button("Set up \(provider.rawValue)") { presentPicker(setup: true) }
                    .buttonStyle(.borderless).frame(minHeight: 44).disabled(locked)
                    .accessibilityIdentifier("connection.setup")
            }
        } else if provider == .localDevVPN, !session.isBusy, !session.isStopping,
                  session.clearUnconfirmed || session.status.isDropped {
            LocalDevVPNControlRow()
        }
    }

    @ViewBuilder private var builtInControls: some View {
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        let reconnect = !session.isBusy && !session.isStopping && !session.clearVerificationPending &&
            (session.clearUnconfirmed || session.status.isDropped)
        if builtIn.activity == .starting && stoppedWaiting {
            Text("Elsepin VPN may still connect. Check its status here or in Settings.").elsepinSupportingText()
        } else if builtIn.activity == .starting || connection.checking {
            HStack {
                ProgressView()
                Text(connection.checking ? "Checking iPhone…" : "Connecting…")
            }.frame(minHeight: 48)
            Button("Stop waiting") {
                connectRequested = false
                connection.cancelCheck()
                stoppedWaiting = true
            }
        } else if builtIn.isInUse {
            if !verified && !blocked { RegularCheckButton(connection: connection, disabled: locked || !builtIn.localReady) }
            if let detail = builtIn.detail, !builtIn.localReady { Text(detail).elsepinSupportingText() }
            Button {
                methods.invalidateCheck()
                builtIn.disconnect()
            } label: {
                Label("Disconnect", systemImage: "power").frame(maxWidth: .infinity)
            }.buttonStyle(ElsepinActionStyle(kind: .secondary)).disabled(locked)
        } else if !blocked || reconnect {
            Button {
                guard !LocalDevVPN.hasActiveIPv4Tunnel else { return }
                stoppedWaiting = false
                connectRequested = !reconnect
                builtIn.connect(local: true) {
                    TunnelConfig.provider == .builtIn && !session.isBusy && !session.isStopping &&
                        !LocalDevVPN.hasActiveIPv4Tunnel && (reconnect || !session.hasSession)
                }
            } label: {
                Text(reconnect ? "Reconnect" : (builtIn.detail == nil ? "Connect" : "Try again"))
                    .frame(maxWidth: .infinity)
            }.buttonStyle(ElsepinActionStyle()).disabled((locked && !reconnect) || builtIn.activity != .idle || LocalDevVPN.hasActiveIPv4Tunnel)
            if LocalDevVPN.hasActiveIPv4Tunnel {
                Text("Disconnect the other VPN before connecting.").elsepinSupportingText()
            } else if let detail = builtIn.detail { Text(detail).elsepinSupportingText() }
            else { Text("The first time, iOS will ask to add a VPN configuration.").elsepinSupportingText() }
        }
        Color.clear.frame(height: 0)
            .onChange(of: builtIn.localReady) { _, _ in checkBuiltInIfReady() }
            .onChange(of: connection.wifiAvailable) { _, _ in checkBuiltInIfReady() }
            .onChange(of: scene) { _, _ in checkBuiltInIfReady() }
        #endif
    }

    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    private func checkBuiltInIfReady() {
        guard visible, connectRequested, !blocked, scene == .active, builtIn.localReady,
              connection.wifiAvailable == true, pairing.hasPairingFile else { return }
        connectRequested = false
        connection.startRegularCheck(pairing: pairing, session: session)
    }
    #endif
}

struct ProviderIcon: View {
    let method: DevelopmentProvider
    var body: some View {
        let shade: Color = method == .builtIn ? .teal : method == .clashMi ? .purple : .blue
        Image(systemName: method == .clashMi ? "globe" : method == .wireGuard ? "shield.lefthalf.filled" : "checkmark.shield")
            .foregroundStyle(shade).frame(width: 34, height: 34)
            .background(shade.opacity(0.1), in: RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
    }
}

struct RegularCheckButton: View {
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject var connection: SetupConnectionModel
    var disabled: Bool
    var body: some View {
        Button {
            guard !disabled else { return }
            connection.startRegularCheck(pairing: pairing, session: session)
        } label: {
            Label(connection.checking ? "Checking…" : (connection.issue == nil ? "Check connection" : "Try again"),
                  systemImage: "waveform.path.ecg").frame(maxWidth: .infinity)
        }.buttonStyle(ElsepinActionStyle(immediatePress: true, horizontalPadding: 5))
            .disabled(disabled).accessibilityIdentifier("connection.check")
    }
}

struct ConnectionReadings: View {
    @ObservedObject var connection: SetupConnectionModel
    let provider: DevelopmentProvider
    let verified: Bool
    private var vpn: String {
        if provider == .builtIn {
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            let controller = DevelopmentTunnelController.shared
            if controller.localReady { return "Connected" }
            if controller.isInUse { return controller.statusText }
            #endif
            return "Off"
        }
        return connection.tunnelDetected ? "Detected" : "Not detected"
    }
    private var phone: String {
        if connection.checking { return "Checking…" }
        if verified { return "Verified" }
        switch connection.issue {
        case .pairingRejected: return "Pairing rejected"
        case .timedOut, .serviceUnavailable, .developerHandshakeFailed: return "No response"
        default: return "Not checked"
        }
    }
    var body: some View {
        VStack(spacing: 9) {
            LabeledContent("VPN", value: vpn).accessibilityElement(children: .ignore)
                .accessibilityLabel("VPN").accessibilityValue(vpn).accessibilityIdentifier("connection.transport")
            LabeledContent("iPhone check", value: phone).accessibilityElement(children: .ignore)
                .accessibilityLabel("iPhone check").accessibilityValue(phone).accessibilityIdentifier("connection.phoneCheck")
        }.font(.subheadline)
    }
}

/// Normal-width map actions use the approved 1:1.8 split. Grow vertically
/// rather than compressing long provider names or accessibility sizes.
private struct ProviderActionRow: Layout {
    let paired: Bool
    private func widths(_ width: CGFloat, _ count: Int) -> [CGFloat] {
        guard count == 2 && paired else { return Array(repeating: width, count: count) }
        let usable = max(0, width - 9), first = (usable / 2.8).rounded()
        return [first, usable - first]
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let sizes = zip(subviews, widths(width, subviews.count)).map { view, w in
            view.sizeThatFits(.init(width: w, height: nil)).height
        }
        return CGSize(width: width, height: paired ? (sizes.max() ?? 0) : sizes.reduce(0,+) + (sizes.count > 1 ? 9 : 0))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var point = bounds.origin
        for (view, width) in zip(subviews, widths(bounds.width, subviews.count)) {
            let size = ProposedViewSize(width: width, height: paired ? bounds.height : nil)
            view.place(at: point, anchor: .topLeading, proposal: size)
            if paired { point.x += width + 9 } else { point.y += view.sizeThatFits(size).height + 9 }
        }
    }
}
