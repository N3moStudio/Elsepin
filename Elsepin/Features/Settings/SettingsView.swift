import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.interfaceScale) private var scale
    var isRoot = false
    var guide: Binding<SpotlightStep?>? = nil
    private var currentStep: SpotlightStep? { guide?.wrappedValue }
    private var focus: SettingsDestination? { currentStep?.destination }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var updates: AppUpdateController
    @State private var search = ""
    @State private var selectedShortcut: SettingsDestination?
    @ObservedObject private var demo = DevModeController.shared

    var body: some View {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        let _ = ValidationJoystickSettingsTrace.current?.mark(.settingsBody)
        #endif
        NavigationStack {
            ScrollViewReader { scroll in
                directory
                    .safeAreaInset(edge: .bottom) { spotlight(directory: true) }
                    .task(id: focus) {
                        guard let focus else { return }
                        // Wait for the tab or preceding destination to finish its transition.
                        do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
                        scroll.scrollTo(focus, anchor: .center)
                    }
            }
            .navigationDestination(item: $selectedShortcut) { destination in
                if destination == .appearance && focus == .appearance {
                    ScrollViewReader { scroll in
                        destinationWithGuide(destination)
                            .task {
                                // Reveal the selector above the tour card after navigation.
                                do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
                                scroll.scrollTo("appearance.mapView", anchor: .center)
                            }
                    }
                } else {
                    destinationWithGuide(destination)
                }
            }
        }
    }

    private func destinationWithGuide(_ item: SettingsDestination) -> some View {
        destination(for: item)
            .safeAreaInset(edge: .bottom) {
                if item == focus { spotlight(directory: false) }
            }
    }

    private var directory: some View {
            List {
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                let _ = ValidationJoystickSettingsTrace.current?.mark(.listContent)
                #endif
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    settingsIdentity
                        .id(SettingsDestination.appearance)
                    directorySection("Safety & connection") {
                        safetyLink
                        connectionLink
                    }
                    Section {
                        let layout = typeSize >= .xxxLarge
                            ? AnyLayout(VStackLayout(spacing: 8))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                        layout {
                            shortcut(.minimizeMap, value: preferences.mapInterface.isMinimized ? "On" : "Off")
                            if typeSize < .xxxLarge {
                                Divider().padding(.vertical, 12).accessibilityHidden(true)
                            }
                            shortcut(.speeds, value: preferences.speedUnit.symbol)
                        }
                        .listRowInsets(EdgeInsets())
                        setting(.shortcuts)
                        LowPowerModeStatus()
                    } header: {
                        SettingsSectionHeading("Map & movement")
                    }.elsepinSettingsRows()
                    directorySection("Widgets & notifications") {
                        setting(.widgets)
                        setting(.activity)
                        setting(.notifications)
                    }
                    directorySection("Data & privacy") {
                        setting(.privacy)
                        setting(.backup)
                    }
                    directorySection("Help, updates & about") {
                        if guide != nil { replayTutorial }
                        setting(.report)
                        setting(.diagnostics)
                        if demo.enabled {
                            NavigationLink { DemoSettingsView() } label: {
                                SettingsRowLabel("Dev Mode · Demo data", systemImage: "hammer")
                            }.settingsIconSeparator()
                        }
                        if let release = updates.notice {
                            AppUpdateNotice(release: release) { updates.dismiss(release) }
                        }
                        setting(.updates)
                        setting(.about)
                    }
                } else {
                    let matches = SettingsDestination.results(for: search)
                    let undoMatches = MovementSettingSearch.undo(search)
                    let powerMatches = MovementSettingSearch.power(search)
                    #if ELSEPIN_TUNNEL_SIGNING_CHECK
                    let vpnMatches = "Development VPN (Experimental) LocalDevVPN tunnel".localizedCaseInsensitiveContains(
                        search.trimmingCharacters(in: .whitespacesAndNewlines))
                    #else
                    let vpnMatches = false
                    #endif
                    if matches.isEmpty && !vpnMatches && !undoMatches && !powerMatches { ContentUnavailableView.search(text: search).listRowBackground(Color.clear) }
                    else {
                        directorySection("Results") {
                            if undoMatches { TeleportUndoSetting().id(AppDataWorkspace.shared.context.generation) }
                            if powerMatches { LowPowerModeStatus() }
                            #if ELSEPIN_TUNNEL_SIGNING_CHECK
                            if vpnMatches { developmentVPNLink }
                            #endif
                            ForEach(matches) { item in
                                if item == .tutorial { if guide != nil { replayTutorial } }
                                else if item == .sessionSafety { safetyLink }
                                else if item == .connection { connectionLink }
                                else { setting(item) }
                            }
                        }
                    }
                }
            }
            .elsepinSettingsScreen().loggedNavigationTitle("Settings")
            .navigationBarTitleDisplayMode(isRoot ? .large : .inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find a setting")
            .contentMargins(.top, 8, for: .scrollContent)
            .toolbar {
                if !isRoot { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
    }

    @ViewBuilder private func highlight(_ item: SettingsDestination) -> some View {
        ElsepinPalette.surface.overlay {
            if focus == item {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ElsepinTheme.accent.opacity(0.1))
                    .strokeBorder(ElsepinTheme.accent, lineWidth: 2)
                    .padding(3)
            }
        }
    }

    private var safetyLink: some View {
        Button { selectedShortcut = .sessionSafety } label: {
            HStack(spacing: SettingsColumn.gap) {
                SettingsDirectoryIcon(symbol: SettingsDestination.sessionSafety.symbol)
                Text("Session safety")
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).settingsIconSeparator().accessibilityIdentifier("settings.sessionSafety")
            .listRowBackground(highlight(.sessionSafety))
            .id(SettingsDestination.sessionSafety)
    }

    private var connectionLink: some View {
        Button { selectedShortcut = .connection } label: {
            HStack {
                SettingsConnectionSummary()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsIconSeparator()
        .accessibilityIdentifier("settings.connection")
        .listRowBackground(highlight(.connection))
        .id(SettingsDestination.connection)
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        .onAppear { ValidationJoystickSettingsTrace.current?.connectionAppeared() }
        #endif
    }

    private var replayTutorial: some View {
        Button {
            search = ""
            if let guide { guide.wrappedValue = .search }
        } label: {
            HStack(spacing: SettingsColumn.gap) {
                SettingsDirectoryIcon(symbol: SettingsDestination.tutorial.symbol)
                Text("Replay tutorial")
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsIconSeparator()
        .accessibilityHint("Replay the tour without changing your session.")
        .accessibilityIdentifier("settings.replayTour")
    }

    @ViewBuilder private func spotlight(directory: Bool) -> some View {
        if let step = currentStep, let item = step.destination {
            SettingsSpotlight(step: step, directory: directory, skip: {
                selectedShortcut = nil
                guide?.wrappedValue = nil
            }, advance: {
                if directory {
                    search = ""
                    selectedShortcut = item
                } else {
                    selectedShortcut = nil
                    guide?.wrappedValue = SpotlightStep(rawValue: step.rawValue + 1)
                }
            })
        }
    }

    private func directorySection<Rows: View>(_ title: LocalizedStringKey,
                                              @ViewBuilder rows: () -> Rows) -> some View {
        Section {
            rows()
        } header: {
            SettingsSectionHeading(title)
        }
        .elsepinSettingsRows()
    }

    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    private var developmentVPNLink: some View {
        NavigationLink { DevelopmentTunnelSettingsView() } label: {
            HStack(spacing: SettingsColumn.gap) {
                SettingsDirectoryIcon(symbol: "lock.shield")
                Text("Development VPN (Experimental)").foregroundStyle(.primary)
            }.frame(minHeight: 44)
        }.settingsIconSeparator().accessibilityIdentifier("settings.vpn")
    }
    #endif

    private var settingsIdentity: some View {
        Section {
            Button { selectedShortcut = .appearance } label: {
                HStack(spacing: 15) {
                    if !typeSize.isAccessibilitySize {
                        SettingsThemeSample(style: preferences.visualStyle, icon: preferences.iconSelection)
                    }
                    VStack(alignment: .leading, spacing: 5 + scale.extraTextSpacing) {
                        Text("Appearance").elsepinTitle(.title2).foregroundStyle(.primary)
                        Text("\(preferences.visualStyle.title) · \(preferences.iconSelection.title)")
                            .elsepinSupportingText()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(20)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .accessibilityLabel("Appearance")
            .accessibilityValue("\(preferences.visualStyle.title) theme, \(preferences.iconSelection.title) icon")
            .accessibilityIdentifier("settings.appearance")
            .listRowBackground(highlight(.appearance))
            .listRowInsets(EdgeInsets())
        }.elsepinSettingsRows()
    }

    private func shortcut(_ item: SettingsDestination, value: String) -> some View {
        Button { selectedShortcut = item } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: item.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ElsepinTheme.accent)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3 + scale.extraTextSpacing) {
                    Text(item.title).font(.headline).foregroundStyle(.primary)
                    Text(value).elsepinSupportingText()
                }.fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityLabel(item.title)
        .accessibilityValue(value)
        .accessibilityIdentifier(item == .minimizeMap ? "settings.minimize" : "settings.speeds")
    }

    private func currentValue(for item: SettingsDestination) -> String? {
        switch item {
        case .appearance: return preferences.visualStyle.title
        case .minimizeMap: return preferences.mapInterface.isMinimized ? "On" : "Off"
        case .activity: return preferences.liveActivities ? "On" : "Off"
        case .speeds: return preferences.speedUnit.symbol
        case .updates: return updates.availableUpdate == nil ? nil : "New"
        default: return nil
        }
    }

    @ViewBuilder private func setting(_ item: SettingsDestination) -> some View {
        let value = currentValue(for: item)
        let link = NavigationLink { destination(for: item) } label: {
            HStack(spacing: SettingsColumn.gap) {
                SettingsDirectoryIcon(symbol: item.symbol)
                VStack(alignment: .leading, spacing: 4 + scale.extraTextSpacing) {
                    Text(item.title).foregroundStyle(.primary)
                    if item == .report {
                        Text("Automatic details omit locations").elsepinSupportingText()
                    } else if item == .diagnostics {
                        Text("Developer logs include exact locations").elsepinSupportingText()
                    }
                    if typeSize.isAccessibilitySize, let value {
                        Text(value).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
                Spacer(minLength: 4)
                if !typeSize.isAccessibilitySize, let value {
                    Text(value).font(.subheadline).foregroundStyle(.secondary)
                }
            }.frame(minHeight: 44)
        }.settingsIconSeparator()
        if let value {
            let valued = link.accessibilityLabel(item.title).accessibilityValue(value)
            if item == .minimizeMap { valued.accessibilityIdentifier("settings.minimize") }
            else { valued }
        } else {
            link
        }
    }

    @ViewBuilder private func destination(for item: SettingsDestination) -> some View {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        let _ = ValidationJoystickSettingsTrace.current?.mark(.destination)
        #endif
        switch item {
        case .sessionSafety: SessionSafetyView()
        case .safetyNotice: SafetyNoticeView()
        case .tutorial: replayTutorial
        case .minimizeMap: MapInterfaceSettingsView()
        case .updates:
            List { AppUpdateStatusSection() }.elsepinSettingsScreen().loggedNavigationTitle("Software updates").navigationBarTitleDisplayMode(.inline)
        case .connection: ConnectionSettingsView()
        case .appearance: AppearanceSettingsView()
        case .activity, .notifications:
            List { SessionSettingsSections(category: item == .activity ? .activity : .warnings) }
                .elsepinSettingsScreen().loggedNavigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
        case .privacy: PrivacySettingsView()
        case .speeds: UsualSpeedsSettingsView()
        case .shortcuts: PanelShortcutsView()
        case .widgets: HomeWidgetsSettingsView()
        case .recovery: TripRecoveryView()
        case .demo: DemoSettingsView()
        case .remoteFindMy: FindMyChecksView()
        case .report: ProblemReportView()
        case .diagnostics:
            List {
                DeveloperLogExportSection()
                Section {
                    NavigationLink { DemoSettingsView() } label: {
                        SettingsRowLabel(SettingsDestination.demo.title, systemImage: SettingsDestination.demo.symbol)
                    }.settingsIconSeparator()
                }.elsepinSettingsRows()
            }.elsepinSettingsScreen()
                .loggedNavigationTitle("Diagnostics").navigationBarTitleDisplayMode(.inline)
        case .about: ElsepinAboutSettingsView()
        case .backup: LibraryBackupView()
        }
    }

}

struct SettingsSectionHeading: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.primary)
            .textCase(nil)
    }
}

private struct LowPowerModeStatus: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle(isOn: Binding(get: { session.mapLowPower }, set: { preferences.mapPower = $0 ? .on : .off })) {
                HStack(spacing: SettingsColumn.gap) {
                    SettingsDirectoryIcon(symbol: "battery.50percent")
                    Text("Low Power Mode")
                }
            }
            .accessibilityIdentifier("settings.lowPowerMode")
            if preferences.mapPower == .followPhone {
                Text("Follows your iPhone. Saves power by refreshing the map less often.")
                    .elsepinSupportingText().padding(.leading, SettingsColumn.label)
            } else {
                Button("Follow iPhone again") { preferences.mapPower = .followPhone }
                    .font(.subheadline.weight(.medium)).buttonStyle(.borderless)
                    .padding(.leading, SettingsColumn.label).accessibilityIdentifier("settings.powerAuto")
            }
        }
        .padding(.vertical, 4)
        .settingsIconSeparator()
    }
}

// Keep the icon column independent of each SF Symbol's intrinsic width.
// Text-only rows keep the platform separator. Rows with icons start the
// separator at the label so it never cuts through the icon column.
private enum SettingsColumn {
    static let icon: CGFloat = 28
    static let gap: CGFloat = 14
    static let label = icon + gap
}

extension View {
    func settingsIconSeparator() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading] + SettingsColumn.label
        }
    }
}

struct SettingsRowLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: SettingsColumn.gap) {
            SettingsDirectoryIcon(symbol: systemImage)
            Text(title).multilineTextAlignment(.leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct SettingsDirectoryIcon: View {
    @Environment(\.elsepinVisualStyle) private var style
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .resizable().scaledToFit()
            .font(.body.weight(.medium))
            .foregroundStyle(ElsepinPalette.color(.secondary, style: style))
            .frame(width: symbol == "battery.50percent" ? 23 : 20, height: 20)
            .frame(width: SettingsColumn.icon, height: 28)
            .accessibilityHidden(true)
    }
}

/// The active icon sits on two print swatches from the selected theme.
private struct SettingsThemeSample: View {
    let style: ElsepinVisualStyle
    let icon: ElsepinIconSelection

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        ZStack {
            shape.fill(ElsepinPalette.color(.secondary, style: style).opacity(0.40))
                .rotationEffect(.degrees(-15))
                .offset(x: -8, y: 1)
            shape.fill(ElsepinPalette.color(.accent, style: style))
                .rotationEffect(.degrees(-7))
                .offset(x: -3)
            ElsepinAppIconPreview(selection: icon, size: 54)
                .offset(x: 3, y: -1)
        }
        .frame(width: 54, height: 54)
        .padding(.leading, 10).padding(.vertical, 5)
        .accessibilityHidden(true)
    }
}

private struct SettingsConnectionSummary: View {
    @Environment(\.interfaceScale) private var scale
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    var body: some View {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        let _ = ValidationJoystickSettingsTrace.current?.mark(.summary)
        #endif
        ForegroundTimeline(enabled: session.hasSession) { _ in
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            let _ = ValidationJoystickSettingsTrace.current?.mark(.timeline)
            #endif
            HStack(spacing: SettingsColumn.gap) {
                SettingsDirectoryIcon(symbol: SettingsDestination.connection.symbol)
                VStack(alignment: .leading, spacing: 4 + scale.extraTextSpacing) {
                    Text("Connection").font(.body).foregroundStyle(.primary)
                    let needsPairing = !pairing.hasPairingFile && !session.hasSession
                    Text(needsPairing ? "Pair your iPhone" : session.statusTitle)
                        .font(.subheadline)
                        .foregroundStyle(needsPairing || session.showsClosedSessionNotice ? ElsepinPalette.color(.muted) : session.effectivePhase.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
    }
}

/// Details stay available without filling the screen before someone needs them.
struct SettingsHelp: View {
    var title = "How it works"
    let lines: [String]
    var body: some View {
        DisclosureGroup {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index]).font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 3)
            }
        } label: {
            Label(title, systemImage: "questionmark.circle")
                .font(.subheadline).foregroundStyle(.primary)
                .padding(.vertical, 3)
        }
    }
}

struct ConnectionSettingsView: View {
    @State private var showPairOnDevice = false
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var showSetupChecklist = false

    var body: some View {
        List {
            SessionSettingsSections(category: .connection)
            ConnectionPairingSection(showPairOnDevice: $showPairOnDevice)
            Section {
                Button { showSetupChecklist = true } label: {
                    SettingsRowLabel("Review setup checklist", systemImage: "checklist")
                }
                .settingsIconSeparator()
                .disabled(session.hasSession || session.isBusy || session.clearUnconfirmed)
                NavigationLink { DevelopmentTunnelSettingsView() } label: {
                    SettingsRowLabel("Development tunnel", systemImage: "network")
                }
                .settingsIconSeparator()
                .accessibilityIdentifier("settings.developmentTunnel")
            } footer: {
                if session.clearUnconfirmed { Text("Tap Retry clear before reviewing setup.") }
                else if session.hasSession { Text("Stop the current session before reviewing setup.") }
                else if session.isBusy { Text("Setup will be available when the current request finishes.") }
            }.elsepinSettingsRows()
            Section("Connection checks") {
                Stepper(value: $preferences.connectionCheckSeconds, in: 3...15) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check interval")
                        Text("\(preferences.connectionCheckSeconds) seconds").elsepinSupportingText()
                    }
                }.frame(minHeight: 44)
                NavigationLink { FindMyChecksView() } label: {
                    SettingsRowLabel(SettingsDestination.remoteFindMy.title, systemImage: SettingsDestination.remoteFindMy.symbol)
                }.settingsIconSeparator()
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Connection").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPairOnDevice) { PairOnDeviceView() }
        .sheet(isPresented: $showSetupChecklist) {
            SetupFlowView(initialStep: SetupGate.initialStep(hasPairingFile: pairing.hasPairingFile), isReview: true, onFinished: {
                SetupGate.markComplete(); showSetupChecklist = false
            }, onSkip: { showSetupChecklist = false })
        }
    }
}

struct ConnectionPairingSection: View {
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @State private var showImporter = false
    @Binding var showPairOnDevice: Bool
    @State private var confirmRemovePairing = false
    @State private var confirmRestorePairing = false
    @State private var pairingError: String?
    private var pairingChangeBlocked: Bool { session.hasSession || session.isBusy }
    private var supportsOnDevicePairing: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        // Exercise navigation without calling an iOS pairing service. The two
        // OS-gated jobs use the normal availability check on iOS 27.
        if ValidationFixture.enabled && ProcessInfo.processInfo.arguments.contains("--pairing-ui-fixture") {
            return true
        }
        #endif
        if #available(iOS 27.0, *) { return true }
        return false
    }

    var body: some View {
        Section {
            Label(pairing.unreadable ? "Pairing file unreadable" : (pairing.hasPairingFile ? "Pairing file ready" : "Pairing needed"),
                  systemImage: pairing.hasPairingFile ? "checkmark.circle" : "exclamationmark.circle")
                .foregroundStyle(pairing.hasPairingFile ? ElsepinTheme.statusGood : ElsepinTheme.statusWarn)
                .settingsIconSeparator()
                .accessibilityIdentifier("connection.pairingStatus")
            if let pairingError = pairingError ?? pairing.lastError {
                Text(pairingError).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            }
            if pairing.canRestorePairing {
                Button("Restore previous pairing", systemImage: "arrow.uturn.backward") {
                    confirmRestorePairing = true
                }.disabled(pairingChangeBlocked)
                .confirmationDialog("Restore the previous pairing?", isPresented: $confirmRestorePairing,
                                    titleVisibility: .visible) {
                    Button("Restore pairing") {
                        guard canReplacePairing(), pairing.canRestorePairing else { return }
                        do { try pairing.restorePreviousPairing(); pairingError = nil }
                        catch { pairingError = "The previous pairing could not be restored." }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This replaces the current pairing. Check the connection afterward.")
                }
            }
            if pairing.hasPairingFile || pairing.unreadable || pairing.canRestorePairing {
                DisclosureGroup {
                    if supportsOnDevicePairing { pairOnDevice }
                    importFile
                    pasteFile
                    Button("Remove pairing file", role: .destructive) { confirmRemovePairing = true }
                        .elsepinRowAction(destructive: true)
                        .disabled(session.clearUnconfirmed)
                    Text("Use an RPPairing file from idevice_pair. SideStore files are separate.")
                        .elsepinSupportingText(.footnote)
                } label: {
                    SettingsRowLabel("Manage pairing", systemImage: "key")
                }.settingsIconSeparator().disabled(pairingChangeBlocked)
            } else {
                if supportsOnDevicePairing {
                    pairOnDevice.disabled(pairingChangeBlocked)
                }
                importFile.disabled(pairingChangeBlocked)
                DisclosureGroup {
                    pasteFile
                    Text("Use an RPPairing file from idevice_pair. SideStore files are separate.")
                        .elsepinSupportingText(.footnote)
                } label: {
                    SettingsRowLabel("More pairing options", systemImage: "ellipsis.circle")
                }.settingsIconSeparator().disabled(pairingChangeBlocked)
            }
        } header: {
            Text("iPhone pairing")
        } footer: {
            if session.hasSession {
                Text("Stop spoofing before changing this iPhone’s pairing.")
            } else if session.isBusy {
                Text("Wait for the current request to finish before changing pairing.")
            } else if session.clearUnconfirmed && pairing.hasPairingFile {
                Text("You can replace the pairing file if needed. Tap Retry clear on the map before removing it.")
            } else if !pairing.hasPairingFile && !supportsOnDevicePairing {
                Text("Create an RPPairing file with idevice_pair on a computer.")
            }
        }
        .elsepinSettingsRows()
        .sheet(isPresented: $showImporter) {
            PairingDocumentPicker(onPick: { url in
                showImporter = false
                guard canReplacePairing() else { return }
                do { try pairing.importPairing(from: url) }
                catch { pairingError = error.localizedDescription }
            }, onCancel: { showImporter = false }).ignoresSafeArea()
        }
        .loggedConfirmationDialog("Remove this iPhone’s pairing?", isPresented: $confirmRemovePairing, titleVisibility: .visible) {
            Button("Remove pairing", role: .destructive) {
                guard !session.clearUnconfirmed, canReplacePairing() else { return }
                do { try pairing.removePairing(); pairingError = nil }
                catch { pairingError = error.localizedDescription }
            }
        } message: { Text("This removes the pairing and any recovery copy. Saved places and routes stay here.") }
    }

    private var pairOnDevice: some View {
        Button("Pair on this iPhone", systemImage: "key") {
            pairingError = nil
            showPairOnDevice = true
        }
            .buttonStyle(ElsepinActionStyle(kind: pairing.hasPairingFile ? .row : .primary,
                                         immediatePress: true, compact: true, fullWidth: true))
            .accessibilityIdentifier("connection.pairOnDevice")
    }

    private var importFile: some View {
        Button("Import pairing file", systemImage: "square.and.arrow.down") {
            pairingError = nil
            showImporter = true
        }
            .buttonStyle(ElsepinActionStyle(kind: !pairing.hasPairingFile && !supportsOnDevicePairing ? .primary : .row,
                                         immediatePress: true, compact: true, fullWidth: true))
            .accessibilityIdentifier("connection.importPairing")
    }

    private var pasteFile: some View {
        Button("Paste pairing file", systemImage: "document.on.clipboard") {
            guard canReplacePairing() else { return }
            do { try pairing.importPairingFromClipboard(); pairingError = nil }
            catch { pairingError = error.localizedDescription }
        }.buttonStyle(ElsepinActionStyle(kind: .row))
    }

    private func canReplacePairing() -> Bool {
        guard !pairingChangeBlocked else {
            pairingError = "Stop spoofing before changing this iPhone’s pairing."
            return false
        }
        return true
    }
}

struct DevelopmentTunnelSettingsView: View {
    @EnvironmentObject private var session: SpoofSession
    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    @EnvironmentObject private var preferences: SessionPreferences
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @State private var tunnelIP = TunnelConfig.externalIP
    @State private var showLocalDevVPN = false
    @State private var showWireGuard = false
    @State private var showClashMi = false
    @AppStorage(DevelopmentProvider.selectionKey) private var provider = DevelopmentProvider.localDevVPN.rawValue
    @StateObject private var connection = SetupConnectionModel()
    #if ELSEPIN_TUNNEL_SIGNING_CHECK
    @ObservedObject private var builtIn = DevelopmentTunnelController.shared
    @StateObject private var localConnection = SetupConnectionModel()
    #endif

    var body: some View {
        List {
            if DevelopmentProvider.showsDirectWiFi(selected: provider) {
                PairedDeveloperConnectionSection(connection: connection)
            }
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            Section {
                Toggle("Show VPN icon on map", isOn: $preferences.showVPNShortcut)
                    .accessibilityIdentifier("developmentTunnel.showMapShortcut")
                NavigationLink("External VPNs") {
                    List { externalConnectionSettings }
                        .elsepinSettingsScreen().navigationTitle("External VPNs").navigationBarTitleDisplayMode(.inline)
                        .onAppear { connection.startMonitoring() }
                        .onDisappear { connection.leftForeground() }
                }.accessibilityIdentifier("developmentTunnel.externalSettings")
                    .disabled(connection.nativeCheckOutstanding)
                NavigationLink("Built-in VPN") {
                    DevelopmentTunnelSigningSection(canStart: {
                        !session.hasSession && !session.clearUnconfirmed && session.canChangeTunnelAddress
                    }, controller: builtIn, connection: localConnection)
                    .elsepinSettingsScreen().navigationTitle("Built-in VPN").navigationBarTitleDisplayMode(.inline)
                }.accessibilityIdentifier("developmentTunnel.startupTest")
                    .disabled(connection.nativeCheckOutstanding)
            }.elsepinSettingsRows()
            #else
            externalConnectionSettings
            #endif
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Development tunnel").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLocalDevVPN, onDismiss: { connection.refreshTunnel() }) {
            LocalDevVPNSetupView(connection: connection)
        }
        .sheet(isPresented: $showClashMi, onDismiss: { connection.refreshTunnel() }) {
            ClashMiSetupView { connection.transportDidChange() }
        }
        .sheet(isPresented: $showWireGuard, onDismiss: {
            tunnelIP = TunnelConfig.externalIP
            connection.refreshTunnel()
        }) { WireGuardSetupView { connection.transportDidChange() } }
        .onAppear { if scenePhase == .active { connection.startMonitoring() } }
        .onDisappear { connection.leftForeground() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { connection.startMonitoring() }
            else { connection.leftForeground() }
        }
        .onChange(of: provider) { _, _ in
            tunnelIP = TunnelConfig.externalIP
            connection.refreshTunnel()
        }
    }

    @ViewBuilder private var externalConnectionSettings: some View {
        Section {
            if provider != DevelopmentProvider.directWiFi.rawValue {
                LabeledContent("Provider", value: provider)
                    .accessibilityIdentifier("developmentTunnel.provider")
                LabeledContent("VPN tunnel", value: connection.tunnelDetected ? "Detected" : "Not detected")
                    .accessibilityIdentifier("developmentTunnel.interface")
            }
            Button { showLocalDevVPN = true } label: {
                SettingsRowLabel("Set up LocalDevVPN", systemImage: "lock.shield")
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .settingsIconSeparator()
            .accessibilityIdentifier("localDevVPN.openOrInstall")
            .disabled(!session.canChangeTunnelAddress || session.hasSession || session.isBusy)
            Button { showWireGuard = true } label: {
                SettingsRowLabel("Set up WireGuard", systemImage: "shield.lefthalf.filled")
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .settingsIconSeparator()
            .disabled(!session.canChangeTunnelAddress || session.hasSession)
            Button { showClashMi = true } label: {
                SettingsRowLabel("Set up Clash Mi", systemImage: "network")
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .settingsIconSeparator()
            .accessibilityIdentifier("developmentTunnel.clashMi")
            .disabled(!session.canChangeTunnelAddress || session.hasSession || session.isBusy)
        } header: {
            #if !ELSEPIN_TUNNEL_SIGNING_CHECK
            Text("External VPNs")
            #endif
        } footer: {
            if connection.nativeCheckOutstanding {
                Text("Wait for the connection check to finish before switching VPNs.")
            } else if session.hasSession || !session.canChangeTunnelAddress {
                Text("Stop the current session before switching VPNs.")
            } else if provider != DevelopmentProvider.directWiFi.rawValue {
                Text("Use Check connection in the setup checklist to verify the paired service.")
            }
        }.elsepinSettingsRows()
            .disabled(connection.nativeCheckOutstanding)
            #if ELSEPIN_TUNNEL_SIGNING_CHECK
            .disabled(builtIn.isInUse)
            #endif
        if provider == DevelopmentProvider.localDevVPN.rawValue {
            Section {
                DisclosureGroup("Advanced connection settings") {
                    Group {
                        TextField("Device tunnel IP", text: $tunnelIP)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onSubmit(saveTunnelAddress)
                        Button("Save tunnel IP", action: saveTunnelAddress).buttonStyle(ElsepinActionStyle(kind: .row))
                    }.disabled(!session.canChangeTunnelAddress)
                    if !session.canChangeTunnelAddress {
                        Text("Stop spoofing to change the tunnel IP.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Default is \(TunnelConfig.defaultIP). Use the destination shown by your helper. You can paste an address ending in /32.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.elsepinSettingsRows()
                .disabled(connection.nativeCheckOutstanding)
        }
    }

    private func saveTunnelAddress() {
        guard session.canChangeTunnelAddress, !connection.nativeCheckOutstanding else { return }
        TunnelConfig.setTargetIP(tunnelIP)
        tunnelIP = TunnelConfig.externalIP
        connection.refreshTunnel()
    }
}

struct LocalDevVPNControlRow: View {
    @EnvironmentObject private var session: SpoofSession
    @AppStorage(DevelopmentProvider.selectionKey) private var provider = DevelopmentProvider.localDevVPN.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var canLaunch = LocalDevVPN.canLaunch
    @State private var showHelp = false
    private var selected: Bool { provider == DevelopmentProvider.localDevVPN.rawValue }

    var body: some View {
        let title = selected ? (canLaunch ? "Open LocalDevVPN" : "LocalDevVPN help") : "Use LocalDevVPN"
        Button {
            if !selected {
                guard !session.hasSession, session.canChangeTunnelAddress else { return }
                provider = DevelopmentProvider.localDevVPN.rawValue
                PhoneLink.disconnect()
            } else if canLaunch {
                LocalDevVPN.open { canLaunch = false; showHelp = true }
            } else {
                showHelp = true
            }
        } label: {
            SettingsRowLabel(title, systemImage: selected && !canLaunch ? "questionmark.circle" : "lock.shield")
        }
        .disabled(!selected && (session.hasSession || !session.canChangeTunnelAddress))
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .settingsIconSeparator()
        .accessibilityIdentifier("localDevVPN.openOrInstall")
        .onChange(of: scenePhase) { _, phase in if phase == .active { canLaunch = LocalDevVPN.canLaunch } }
        .alert("Connect LocalDevVPN", isPresented: $showHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Turn on the tunnel in LocalDevVPN, then return to Elsepin. If it’s already on, you can check the connection without opening the helper again.")
        }
    }
}

private struct ElsepinAboutSettingsView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 48.0
    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    ElsepinAppMark().foregroundStyle(ElsepinTheme.accent.gradient).frame(width: 72, height: 72).accessibilityHidden(true)
                    Text("Elsepin").font(.system(size: titleSize, weight: .bold)).tracking(-2)
                    ElsepinSignature()
                }.padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
            }.elsepinSettingsRows()
            Section {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Engine", value: "idevice DVT location simulation")
            }.elsepinSettingsRows()
            Section("Built on open source") {
                NavigationLink { ElsepinAcknowledgmentsView() } label: { Label("Licenses & acknowledgments", systemImage: "text.document") }
            }.elsepinSettingsRows()
        }.elsepinSettingsScreen().loggedNavigationTitle("About Elsepin").navigationBarTitleDisplayMode(.inline)
    }
}

struct PlacesView: View {
    @Environment(\.interfaceScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @ObservedObject private var bin = RecentlyDeletedStore.shared

    var isRoot = false
    var onTrip: (SavedTrip, PlannedRoute) -> Void = { _, _ in }
    var onPlace: (SavedPlace) -> Void = { _ in }
    var onCreateRoute: (() -> Void)? = nil
    var onImportGPX: ((URL) -> Void)? = nil

    private enum Category: String, CaseIterable {
        case favorites = "Favorites", pins = "Pins", routes = "Routes", areas = "Areas"

        var symbol: String {
            switch self {
            case .pins: "mappin"
            case .routes: "point.topleft.down.to.point.bottomright.curvepath"
            case .areas: "square.dashed"
            case .favorites: "star"
            }
        }

        var id: String { rawValue.lowercased() }
    }

    @State private var category = Category.favorites
    @State private var editingPath: SavedTrip?
    @State private var retryingPath = false
    @AppStorage(FavoriteOrder.key, store: AppDataWorkspace.defaults) private var favoriteOrder: Data = Data()
    @State private var editingOrder = false

    private var groupedEntries: [FavoriteEntry] {
        let pins = session.favorites.map(FavoriteEntry.pin)
        let trips = library.trips.filter(\.isFavorite).map(FavoriteEntry.trip)
        let areas = session.namedAreas.filter { $0.favorite == true }.map(FavoriteEntry.area)
        return pins + trips + areas
    }

    private var orderedIDs: [String] {
        (try? JSONDecoder().decode([String].self, from: favoriteOrder)) ?? []
    }
    @Namespace private var categorySelection
    @State private var pinEditor: PinDraft?
    @State private var areaEditor: NamedAreaDraft?
    @State private var deletingPlace: SavedPlace?
    @State private var choosingGPX = false

    private var favoriteCount: Int {
        session.favorites.count + library.trips.lazy.filter(\.isFavorite).count + session.namedAreas.lazy.filter { $0.favorite == true }.count
    }
    private var canImportGPX: Bool {
        onImportGPX != nil && library.isReady && !session.isBusy && !session.isStopping &&
            !session.routeStopping && !session.clearUnconfirmed
    }
    private var canCreateRoute: Bool {
        onCreateRoute != nil && library.isReady && session.journey == nil && !session.isBusy
    }

    var body: some View {
        NavigationStack {
            content
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background { ElsepinCanvas() }
                .listRowSpacing(0)
                .listSectionSpacing(16 + scale.extraTextSpacing)
                .safeAreaInset(edge: .bottom, spacing: 0) { addControl }
                .loggedNavigationTitle("Library")
                .onChange(of: category) { _, _ in library.cancelSelection() }
                .onDisappear { library.cancelSelection() }
                .navigationBarTitleDisplayMode(isRoot ? .large : .inline)
                .sheet(isPresented: $editingOrder) {
                    FavoriteOrderEditor(grouped: groupedEntries, order: orderedIDs) { ids in
                        favoriteOrder = (try? JSONEncoder().encode(ids)) ?? Data()
                    }
                }
                .toolbar {
                    if category == .routes, onImportGPX != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Import GPX") {
                                library.cancelSelection()
                                choosingGPX = true
                            }
                            .disabled(!canImportGPX)
                            .opacity(canImportGPX ? 1 : 0.45)
                            .accessibilityIdentifier("library.importGPX")
                            .accessibilityHint("Choose a downloaded route to review before starting.")
                        }
                    }
                    if category == .favorites && library.isReady && favoriteCount > 1 {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Edit order") { editingOrder = true }
                                .accessibilityIdentifier("favorites.order")
                        }
                    }
                    if !isRoot {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    }
                }
                .modifier(GPXFilePicker(presented: $choosingGPX) { url in
                    guard library.isCurrentWorkspace else { return }
                    onImportGPX?(url)
                })
                // A sorted Favorites row may disappear while the library reloads.
                // Keep the editor and its point undo stack above that changing list.
                .sheet(item: $editingPath, onDismiss: { retryingPath = false }) { trip in
                    PathEditorSheet(title: "Edit path", points: trip.points,
                                    hasStops: !trip.stops.isEmpty || !(trip.travelSections ?? []).isEmpty,
                                    savedPath: true) { points in
                        // A second, explicit Save applies only to this route and
                        // uses the reloaded labels, stops and previous version.
                        let target = retryingPath ? library.trips.first { $0.id == trip.id && $0.source == .drawn } : trip
                        guard let target else { return "This trip is no longer saved." }
                        if library.replaceDrawnPath(target, points: points) { return nil }
                        retryingPath = library.recoveringEdit
                        return library.error ?? "Couldn't save this path."
                    }
                }
                .fullScreenCover(item: $pinEditor) { draft in PinEditor(draft: draft) }
                .fullScreenCover(item: $areaEditor) { draft in
                    NamedAreaEditor(draft: draft) { area in
                        session.replaceNamedAreas(session.namedAreas.filter { $0.id != area.id } + [area])
                    }
                }
                .loggedAlert("Delete pin?", isPresented: Binding(get: { deletingPlace != nil }, set: { if !$0 { deletingPlace = nil } })) {
                    Button("Cancel", role: .cancel) { deletingPlace = nil }
                    if let place = deletingPlace {
                        Button("Delete pin", role: .destructive) {
                            session.removeFavorite(place)
                            deletingPlace = nil
                        }
                    }
                } message: {
                    Text("\(deletingPlace?.displayName ?? "This pin") will move to Recently Deleted.")
                }
        }
    }

    private var content: some View {
        List {
            // The category strip and the rows share one scroll offset, including
            // a pull past the large title on a short or empty list.
            Section {
                categoryNavigation
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if (category == .favorites || category == .pins) && session.savedPinRecoveryCount > 0 {
                Section {
                    NavigationLink { SavedPlaceRecoveryView() } label: {
                        Label("Some saved-place data couldn't be read. Review recovery copies.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                    }
                }.elsepinSettingsRows()
            }
            switch category {
            case .pins:
                pins
            case .routes:
                Section {
                    if library.isReady && session.journey != nil { routeAvailability }
                    SavedTripsSection(onChoose: onTrip, favoritesOnly: false, editingPath: $editingPath)
                }.elsepinSettingsRows()
            case .areas:
                Section { NamedAreasSection(onEdit: editArea) }.elsepinSettingsRows()
            case .favorites:
                favorites
            }
            if bin.items.contains(where: { $0.isUnexpired(at: Date()) }) {
                Section {
                    NavigationLink { RecentlyDeletedView() } label: {
                        Label("Recently Deleted", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("library.recentlyDeleted")
                }.elsepinSettingsRows()
            } else if let error = bin.error {
                Section {
                    Text(error).elsepinSupportingText().foregroundStyle(ElsepinTheme.statusWarn)
                }.elsepinSettingsRows()
            }
        }
    }

    private var routeAvailability: some View {
        Label("Preview or import another route without changing your current trip.", systemImage: "map")
            .elsepinSupportingText()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("library.routeAvailability")
    }

    @ViewBuilder private var categoryNavigation: some View {
        if typeSize.isAccessibilitySize {
            categoryMenu
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(Category.allCases, id: \.self) { categoryCell($0) }
                }
                .padding(3)
                .background(.regularMaterial, in: Capsule())
                .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: category)

                categoryMenu
            }
        }
    }

    private func categoryCell(_ item: Category) -> some View {
        let selected = item == category
        let count = itemCount(item)
        return Button {
            category = item
        } label: {
            Text(item.rawValue)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? ElsepinTheme.accent : Color.primary)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.09))
                            .matchedGeometryEffect(id: "selection", in: categorySelection)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityValue(count.map { $0 == 1 ? "1 item" : "\($0) items" } ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("library.category." + item.id)
    }

    private var categoryMenu: some View {
        Menu {
            Picker("Library category", selection: $category) {
                ForEach(Category.allCases, id: \.self) { item in
                    Label(item.rawValue, systemImage: item.symbol).tag(item)
                }
            }
        } label: {
            HStack(spacing: 12) {
                Label(category.rawValue, systemImage: category.symbol)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .elsepinGlass(.regular, allowInLowPower: false, in: Capsule())
        .accessibilityLabel("Library category")
        .accessibilityValue(category.rawValue)
        .accessibilityIdentifier("library.category")
    }

    private func itemCount(_ category: Category) -> Int? {
        switch category {
        case .pins: session.pinReadFailed ? nil : session.savedPins.count
        case .routes: library.isReady ? library.trips.count : nil
        case .areas: session.areaReadFailed ? nil : session.namedAreas.count
        case .favorites: library.isReady ? favoriteCount : nil
        }
    }

    private var addControl: some View {
        Group {
            if category == .favorites {
                Menu {
                    Button("Add favorite pin", systemImage: "mappin") { addPin(favorite: true) }
                        .disabled(session.pinReadFailed || session.savedPins.count >= 1000)
                    if let onCreateRoute {
                        Button("Create a route", systemImage: Category.routes.symbol, action: onCreateRoute)
                            .disabled(!canCreateRoute)
                    }
                } label: {
                    addIcon
                }
                .accessibilityLabel("Add to Library")
            } else {
                Button {
                    switch category {
                    case .pins: addPin()
                    case .routes: onCreateRoute?()
                    case .areas: editArea(nil)
                    case .favorites: break
                    }
                } label: {
                    addIcon
                }
                .disabled(addDisabled)
                .accessibilityLabel(addTitle)
            }
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .frame(width: 48, height: 48)
        .accessibilityIdentifier("library.add." + category.id)
        .padding(.trailing, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var addIcon: some View {
        Image(systemName: "plus")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(ElsepinTheme.onAccent)
            .frame(width: 48, height: 48)
            .background(ElsepinTheme.accent, in: Circle())
            .contentShape(Rectangle())
    }

    private var addTitle: String {
        switch category {
        case .pins: "Add pin"
        case .routes: "Create a route"
        case .areas: "Draw a named area"
        case .favorites: "Add to Library"
        }
    }

    private var addDisabled: Bool {
        switch category {
        case .pins: session.pinReadFailed || session.savedPins.count >= 1000
        case .routes: !canCreateRoute
        case .areas: session.areaReadFailed || session.namedAreas.count >= 100
        case .favorites: false
        }
    }

    private func addPin(favorite: Bool = false) {
        let draft = PinDraft(place: nil, center: session.pin ?? session.simulated ?? session.realCoordinate)
        draft.favorite = favorite
        pinEditor = draft
    }

    private func editArea(_ area: NamedArea?) {
        areaEditor = NamedAreaDraft(area: area, center: session.pin ?? session.simulated ?? session.realCoordinate)
    }

    @ViewBuilder private var pins: some View {
        Section {
            if session.pinReadFailed {
                Text(BackupError.unreadablePins.localizedDescription)
                    .elsepinSupportingText().foregroundStyle(ElsepinTheme.statusWarn)
            } else if session.savedPins.isEmpty { Text("No pins").elsepinSupportingText() }
            ForEach(session.savedPins) { pinRow($0) }
        }.elsepinSettingsRows()
    }

    private var favorites: some View {
        Section {
            if library.isReady && session.journey != nil && library.trips.contains(where: \.isFavorite) {
                routeAvailability
            }
            if library.isReady && favoriteCount == 0 { Text("No favorites yet").elsepinSupportingText() }
            let order = orderedIDs
            if order.isEmpty || !library.isReady {
                ForEach(session.favorites) { pinRow($0) }
                SavedTripsSection(onChoose: onTrip, favoritesOnly: true, editingPath: $editingPath)
                NamedAreasSection(onEdit: editArea, favoritesOnly: true)
            } else {
                ForEach(FavoriteOrder.applying(order, to: groupedEntries)) { entry in
                    switch entry {
                    case .pin(let pin): pinRow(pin)
                    case .trip(let trip): SavedTripsSection(onChoose: onTrip, favoritesOnly: true, onlyTrip: trip, editingPath: $editingPath)
                    case .area(let area): NamedAreasSection(onEdit: editArea, favoritesOnly: true, onlyArea: area)
                    }
                }
                if let error = library.error { Text(error).font(.caption).foregroundStyle(ElsepinTheme.statusWarn) }
            }
        }.elsepinSettingsRows()
    }

    private func pinRow(_ place: SavedPlace) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Button { onPlace(place); if !isRoot { dismiss() } } label: {
                HStack(spacing: 10) {
                    if !typeSize.isAccessibilitySize {
                        LibraryItemIcon(kind: .pin)
                    }
                    VStack(alignment: .leading, spacing: 3 + scale.extraTextSpacing) {
                        Text(place.displayName).elsepinTitle(.body, fallbackWeight: .semibold)
                        Text(place.address.map { "Pin · " + $0 } ?? "Pin")
                            .elsepinSupportingText(.subheadline).lineLimit(2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 5)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .accessibilityLabel(place.displayName)
            .accessibilityValue(place.isFavorite ? "Favorite" : "Saved")
            .accessibilityHint("Shows this pin on the map.")

            HStack(spacing: 4) {
                Menu {
                    Button(place.isFavorite ? "Unfavorite" : "Favorite", systemImage: "star") {
                        session.togglePinFavorite(place)
                    }
                    Button("Edit pin", systemImage: "pencil") { pinEditor = PinDraft(place: place, center: place.coordinate) }
                    Button("Delete pin", systemImage: "trash", role: .destructive) { deletingPlace = place }
                } label: {
                    pinActionIcon("ellipsis", color: ElsepinTheme.accent)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Options for \(place.displayName)")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") { deletingPlace = place }.tint(.red)
            Button(place.isFavorite ? "Unfavorite" : "Favorite", systemImage: place.isFavorite ? "star.slash" : "star") {
                session.togglePinFavorite(place)
            }.tint(.orange)
        }
    }

    private func pinActionIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

struct LibraryItemIcon: View {
    enum Kind { case pin, route, area }
    let kind: Kind
    var body: some View {
        let symbol: String
        let tint: Color
        switch kind {
        case .pin: (symbol, tint) = ("mappin", Color(red: 0.80, green: 0.69, blue: 0.97))
        case .route: (symbol, tint) = ("point.topleft.down.to.point.bottomright.curvepath", Color(red: 0.50, green: 0.83, blue: 0.75))
        case .area: (symbol, tint) = ("square.dashed", Color(red: 0.91, green: 0.74, blue: 0.45))
        }
        return Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 29, height: 29)
            .background(tint.opacity(0.19), in: Circle())
            .accessibilityHidden(true)
    }
}

private enum FavoriteEntry: Identifiable {
    case pin(SavedPlace), trip(SavedTrip), area(NamedArea)

    var id: String {
        switch self {
        case .pin(let pin): return pin.favoriteOrderID
        case .trip(let trip): return "route:" + trip.id.uuidString
        case .area(let area): return "area:" + area.id.uuidString
        }
    }

    var label: Label<Text, Image> {
        switch self {
        case .pin(let pin): Label(pin.displayName, systemImage: "mappin")
        case .trip(let trip): Label(trip.name, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        case .area(let area): Label(area.name, systemImage: "square.dashed")
        }
    }
}

private struct FavoriteOrderEditor: View {
    @Environment(\.dismiss) private var dismiss
    let grouped: [FavoriteEntry]
    let save: ([String]) -> Void
    @State private var entries: [FavoriteEntry]
    @State private var custom: Bool

    init(grouped: [FavoriteEntry], order: [String], save: @escaping ([String]) -> Void) {
        self.grouped = grouped
        self.save = save
        _entries = State(initialValue: FavoriteOrder.applying(order, to: grouped))
        _custom = State(initialValue: !order.isEmpty)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entries) { entry in entry.label.lineLimit(1) }
                        .onMove { offsets, destination in
                            entries.move(fromOffsets: offsets, toOffset: destination)
                            custom = true
                        }
                } footer: { Text("Drag to mix pins, routes and areas. New favorites appear at the end of a custom order.") }
                .elsepinSettingsRows()
                Section {
                    Button("Reset to grouped order") { entries = grouped; custom = false }
                        .disabled(!custom)
                        .accessibilityIdentifier("favorites.resetOrder")
                }.elsepinSettingsRows()
            }
            .environment(\.editMode, .constant(.active))
            .elsepinSettingsScreen()
            .navigationTitle("Favorite order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save(custom ? entries.map(\.id) : [])
                        dismiss()
                    }
                }
            }
        }
    }
}

struct TeleportUndoSetting: View {
    @AppStorage(TeleportUndo.key, store: AppDataWorkspace.defaults) private var seconds = TeleportUndo.defaultSeconds
    var body: some View {
        Picker(selection: Binding(get: { TeleportUndo.seconds(seconds) }, set: { seconds = $0 })) {
            ForEach(TeleportUndo.choices, id: \.self) { duration in
                Text("\(duration) seconds").tag(duration)
            }
        } label: {
            SettingsRowLabel("Teleport undo", systemImage: "arrow.uturn.backward")
        }
        .pickerStyle(.menu)
        .settingsIconSeparator()
        .accessibilityHint("How long the Undo button stays on the map after a second teleport.")
        .accessibilityIdentifier("settings.teleportUndo")
    }
}

#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
extension SettingsView {
    // Mount the same destinations as the directory, excluding the tutorial action.
    func auditDestination(_ item: SettingsDestination) -> some View { destination(for: item) }
}
#endif
