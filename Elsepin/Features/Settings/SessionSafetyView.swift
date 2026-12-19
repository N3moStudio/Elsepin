import SwiftUI

/// Session time includes pauses, held locations and changes of movement mode.
struct SessionSafetyView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var pairing: PairingStore

    var body: some View {
        List {
            if session.hasSession, let start = session.startedAt {
                Section("Current session") {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        sessionCard(start: start, now: context.date)
                    }
                    Button { session.stop(pairing: pairing) } label: {
                        Label("Stop now", systemImage: "stop.circle")
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(SafetyActionStyle(tone: .stop))
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("safety.stop")
                }.elsepinSettingsRows()
            }
            Section {
                durationPicker("Auto-stop", id: "limit", selection: $preferences.autoStopMinutes,
                               choices: SessionSafety.autoStopOptions)
                durationPicker("Check in", id: "interval", selection: $preferences.reminderMinutes,
                               choices: SessionSafety.checkInOptions)
            } header: {
                SettingsSectionHeading("Session limits")
            } footer: {
                Text("Time starts with the session and includes pauses and held locations. Check-ins never extend the deadline.")
            }.elsepinSettingsRows()
            Section {
                TeleportUndoSetting().id(AppDataWorkspace.shared.context.generation)
                NavigationLink { TripRecoveryView() } label: {
                    SettingsRowLabel(SettingsDestination.recovery.title, systemImage: SettingsDestination.recovery.symbol)
                }
                .settingsIconSeparator()
                .accessibilityIdentifier("safety.recovery")
                NavigationLink { SafetyNoticeView() } label: {
                    SettingsRowLabel(SettingsDestination.safetyNotice.title, systemImage: SettingsDestination.safetyNotice.symbol)
                }
                .settingsIconSeparator()
                .accessibilityIdentifier("safety.notice")
            } header: {
                SettingsSectionHeading("Recovery & guidance")
            }.elsepinSettingsRows()
            Section {
                if let next = session.nextCheckIn, session.autoStopDeadline.map({ next < $0 }) ?? true {
                    LabeledContent("Next check-in") { Text(next, style: .time) }
                }
                if !session.notificationPermission {
                    NotificationSettingsActions()
                } else {
                    SettingsRowLabel("Notifications allowed", systemImage: "bell.badge")
                }
            } header: {
                SettingsSectionHeading("Away from the app")
            } footer: {
                Text("If iOS suspends Elsepin or the connection drops, Auto-stop may be delayed. Reopen Elsepin to check. If the location is still unconfirmed, use Retry clear.")
            }.elsepinSettingsRows()
            if session.clearUnconfirmed && !session.hasSession {
                Section {
                    Text("Location may still be simulated").font(.headline)
                    Button("Retry clear") { session.retryClear(pairing: pairing) }
                        .disabled(session.isStopping)
                }.elsepinSettingsRows()
            }
        }.elsepinSettingsScreen().loggedNavigationTitle("Session safety")
            .navigationBarTitleDisplayMode(.inline)
    }

    private func sessionCard(start: Date, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let deadline = session.autoStopDeadline {
                Text("Auto-stop at \(deadline, style: .time)").font(.title2.weight(.semibold))
                Text("Started at \(start, style: .time)").elsepinSupportingText()
                let span = max(1, deadline.timeIntervalSince(start))
                ProgressView(value: min(1, max(0, now.timeIntervalSince(start) / span)))
                    .tint(ElsepinTheme.accent)
            } else {
                Text("Auto-stop is off").font(.title2.weight(.semibold))
                Text("Started at \(start, style: .time) · Stop manually when finished.").elsepinSupportingText()
            }
        }.padding(.vertical, 8)
    }

    private func durationPicker(_ title: String, id: String, selection: Binding<Int>, choices: [Int]) -> some View {
        Picker(title, selection: selection) {
            ForEach(choices, id: \.self) { minutes in
                Text(Self.duration(minutes)).tag(minutes)
            }
        }.pickerStyle(.menu).frame(minHeight: 44)
            .accessibilityIdentifier("safety." + id)
    }

    static func duration(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "Off"
        case 30: return "30 minutes"
        case 60: return "1 hour"
        default: return "\(minutes / 60) hours"
        }
    }
}

private enum SafetyPresentation: String, Identifiable {
    case checkIn, deadline
    var id: String { rawValue }
}

/// The check-in may be dismissed. Its dismissal never moves the stop deadline.
struct SessionSafetyPresenter: ViewModifier {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var privacy: AppPrivacyController
    let canPresent: Bool

    private var current: SafetyPresentation? {
        guard canPresent, privacy.canOpenContent, scenePhase == .active else { return nil }
        if session.autoStopTriggered { return .deadline }
        return session.checkInDue && session.hasSession ? .checkIn : nil
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: preferences.reminderMinutes) { _, _ in
                session.refreshSessionSafety(pairing: pairing)
            }
            .onChange(of: preferences.autoStopMinutes) { _, _ in
                session.refreshSessionSafety(pairing: pairing)
            }
            .sheet(item: Binding(get: { current }, set: { next in
                guard next == nil, let value = current else { return }
                if value == .deadline { session.autoStopTriggered = false }
                else { session.acknowledgeCheckIn() }
            })) { item in
                SessionSafetySheet(isCheckIn: item == .checkIn)
            }
    }
}

private struct SafetyActionStyle: ButtonStyle {
    enum Tone { case main, neutral, stop }
    let tone: Tone

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tone == .main ? ElsepinTheme.onAccent : tone == .stop ? ElsepinTheme.danger : Color.primary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(tone == .main ? ElsepinTheme.accent :
                        tone == .stop ? ElsepinTheme.danger.opacity(0.15) : Color.primary.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct SessionSafetySheet: View {
    let isCheckIn: Bool
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinVisualStyle) private var style
    @State private var height: CGFloat = 162

    private var checkingIn: Bool { isCheckIn && !session.autoStopTriggered }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if checkingIn { checkIn } else { result }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(17)
            .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 8).padding(.bottom, 6)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { measured in
                if measured > 0 { height = measured }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(.clear)
    }

    private func heading<Detail: View>(_ title: String, icon: String, tint: Color,
                                      id: String, @ViewBuilder detail: () -> Detail) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if icon == "progress" { ProgressView().tint(tint) }
                else { Image(systemName: icon).font(.title3.weight(.medium)).foregroundStyle(tint) }
            }
            .frame(width: 37, height: 37).background(tint.opacity(0.13), in: Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).accessibilityIdentifier(id)
                detail().font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var checkIn: some View {
        heading("Keep simulating?", icon: "clock", tint: ElsepinTheme.accent, id: "safety.prompt") {
            if let deadline = session.autoStopDeadline {
                Text("Auto-stop stays set for \(deadline, style: .time).")
                    .accessibilityIdentifier("safety.limitTime")
            } else {
                Text("Auto-stop is off. Stop manually when you’re done.")
                    .accessibilityIdentifier("safety.noLimit")
            }
        }
        HStack(spacing: 8) {
            Button {
                session.acknowledgeCheckIn()
                session.stop(pairing: pairing)
            } label: { Label("Stop now", systemImage: "stop.circle") }
                .buttonStyle(SafetyActionStyle(tone: .stop)).accessibilityIdentifier("safety.promptStop")
            Button("Keep going") { session.acknowledgeCheckIn() }
                .buttonStyle(SafetyActionStyle(tone: .main)).accessibilityIdentifier("safety.keep")
        }
    }

    private var done: some View {
        Button("Done") { dismiss() }.buttonStyle(SafetyActionStyle(tone: .neutral))
    }

    @ViewBuilder private var result: some View {
        if session.isStopping {
            heading("Time limit reached", icon: "progress", tint: ElsepinTheme.accent, id: "safety.pending") {
                Text("Movement stopped. Waiting for your iPhone to clear the simulation.")
            }
            Button("Hide") { dismiss() }.buttonStyle(SafetyActionStyle(tone: .neutral))
        } else if session.clearUnconfirmed {
            heading("Location may still be simulated", icon: "exclamationmark.triangle",
                    tint: ElsepinTheme.statusWarn, id: "safety.unconfirmed") {
                Text(session.postClearFix == .simulated
                    ? session.clearDetail : "Check your connection and try again.")
            }
            HStack(spacing: 8) {
                done
                Button("Retry clear") { session.retryClear(pairing: pairing) }
                    .buttonStyle(SafetyActionStyle(tone: .main)).accessibilityIdentifier("safety.retry")
            }
        } else {
            let sent = session.clearWasAccepted
            let verified = session.postClearFix == .device
            heading(sent ? session.clearTitle : "Time limit reached",
                    icon: verified ? "checkmark.circle" : "info.circle",
                    tint: verified ? ElsepinTheme.statusGood : ElsepinTheme.accent, id: "safety.cleared") {
                Text(sent ? session.clearDetail : "The session ended before a location was sent.")
            }
            done
        }
    }
}
