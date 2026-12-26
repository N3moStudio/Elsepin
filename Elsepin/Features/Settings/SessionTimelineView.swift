import SwiftUI
import UniformTypeIdentifiers

struct ProblemMoment: Identifiable {
    let id = UUID()
    let time = Date()
}

struct ProblemMomentButton: View {
    @State private var moment: ProblemMoment?
    var body: some View {
        Button { moment = ProblemMoment() } label: {
            Label("Mark this moment", systemImage: "flag")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .sheet(item: $moment) { ProblemMomentSheet(moment: $0) }
    }
}

struct ProblemMomentSheet: View {
    let moment: ProblemMoment
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var marked = false
    @State private var started = false
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if marked {
                        Label("Moment saved", systemImage: "checkmark.circle").foregroundStyle(ElsepinTheme.statusGood)
                        Text(moment.time, format: .dateTime.hour().minute().second())
                    } else if error == nil { ProgressView("Saving this moment…") }
                    if !marked, let error { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }
                } footer: {
                    if marked {
                        Text("The timestamp stays in your local log. You choose whether to export it in Diagnostics.")
                    }
                }.elsepinSettingsRows()
                if marked {
                    Section {
                        TextField("What happened? (optional)", text: $note, axis: .vertical)
                            .lineLimit(3...5)
                            .onChange(of: note) { _, value in if value.count > 300 { note = String(value.prefix(300)) } }
                        Button {
                            error = nil
                            saving = true
                            Task {
                                do {
                                    try await DeveloperLogStore.shared.addProblemNote(note, marker: moment.id)
                                    dismiss()
                                } catch { self.error = error.localizedDescription }
                                saving = false
                            }
                        } label: {
                            Text(saving ? "Saving…" : "Save note")
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }.disabled(saving || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let error { Text(error).foregroundStyle(ElsepinTheme.statusWarn) }
                    } footer: { Text("Developer exports include any note you add.") }.elsepinSettingsRows()
                }
            }
            .elsepinSettingsScreen().loggedNavigationTitle("Mark this moment").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(saving) } }
            .interactiveDismissDisabled(saving)
            .task {
                guard !started else { return }; started = true
                do { try await DeveloperLogStore.shared.markProblem(id: moment.id, at: moment.time); marked = true }
                catch { self.error = error.localizedDescription }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SessionTimelineView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: DeveloperLogStore.TimelineSnapshot?
    @State private var selectedIncident: SessionTimelineEntry?
    @State private var confirmExport = false
    @State private var preparing = false
    @State private var exporting = false
    @State private var document = DeveloperLogDocument()
    @State private var exportMessage: String?
    var body: some View {
        List {
            Section {
                ProblemMomentButton()
                if preparing { ProgressView("Preparing incident log…") }
                if let exportMessage { Text(exportMessage).elsepinSupportingText(.footnote) }
                if let snapshot {
                    if !snapshot.recording { Text("Recording is off. Existing moments stay until this batch resets.").foregroundStyle(ElsepinTheme.statusWarn) }
                    if snapshot.incomplete { Text("Some events may be missing because the log is full or storage was unavailable.").foregroundStyle(ElsepinTheme.statusWarn) }
                    Text("This batch ends \(snapshot.end.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Each batch covers 48 hours. Successful updates are grouped here. The full export has more detail. Gaps can occur when Elsepin can’t run. Their cause may be unknown.")
            }.elsepinSettingsRows()
            if let snapshot {
                Section("Latest first") {
                    if snapshot.entries.isEmpty { Text("No recorded highlights yet.").foregroundStyle(.secondary) }
                    ForEach(snapshot.entries.reversed()) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.kind == "problem_moment" ? "Moment you marked" : entry.title)
                                .font(.subheadline.weight(.semibold))
                            Text(entry.firstAt, format: .dateTime.month().day().hour().minute().second())
                                .font(.caption).foregroundStyle(.secondary)
                            if entry.count > 1 {
                                Text("\(entry.count) updates · last at \(entry.lastAt.formatted(date: .omitted, time: .standard))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if !entry.detail.isEmpty { Text(entry.detail).elsepinSupportingText(.footnote) }
                            if entry.kind == "problem_moment", entry.marker != nil {
                                Button {
                                    selectedIncident = entry; confirmExport = true
                                } label: {
                                    Label("Export around this moment", systemImage: "square.and.arrow.up")
                                        .frame(minHeight: 44)
                                }.buttonStyle(.borderless).disabled(preparing || exporting)
                            }
                        }.padding(.vertical, 3)
                    }
                    if snapshot.trimmed { Text("Showing the latest 1,000 highlights. Earlier detail may still be in this batch’s developer export.").font(.footnote).foregroundStyle(.secondary) }
                }.elsepinSettingsRows()
            } else { ProgressView("Loading timeline…") }
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Session timeline").navigationBarTitleDisplayMode(.inline)
        .loggedConfirmationDialog("Export this incident?", isPresented: $confirmExport, titleVisibility: .visible) {
            Button("Prepare incident log") {
                guard let marker = selectedIncident?.marker else { return }
                preparing = true
                Task {
                    do {
                        document = DeveloperLogDocument(data: try await DeveloperLogStore.shared.exportIncident(marker: marker))
                        exporting = true
                    } catch { exportMessage = error.localizedDescription }
                    preparing = false
                }
            }
        } message: {
            Text("Includes exact locations and notes from up to five minutes before and after this moment. Only events already recorded are included. Nothing is uploaded automatically.")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .plainText,
                      defaultFilename: "Elsepin-incident-\(selectedIncident?.marker ?? "log").jsonl") { result in
            switch result {
            case .success: exportMessage = "Incident exported. Review its locations and notes before sharing."
            case .failure: exportMessage = "Export was cancelled or couldn't finish. The original log is still available."
            }
            document = DeveloperLogDocument()
        }
        .refreshable { snapshot = await DeveloperLogStore.shared.timeline() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                snapshot = await DeveloperLogStore.shared.timeline()
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            }
        }
    }
}
