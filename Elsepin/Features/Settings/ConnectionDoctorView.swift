import SwiftUI

/// An explicit visit checks setup once. Active, interrupted and uncleared
/// sessions show existing evidence and retain their own manual controls.
struct ConnectionDoctorView: View {
    @State private var showPairOnDevice = false
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var connection = SetupConnectionModel()
    @State private var inspected = false
    @State private var visible = false
    @State private var installedExtensions: [String: URL] = [:]
    @State private var showSigning = false
    private var widgetInstalled: Bool { installedExtensions["com.apple.widgetkit-extension"] != nil }
    private var shareInstalled: Bool { installedExtensions["com.apple.share-services"] != nil }

    private var evidence: ConnectionDoctor.Session {
        ConnectionDoctor.session(phase: session.effectivePhase, hasSession: session.hasSession,
            busy: session.isBusy, interrupted: session.reopenedWithoutConnection || session.restoredRouteAwaitingConnection,
            stopping: session.isStopping, needsClear: session.clearUnconfirmed,
            acceptedClear: session.clearWasAccepted, postClear: session.postClearFix)
    }
    private var enabled: Bool { visible && scenePhase == .active }
    private var verified: Bool {
        if case .verified = connection.lifecycle.state { return true }
        return false
    }
    private var provider: DevelopmentProvider { TunnelConfig.provider }
    private var providerStatus: String {
        if verified && evidence.canProbe { return "Reached" }
        if provider == .directWiFi { return connection.directWiFiReady ? "Available" : "Check setup" }
        return connection.tunnelDetected ? "Tunnel detected" : "Not detected"
    }
    private var serviceStatus: String {
        guard evidence.canProbe else { return "Skipped" }
        switch connection.lifecycle.state {
        case .checking: return connection.didRetry ? "Retrying…" : "Checking…"
        case .verified: return "Verified"
        case .failed: return "Unverified"
        case .idle: return "Unchecked"
        }
    }

    var body: some View {
        List {
            if evidence != .readyToCheck { history }
            if evidence.canProbe { check }
            Section {
                LabeledContent("Wi-Fi", value: connection.wifiAvailable.map { $0 ? "Connected" : "Unavailable" } ?? "Checking…")
                LabeledContent(provider.rawValue, value: providerStatus)
                LabeledContent("iPhone pairing", value: pairingStatus)
                LabeledContent("Developer service", value: serviceStatus)
                    .accessibilityIdentifier("doctor.service")
            } header: {
                Text("Connection")
            } footer: {
                Text(evidence.canProbe ? "A detected tunnel alone cannot verify pairing."
                     : "A new service check is skipped while a session may still need attention.")
            }.elsepinSettingsRows()

            Section {
                DisclosureGroup("Extensions & signing", isExpanded: $showSigning) {
                    LabeledContent("Widget extension", value: widgetInstalled ? "Installed" : "Missing")
                    LabeledContent("Maps sharing", value: shareInstalled ? "Installed" : "Missing")
                    LabeledContent("Shared App Group", value: HomeWidgetPublisher.available ? "Accessible" : "Unavailable")
                        .accessibilityIdentifier("doctor.group")
                    if showSigning { signingDetails }
                }
                if !widgetInstalled || !shareInstalled || !HomeWidgetPublisher.available {
                    Text("Widgets or sharing may be unavailable. You can still paste links in the planner.")
                        .elsepinSupportingText(.footnote)
                }
            }.elsepinSettingsRows()

            if !pairing.hasPairingFile || connection.issue == .pairingRejected {
                ConnectionPairingSection(showPairOnDevice: $showPairOnDevice)
            }
            Section {
                NavigationLink { DevelopmentTunnelSettingsView() } label: {
                    SettingsRowLabel("Development tunnel", systemImage: "network")
                }.settingsIconSeparator()
                NavigationLink { HomeWidgetsSettingsView() } label: {
                    SettingsRowLabel("Home Screen widgets", systemImage: SettingsDestination.widgets.symbol)
                }.settingsIconSeparator()
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Connection Doctor").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPairOnDevice) { PairOnDeviceView() }
        .onAppear {
            visible = true
            installedExtensions = Self.extensionPoints
            if scenePhase == .active { start() }
        }
        .onDisappear { visible = false; connection.leftForeground() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && visible { start() } else { connection.leftForeground() }
        }
        .onChange(of: connection.wifiAvailable) { _, _ in inspectIfReady() }
        .onChange(of: pairing.revision) { _, _ in connection.pairingDidChange() }
        .onChange(of: evidence.canProbe) { _, canProbe in
            if !canProbe { connection.transportDidChange() }
        }
        .task(id: connection.lifecycle.state) {
            guard case .verified(let date) = connection.lifecycle.state else { return }
            let seconds = max(0, SetupReadiness.verificationLifetime - Date().timeIntervalSince(date))
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            connection.expireVerification(date)
        }
    }

    private var pairingStatus: String {
        if !pairing.hasPairingFile { return "Missing" }
        if connection.issue == .pairingRejected { return "Rejected" }
        return verified && evidence.canProbe ? "Verified" : "File present"
    }

    private var history: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if evidence == .clearing { ProgressView().controlSize(.small) }
                    Text(evidence.title).font(.headline).accessibilityIdentifier("doctor.session")
                }
                Text(evidence.detail).elsepinSupportingText()
            }
            if let date = session.lastConfirmedAt {
                LabeledContent("Last accepted update", value: date.formatted(date: .abbreviated, time: .standard))
                    .accessibilityIdentifier("doctor.lastAccepted")
            }
            if session.restoredRouteAwaitingConnection {
                Text("Review the saved route on the map before resuming.").elsepinSupportingText(.footnote)
            }
            if !session.isStopping { ConnectionSessionActions(idPrefix: "doctor").disabled(!enabled) }
            if [.interrupted, .lost, .needsClear].contains(evidence) && provider == .localDevVPN {
                LocalDevVPNControlRow()
            }
        }.elsepinSettingsRows()
    }

    private var check: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                if connection.checking {
                    ProgressView(connection.didRetry ? "Retrying once…" : "Checking the connection…")
                } else if verified {
                    Label("Developer service reached", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(ElsepinTheme.statusGood)
                } else if let issue = connection.issue {
                    Text(issue.title).font(.headline).accessibilityIdentifier("doctor.issue")
                    Text(issue.detail).elsepinSupportingText()
                }
                if connection.didRetry && !connection.checking {
                    Text("Retried once. No location was sent or cleared.")
                        .elsepinSupportingText(.footnote).accessibilityIdentifier("doctor.retried")
                } else {
                    Text("This check never sends or clears a location.").elsepinSupportingText(.footnote)
                }
            }
            if connection.checking {
                Button { connection.cancelCheck() } label: {
                    Label("Cancel check", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true))
            } else {
                Button {
                    connection.startDoctorCheck(pairing: pairing, session: session)
                } label: {
                    Label("Check again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }.buttonStyle(ElsepinActionStyle(kind: .primary))
                    .disabled(!enabled || connection.nativeCheckOutstanding || connection.wifiAvailable == nil)
                    .accessibilityIdentifier("doctor.check")
            }
        }.elsepinSettingsRows()
    }

    private func start() {
        connection.startMonitoring(refreshPeriodically: false)
        inspectIfReady()
    }

    private func inspectIfReady() {
        guard !showPairOnDevice, enabled, !inspected, connection.wifiAvailable != nil else { return }
        inspected = true
        if evidence.canProbe { connection.startDoctorCheck(pairing: pairing, session: session) }
    }

    private var signingDetails: some View {
        let app = Self.profileGroups(at: Bundle.main.bundleURL)
        let widget = installedExtensions["com.apple.widgetkit-extension"].flatMap { Self.profileGroups(at: $0) }
        let share = installedExtensions["com.apple.share-services"].flatMap { Self.profileGroups(at: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Signing profiles").font(.subheadline.weight(.semibold))
            LabeledContent("Elsepin", value: ElsepinSharedGroup.profileStatus(app, matching: nil))
                .accessibilityIdentifier("doctor.appProfile")
            if widgetInstalled {
                LabeledContent("Widgets", value: ElsepinSharedGroup.profileStatus(widget, matching: app))
            }
            if shareInstalled {
                LabeledContent("Maps sharing", value: ElsepinSharedGroup.profileStatus(share, matching: app))
            }
            Text("All three need the same App Group. Profiles list permissions the signer can use. Shared App Group above checks whether this app can actually open it.")
                .elsepinSupportingText(.footnote)
            Text(ElsepinSharedGroup.group).font(.footnote.monospaced()).textSelection(.enabled)
            Text("A matching team suffix works too. If access is unavailable, ask your signer to enable this group and keep both extensions. Pairing and VPN settings don’t affect it.")
                .elsepinSupportingText(.footnote)
        }.font(.subheadline)
    }

    // Signed bundles are immutable until the next install. Avoid reading the
    // same three files on each connection or lifecycle update.
    private static let profileCache: [URL: [String]] = {
        var result: [URL: [String]] = [:]
        for bundle in [Bundle.main.bundleURL] + Array(extensionPoints.values) {
            let url = bundle.appendingPathComponent("embedded.mobileprovision")
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                result[bundle] = ElsepinSharedGroup.profileGroups(in: data)
            }
        }
        return result
    }()

    private static func profileGroups(at bundle: URL) -> [String]? { profileCache[bundle] }

    private static let extensionPoints: [String: URL] = {
        guard let directory = Bundle.main.builtInPlugInsURL,
              let paths = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [:] }
        var result: [String: URL] = [:]
        for url in paths where url.pathExtension == "appex" {
            guard let attributes = Bundle(url: url)?.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                  let point = attributes["NSExtensionPointIdentifier"] as? String else { continue }
            result[point] = url
        }
        return result
    }()
}
