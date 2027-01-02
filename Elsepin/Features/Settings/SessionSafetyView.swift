import SwiftUI

/// Session time includes pauses, held locations and changes of movement mode.
struct SessionSafetyView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var pairing: PairingStore

    @Environment(\.dynamicTypeSize) private var typeSize

    private var duration: Int { session.selectedTimeLimit }

    var body: some View {
        List {
            Section {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 12) {
                        summary(now: context.date)
                        limitMenu
                    }.padding(.vertical, 8)
                }
            } header: {
                SettingsSectionHeading(session.hasSession ? "Current session" : "Next session")
            }.elsepinSettingsRows()
            Section {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "bell").foregroundStyle(.secondary).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Check in")
                            if session.hasSession, let next = session.nextCheckIn,
                               session.autoStopDeadline.map({ next < $0 }) ?? true {
                                Text("Next check-in at \(next, style: .time)").elsepinSupportingText()
                            } else {
                                Text("A reminder to stop or keep going.").elsepinSupportingText()
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        Picker("Check in", selection: $preferences.reminderMinutes) {
                            ForEach(SessionSafety.checkInOptions, id: \.self) { minutes in
                                Text(Self.duration(minutes)).tag(minutes)
                            }
                        }.pickerStyle(.inline)
                    } label: {
                        HStack(spacing: 4) {
                            Text(Self.duration(preferences.reminderMinutes))
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.blue.opacity(0.09), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .tint(.blue)
                    .accessibilityLabel("Check in")
                    .accessibilityValue(Self.duration(preferences.reminderMinutes))
                    .accessibilityIdentifier("safety.interval")
                }
            } footer: {
                Text("Pauses and held locations count toward the limit. Check-ins don’t extend it.")
            }.elsepinSettingsRows()
            // Retain these destinations until Trip settings replaces these links.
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
            } footer: {
                if duration > 0 {
                    Text("Auto-stop may be delayed if Elsepin is suspended or loses its connection. Reopen Elsepin to check.")
                }
            }.elsepinSettingsRows()
        }.elsepinSettingsScreen().loggedNavigationTitle("Session safety")
            .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func summary(now: Date) -> some View {
        if session.hasSession, let start = session.startedAt {
            if let deadline = session.autoStopDeadline {
                Text("Auto-stop at \(deadline, style: .time)").font(.title2.weight(.semibold))
                Text("Started at \(start, style: .time) · \(Self.duration(duration)) total").elsepinSupportingText()
                let span = max(1, deadline.timeIntervalSince(start))
                ProgressView(value: min(1, max(0, now.timeIntervalSince(start) / span))).tint(.blue)
            } else {
                Text("Auto-stop is off").font(.title2.weight(.semibold))
                Text("Started at \(start, style: .time) · Stop manually when finished.").elsepinSupportingText()
            }
        } else if duration > 0 {
            Text("Auto-stop after \(Self.duration(duration))").font(.title2.weight(.semibold))
            Text("The timer starts when your session begins.").elsepinSupportingText()
        } else {
            Text("Auto-stop is off").font(.title2.weight(.semibold))
            Text("Set a limit now or stop manually when you’re done.").elsepinSupportingText()
        }
    }

    private var limitMenu: some View {
        Menu {
            Picker("Auto-stop", selection: Binding(get: { duration }, set: {
                session.chooseTimeLimit($0, pairing: pairing)
            })) {
                ForEach(SessionSafety.autoStopOptions, id: \.self) { minutes in
                    Text(Self.duration(minutes)).tag(minutes)
                }
            }.pickerStyle(.inline)
        } label: {
            Label(duration == 0 ? "Set time limit" : "Change time limit", systemImage: "timer")
                .font(.body.weight(.semibold)).foregroundStyle(Color.blue)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .disabled(session.isBusy || session.isStopping || session.clearUnconfirmed || session.clearVerificationPending)
        .accessibilityIdentifier("safety.limit")
        .accessibilityValue(Self.duration(duration))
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

/// Expiry belongs to the active tab’s glass tray. Only a check-in presents a sheet.
struct SessionSafetyPresenter: ViewModifier {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var privacy: AppPrivacyController
    let canPresent: Bool

    private var checkingIn: Bool {
        canPresent && privacy.canOpenContent && scenePhase == .active &&
            session.checkInDue && session.hasSession && !session.autoStopTriggered
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: preferences.reminderMinutes) { _, _ in
                session.refreshSessionSafety(pairing: pairing)
            }
            .sheet(isPresented: Binding(get: { checkingIn }, set: { visible in
                if !visible && checkingIn { session.acknowledgeCheckIn() }
            })) { SessionSafetySheet() }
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
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.elsepinVisualStyle) private var style
    @State private var height: CGFloat = 162

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                checkIn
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
                detail().elsepinSupportingText()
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
}
