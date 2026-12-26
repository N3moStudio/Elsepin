import SwiftUI
import UIKit

private enum RepeatDays {
    static var ordered: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    static func label(_ days: Set<Int>) -> String {
        if days.isEmpty { return "Never" }
        if days.count == 7 { return "Every day" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        let names = Calendar.current.shortStandaloneWeekdaySymbols
        return ordered.filter(days.contains).map { names[$0 - 1] }.joined(separator: ", ")
    }
}

private struct ReminderRepeatPicker: View {
    @Binding var days: Set<Int>
    let arriveBy: Bool

    var body: some View {
        List {
            Section {
                ForEach(RepeatDays.ordered, id: \.self) { day in
                    Button {
                        if days.contains(day) { days.remove(day) } else { days.insert(day) }
                    } label: {
                        HStack {
                            Text(Calendar.current.standaloneWeekdaySymbols[day - 1]).foregroundStyle(.primary)
                            Spacer()
                            if days.contains(day) { Image(systemName: "checkmark").accessibilityHidden(true) }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
                    .accessibilityIdentifier("routeReminder.day.\(day)")
                }
            } footer: {
                Text(arriveBy
                     ? "Choose the days you want to arrive. You may get the reminder the day before."
                     : "Choose the days you want a reminder each week.")
            }.elsepinSettingsRows()
            Section {
                Button("Never repeat") { days.removeAll() }.disabled(days.isEmpty)
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen()
        .navigationTitle("Repeat").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReminderPermissionSection: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Text("Notifications are off for Elsepin. Turn them on to receive route reminders.")
            Button("Open notification settings", systemImage: "bell") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
        }.elsepinSettingsRows()
    }
}

/// The route menu opens its own reminders first. A nil trip shows all saved routes.
struct RouteReminderList: View {
    let trip: SavedTrip?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: TripLibrary
    @ObservedObject private var reminders = RouteReminderStore.shared
    @State private var editing: Selection?
    @State private var deleting: RouteReminder?
    @State private var message: String?

    private struct Selection: Identifiable {
        let id = UUID()
        let trip: SavedTrip
        let item: RouteReminder?
    }

    private struct Row: Identifiable {
        let trip: SavedTrip
        let item: RouteReminder
        let next: Date?
        var id: UUID { item.id }
    }

    private var rows: [Row] {
        let now = Date()
        return (trip.map { [$0] } ?? library.trips).flatMap { saved in
            reminders.reminders(for: saved.id).map { Row(trip: saved, item: $0, next: $0.nextDate(after: now)) }
        }.sorted {
            if $0.next == $1.next { return $0.id.uuidString < $1.id.uuidString }
            return ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture)
        }
    }

    var body: some View {
        List {
            if reminders.denied { ReminderPermissionSection() }
            Section {
                if rows.isEmpty {
                    ContentUnavailableView("No reminders", systemImage: "bell",
                        description: Text(library.trips.isEmpty ? "Save a route first." : "Tap + to add a reminder."))
                        .accessibilityIdentifier("routeReminder.empty")
                } else {
                    ForEach(rows) { row in reminderRow(row) }
                }
            } header: {
                if let trip { Text(trip.name).textCase(nil) }
            } footer: {
                Text("Reminders appear on this iPhone. You start the route yourself.")
            }.elsepinSettingsRows()
            if trip != nil {
                Section {
                    NavigationLink("All reminders") { RouteReminderList(trip: nil) }
                        .accessibilityIdentifier("routeReminder.all")
                }.elsepinSettingsRows()
            }
        }
        .elsepinSettingsScreen()
        .navigationTitle(trip == nil ? "All reminders" : "Manage reminders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if trip != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("routeReminder.done")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let trip {
                    Button("Add reminder", systemImage: "plus") { editing = Selection(trip: trip, item: nil) }
                        .labelStyle(.iconOnly).accessibilityIdentifier("routeReminder.add")
                } else {
                    Menu("Add reminder", systemImage: "plus") {
                        ForEach(library.trips) { saved in
                            Button(saved.name) { editing = Selection(trip: saved, item: nil) }
                        }
                    }.labelStyle(.iconOnly).disabled(library.trips.isEmpty)
                }
            }
        }
        .disabled(!library.isReady || reminders.saving != nil)
        .task { await reminders.refresh() }
        .sheet(item: $editing) { selection in
            RouteReminderEditor(trip: selection.trip, existing: selection.item)
        }
        .alert("Delete reminder?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { item in
            Button("Delete reminder", role: .destructive) { reminders.delete(item, in: library) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn’t update reminder", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: { Text(message ?? "") }
    }

    private func reminderRow(_ row: Row) -> some View {
        let item = row.item
        let timing = item.arrival == nil ? "Remind at" : "Arrive by"
        let when = item.targetDate().formatted(date: item.weekdays.isEmpty ? .abbreviated : .omitted, time: .shortened)
        let toggleLabel = "Reminder for \(row.trip.name). \(timing) \(when)"
        let alertTime = item.arrival != nil && item.isEnabled
            ? row.next.map { ". Next alert \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
            : ""
        return HStack(spacing: 12) {
            Button {
                editing = Selection(trip: row.trip, item: item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if trip == nil { Text(row.trip.name).font(.headline).lineLimit(2) }
                    Text("\(timing) \(when)").font(.body.weight(.medium)).monospacedDigit()
                    Text(item.weekdays.isEmpty ? "Once" : RepeatDays.label(item.weekdays))
                        .elsepinSupportingText(.subheadline)
                    if let next = row.next, item.arrival != nil || !item.weekdays.isEmpty {
                        Label(next.formatted(date: .abbreviated, time: .shortened), systemImage: "bell")
                            .font(.caption).foregroundStyle(ElsepinTheme.accent)
                    }
                }
                .multilineTextAlignment(.leading).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).accessibilityHint("Edit reminder").accessibilityIdentifier("routeReminder.edit")
            Toggle(toggleLabel + alertTime, isOn: Binding(get: { item.isEnabled }, set: { enabled in
                var changed = item
                changed.isEnabled = enabled
                if enabled && changed.nextDate(after: Date()) == nil {
                    editing = Selection(trip: row.trip, item: changed)
                } else {
                    Task { @MainActor in message = await reminders.save(changed, for: row.trip, in: library) }
                }
            })).labelsHidden().accessibilityIdentifier("routeReminder.toggle")
        }
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = item }
        }
    }
}

/// A draft stays local to this sheet until the user saves.
private struct RouteReminderEditor: View {
    @Environment(\.openURL) private var openURL
    let trip: SavedTrip
    let existing: RouteReminder?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: TripLibrary
    @ObservedObject private var reminders = RouteReminderStore.shared
    @State private var reminderID: UUID
    @State private var date: Date
    @State private var arriveBy: Bool
    @State private var arrivalDate: Date?
    @State private var preparation: Int
    @State private var weekdays: Set<Int>
    @State private var duration: TimeInterval?
    @State private var estimated = false
    @State private var saving = false
    @State private var deleting = false
    @State private var message: String?

    init(trip: SavedTrip, existing: RouteReminder?) {
        self.trip = trip
        self.existing = existing
        _reminderID = State(initialValue: existing?.id ?? UUID())
        let date = existing.map { $0.arrival == nil ? $0.targetDate() : $0.date }
        _date = State(initialValue: date ?? RouteReminder.suggestedDate(after: Date()))
        _arriveBy = State(initialValue: existing?.arrival != nil)
        _arrivalDate = State(initialValue: existing?.arrival == nil ? nil : existing?.targetDate())
        _preparation = State(initialValue: existing?.arrival?.preparationMinutes ?? 5)
        _weekdays = State(initialValue: existing?.weekdays ?? [])
    }

    private var arrival: RouteReminder.Arrival? {
        guard let arrivalDate else { return nil }
        return RouteReminder.Arrival(date: arrivalDate, preparationMinutes: preparation)
    }

    private func proposal(now: Date) -> RouteReminder? {
        if !arriveBy {
            return RouteReminder(id: reminderID, routeID: trip.id, selected: date, now: now, weekdays: weekdays)
        }
        guard let arrival, let duration else { return nil }
        return RouteReminder(id: reminderID, routeID: trip.id, arrival: arrival, duration: duration, now: now, weekdays: weekdays)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Timing", selection: $arriveBy) {
                        Text("Remind at").tag(false)
                        Text("Arrive by").tag(true)
                    }.pickerStyle(.segmented).accessibilityIdentifier("routeReminder.timing")
                    if arriveBy {
                        arrivalControls
                    } else {
                        DatePicker("When", selection: $date,
                                   displayedComponents: weekdays.isEmpty ? [.date, .hourAndMinute] : .hourAndMinute)
                            .datePickerStyle(.compact)
                        if weekdays.isEmpty {
                            HStack(spacing: 10) {
                                preset(15, "In 15 min")
                                preset(60, "In 1 hour")
                            }.buttonStyle(.bordered)
                        }
                    }
                    NavigationLink {
                        ReminderRepeatPicker(days: $weekdays, arriveBy: arriveBy)
                    } label: {
                        LabeledContent("Repeat", value: RepeatDays.label(weekdays))
                    }.accessibilityIdentifier("routeReminder.repeat")
                } header: {
                    Text(trip.name).textCase(nil)
                } footer: {
                    Text(arriveBy
                         ? "Based on saved speeds and waits. Update after route edits. You start the route yourself."
                         : "You start the route yourself.")
                }.elsepinSettingsRows()
                if reminders.denied { ReminderPermissionSection() }
                if let existing {
                    Section {
                        Button("Delete reminder", systemImage: "trash", role: .destructive) {
                            deleting = true
                        }.accessibilityIdentifier("routeReminder.remove")
                    }.elsepinSettingsRows()
                    .alert("Delete reminder?", isPresented: $deleting) {
                        Button("Delete reminder", role: .destructive) {
                            reminders.delete(existing, in: library)
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
            .elsepinSettingsScreen()
            .navigationTitle(existing == nil ? "New reminder" : "Edit reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .safeAreaInset(edge: .bottom) {
                TimelineView(.everyMinute) { context in saveBar(now: context.date) }
            }
            .onChange(of: date) { _, _ in message = nil }
            .onChange(of: arrivalDate) { _, _ in message = nil }
            .onChange(of: preparation) { _, _ in message = nil }
            .onChange(of: weekdays) { _, _ in message = nil }
            .task(id: arriveBy) {
                message = nil
                guard arriveBy, !estimated else { return }
                let result = await Task.detached(priority: .userInitiated) { [trip] in
                    RouteReminder.estimatedDuration(for: trip)
                }.value
                guard !Task.isCancelled else { return }
                duration = result
                if let result, arrivalDate == nil {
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
            DatePicker("Arrive by", selection: Binding(get: { arrivalDate ?? date }, set: { arrivalDate = $0 }),
                       displayedComponents: weekdays.isEmpty ? [.date, .hourAndMinute] : .hourAndMinute)
                .accessibilityIdentifier("routeReminder.arrival")
            Stepper("Preparation · \(preparation) min", value: $preparation, in: RouteReminder.Arrival.preparationRange)
                .accessibilityLabel("Preparation time")
                .accessibilityValue("\(preparation) min")
                .accessibilityIdentifier("routeReminder.preparation")
            LabeledContent(trip.stops.isEmpty ? "Trip time" : "Trip with stops", value: JourneyText.duration(duration))
            let now = Date()
            let next = proposal(now: now)?.nextDate(after: now)
            let leave = next?.addingTimeInterval(Double(preparation) * 60) ?? departure
            LabeledContent("Leave by", value: leave.formatted(date: .abbreviated, time: .shortened))
                .accessibilityIdentifier("routeReminder.departure")
            if let reminderDate = next ?? arrival.reminderDate(duration: duration) {
                LabeledContent("Reminder", value: reminderDate.formatted(date: .abbreviated, time: .shortened))
                    .accessibilityIdentifier("routeReminder.trigger")
            }
        } else {
            Text("Couldn’t estimate this trip. Use Remind at to choose a notification time.")
        }
    }

    private func save(_ value: RouteReminder, enabled: Bool) {
        guard !saving else { return }
        var draft = value
        draft.isEnabled = enabled
        saving = true
        Task { @MainActor in
            message = await reminders.save(draft, for: trip, in: library)
            saving = false
            if message == nil { dismiss() }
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
            let rejected = message != nil && reminders.rejectedReminderID == reminderID
            if rejected && !reminders.denied {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    Label("Open notification settings", systemImage: "bell")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            if (rejected || reminders.denied), existing == nil, let reminder {
                Button {
                    save(reminder, enabled: false)
                } label: {
                    Text("Save with alerts off")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(saving || !library.isReady)
                .accessibilityHint("Keeps this time in Manage reminders. You can turn on its alert later.")
                .accessibilityIdentifier("routeReminder.savePaused")
            }
            Button {
                guard let reminder else { return }
                save(reminder, enabled: existing?.isEnabled ?? true)
            } label: {
                if saving {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text(existing == nil ? "Set reminder" : "Update reminder").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(ElsepinActionStyle())
            .disabled(saving || (reminders.denied && existing?.isEnabled != false) || !library.isReady || reminder == nil)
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
                        Text("\(trip.movementTitle) · \(trip.originName) → \(trip.destinationName)")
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
