import SwiftUI
import UIKit

/// Editing is local to the sheet until iOS accepts the chosen time.
struct RouteReminderEditor: View {
    let trip: SavedTrip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var library: TripLibrary
    @ObservedObject private var reminders = RouteReminderStore.shared
    @State private var date: Date
    @State private var arriveBy = false
    @State private var arrivalDate: Date?
    @State private var preparation = 5
    @State private var duration: TimeInterval?
    @State private var estimated = false
    @State private var loaded = false
    @State private var saving = false
    @State private var message: String?

    init(trip: SavedTrip, scheduled: Date?) {
        self.trip = trip
        _date = State(initialValue: scheduled ?? RouteReminder.suggestedDate(after: Date()))
    }

    private var arrival: RouteReminder.Arrival? {
        guard let arrivalDate else { return nil }
        return RouteReminder.Arrival(date: arrivalDate, preparationMinutes: preparation)
    }

    private func proposal(now: Date) -> RouteReminder? {
        if !arriveBy { return RouteReminder(id: trip.id, selected: date, now: now) }
        guard let arrival, let duration else { return nil }
        return RouteReminder(id: trip.id, arrival: arrival, duration: duration, now: now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(trip.name, systemImage: "bell.badge").lineLimit(2)
                    Picker("Timing", selection: $arriveBy) {
                        Text("Remind at").tag(false)
                        Text("Arrive by").tag(true)
                    }.pickerStyle(.segmented).accessibilityIdentifier("routeReminder.timing")
                    if arriveBy {
                        arrivalControls
                    } else {
                        DatePicker("Day", selection: $date, displayedComponents: .date)
                        DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel).labelsHidden()
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 10) {
                            preset(15, "In 15 min")
                            preset(60, "In 1 hour")
                        }.buttonStyle(.bordered)
                    }
                } footer: {
                    Text(arriveBy
                         ? "The estimate uses saved speeds and stop times. If you change the route, update this reminder. You start the route yourself."
                         : "One reminder on this iPhone. Open it to check your connection and review the route. You choose when to start.")
                }.elsepinSettingsRows()

                if reminders.denied {
                    Section {
                        Text("Notifications are off for Elsepin. Turn them on to receive route reminders.")
                        Button("Open notification settings", systemImage: "bell") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }.elsepinSettingsRows()
                }
                if reminders.date(for: trip.id) != nil {
                    Section {
                        Button("Remove reminder", systemImage: "bell.slash", role: .destructive) {
                            guard library.isReady, library.isCurrentWorkspace else { return }
                            reminders.cancel([trip.id])
                            dismiss()
                        }.accessibilityIdentifier("routeReminder.remove")
                    }.elsepinSettingsRows()
                }
            }
            .elsepinSettingsScreen()
            .navigationTitle("Route reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .disabled(saving || !loaded)
            .interactiveDismissDisabled(saving)
            .safeAreaInset(edge: .bottom) {
                TimelineView(.everyMinute) { context in saveBar(now: context.date) }
            }
            .onChange(of: date) { _, _ in message = nil }
            .onChange(of: arrivalDate) { _, _ in message = nil }
            .onChange(of: preparation) { _, _ in message = nil }
            .task(id: phase) {
                guard phase == .active else { return }
                await reminders.refresh()
                guard !loaded, !Task.isCancelled else { return }
                if let existing = reminders.reminder(for: trip.id) {
                    date = existing.date
                    if let arrival = existing.arrival {
                        arriveBy = true
                        arrivalDate = arrival.date
                        preparation = arrival.preparationMinutes
                    }
                }
                loaded = true
            }
            .task(id: arriveBy) {
                message = nil
                guard arriveBy, !estimated else { return }
                let result = await Task.detached(priority: .userInitiated) { [trip] in
                    RouteReminder.estimatedDuration(for: trip)
                }.value
                guard !Task.isCancelled else { return }
                duration = result
                if let result, arrivalDate == nil {
                    // When switching modes, start with the same alert time.
                    arrivalDate = date.addingTimeInterval((ceil(result / 60) + Double(preparation)) * 60)
                }
                estimated = true
            }
        }
    }

    @ViewBuilder private var arrivalControls: some View {
        if !estimated {
            ProgressView("Estimating travel time…")
        } else if let duration, let arrival, let departure = arrival.departure(duration: duration) {
            DatePicker("Arrive by", selection: Binding(get: { arrivalDate ?? date }, set: { arrivalDate = $0 }))
                .accessibilityIdentifier("routeReminder.arrival")
            Stepper("Preparation · \(preparation) min", value: $preparation, in: RouteReminder.Arrival.preparationRange)
                .accessibilityLabel("Preparation time")
                .accessibilityValue("\(preparation) min")
                .accessibilityIdentifier("routeReminder.preparation")
            LabeledContent("Trip with stops", value: JourneyText.duration(duration))
            LabeledContent("Leave by", value: departure.formatted(date: .abbreviated, time: .shortened))
                .accessibilityIdentifier("routeReminder.departure")
            if let reminderDate = arrival.reminderDate(duration: duration) {
                LabeledContent("Reminder", value: reminderDate.formatted(date: .abbreviated, time: .shortened))
                    .accessibilityIdentifier("routeReminder.trigger")
            }
        } else {
            Text("Couldn’t estimate this trip. Use Remind at to choose a notification time.")
        }
    }

    private func saveBar(now: Date) -> some View {
        let reminder = proposal(now: now)
        return VStack(spacing: 8) {
            if !reminders.denied {
                if reminder == nil, !arriveBy || duration != nil {
                    Text(arriveBy ? "Choose a later arrival or less preparation time so the reminder is in the future."
                         : "Choose a time in the future.")
                        .font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                } else if let message {
                    Text(message).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                }
            }
            Button {
                guard !saving, let reminder else { return }
                saving = true
                Task { @MainActor in
                    message = await reminders.schedule(reminder, for: trip, in: library)
                    saving = false
                    if message == nil { dismiss() }
                }
            } label: {
                if saving {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text(reminders.date(for: trip.id) == nil ? "Set reminder" : "Update reminder")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(ElsepinActionStyle())
            .disabled(!loaded || saving || reminders.denied || !library.isReady || reminder == nil)
            .accessibilityIdentifier("routeReminder.save")
        }.padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
    }

    private func preset(_ minutes: Int, _ label: String) -> some View {
        Button { date = RouteReminder.suggestedDate(after: Date(), minutes: minutes) } label: {
            Text(label).frame(maxWidth: .infinity, minHeight: 34)
        }
        .accessibilityIdentifier("routeReminder.preset.\(minutes)")
    }
}

/// A tap can arrive on a cold launch, while the app is locked or in an editor.
/// Let the normal unlock and load gates finish. Never interrupt a running route.
struct RouteReminderPresenter: ViewModifier {
    @ObservedObject var library: TripLibrary
    @Binding var reviewing: Bool
    let canPresent: Bool
    let review: (SavedTrip) -> Void
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var privacy: AppPrivacyController
    @EnvironmentObject private var reset: AppResetController
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject private var navigation = SessionNotificationNavigation.shared
    @State private var selection: Selection?
    @State private var reviewID: UUID?
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @State private var launchedFixture = false
    #endif

    private struct Selection: Identifiable { let id: UUID }

    private var available: Bool {
        canPresent && phase == .active && privacy.canOpenContent && library.isCurrentWorkspace &&
            !AppDataWorkspace.shared.isDemo && !reset.isResetting && !DevModeController.shared.switching
    }

    func body(content: Content) -> some View {
        content
            .task(id: phase) {
                if phase == .active { await RouteReminderStore.shared.refresh() }
            }
            .onChange(of: available, initial: true) { _, _ in openIfReady() }
            .onChange(of: library.loadState) { _, _ in openIfReady() }
            .onChange(of: navigation.pendingRouteReminder) { _, _ in openIfReady() }
            .sheet(item: $selection, onDismiss: finishReview) { item in
                RouteReminderReview(library: library, id: item.id) {
                    reviewID = item.id
                    selection = nil
                }
            }
    }

    private func openIfReady() {
        guard available, !reviewing, selection == nil, library.loadState != .loading else { return }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if !launchedFixture && ProcessInfo.processInfo.arguments.contains("--preview-route-reminder"),
           let id = library.trips.first?.id {
            launchedFixture = true
            navigation.pendingRouteReminder = id
        }
        #endif
        guard let id = navigation.pendingRouteReminder else { return }
        reviewing = true
        navigation.pendingRouteReminder = nil
        selection = Selection(id: id)
    }

    private func finishReview() {
        reviewing = false
        defer { reviewID = nil }
        guard let id = reviewID else { openIfReady(); return }
        guard available, library.isReady, session.journey == nil, !session.isBusy,
              !session.clearUnconfirmed, !session.isStopping, !session.showsClosedSessionNotice,
              let trip = library.trips.first(where: { $0.id == id }) else { return }
        review(trip)
    }
}

private struct RouteReminderReview: View {
    @ObservedObject var library: TripLibrary
    let id: UUID
    let review: () -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if library.isReady, let trip = library.trips.first(where: { $0.id == id }) {
                    let status = RouteReminder.readiness(
                        clearUnconfirmed: session.clearUnconfirmed || session.showsClosedSessionNotice,
                        occupied: session.isBusy || session.isStopping || session.journey != nil,
                        paired: pairing.hasPairingFile, confirmed: session.isSpoofing)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(trip.name).font(.title2.bold()).lineLimit(2)
                        Text("\(trip.mode.title) · \(trip.originName) → \(trip.destinationName)")
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    NavigationLink {
                        ConnectionDoctorView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "stethoscope").font(.title3)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Connection Doctor").font(.headline)
                                Text(status.message).font(.subheadline).foregroundStyle(.secondary)
                            }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold))
                        }.padding(16).background(.quaternary, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain).accessibilityIdentifier("routeReminder.doctor")
                    Spacer(minLength: 0)
                    Button(action: review) {
                        Text("Review route").frame(maxWidth: .infinity)
                    }.buttonStyle(ElsepinActionStyle()).disabled(!status.allowsPreview)
                        .accessibilityIdentifier("routeReminder.review")
                } else {
                    ContentUnavailableView("Route unavailable", systemImage: "map",
                        description: Text(library.loadState == .failed ?
                                          "Open Library and retry loading your routes." : "This route is no longer saved."))
                }
            }
            .padding(22)
            .navigationTitle("Route reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}
