import SwiftUI
import UniformTypeIdentifiers

struct ConnectionDetailsView: View {
    var title: String? = nil
    var routePreview = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @State private var showPairOnDevice = false
    @ObservedObject private var computer = CompanionClient.shared
    @StateObject private var navigation = ConnectionNavigation()
    private var needsSessionDetails: Bool {
        session.hasSession || session.isBusy || session.clearUnconfirmed || session.clearVerificationPending ||
            (session.clearWasAccepted && title == nil) || session.showsClosedSessionNotice
    }
    var body: some View {
        List {
            if needsSessionDetails {
                SessionSettingsSections(category: .connection)
                ConnectionPairingSection(showPairOnDevice: $showPairOnDevice)
                Section("Find My evidence") {
                    FindMyEvidenceSummary(useWindows: computer.enabled)
                    NavigationLink("Find My & Life360 checks") { FindMyChecksView() }
                }.elsepinSettingsRows()
                Section { NavigationLink("Connection settings") { ConnectionSettingsView() } }.elsepinSettingsRows()
            } else {
                ConnectionMethodSection(navigation: navigation, map: true, title: title)
            }
        }.elsepinSettingsScreen().loggedNavigationTitle("Connection details").navigationBarTitleDisplayMode(.inline)
        .modifier(ConnectionDestinations(navigation: navigation, routePreview: routePreview))
        .safeAreaInset(edge: .bottom) { CellularReminder() }
        .navigationDestination(isPresented: $showPairOnDevice) { PairOnDeviceView() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ElsepinReturnToMap"))) { _ in dismiss() }
    }
}

struct DemoSettingsView: View {
    var body: some View {
        List { DevModeSection() }
            .elsepinSettingsScreen().loggedNavigationTitle("Dev Mode").navigationBarTitleDisplayMode(.inline)
    }
}

struct ServiceChecksView: View {
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject private var companion = CompanionClient.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    private var canCheck: Bool { visible && scenePhase == .active }
    var body: some View {
        List {
            if companion.paired {
                Section("Connection") {
                    Toggle("Use Windows helper", isOn: $companion.enabled)
                    if let endpoint = companion.endpoint { Text(endpoint).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    if let date = companion.connectedAt {
                        Text("Helper replied ") + Text(date, style: .relative)
                    }
                    if let message = companion.message { Text(message).font(.subheadline).foregroundStyle(.secondary) }
                    Button(companion.fetching ? "Connecting…" : "Test connection") { Task { await companion.refresh() } }
                        .frame(minHeight: 44).disabled(companion.fetching || !canCheck)
                }.elsepinSettingsRows()
                Section("Latest reports") {
                    let reports = companion.reports.filter { $0.provider != "findmy-person" }
                    if reports.isEmpty && !companion.fetching {
                        Text("No reports yet. Open the helper on your computer, then tap Refresh reports.")
                            .elsepinSupportingText()
                    }
                    ForegroundTimeline { timeline in
                        ForEach(reports) { report in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(report.providerName).font(.headline)
                                Text(report.target).elsepinSupportingText(.footnote)
                                CheckEvidenceRow(result: VerificationResult.evaluate(report, history: session.verification.history,
                                    now: timeline, active: session.effectivePhase == .active))
                                if let timestamp = report.locatedAt {
                                    HStack { Text("Location age:"); Text(Date(timeIntervalSince1970: timestamp), style: .relative) }.font(.caption)
                                }
                            }
                        }
                    }
                    Button(companion.fetching ? "Checking…" : "Refresh reports") { Task { await companion.refresh() } }
                        .frame(minHeight: 44).disabled(companion.fetching || !canCheck)
                    Button("Disconnect computer", role: .destructive) { companion.unpair() }
                }.elsepinSettingsRows()
            }
            Section {
                NavigationLink(companion.paired ? "Setup & help" : "Set up computer checks") { CompanionSetupView() }
            } footer: {
                Text("Keep your computer awake and on the same Wi-Fi as this iPhone.")
            }.elsepinSettingsRows()
            Section {
                SettingsHelp(lines: [
                    "When enabled, checks refresh about once a minute during a location session while iOS lets Elsepin run. Reports also appear in the Live Activity.",
                    "A match means the reported location agreed with what Elsepin sent at that time. An old report does not confirm your current location.",
                    "Find My checks Devices, not People. These service connections are unofficial and may stop working."
                ])
            }.elsepinSettingsRows()
        }.elsepinSettingsScreen().loggedNavigationTitle("Windows helper").navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true }
        .onDisappear { visible = false; if !companion.enabled { companion.cancel() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active && !companion.enabled { companion.cancel() } }
        .task(id: "\(canCheck)-\(companion.paired)-\(companion.enabled)") {
            guard canCheck, !companion.enabled else { return }
            while !Task.isCancelled {
                if companion.paired { await companion.refresh() }
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
            }
        }
    }
}

private struct CheckEvidenceRow: View {
    let result: VerificationResult
    var body: some View {
        Label(result.text, systemImage: result.kind == .match ? "checkmark.circle" : result.kind == .different ? "exclamationmark.circle" : "clock")
            .font(.subheadline).foregroundStyle(result.kind == .match ? Color.green : result.kind == .different ? Color.orange : Color.secondary)
    }
}

private struct CompanionSetupView: View {
    @ObservedObject private var companion = CompanionClient.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showImport = false
    @State private var pendingLink: Data?
    @State private var importError: String?
    var body: some View {
        List {
            Section("On your laptop") {
                if let file = Bundle.main.url(forResource: "Elsepin-Windows-Helper", withExtension: "zip") {
                    ShareLink(item: file) { Label("Save Windows helper", systemImage: "square.and.arrow.up").frame(minHeight: 44) }
                }
                Text("Extract the ZIP, open Start Companion.cmd, then sign in and choose your iPhone.")
            }.elsepinSettingsRows()
            Section("On this iPhone") {
                Button { showImport = true } label: {
                    Label("Import setup file", systemImage: "square.and.arrow.down").frame(minHeight: 44)
                }
                Text("Transfer ElsepinCompanionPairing.json from your laptop. Keep it private.").font(.footnote).foregroundStyle(.secondary)
            }.elsepinSettingsRows()
            Section {
                SettingsHelp(title: "Connection help", lines: [
                    "Leave the helper open and both devices on the same Wi-Fi. After importing, tap Test connection, then enable Use Windows helper.",
                    "The updated helper detects a local address and reuses its pairing after a restart on that address. If your laptop’s address changes, import the new file.",
                    "If Safari reaches the helper but shows 401 Unauthorized, the network works. Elsepin must send the key from the matching setup file.",
                    "Allow Local Network access for Elsepin. Allow the helper through Windows Firewall on your trusted network.",
                    "Older LocusCompanionPairing.json files can still be imported. This is separate from the device pairing used to spoof."
                ])
                SettingsHelp(title: "Install help & Life360", lines: [
                    "Install Python 3.12 or 3.13 on Windows with Add Python to PATH selected. The first helper launch installs dependencies.",
                    "Life360 is optional. Use a separate consenting viewer account that can already see you in your Circle; using this iPhone’s account may sign it out."
                ])
                Link("Get Python", destination: URL(string: "https://www.python.org/downloads/windows/")!)
            }.elsepinSettingsRows()
        }.elsepinSettingsScreen().loggedNavigationTitle("Connect Windows helper").navigationBarTitleDisplayMode(.inline)
        .modifier(HelperSetupImporter(show: $showImport, failure: $importError, invalid: CompanionClient.CompanionError.invalid) { data in
            guard let link = try? JSONDecoder().decode(CompanionLink.self, from: data), link.valid else { throw CompanionClient.CompanionError.invalid }
            pendingLink = data
        })
        .loggedAlert("Pair this computer?", isPresented: Binding(get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } })) {
            Button("Cancel", role: .cancel) { pendingLink = nil }
            Button("Pair") {
                if let pendingLink { do { try companion.pair(data: pendingLink); dismiss() } catch { importError = error.localizedDescription } }
                pendingLink = nil
            }
        } message: { Text("Only import a file from your own Elsepin helper. It lets this iPhone read that computer's selected location reports.") }
        .loggedAlert("Couldn’t use the setup file", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) { importError = nil }
        } message: { Text(importError ?? "") }
    }
}

/// Share a bounded read between the two helper screens. Each still validates
/// its own format and asks for confirmation before saving a link.
struct HelperSetupImporter: ViewModifier {
    @Binding var show: Bool
    @Binding var failure: String?
    let invalid: Error
    let preview: (Data) throws -> Void
    @State private var reading: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .disabled(reading != nil)
            .fileImporter(isPresented: $show, allowedContentTypes: [.json]) { result in
                guard reading == nil else { return }
                switch result {
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { failure = error.localizedDescription }
                case .success(let url):
                    let access = url.startAccessingSecurityScopedResource()
                    reading = Task { @MainActor in
                        defer {
                            if access { url.stopAccessingSecurityScopedResource() }
                            if !Task.isCancelled { reading = nil }
                        }
                        do {
                            let data = try await ImportFileReadCoordinator.helperData(url, invalid: invalid)
                            guard !Task.isCancelled else { return }
                            try preview(data)
                        } catch {
                            if !Task.isCancelled { failure = error.localizedDescription }
                        }
                    }
                }
            }
            .onDisappear {
                reading?.cancel()
                reading = nil
            }
    }
}
