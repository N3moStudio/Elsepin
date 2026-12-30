import SwiftUI

private extension RecentHistoryRetention {
    // The backup review describes when deletion happens. This picker asks
    // how long to keep the entries instead.
    var durationLabel: String {
        switch self {
        case .forever: return "Until I delete them"
        case .oneDay: return "24 hours"
        case .oneWeek: return "7 days"
        case .oneMonth: return "30 days"
        }
    }
}

struct PrivacySettingsView: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var protection: AppPrivacyController
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @State private var deletion: Deletion?
    @State private var historyError: String?
    @ObservedObject private var bin = RecentlyDeletedStore.shared
    private var unreadableHistory: Bool { session.recentRouteReadFailed || session.completedHistoryReadFailed }

    private enum Deletion: String, Identifiable {
        case recents, stopSaving, favorites, trips
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recents: return "Clear recent pins & routes?"
            case .stopSaving: return "Stop saving and clear recent pins & routes?"
            case .favorites: return "Delete all saved pins?"
            case .trips: return "Delete all saved routes?"
            }
        }
    }

    var body: some View {
        List {
            appPrivacy
            recentHistory
            savedLibrary
            AppResetSection()
        }
        .elsepinSettingsScreen()
        .loggedNavigationTitle(SettingsDestination.privacy.title)
        .navigationBarTitleDisplayMode(.inline)
        .loggedAlert(deletion?.title ?? "Clear history?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        )) {
            if let deletion {
                Button(deletion == .stopSaving ? "Stop saving & clear" : "Delete", role: .destructive) { perform(deletion) }
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        } message: {
            if deletion == .favorites { Text("Permanently deletes all saved pins, including those in Recently Deleted. Recent history, saved routes, and an active route are kept. This cannot be undone.") }
            else if deletion == .trips { Text("Permanently deletes saved routes, including routes in Recently Deleted. Saved pins, recent history, and an active route are kept. This cannot be undone.") }
            else { Text("This clears recent pins, recent routes and completed trip summaries. Your saved pins, saved routes and active route are kept.") }
        }
    }

    private var appPrivacy: some View {
        Section {
            Toggle("Require Face ID or passcode", isOn: Binding(
                get: { preferences.appLockEnabled },
                set: { protection.setProtectionEnabled($0) }
            )).disabled(protection.isAuthenticating)
            Toggle("Hide Elsepin Contents in App Switcher", isOn: Binding(
                get: { preferences.appLockEnabled || preferences.hideInAppSwitcher },
                set: { preferences.hideInAppSwitcher = $0 }
            ))
                .disabled(preferences.appLockEnabled)
            if preferences.appLockEnabled {
                Text("App protection always covers Elsepin while it is inactive.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = protection.error {
                Text(error).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            }
        } header: {
            Text("App privacy")
        } footer: {
            if preferences.appLockEnabled || preferences.hideInAppSwitcher {
                Text("Background reliability is still being tested with these options on.")
            }
        }.elsepinSettingsRows()
    }

    private var recentHistory: some View {
        Section {
            Toggle("Save recent pins & routes", isOn: Binding(
                get: { preferences.saveRecentLocations },
                set: { save in
                    if save { preferences.saveRecentLocations = true }
                    else { deletion = .stopSaving }
                }
            ))
            if preferences.saveRecentLocations {
                Picker("Keep recents", selection: $preferences.recentHistoryRetention) {
                    ForEach(RecentHistoryRetention.allCases) { option in Text(option.durationLabel).tag(option) }
                }
                NavigationLink("Trip history") { CompletedTripHistoryView() }
                    .accessibilityIdentifier("privacy.tripHistory")
            }
            Button("Clear recent pins & routes", role: .destructive) { deletion = .recents }
                .disabled(historyError == nil && session.recentHistoryClearFailure == nil && !unreadableHistory && session.recents.isEmpty &&
                          session.recentRoutes.isEmpty && session.completedTrips.isEmpty)
            if let historyError = historyError ?? session.recentHistoryClearFailure {
                Text(historyError).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            } else if unreadableHistory {
                Text("Some history couldn’t be read. The original file was kept. Clearing history removes it.")
                    .font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            }
            SettingsHelp(title: "About history", lines: [
                "Your history stays on this phone. Old recents are removed when Elsepin is running or you reopen it.",
                "Trip history follows the same settings. Each completed trip stores its name, finish time, elapsed time and distance.",
                "Choosing a time limit also clears old entries that have no date.",
                "Elsepin has no account or analytics. Apple Maps uses Apple services for maps, search and routes.",
                "Reviewing a short Google Maps link contacts Google to expand it. Full directions links are read locally. Place searches and route planning use Apple Maps.",
                "Downloading a road map tells GitHub which state you requested. Your route stays on this phone for matching. Remove maps in Road limits."
            ])
        } header: {
            Text("Recent history")
        } footer: {
            Text("Clearing recents also clears trip history. Your saved pins and routes are kept.")
        }.elsepinSettingsRows()
    }

    private var savedLibrary: some View {
        Section("Saved library") {
            Button("Delete all saved pins…", role: .destructive) { deletion = .favorites }
                .disabled(session.pinReadFailed || (session.savedPins.isEmpty && !bin.items.contains { $0.payload.kind == "Saved place" }))
            Button("Delete all saved routes…", role: .destructive) { deletion = .trips }
                .disabled(library.trips.isEmpty && library.error == nil && !bin.items.contains { $0.payload.kind == "Saved trip" })
        }.elsepinSettingsRows()
    }

    private func perform(_ action: Deletion) {
        switch action {
        case .recents, .stopSaving:
            if action == .stopSaving { preferences.saveRecentLocations = false }
            do {
                try session.clearRecentHistory()
                historyError = nil
            } catch {
                historyError = session.recentHistoryClearFailure == nil ? "Couldn’t clear all recent history. Try clearing it again." : nil
            }
        case .favorites: session.clearFavorites()
        case .trips:
            if !library.clearAll() { session.lastError = library.error }
        }
        deletion = nil
    }
}
