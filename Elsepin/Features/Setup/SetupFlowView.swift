import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One connection checklist. Verification still uses a temporary handshake;
/// simplifying the presentation never skips prerequisites or sends a location.
struct SetupFlowView: View {
    typealias Step = SetupStage
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.elsepinVisualStyle) private var style
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var connection = SetupConnectionModel()
    @StateObject private var pairingHost = PairOnDeviceService()
    @State private var showImporter = false
    @ObservedObject private var methods = ConnectionMethods.shared
    private var provider: String { methods.active.rawValue }
    @State private var showWireGuard = false
    @State private var showClashMi = false
    @State private var showLocalDevVPN = false
    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    @State private var showLocal = false
    @ObservedObject private var localVPN = DevelopmentTunnelController.shared
    private var localVPNBusy: Bool { localVPN.isInUse }
    #else
    private var localVPNBusy: Bool { false }
    #endif
    @State private var importHelp: String?
    @State private var wantsNewPairing = false
    @State private var pairingOptionsExpanded: Bool
    let isReview: Bool
    var onFinished: () -> Void
    var onSkip: (() -> Void)?

    init(initialStep: Step = .wifi, isReview: Bool = false, onFinished: @escaping () -> Void, onSkip: (() -> Void)? = nil) {
        _pairingOptionsExpanded = State(initialValue: initialStep == .pairing)
        self.isReview = isReview
        self.onFinished = onFinished
        self.onSkip = onSkip
    }

    private var supportsOnDevicePairing: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.welcomePairing { return true }
        #endif
        if #available(iOS 27.0, *) { return true }
        return false
    }
    private var setupBlocked: Bool { session.hasSession || session.isBusy || session.clearUnconfirmed || session.clearVerificationPending }
    private var changingProviderBlocked: Bool {
        setupBlocked || connection.checking || connection.nativeCheckOutstanding || pairingHost.isBusy
    }
    private var verified: Bool { !needsPairing && connection.canFinish(pairing: pairing, session: session) }
    private var needsPairing: Bool { !pairing.hasPairingFile || wantsNewPairing }
    private var pairingFailed: Bool {
        if case .failed = pairingHost.phase { return true }
        return false
    }
    private var requiresWiFi: Bool { needsPairing || !connection.canTrySavedPairing }
    private var wifiStatus: String {
        guard let available = connection.wifiAvailable else { return "Checking…" }
        return available ? "Connected" : "Not connected"
    }

    private var vpnStatus: String {
        if verified { return "Verified" }
        if connection.tunnelDetected { return "Tunnel detected" }
        return "Needs connection"
    }

    private func checkLocalVPN() {
        guard !changingProviderBlocked, !localVPNBusy, !needsPairing,
              provider == DevelopmentProvider.localDevVPN.rawValue else { return }
        connection.startRegularCheck(pairing: pairing, session: session)
    }

    private var directStatus: String {
        if needsPairing { return "Pair first to try without a VPN" }
        if let reason = connection.directWiFiBlockReason { return reason }
        if provider == DevelopmentProvider.directWiFi.rawValue {
            return verified ? "Verified" : "Tap to check again"
        }
        return "Check this iPhone without a VPN"
    }

    @ViewBuilder private var onPhoneOptions: some View {
        Button {
            connection.startDirectWiFiCheck(pairing: pairing, session: session)
        } label: {
            connectionRow("Direct Wi-Fi", status: directStatus, symbol: "iphone.radiowaves.left.and.right",
                          complete: verified && provider == DevelopmentProvider.directWiFi.rawValue)
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityIdentifier("setup.directWiFi")
        .disabled(changingProviderBlocked || needsPairing || !connection.directWiFiReady)
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        rowDivider
        Button { showLocal = true } label: {
            connectionRow("Built-in VPN", status: provider == DevelopmentProvider.builtIn.rawValue ? vpnStatus : "Try Elsepin VPN on this iPhone",
                          symbol: "lock.shield", complete: verified && provider == DevelopmentProvider.builtIn.rawValue,
                          disclosure: true)
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityIdentifier("setup.builtIn")
        .disabled(changingProviderBlocked)
        .sheet(isPresented: $showLocal, onDismiss: { connection.refreshTunnel() }) {
            NavigationStack {
                DevelopmentTunnelSigningSection(canStart: {
                    !setupBlocked && session.canChangeTunnelAddress
                }, controller: localVPN, connection: connection, inChecklist: true)
                .elsepinSettingsScreen().navigationTitle("Built-in VPN").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showLocal = false } } }
            }
        }
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                setupHeading

                VStack(spacing: 0) {
                    connectionRow("Wi-Fi", status: wifiStatus, symbol: "wifi",
                                  complete: connection.wifiAvailable == true)
                    rowDivider
                    if DevelopmentProvider.showsDirectWiFi(selected: provider) {
                        onPhoneOptions
                        rowDivider
                    }
                    Button { showLocalDevVPN = true } label: {
                        connectionRow("LocalDevVPN",
                            status: provider == DevelopmentProvider.localDevVPN.rawValue ? vpnStatus : "Set up LocalDevVPN",
                            symbol: "lock.shield", complete: verified && provider == DevelopmentProvider.localDevVPN.rawValue,
                            disclosure: true)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("setup.localDevVPN")
                    .disabled(changingProviderBlocked || localVPNBusy)
                    rowDivider
                    Button { showWireGuard = true } label: {
                        connectionRow("WireGuard",
                            status: provider == DevelopmentProvider.wireGuard.rawValue ? vpnStatus : "Optional local tunnel",
                            symbol: "shield.lefthalf.filled", complete: verified && provider == DevelopmentProvider.wireGuard.rawValue, disclosure: true)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("setup.wireguard")
                    .disabled(changingProviderBlocked || localVPNBusy)
                    rowDivider
                    Button { showClashMi = true } label: {
                        connectionRow("Clash Mi", status: provider == DevelopmentProvider.clashMi.rawValue ? vpnStatus : "Optional loopback profile",
                            symbol: "network", complete: verified && provider == DevelopmentProvider.clashMi.rawValue, disclosure: true)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("setup.clashMi")
                    .disabled(changingProviderBlocked || localVPNBusy)
                    rowDivider
                    connectionRow("iPhone pairing", status: pairing.unreadable ? "Unreadable" : (pairing.hasPairingFile ? "Saved" : "Not paired"),
                                  symbol: "iphone", complete: pairing.hasPairingFile)
                }
                .background(ElsepinPalette.color(.surface, style: style),
                            in: RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous))

                #if !ELSEPIN_TUNNEL_SIGNING_CHECK
                if provider == DevelopmentProvider.builtIn.rawValue {
                    Text("This edition has no built-in VPN. Choose an external VPN to continue.")
                        .elsepinSupportingText(.footnote)
                }
                #endif
                if session.clearUnconfirmed { issueCard(.pendingClear) }
                else if setupBlocked { issueCard(.activeSession) }
                else if requiresWiFi && connection.wifiAvailable == false { issueCard(.wifiRequired) }
                else if let issue = connection.issue { issueCard(issue) }

                if !setupBlocked {
                    if pairingHost.isBusy || pairingFailed { pairingProgress }
                    if let importHelp {
                        Label(importHelp, systemImage: "exclamationmark.circle")
                            .font(.subheadline).foregroundStyle(ElsepinTheme.statusWarn)
                    }
                    DisclosureGroup(isExpanded: $pairingOptionsExpanded) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Use an RPPairing file from idevice_pair.")
                                .elsepinSupportingText(.footnote).padding(.vertical, 6)
                            Button("Import pairing file") { showImporter = true }.elsepinRowAction()
                            Button("Paste pairing file") {
                                do { try pairing.importPairingFromClipboard(); importHelp = nil; wantsNewPairing = false }
                                catch { importHelp = error.localizedDescription }
                            }.elsepinRowAction()
                            if pairing.hasPairingFile && supportsOnDevicePairing {
                                Button("Pair again") {
                                    guard connection.wifiAvailable == true, !changingProviderBlocked else { return }
                                    wantsNewPairing = true
                                    pairingOptionsExpanded = false
                                    startPairing()
                                }.elsepinRowAction().disabled(connection.wifiAvailable != true || changingProviderBlocked)
                                if wantsNewPairing {
                                    Button("Use saved pairing") {
                                        pairingHost.resetToIdle()
                                        wantsNewPairing = false
                                    }.elsepinRowAction()
                                }
                            }
                        }
                    } label: { Text("Pairing options").frame(minHeight: 44) }
                    .disabled(pairingHost.isBusy || connection.checking || connection.nativeCheckOutstanding)
                }
            }
            .padding(24).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background { ElsepinCanvas() }.tint(ElsepinTheme.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) {
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                if ValidationFixture.welcomePairing {
                    if pairingHost.isBusy || connection.checking {
                        Button("Simulator demo · Next step") {
                            if connection.checking { LocationEngine.finishWelcomeCheck() }
                            else { pairingHost.advanceFixture(pairingStore: pairing) }
                        }
                        .font(.footnote.weight(.medium))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("setup.demo.next")
                    } else {
                        Text("Simulator demo · No device connection")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("setup.demo.label")
                    }
                }
                #endif
                footerAction.disabled(setupBlocked)
                if let onSkip {
                    Button {
                        connection.cancelCheck(); pairingHost.resetToIdle(); onSkip()
                    } label: {
                        Text(isReview ? "Close checklist" : "Set up later")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
            .background(ElsepinPalette.canvas)
        }
        .onAppear {
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            if TunnelConfig.provider == .builtIn { DevelopmentTunnelController.shared.refresh() }
            #endif
            if !SetupGate.isComplete { SetupGate.markInProgress() }
            if pairing.unreadable { pairingOptionsExpanded = true }
            if scenePhase == .active { connection.startMonitoring() }
        }
        .sheet(isPresented: $showLocalDevVPN, onDismiss: { connection.refreshTunnel() }) {
            LocalDevVPNSetupView(connection: connection, useSavedPairing: !needsPairing, showCellular: isReview,
                                 check: needsPairing || verified ? nil : checkLocalVPN)
        }
        .onDisappear { connection.stopMonitoring(); pairingHost.resetToIdle() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { connection.startMonitoring() }
            else if phase == .background { connection.leftForeground() }
        }
        .onChange(of: pairingHost.phase) { _, phase in
            if phase == .succeeded {
                wantsNewPairing = false; pairingOptionsExpanded = false
            }
        }
        .onChange(of: pairing.revision) { _, _ in connection.pairingDidChange() }
        .onChange(of: connection.issue) { _, issue in
            if issue == .pairingRejected || issue == .pairingRequired { pairingOptionsExpanded = true }
        }
        .onChange(of: setupBlocked) { _, blocked in
            if blocked { showImporter = false; connection.cancelCheck(); pairingHost.resetToIdle() }
        }
        .sheet(isPresented: $showClashMi, onDismiss: { connection.refreshTunnel() }) {
            ClashMiSetupView { connection.transportDidChange() }
        }
        .sheet(isPresented: $showWireGuard, onDismiss: { connection.refreshTunnel() }) {
            WireGuardSetupView { connection.transportDidChange() }
        }
        .sheet(isPresented: $showImporter) {
            PairingDocumentPicker(onPick: { url in
                showImporter = false
                guard !setupBlocked else { importHelp = "Stop your session before changing pairing."; return }
                do {
                    try pairing.importPairing(from: url)
                    importHelp = nil; wantsNewPairing = false; pairingOptionsExpanded = false
                } catch { importHelp = error.localizedDescription }
            }, onCancel: { showImporter = false }).ignoresSafeArea()
        }
    }

    @ViewBuilder private var setupHeading: some View {
        if style == .afterhours {
            VStack(spacing: 18) {
                ElsepinAppIconPreview(selection: preferences.iconSelection, size: 88)
                setupTitle.multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.vertical, 16)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if style == .glacier { ElsepinAppIconPreview(selection: preferences.iconSelection, size: 72) }
                setupTitle
                if style == .porcelain { ElsepinAppIconPreview(selection: preferences.iconSelection, size: 58) }
            }.padding(.vertical, 12)
        }
    }
    private var setupTitle: some View {
        VStack(alignment: style == .afterhours ? .center : .leading, spacing: 8) {
            Text(verified ? "Connection verified" : "Connect your iPhone")
                .elsepinTitle(.largeTitle).accessibilityAddTraits(.isHeader)
            if !setupBlocked && !verified && !needsPairing {
                Text("The connection check keeps your location in place.").elsepinSupportingText(.body)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    // Row leading inset + icon width + label gap aligns each rule with the text.
    private var rowDivider: some View { Divider().padding(.leading, 16 + 38 + 12) }

    private func connectionRow(_ title: String, status: String, symbol: String,
                               complete: Bool, disclosure: Bool = false) -> some View {
        HStack(spacing: 12) {
            ElsepinRowIcon(symbol: symbol)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(status).elsepinSupportingText()
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if complete {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(ElsepinTheme.accent).accessibilityHidden(true)
            }
            if disclosure {
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var pairingProgress: some View {
        switch pairingHost.phase {
        case .idle, .succeeded: EmptyView()
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle")
                .font(.subheadline).foregroundStyle(ElsepinTheme.statusWarn)
        case .stopping:
            ProgressView("Finishing the previous pairing attempt…")
        case .advertising:
            VStack(alignment: .leading, spacing: 10) {
                ProgressView("Waiting for iPhone Settings")
                if pairingHost.retryingPairing {
                    Text("Dismiss the error and tap Pair with Elsepin again in Developer Mode. The previous code expired.")
                        .elsepinSupportingText()
                } else {
                    Text("In Settings, open Privacy & Security › Developer Mode › Pair with Elsepin. Use your iPhone passcode only if asked for it.")
                        .elsepinSupportingText()
                }
                Text("Touch and hold the Dynamic Island for the code, or check the pairing notification or this screen.")
                    .elsepinSupportingText(.footnote)
            }
        case .deviceConnected: ProgressView("Preparing pairing code")
        case .awaitingPIN(let pin):
            VStack(alignment: .leading, spacing: 8) {
                Text("Use this when Settings asks for a pairing code").font(.headline)
                Text(pin).font(.system(.largeTitle, design: .monospaced, weight: .bold))
                    .monospacedDigit().tracking(4).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(ElsepinTheme.accent).privacySensitive()
                    .accessibilityLabel("Pairing code \(pin.map(String.init).joined(separator: " "))")
            }
        }
    }

    @ViewBuilder private var footerAction: some View {
        if connection.checking {
            ProgressView("Checking connection…").font(.subheadline)
            primaryButton("Cancel check") { connection.cancelCheck() }
        } else if connection.nativeCheckOutstanding {
            primaryButton("Finishing check…", enabled: false) { }
        } else if pairingHost.isBusy {
            primaryButton("Cancel pairing") { pairingHost.resetToIdle(); wantsNewPairing = false }
        } else if verified {
            primaryButton(isReview ? "Finish setup" : "Open map") {
                guard connection.canFinish(pairing: pairing, session: session) else { return }
                onFinished()
            }
        } else if requiresWiFi && connection.wifiAvailable == nil {
            ProgressView("Checking Wi-Fi…").frame(minHeight: 52)
        } else if requiresWiFi && connection.wifiAvailable == false {
            // The checklist gives the next action. Monitoring advances this
            // footer automatically when Wi-Fi returns.
            EmptyView()
        } else if needsPairing {
            if supportsOnDevicePairing {
                primaryButton("Pair iPhone", action: startPairing)
            } else { primaryButton("Import pairing file") { showImporter = true } }
        } else {
            primaryButton(connection.issue == nil ? "Check connection" : "Try again") {
                connection.startRegularCheck(pairing: pairing, session: session)
            }
        }
    }

    private func startPairing() {
        importHelp = nil
        connection.cancelCheck()
        pairingHost.acknowledgeFailure()
        pairingHost.start(pairingStore: pairing, preferences: preferences)
    }

    private func primaryButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(ElsepinActionStyle()).disabled(!enabled)
    }

    private func issueCard(_ issue: SetupIssue) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(issue.title, systemImage: "exclamationmark.circle")
                .font(.headline).foregroundStyle(ElsepinTheme.statusWarn)
            // The changed-setup headline already gives the next action.
            if issue != .configurationChanged {
                Text(issue == .cancelled && connection.nativeCheckOutstanding
                     ? SetupIssue.previousCheckRunning.setupAction : issue.setupAction)
                    .elsepinSupportingText()
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

enum SetupGate {
    static let defaultsKey = "locus.setupComplete"
    static let inProgressKey = "locus.setupInProgress"
    static let deferredKey = "locus.setupDeferred"
    static let lastStepKey = "shift.setup.lastStep"

    static var isComplete: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }

    static func markInProgress() { UserDefaults.standard.set(true, forKey: inProgressKey) }
    static func markComplete() {
        UserDefaults.standard.set(true, forKey: defaultsKey)
        UserDefaults.standard.set(false, forKey: inProgressKey)
        UserDefaults.standard.set(false, forKey: deferredKey)
    }
    static func markDeferred() {
        UserDefaults.standard.set(true, forKey: deferredKey)
        UserDefaults.standard.set(false, forKey: inProgressKey)
    }
    static func initialStep(hasPairingFile: Bool) -> SetupFlowView.Step {
        let saved = SetupStage(rawValue: UserDefaults.standard.integer(forKey: lastStepKey)) ?? .wifi
        if saved == .ready { return .connection }
        if saved == .connection && !hasPairingFile { return .pairing }
        return saved
    }
}


struct LocalDevVPNSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @ObservedObject var connection: SetupConnectionModel
    var useSavedPairing = true
    var showCellular = true
    var check: (() -> Void)? = nil
    @ObservedObject private var methods = ConnectionMethods.shared
    private var provider: String { methods.active.rawValue }
    @State private var canLaunch = LocalDevVPN.canLaunch
    @State private var lookup = false
    @State private var lookupFailed = false
    @State private var launchFailed = false
    private var selected: Bool { provider == DevelopmentProvider.localDevVPN.rawValue }
    private var verified: Bool { useSavedPairing && connection.canFinish(pairing: pairing, session: session) }
    private var blocked: Bool {
        session.hasSession || session.isBusy || !session.canChangeTunnelAddress ||
        connection.checking || connection.nativeCheckOutstanding
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        lookupFailed = false
                        lookup = true
                    } label: {
                        Label(lookup ? "Finding the latest build…" : "Get LocalDevVPN", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("localvpn.download")
                    .disabled(lookup)
                    if lookupFailed {
                        Text("Open the latest successful build and look under Artifacts.")
                        Link("View developer builds", destination: LocalDevVPNDownload.builds)
                    }
                    if canLaunch && !launchFailed {
                        Button {
                            guard !blocked else { return }
                            LocalDevVPN.open { launchFailed = true }
                        } label: {
                            Label("Open LocalDevVPN", systemImage: "arrow.up.forward.app")
                        }
                        .accessibilityIdentifier("localvpn.open")
                        .disabled(blocked)
                    } else {
                        Text("Open LocalDevVPN from your Home Screen.")
                    }
                } header: {
                    Text("Optional VPN")
                } footer: {
                    Text("Check App Store purchases first. The GitHub IPA needs a GitHub login and paid Apple Developer signing with VPN access.")
                }.elsepinSettingsRows()
                Section {
                    Text("Turn on LocalDevVPN. Leave other VPNs off.")
                    if selected {
                        LabeledContent("Connection", value: verified ? "Verified" : (connection.tunnelDetected ? "Tunnel detected" : "Not detected"))
                            .accessibilityIdentifier("localvpn.tunnel")
                        if showCellular {
                            NavigationLink {
                                CellularConnectionView(connection: connection, useSavedPairing: useSavedPairing)
                            } label: {
                                Label("Connect over cellular", systemImage: "antenna.radiowaves.left.and.right")
                            }
                            .accessibilityIdentifier("localvpn.cellular")
                        }
                    }
                    if !selected {
                        Button {
                            guard !blocked else { return }
                            guard methods.select(.localDevVPN) else { return }
                            PhoneLink.disconnect()
                            connection.transportDidChange()
                            connection.refreshTunnel()
                            dismiss()
                        } label: { Text("Use LocalDevVPN").frame(maxWidth: .infinity) }
                        .buttonStyle(ElsepinActionStyle(kind: .primary, compact: true))
                        .accessibilityIdentifier("localvpn.select")
                        .disabled(blocked)
                    } else if let check {
                        Button {
                            guard !blocked, !session.clearUnconfirmed else { return }
                            dismiss()
                            check()
                        } label: { Text("Check connection").frame(maxWidth: .infinity) }
                        .buttonStyle(ElsepinActionStyle(kind: .primary, compact: true))
                        .accessibilityIdentifier("localvpn.check")
                        .disabled(blocked || session.clearUnconfirmed)
                    }
                } header: {
                    Text("Connect on this iPhone")
                } footer: {
                    if selected && !verified && check == nil {
                        Text("After pairing your iPhone, tap Check connection in setup.")
                    } else {
                        Text("LocalDevVPN and Clash Mi can look identical to iOS. Use only one.")
                    }
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen().loggedNavigationTitle("LocalDevVPN").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    canLaunch = LocalDevVPN.canLaunch
                    connection.refreshTunnel()
                }
            }
            .task(id: lookup) {
                guard lookup else { return }
                let link = try? await LocalDevVPNDownload.currentArtifact()
                guard !Task.isCancelled else { return }
                lookup = false
                if let link { openURL(link) { accepted in lookupFailed = !accepted } }
                else { lookupFailed = true }
            }
        }
    }
}

/// A private client configuration created only on an explicit export.
struct PhoneProfileDocument: FileDocument {
    static let type = UTType(filenameExtension: "conf", conformingTo: .data) ?? .data
    static var readableContentTypes: [UTType] { [type, .yaml] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// WireGuard on iOS registers com.wireguard.config.quick documents rather
/// than a launch scheme. Let the user choose the recipient of the private
/// file in Open In. Do not create another key file or put it on the clipboard.
struct WireGuardOpenIn: UIViewRepresentable {
    let file: URL
    let unavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.title = "Open in WireGuard…"
        configuration.image = UIImage(systemName: "arrow.up.forward.app")
        configuration.imagePadding = 10
        configuration.contentInsets = .zero
        button.configuration = configuration
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = "wireguard.openIn"
        button.addTarget(context.coordinator, action: #selector(Coordinator.open(_:)), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.file = file
        context.coordinator.unavailable = unavailable
        button.isEnabled = context.environment.isEnabled
    }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) { coordinator.finish() }

    @MainActor
    final class Coordinator: NSObject, @MainActor UIDocumentInteractionControllerDelegate {
        var file: URL?
        var unavailable: (() -> Void)?
        private var controller: UIDocumentInteractionController?
        private var scoped: URL?

        @objc func open(_ sender: UIButton) {
            guard controller == nil, let file else { return }
            if file.startAccessingSecurityScopedResource() { scoped = file }
            let menu = UIDocumentInteractionController(url: file)
            menu.uti = "com.wireguard.config.quick"
            menu.delegate = self
            controller = menu
            if !menu.presentOpenInMenu(from: sender.bounds, in: sender, animated: true) {
                finish()
                unavailable?()
            }
        }

        func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
            finish()
        }

        func finish() {
            scoped?.stopAccessingSecurityScopedResource()
            scoped = nil
            controller = nil
        }
    }
}

struct WireGuardSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject private var methods = ConnectionMethods.shared
    private var provider: String { methods.active.rawValue }
    @State private var document: PhoneProfileDocument?
    @State private var exporting = false
    @State private var preparing = false
    @State private var savedFile: URL?
    @State private var errorMessage: String?
    @State private var seenInterface = LocalDevVPN.hasWireGuardAddress
    var didSelect: () -> Void

    private var blocked: Bool {
        preparing || exporting || session.hasSession || session.isBusy || !session.canChangeTunnelAddress
    }

    private func exportProfile() {
        guard !blocked else { return }
        preparing = true
        errorMessage = nil
        Task {
            defer { preparing = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { try PhoneLink.profile() }.value
                guard !session.hasSession, !session.isBusy else { return }
                document = PhoneProfileDocument(data: data)
                exporting = true
            } catch {
                errorMessage = "Couldn’t prepare the profile. Unlock this iPhone and try again."
            }
        }
    }

    private func selectWireGuard() {
        guard !blocked else { return }
        // Generating keys before a cancelled export does not set up a tunnel.
        guard savedFile != nil || (seenInterface && PhoneLink.hasIdentity) else {
            errorMessage = "Save your profile before selecting WireGuard."
            return
        }
        guard LocalDevVPN.hasWireGuardAddress else {
            errorMessage = SetupIssue.wireGuardRoute.setupAction
            return
        }
        guard methods.select(.wireGuard) else { return }
        didSelect()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Link(destination: URL(string: "https://apps.apple.com/us/app/wireguard/id1441195209")!) {
                        Label("Get WireGuard", systemImage: "arrow.up.right.square")
                    }
                    Button(action: exportProfile) {
                        Label("Save Elsepin.conf", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("wireguard.export")
                    .disabled(blocked)
                    if let savedFile {
                        WireGuardOpenIn(file: savedFile) {
                            errorMessage = "Open WireGuard, tap + and import the file you just saved."
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(blocked)
                    }
                } header: {
                    Text("Optional VPN")
                } footer: {
                    Text("Save on this iPhone. The file contains a private key. Delete it after import.")
                }.elsepinSettingsRows()
                Section {
                    Text("Import Elsepin.conf in WireGuard, then turn on Elsepin.")
                    if seenInterface {
                        LabeledContent("VPN tunnel", value: "Tunnel detected")
                    }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(ElsepinTheme.statusWarn)
                            .accessibilityIdentifier("wireguard.error")
                    }
                    Button(action: selectWireGuard) {
                        Text("Use WireGuard").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .primary, compact: true))
                    .accessibilityIdentifier("wireguard.select")
                    .disabled(blocked)
                } header: {
                    Text("Connect on this iPhone")
                } footer: {
                    Text("Experimental. Save a new profile after reinstalling or changing signers.")
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen().loggedNavigationTitle("WireGuard").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("wireguard.done")
                }
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: PhoneProfileDocument.type,
                          defaultFilename: "Elsepin.conf") { result in
                document = nil
                switch result {
                case .success(let url): savedFile = url
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled { errorMessage = "Couldn’t save the profile. Try again." }
                }
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { seenInterface = LocalDevVPN.hasWireGuardAddress } }
        }
    }
}

/// An optional local export. Elsepin never installs a profile, contacts a
/// subscription URL or changes the selected connection on a cancelled export.
struct ClashMiSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var session: SpoofSession
    @State private var saved = false
    @ObservedObject private var methods = ConnectionMethods.shared
    private var provider: String { methods.active.rawValue }
    @State private var exporting = false
    @State private var error: String?
    let didSelect: () -> Void

    private var blocked: Bool { session.hasSession || session.isBusy || !session.canChangeTunnelAddress || exporting }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Link(destination: URL(string: "https://apps.apple.com/app/id6744321968")!) {
                        Label("Get Clash Mi", systemImage: "arrow.up.right.square")
                    }
                    Button { error = nil; exporting = true } label: {
                        Label("Save Elsepin.yaml", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("clash.export")
                    .disabled(blocked)
                    if saved {
                        Button {
                            // Opening the app must not connect the user's previous profile.
                            openURL(URL(string: "clashmi://")!) { accepted in
                                if !accepted { error = "Open Clash Mi from your Home Screen and import Elsepin.yaml from Files." }
                            }
                        } label: {
                            Label("Open Clash Mi", systemImage: "arrow.up.forward.app")
                        }
                        .accessibilityIdentifier("clash.open")
                        .disabled(blocked)
                    }
                } header: {
                    Text("Optional VPN")
                } footer: {
                    Text("Only use Clash Mi if you trust it with your VPN traffic.")
                }.elsepinSettingsRows()
                Section {
                    Text("Import Elsepin.yaml from Files, select it and connect.")
                    if let error {
                        Text(error).foregroundStyle(ElsepinTheme.statusWarn)
                            .accessibilityIdentifier("clash.error")
                    }
                    Button {
                        guard !blocked else { return }
                        guard LocalDevVPN.hasClashRoute else {
                            error = SetupIssue.clashRoute.setupAction
                            return
                        }
                        guard methods.select(.clashMi) else { return }
                        PhoneLink.disconnect()
                        didSelect()
                        dismiss()
                    } label: { Text("Use Clash Mi").frame(maxWidth: .infinity) }
                    .buttonStyle(ElsepinActionStyle(kind: .primary, compact: true))
                    .accessibilityIdentifier("clash.select")
                    .disabled(blocked)
                } header: {
                    Text("Connect on this iPhone")
                } footer: {
                    Text("Keep other VPNs off.")
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen().loggedNavigationTitle("Clash Mi").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: $exporting, document: PhoneProfileDocument(data: Data(DevelopmentProvider.clashProfile.utf8)),
                          contentType: .yaml, defaultFilename: "Elsepin.yaml") { result in
                switch result {
                case .success: saved = true
                case .failure(let failure):
                    if (failure as? CocoaError)?.code != .userCancelled { error = "Couldn’t save Elsepin.yaml. Try again." }
                }
            }
        }
    }
}
