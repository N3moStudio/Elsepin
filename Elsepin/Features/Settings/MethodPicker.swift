import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Changing selection starts a trial only. Back and interactive dismissal
/// discard it unless a regular check, Cellular or a session has taken ownership.
struct MethodPicker: View {
    @ObservedObject var connection: SetupConnectionModel
    var initial: DevelopmentProvider?
    var routePreview: Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject private var methods = ConnectionMethods.shared
    @State private var trial: UUID?
    @State private var path = [DevelopmentProvider]()
    @State private var proposed: DevelopmentProvider?
    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    @ObservedObject private var builtIn = DevelopmentTunnelController.shared
    @State private var afterDisconnect: DevelopmentProvider?
    #endif
    private var busy: Bool {
        session.hasSession || session.clearUnconfirmed || session.clearVerificationPending ||
            session.isBusy || !session.canChangeTunnelAddress || connection.nativeCheckOutstanding ||
            PairOnDeviceService.nativeWorkOutstanding || LocationEngine.setupCheckIsRunning
    }
    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section { method(.builtIn) }.elsepinSettingsRows()
                Section("Other VPN apps") {
                    method(.localDevVPN)
                    method(.clashMi)
                    method(.wireGuard)
                }.elsepinSettingsRows()
            }
            .elsepinSettingsScreen().navigationTitle("Connection method")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(for: DevelopmentProvider.self) { candidate in
                ProviderSetup(method: candidate, connection: connection, routePreview: routePreview) { dismiss() }
            }
            .alert("Switch to \(proposed?.rawValue ?? "another method")?", isPresented: Binding(
                get: { proposed != nil }, set: { if !$0 { proposed = nil } }
            ), presenting: proposed) { provider in
                Button("Disconnect and continue") {
                    #if ELSEPIN_TUNNEL_SIGNING_CHECK
                    guard !busy, builtIn.isInUse else { return }
                    afterDisconnect = provider
                    builtIn.disconnect()
                    #endif
                }
                Button("Cancel", role: .cancel) {}
            } message: { provider in
                Text("Disconnect Elsepin VPN to set up \(provider.rawValue). Your saved method stays the same until the check succeeds.")
            }
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            .onChange(of: builtIn.isInUse) { _, live in
                guard !live, let candidate = afterDisconnect else { return }
                afterDisconnect = nil
                choose(candidate)
            }
            #endif
        }
        .onAppear {
            if let initial, path.isEmpty { choose(initial) }
        }
        .onChange(of: path) { _, path in
            if path.isEmpty { cancelTrial() }
        }
        .onDisappear { cancelTrial() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ElsepinReturnToMap"))) { _ in dismiss() }
    }

    private func cancelTrial() {
        if let trial {
            connection.cancelCheck()
            methods.cancelSelection(trial)
            self.trial = nil
            connection.refreshTunnel()
        }
    }

    private func method(_ provider: DevelopmentProvider) -> some View {
        let unavailable = provider == .builtIn && !TunnelConfig.builtInAvailable
        return Button { choose(provider) } label: {
            HStack(spacing: 12) {
                ProviderIcon(method: provider)
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.rawValue).font(.body.weight(.medium))
                    if provider == .builtIn {
                        Text(unavailable ? "Unavailable in this version" : "Built-in · Experimental")
                            .elsepinSupportingText(.footnote)
                    }
                }
                Spacer(minLength: 3)
                if methods.active == provider && !unavailable {
                    Label("Selected", systemImage: "checkmark").font(.footnote).foregroundStyle(.green)
                } else if !unavailable {
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                }
            }.fixedSize(horizontal: false, vertical: true)
        }.buttonStyle(ElsepinActionStyle(kind: .row)).disabled(unavailable || busy)
            .accessibilityIdentifier("connection.method.\(provider.rawValue)")
    }

    private func choose(_ candidate: DevelopmentProvider) {
        guard !busy else { return }
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        guard afterDisconnect == nil else { return }
        if candidate != .builtIn, builtIn.isInUse { proposed = candidate; return }
        #endif
        if candidate == .builtIn && !TunnelConfig.builtInAvailable { return }
        guard methods.select(candidate) else { return }
        connection.transportDidChange()
        connection.refreshTunnel()
        if candidate == .builtIn { dismiss(); return }
        trial = methods.revision
        path = [candidate]
    }
}

private struct ProviderSetup: View {
    let method: DevelopmentProvider
    @ObservedObject var connection: SetupConnectionModel
    let routePreview: Bool
    let finished: () -> Void
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @Environment(\.openURL) private var openURL
    @State private var document: PhoneProfileDocument?
    @State private var exporting = false
    @State private var preparing = false
    @State private var saved: URL?
    @State private var saveFailed = false
    @State private var help = false
    @State private var advanced = false
    @State private var info = false
    @State private var manual = false
    @State private var attempted = false
    @State private var showPairing = false
    @State private var deviceIP = TunnelConfig.externalIP
    @State private var visible = false
    private var local: Bool { method == .localDevVPN }
    private var wireGuard: Bool { method == .wireGuard }
    private var app: String { method.rawValue }
    private var file: String { wireGuard ? "Elsepin.conf" : "Elsepin.yaml" }
    private var busy: Bool {
        session.hasSession || session.clearUnconfirmed || session.clearVerificationPending ||
            session.isBusy || !session.canChangeTunnelAddress || method != TunnelConfig.provider ||
            connection.nativeCheckOutstanding || LocationEngine.setupCheckIsRunning ||
            PairOnDeviceService.nativeWorkOutstanding || preparing || exporting
    }
    private var latestIssue: SetupIssue? { attempted ? connection.issue : nil }
    private var checkStatus: Bool { attempted && (connection.checking || latestIssue != nil) }
    private var seen: Bool { connection.tunnelDetected }
    private var canOpen: Bool {
        guard !manual else { return false }
        if local { return LocalDevVPN.canLaunch }
        if wireGuard { return saved != nil }
        return UIApplication.shared.canOpenURL(URL(string: "clashmi://")!)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading
                if local { launch }
                else {
                    if !checkStatus { exportControls }
                    if saved != nil || checkStatus { launch }
                }
                disclosures
                if checkStatus || local {
                    ConnectionReadings(connection: connection, provider: method, verified: false)
                        .padding().background(.background, in: RoundedRectangle(cornerRadius: 18))
                }
                if local, pairing.hasPairingFile {
                    NavigationLink { SavedCellularSettings(routePreview: routePreview) } label: {
                        Label("Cellular (Experimental)", systemImage: "antenna.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.disabled(busy).accessibilityIdentifier("connection.cellular")
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(ElsepinPalette.canvas)
        .navigationTitle(app).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { checkFooter }
        .onAppear { visible = true; connection.refreshTunnel() }
        .onDisappear { visible = false }
        .onChange(of: scene) { _, next in if next == .active { manual = false; connection.refreshTunnel() } }
        .onChange(of: connection.lifecycle.state) { _, result in
            if visible, attempted, case .verified = result, method == TunnelConfig.provider,
               connection.canFinish(pairing: pairing, session: session) { finished() }
        }
        .sheet(isPresented: $showPairing) { ManagePairingSheet() }
        .fileExporter(isPresented: $exporting, document: document,
                      contentType: wireGuard ? PhoneProfileDocument.type : .yaml, defaultFilename: file) { result in
            document = nil
            switch result {
            case .success(let url): saved = url; manual = false; saveFailed = false
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { saveFailed = true }
            }
        }
        .alert("Import in \(app)", isPresented: $info) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(wireGuard
                 ? "1. Tap the + button in WireGuard.\n2. Choose Create from file or archive.\n3. Select Elsepin.conf in Files.\n4. Turn on the switch next to Elsepin."
                 : "1. Tap + next to My Profiles.\n2. Tap Import Profile File, then Select File.\n3. Pick Elsepin.yaml and tap ✓ to save.\n4. Tap the new profile, then turn on the switch.")
        }
    }

    private var heading: some View {
        HStack(alignment: .top, spacing: 12) {
            ProviderIcon(method: method)
            VStack(alignment: .leading, spacing: 6) {
                if checkStatus {
                    Text("Connection check").font(.caption.weight(.semibold)).foregroundStyle(.teal)
                    Text(connection.checking ? "Checking this iPhone" : (latestIssue?.title ?? "Check connection"))
                        .font(.title3.bold())
                    Text(connection.checking
                         ? (seen ? "VPN detected. Waiting for the paired iPhone to respond." : "Waiting for the paired iPhone to respond.")
                         : (latestIssue?.setupAction ?? "")).elsepinSupportingText()
                } else if local {
                    Text("Turn on LocalDevVPN").font(.title3.bold())
                    Text(canOpen ? "Opening the app requests a VPN connection. Return here to check it."
                         : "Open LocalDevVPN from your Home Screen and turn it on.").elsepinSupportingText()
                } else {
                    Text(saved == nil ? "Step 1 of 2" : "Step 2 of 2").font(.caption.weight(.semibold)).foregroundStyle(.teal)
                    if saved == nil {
                        Text("Save the profile").font(.title3.bold())
                        Text("In Files, choose “On My iPhone”. Already connected? Tap Check connection.").elsepinSupportingText()
                    } else {
                        HStack(spacing: 0) {
                            Text("Import the profile").font(.title3.bold())
                            Button { info = true } label: { Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44) }
                                .accessibilityLabel("Import in \(app)")
                        }
                        Text(wireGuard
                             ? "Import Elsepin.conf and turn on the tunnel. Then delete only the copy in Files."
                             : "In Clash Mi, add Elsepin.yaml from Files. Select it and connect.").elsepinSupportingText()
                    }
                }
            }
        }
    }

    @ViewBuilder private var exportControls: some View {
        if saveFailed { Text("Couldn’t save \(file). Choose a folder and try again.").foregroundStyle(ElsepinTheme.statusWarn) }
        Button { prepareFile() } label: {
            Label(saveFailed ? "Try saving again" : saved == nil ? "Save \(file)" : "Save again",
                  systemImage: saved == nil ? "folder" : "arrow.clockwise").frame(maxWidth: .infinity)
        }.buttonStyle(ElsepinActionStyle(kind: .secondary)).disabled(busy)
            .accessibilityIdentifier(wireGuard ? "wireguard.export" : "clash.export")
        if wireGuard && saved == nil {
            Label("This file contains a private key. Keep it on this iPhone.", systemImage: "lock").elsepinSupportingText(.footnote)
        }
    }

    private func prepareFile() {
        guard !busy else { return }
        preparing = true
        Task {
            defer { preparing = false }
            do {
                let data: Data
                if wireGuard { data = try await Task.detached(priority: .userInitiated) { try PhoneLink.profile() }.value }
                else { data = Data(DevelopmentProvider.clashProfile.utf8) }
                guard visible, method == TunnelConfig.provider, !session.hasSession, !session.isBusy,
                      !session.clearUnconfirmed, !session.clearVerificationPending else { return }
                document = PhoneProfileDocument(data: data)
                exporting = true
            } catch { saveFailed = true }
        }
    }

    @ViewBuilder private var launch: some View {
        if canOpen {
            if wireGuard, let saved {
                WireGuardOpenIn(file: saved) { manual = true }
                    .frame(maxWidth: .infinity, minHeight: 48).disabled(busy)
            } else {
                Button {
                    if local { LocalDevVPN.open { manual = true } }
                    else { openURL(URL(string: "clashmi://")!) { if !$0 { manual = true } } }
                } label: {
                    Label("Open \(app)", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
                }.buttonStyle(ElsepinActionStyle(kind: .secondary)).disabled(busy)
                    .accessibilityIdentifier(local ? "localvpn.open" : "clash.open")
            }
        } else if !local || manual {
            Text("Open \(app) from your Home Screen.").elsepinSupportingText()
        }
    }

    private var disclosures: some View {
        VStack(alignment: .leading, spacing: 6) {
            disclosure("Need \(app)?", binding: $help)
            if help {
                if local {
                    Text("Check your App Store purchases first.").elsepinSupportingText()
                    Link("View developer builds", destination: LocalDevVPNDownload.builds).frame(minHeight: 44)
                        .accessibilityIdentifier("localvpn.download")
                } else {
                    Text(wireGuard ? "Install WireGuard, then come back here to finish setup."
                         : "Install Clash Mi, then come back here. Only use it if you trust it with your VPN traffic.")
                        .elsepinSupportingText()
                    Link("View in App Store", destination: URL(string: wireGuard
                        ? "https://apps.apple.com/us/app/wireguard/id1441195209" : "https://apps.apple.com/app/id6744321968")!)
                        .frame(minHeight: 44)
                }
            }
            if local {
                Divider()
                disclosure("Advanced", binding: $advanced)
                if advanced {
                    Text("Change this only if LocalDevVPN shows a different Device IP.").elsepinSupportingText()
                    TextField("Device IP", text: $deviceIP)
                        .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().textFieldStyle(.roundedBorder).disabled(busy)
                        .accessibilityIdentifier("developmentTunnel.ip")
                }
            }
        }.padding(.horizontal).padding(.vertical, 7).background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func disclosure(_ title: String, binding: Binding<Bool>) -> some View {
        Button {
            let animation: Animation? = reduceMotion ? nil :
                (binding.wrappedValue ? .easeInOut(duration: 0.28) : .spring(response: 0.44, dampingFraction: 0.76))
            withAnimation(animation) { binding.wrappedValue.toggle() }
        } label: {
            HStack {
                Text(title); Spacer()
                Image(systemName: binding.wrappedValue ? "chevron.up" : "chevron.down").font(.caption)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityValue(binding.wrappedValue ? "Expanded" : "Collapsed")
    }

    private var checkFooter: some View {
        VStack(spacing: 6) {
            if !pairing.hasPairingFile || latestIssue == .pairingRejected {
                Button("Manage pairing") { showPairing = true }.frame(minHeight: 44)
                    .accessibilityIdentifier("connection.managePairing")
            }
            Button {
                guard !busy else { return }
                if local { TunnelConfig.setTargetIP(deviceIP); deviceIP = TunnelConfig.externalIP }
                attempted = true
                connection.startRegularCheck(pairing: pairing, session: session)
            } label: {
                Label(connection.checking ? "Checking…" : (latestIssue == nil ? "Check connection" : "Try again"),
                      systemImage: "waveform.path.ecg").frame(maxWidth: .infinity)
            }.buttonStyle(ElsepinActionStyle(immediatePress: true)).disabled(busy || !pairing.hasPairingFile)
                .accessibilityIdentifier("connection.setupCheck")
            if connection.checking {
                Button("Stop waiting") { connection.cancelCheck() }.frame(minHeight: 44)
            } else if latestIssue != nil {
                Text("Your saved method hasn’t changed.").elsepinSupportingText(.footnote)
                if !local { Button("Back to setup") { attempted = false }.frame(minHeight: 44) }
            } else {
                Text(method == TunnelConfig.regularProvider ? "Checks this VPN and your paired iPhone."
                     : "A successful check switches to \(app).").elsepinSupportingText(.footnote)
            }
        }.padding(.horizontal, 20).padding(.vertical, 8).background(.regularMaterial)
    }
}
