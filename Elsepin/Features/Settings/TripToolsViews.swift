import SwiftUI
import MapKit

struct TripRecoveryView: View {
    @EnvironmentObject private var recovery: TripRecoveryStore
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var connection = SetupConnectionModel()
    @State private var confirmDiscard = false

    var body: some View {
        List {
            if session.recoveryAvailable, let saved = recovery.checkpoint {
                Section("Interrupted trip") {
                    Text(saved.trip.name).font(.headline)
                    RecoveryRouteMap(checkpoint: saved)
                        .id(RecoveryRouteMap.ID(tripID: saved.trip.id, savedAt: saved.savedAt))
                        .frame(height: 170).clipShape(RoundedRectangle(cornerRadius: 16))
                    LabeledContent("Saved progress", value: JourneyText.distance(saved.metres))
                    LabeledContent("Saved", value: saved.savedAt.formatted(date: .abbreviated, time: .shortened))
                    if let accepted = session.lastConfirmedAt {
                        LabeledContent("Last accepted update", value: accepted.formatted(date: .abbreviated, time: .standard))
                    }
                    if session.reopenedWithoutConnection {
                        Text("The previous location may still be set. Resume sends the saved point and continues the trip.")
                            .font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                        NavigationLink("Connection Doctor") { ConnectionDoctorView() }
                    } else {
                        Text("Resume continues from the saved point with any remaining stops.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if connection.wifiAvailable == true {
                        Label("Wi-Fi ready", systemImage: "wifi")
                    } else if connection.canTrySavedPairing {
                        Label("Local tunnel detected", systemImage: "network")
                    } else {
                        Label("Connect to Wi-Fi or your local VPN", systemImage: "wifi")
                    }
                    if TunnelConfig.provider == .directWiFi {
                        Label("Turn off other VPNs for Direct Wi-Fi", systemImage: "network")
                    } else {
                        Label("Keep \(TunnelConfig.provider.rawValue) turned on", systemImage: "lock.shield")
                    }
                    if !pairing.hasPairingFile { Text("Import your pairing file in Connection settings first.").foregroundStyle(ElsepinTheme.statusWarn) }
                    Button {
                        if session.resumeSavedTrip(pairing: pairing, wifiAvailable: connection.wifiAvailable == true) { dismiss() }
                    } label: {
                        Label("Resume trip", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }.buttonStyle(ElsepinActionStyle(immediatePress: true))
                        .disabled(!connection.canTrySavedPairing || !pairing.hasPairingFile || session.isBusy || scenePhase != .active)
                        .accessibilityIdentifier("recovery.resume")
                    Button("Discard recovery point", role: .destructive) { confirmDiscard = true }
                        .elsepinRowAction(destructive: true)
                }.elsepinSettingsRows()
            }
            Section {
                Toggle("Remember interrupted trips", isOn: $recovery.enabled)
                    .onChange(of: recovery.enabled) { _, enabled in if !enabled { session.discardRecovery() } }
            } footer: {
                Text("To resume after Elsepin closes, join Wi-Fi and use the connection you chose in Settings. Cellular alone can’t restart the connection.")
            }.elsepinSettingsRows()
            Section {
                SettingsHelp(lines: [
                    "Elsepin saves one recovery point on this phone about every 10 seconds while moving and when you leave the app. Paused trips save when they change or about every five minutes.",
                    "The saved point may be slightly behind the last update. Elsepin can check Wi-Fi and the selected connection after reopening. Movement waits for Resume.",
                    "Turning off Remember interrupted trips removes the recovery point. Use Stop spoofing to clear the location."
                ])
            }.elsepinSettingsRows()
            if !session.recoveryAvailable || recovery.checkpoint == nil {
                Section {
                    Text(session.journey == nil ? "No interrupted trip to resume." : "Your current trip is running in this app. Use the map to pause or continue it.")
                        .foregroundStyle(.secondary)
                }.elsepinSettingsRows()
            }
            if let error = recovery.error {
                Section {
                    Text(error).foregroundStyle(ElsepinTheme.statusWarn)
                    Button("Clear recovery data", role: .destructive) { confirmDiscard = true }
                }.elsepinSettingsRows()
            }
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Trip recovery").navigationBarTitleDisplayMode(.inline)
        .onAppear { connection.startMonitoring(refreshPeriodically: false) }
        .onDisappear { connection.stopMonitoring() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { connection.startMonitoring(refreshPeriodically: false) }
            else { connection.stopMonitoring() }
        }
        .loggedConfirmationDialog("Discard the saved recovery point?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { session.discardRecovery() }
        } message: { Text("This removes the saved route progress. It does not stop or clear a location already set on your phone.") }
    }
}

private struct RecoveryRouteMap: View {
    struct ID: Hashable {
        let tripID: UUID
        let savedAt: Date
    }

    let checkpoint: TripCheckpoint
    @State private var display: (line: MKPolyline, point: CLLocationCoordinate2D)?

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            if let display {
                MapPolyline(display.line).stroke(ElsepinTheme.accent, lineWidth: 4)
                Marker("Saved point", coordinate: display.point)
            }
        }
        .task {
            guard display == nil else { return }
            let trip = checkpoint.trip
            guard let route = await Task.detached(priority: .userInitiated, operation: { trip.plannedRoute }).value,
                  !Task.isCancelled, let line = await route.prepareMapPolyline(), !Task.isCancelled else { return }
            display = (line, route.track.point(at: checkpoint.metres).coordinate)
        }
    }
}

struct ReliabilityTestView: View {
    @EnvironmentObject private var recorder: ReliabilityRecorder
    @EnvironmentObject private var session: SpoofSession
    @State private var baselineID: Date?
    private var olderResults: [ReliabilityRun] { recorder.history.runs.filter { $0.id != recorder.run?.id } }
    private var baseline: ReliabilityRun? { olderResults.first { $0.id == baselineID } ?? olderResults.first }

    var body: some View {
        List {
            Section {
                Text("Compare sessions of similar length and phone use. Battery readings cover your whole iPhone.")
                    .foregroundStyle(.secondary)
            }.elsepinSettingsRows()
            if let run = recorder.run {
                Section(run.running ? "Test running" : "Last test") {
                    ReliabilityResultRows(run: run)
                    if run.running {
                        Button("End test") { recorder.finish() }.frame(minHeight: 44)
                    } else {
                        Button("Delete result", role: .destructive) { recorder.clear() }.frame(minHeight: 44)
                    }
                }.elsepinSettingsRows()
            }
            if !recorder.running {
                Section {
                    Button {
                        guard session.isSpoofing else { return }
                        recorder.start(confirmedAt: session.lastConfirmedAt, configuration: session.reliabilityConfiguration)
                    } label: {
                        Label(recorder.run == nil ? "Start test" : "Start another test", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }.buttonStyle(.borderedProminent).disabled(!session.isSpoofing)
                    if !session.isSpoofing { Text("Start a location session first.").font(.caption).foregroundStyle(.secondary) }
                }.elsepinSettingsRows()
            }
            if let run = recorder.run, let previous = baseline {
                Section("Compare with a previous test") {
                    Picker("Previous test", selection: Binding(get: { baseline?.id ?? previous.id }, set: { baselineID = $0 })) {
                        ForEach(olderResults) { result in
                            Text(result.startedAt.formatted(date: .abbreviated, time: .shortened)).tag(result.id)
                        }
                    }.pickerStyle(.menu)
                    ReliabilityComparisonRows(current: run, previous: previous)
                }.elsepinSettingsRows()
            }
            if !olderResults.isEmpty {
                Section {
                    ForEach(olderResults) { result in
                        NavigationLink {
                            List { Section { ReliabilityResultRows(run: result) }.elsepinSettingsRows() }
                                .elsepinSettingsScreen().loggedNavigationTitle("Test result").navigationBarTitleDisplayMode(.inline)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(result.startedAt.formatted(date: .abbreviated, time: .shortened))
                                Text("\(JourneyText.duration(result.duration)) · \(ReliabilityResultText.battery(result))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }.frame(minHeight: 44).fixedSize(horizontal: false, vertical: true)
                        }
                    }.onDelete { offsets in
                        let ids = olderResults.map(\.id)
                        for index in offsets { recorder.removeResult(id: ids[index]) }
                    }
                } header: { Text("Saved tests") } footer: { Text("The last eight completed tests stay on this iPhone.") }
                    .elsepinSettingsRows()
            }
            Section {
                SettingsHelp(title: "Understanding the result", lines: [
                    "Unconfirmed means Elsepin had no fresh evidence. iOS may have paused the app; it does not prove the spoof disappeared.",
                    "This watches your current session without sending extra location updates. It cannot check Find My or another person's screen.",
                    "Away from Elsepin includes other apps, interruptions and a locked screen. It is not a measurement of screen-off time. Low Power Mode timing uses its last observed setting.",
                    "Compare tests lasting at least 20 minutes under similar conditions. Other apps, brightness and signal strength affect battery change; it cannot be attributed to Elsepin alone.",
                    "Results stay here and contain no locations. Charging makes battery drops unsuitable for comparison. Stop spoofing also ends the test."
                ])
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Battery & reliability").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !olderResults.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        }
    }
}

private enum ReliabilityResultText {
    static func battery(_ run: ReliabilityRun) -> String {
        if run.chargingObserved { return "Charging detected" }
        guard let drop = run.batteryDrop else { return "Unavailable" }
        if drop == 0 { return "No change recorded" }
        return drop > 0 ? "Down \(drop) percentage points" : "Up \(-drop) percentage points"
    }
    static func time(_ seconds: TimeInterval?) -> String { seconds.map { JourneyText.duration($0) } ?? "Not recorded" }
}

private struct ReliabilityResultRows: View {
    let run: ReliabilityRun
    var body: some View {
        LabeledContent("Started", value: run.startedAt.formatted(date: .abbreviated, time: .shortened))
        LabeledContent("Observed time", value: JourneyText.duration(run.duration))
        LabeledContent("Phone battery", value: ReliabilityResultText.battery(run))
        LabeledContent("In Elsepin", value: ReliabilityResultText.time(run.usage?.inAppSeconds))
        LabeledContent("Away from Elsepin", value: ReliabilityResultText.time(run.usage?.awaySeconds))
        LabeledContent("Unconfirmed periods", value: "\(run.gapCount)")
        LabeledContent("Time unconfirmed", value: JourneyText.duration(run.totalUnconfirmed(at: run.lastObservedAt)))
        LabeledContent("Failed updates", value: "\(run.failedCommands)")
        DisclosureGroup("Test conditions") {
            LabeledContent("Low Power Mode time", value: ReliabilityResultText.time(run.usage?.lowPowerSeconds))
            if let configuration = run.configuration {
                LabeledContent("App build", value: configuration.appVersion)
                LabeledContent("Starting session", value: configuration.activity.title)
                LabeledContent("Find My checks at start", value: configuration.findMyEnabled ? "On" : "Off")
                LabeledContent("Live Activities at start", value: configuration.liveActivityEnabled ? "On" : "Off")
                if run.usage?.configurationChanged == true {
                    Text("Session type or checking options changed during this test.").font(.footnote).foregroundStyle(.secondary)
                }
            } else { Text("Setup details were not saved by this older version.").foregroundStyle(.secondary) }
        }
        if run.interrupted {
            Text("Elsepin closed before the test ended. Results stop at its last saved observation.")
                .foregroundStyle(ElsepinTheme.statusWarn).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ReliabilityComparisonRows: View {
    let current: ReliabilityRun
    let previous: ReliabilityRun
    var body: some View {
        comparison("Observed time", JourneyText.duration(current.duration), JourneyText.duration(previous.duration))
        comparison("Phone battery", ReliabilityResultText.battery(current), ReliabilityResultText.battery(previous))
        comparison("In Elsepin", ReliabilityResultText.time(current.usage?.inAppSeconds), ReliabilityResultText.time(previous.usage?.inAppSeconds))
        comparison("Away from Elsepin", ReliabilityResultText.time(current.usage?.awaySeconds), ReliabilityResultText.time(previous.usage?.awaySeconds))
        comparison("Unconfirmed periods", String(current.gapCount), String(previous.gapCount))
        comparison("Time unconfirmed", JourneyText.duration(current.totalUnconfirmed(at: current.lastObservedAt)),
                   JourneyText.duration(previous.totalUnconfirmed(at: previous.lastObservedAt)))
        let notes = ReliabilityHistory.comparisonNotes(current, previous)
        if !notes.isEmpty {
            DisclosureGroup("Comparison notes (\(notes.count))") {
                ForEach(notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
    private func comparison(_ label: String, _ now: String, _ before: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text("Current: \(now)").fixedSize(horizontal: false, vertical: true)
            Text("Previous: \(before)").fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}

struct PanelShortcutsView: View {
    @EnvironmentObject private var preferences: SessionPreferences
    private var canRemoveShortcut: Bool { preferences.panelShortcuts.count > 1 }

    var body: some View {
        List {
            Section {
                ForEach(preferences.panelShortcuts) { item in
                    SettingsRowLabel(item.title, systemImage: item.icon)
                        .settingsIconSeparator()
                        .accessibilityIdentifier("panelShortcuts.current.\(item.rawValue)")
                        .swipeActions(edge: .trailing) {
                            if canRemoveShortcut {
                                Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
                            }
                        }
                        .accessibilityActions {
                            if canRemoveShortcut {
                                Button("Remove", role: .destructive) { remove(item) }
                            }
                        }
                }
                .onMove { indices, destination in preferences.panelShortcuts.move(fromOffsets: indices, toOffset: destination) }
            } header: { Text("On your panel") } footer: {
                if preferences.panelShortcuts.count >= 3 {
                    Text("All 3 slots are full. Swipe left to remove a shortcut or tap Edit to reorder.")
                } else {
                    Text("Choose up to 3. Swipe left to remove or tap Edit to reorder.")
                }
            }.elsepinSettingsRows()
            if preferences.panelShortcuts.count < 3 {
                Section("Add a shortcut") {
                    ForEach(PanelShortcut.allCases.filter { !preferences.panelShortcuts.contains($0) }) { item in
                        Button {
                            guard preferences.panelShortcuts.count < 3, !preferences.panelShortcuts.contains(item) else { return }
                            preferences.panelShortcuts.append(item)
                        } label: {
                            HStack {
                                SettingsRowLabel(item.title, systemImage: item.icon)
                                Spacer()
                                Image(systemName: "plus.circle").accessibilityHidden(true)
                            }.contentShape(Rectangle())
                        }.settingsIconSeparator()
                    }
                }.elsepinSettingsRows()
            }
            Section {
                Button { preferences.panelShortcuts = PanelShortcut.defaults } label: {
                    SettingsRowLabel("Reset shortcuts", systemImage: "arrow.counterclockwise")
                }
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Panel shortcuts").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
    }

    private func remove(_ item: PanelShortcut) {
        guard canRemoveShortcut else { return }
        withAnimation { preferences.panelShortcuts.removeAll { $0 == item } }
    }
}
