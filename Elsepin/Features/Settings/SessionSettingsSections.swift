import SwiftUI
import UIKit

struct SessionSettingsSections: View {
    enum Category { case activity, warnings, connection }
    var category: Category = .activity
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var preferences: SessionPreferences
    private var showsConnectionStatus: Bool {
        pairing.hasPairingFile || session.hasSession || session.isBusy || session.lastError != nil
            || session.statusTitle != SessionPhase.idle.title
    }

    var body: some View {
        if category == .activity {
            Section("Preview") { ElsepinActivityPreview() }.listRowBackground(Color.clear)
            Section {
                Toggle(isOn: $preferences.liveActivities) {
                    SettingsRowLabel("Enable Live Activities", systemImage: "platter.filled.top.iphone")
                }.accessibilityIdentifier("activity.enabled")
                if preferences.liveActivities { ActivityAvailabilityRow(controller: session.activity) }
            } footer: {
                if !preferences.liveActivities {
                    Text("Turn on Live Activities to customize the Lock Screen and Dynamic Island.")
                }
            }.elsepinSettingsRows()
            if preferences.liveActivities {
                Section("Lock Screen") {
                    Toggle("Hide location name", isOn: $preferences.hideLocation)
                    Toggle("Show route progress", isOn: $preferences.lockScreenProgress)
                }.elsepinSettingsRows()
                Section("Dynamic Island") {
                    Toggle("Hide location name", isOn: $preferences.hideIslandLocation)
                    Toggle("Show route progress", isOn: $preferences.islandProgress)
                    Toggle("Show update timer", isOn: $preferences.islandTimer)
                }.elsepinSettingsRows()
                Section {
                    Toggle("Show Find My iPhone status", isOn: $preferences.showFindMyStatus)
                    Toggle("Show Life360 status", isOn: $preferences.showLife360Status)
                } header: { Text("Service status") } footer: {
                    Text("Hiding a status keeps its checks running. Manage checks in Connection → Find My & Life360.")
                }.elsepinSettingsRows()
            }
        }
        if category == .warnings {
            Section {
                Toggle(isOn: $preferences.connectionAlerts) {
                    SettingsRowLabel("Connection warnings", systemImage: "bell.badge")
                }.settingsIconSeparator()
                NavigationLink { SessionSafetyView() } label: {
                    SettingsRowLabel("Session safety", systemImage: SettingsDestination.sessionSafety.symbol)
                }.settingsIconSeparator()
                if !session.notificationPermission {
                    NotificationSettingsActions()
                }
            } footer: {
                Text("Manage recurring check-ins and Auto-stop in Session safety. Notification delivery depends on iOS settings.")
            }.elsepinSettingsRows()
        }
        if category == .connection {
            Section {
                NavigationLink { ConnectionDoctorView() } label: {
                    SettingsRowLabel("Connection Doctor", systemImage: "stethoscope")
                }.accessibilityIdentifier("connection.doctor")
                CellularSettingsLink()
            }.elsepinSettingsRows()
        }
        if category == .connection && showsConnectionStatus {
            Section("Status") {
                ForegroundTimeline(enabled: session.hasSession) { _ in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            if session.isStopping { ProgressView().controlSize(.small) }
                            Text(session.statusTitle)
                                .font(.headline)
                                .foregroundStyle(session.showsClosedSessionNotice ? Color.secondary : session.effectivePhase.color)
                                .accessibilityIdentifier("connection.status")
                        }
                        if session.clearWasAccepted && !session.isStopping {
                            Text(session.clearDetail).elsepinSupportingText()
                        }
                        if session.isSpoofing && !session.isStopping && !SessionLifetime.shared.stopPending,
                           let last = session.lastConfirmedAt {
                            Text("Last location update \(last, style: .relative)")
                                .elsepinSupportingText()
                                .accessibilityIdentifier("connection.lastUpdate")
                        } else if (session.reopenedWithoutConnection || session.clearUnconfirmed || session.effectivePhase == .disconnected),
                                  let last = session.lastConfirmedAt {
                            Text("Last accepted update · \(last.formatted(date: .abbreviated, time: .standard))")
                                .elsepinSupportingText(.footnote)
                                .accessibilityIdentifier("connection.previousUpdate")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !session.isStopping { ConnectionSessionActions(idPrefix: "connection") }
                if let error = session.lastError { Text(error).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn) }
            }.elsepinSettingsRows()
        }
    }


}

/// Doctor and Connection details use the same confirmation flows as the map.
/// A pending clear takes precedence over any retained point.
struct ConnectionSessionActions: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @State private var pendingStop: StopRequest?
    let idPrefix: String

    var body: some View {
        if session.clearUnconfirmed {
            Button { session.retryClear(pairing: pairing) } label: {
                Label("Retry clear", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true))
            .disabled(session.isBusy)
            .accessibilityIdentifier("\(idPrefix).retryClear")
        } else if session.hasSession {
            if session.canRetryConnection {
                SessionRetryButton()
                    .buttonStyle(ElsepinActionStyle(immediatePress: true, compact: true))
                    .accessibilityIdentifier("\(idPrefix).retryConnection")
            }
            StopSpoofingButton(pendingStop: $pendingStop) {
                Label(session.stopButtonTitle, systemImage: "stop.circle")
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(kind: .destructive, immediatePress: true, compact: true))
            .background { StopConfirmationHost(pendingStop: $pendingStop) }
            .accessibilityIdentifier("\(idPrefix).stop")
        }
    }
}

struct ActivityAvailabilityRow: View {
    @ObservedObject var controller: SessionActivityController
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if scenePhase == .active, let issue = controller.availabilityIssue {
            Label(issue, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// Static samples respond to preferences without starting an activity or timer.
private struct ElsepinActivityPreview: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @State private var onIsland = false

    var body: some View {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let sample = SessionSnapshot(phase: .active, startedAt: now, lastConfirmedAt: now, place: preferences.hideLocation ? nil : "Home",
            lowPower: false, journey: JourneyActivity(state: .moving, progress: 0.42, remainingMetres: 960, estimatedArrival: nil),
            islandPlace: preferences.hideIslandLocation ? nil : "Home", lockScreenShowsProgress: preferences.lockScreenProgress,
            islandShowsProgress: preferences.islandProgress, visualStyle: preferences.visualStyle.rawValue,
            iconDesign: preferences.iconSelection.design.rawValue)
        let palette = ActivityPalette(sample)
        VStack(spacing: 12) {
            Picker("Preview surface", selection: $onIsland) {
                Text("Lock Screen").tag(false)
                Text("Dynamic Island").tag(true)
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ActivityBrand(state: sample)
                    Spacer()
                    if !onIsland || preferences.islandTimer {
                        Text("Sent 0:00").font(.caption.monospacedDigit()).foregroundStyle(palette.color(.muted))
                    }
                }
                ActivityContentDetails(state: sample, onIsland: onIsland, systemIsStale: false, now: now)
            }
            .padding(16)
            .background(onIsland ? Color.black : palette.color(.canvas), in: RoundedRectangle(cornerRadius: 22))
        }
    }
}

struct NotificationSettingsActions: View {
    @EnvironmentObject private var session: SpoofSession

    var body: some View {
        Button { session.enableNotifications() } label: {
            SettingsRowLabel("Enable notifications", systemImage: "bell")
        }.settingsIconSeparator()
        Button {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } label: {
            SettingsRowLabel("Open notification settings", systemImage: "gearshape")
        }.settingsIconSeparator()
    }
}

private struct CellularSettingsLink: View {
    @AppStorage(DevelopmentProvider.selectionKey) private var provider = DevelopmentProvider.localDevVPN.rawValue

    var body: some View {
        if provider == DevelopmentProvider.localDevVPN.rawValue {
            NavigationLink { SavedCellularSettings() } label: {
                SettingsRowLabel("Connect over cellular", systemImage: "antenna.radiowaves.left.and.right")
            }
            .settingsIconSeparator()
            .accessibilityIdentifier("connection.cellular")
        }
    }
}

private struct SavedCellularSettings: View {
    @StateObject private var connection = SetupConnectionModel()
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        CellularConnectionView(connection: connection, useSavedPairing: pairing.hasPairingFile)
            .onAppear { connection.startMonitoring() }
            .onDisappear { connection.stopMonitoring() }
            .onChange(of: scenePhase) { _, value in
                if value == .active { connection.startMonitoring() }
                else { connection.leftForeground() }
            }
            .onChange(of: pairing.revision) { connection.pairingDidChange() }
    }
}
