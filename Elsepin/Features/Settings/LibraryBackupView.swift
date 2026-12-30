import SwiftUI
import UniformTypeIdentifiers

struct LibraryBackupView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var library: TripLibrary
    @StateObject private var input = LibraryBackupInput()
    @State private var document = LibraryBackupDocument()
    @State private var exporting = false
    @State private var replacement: PreparedBackupExport?
    @State private var replacing = false
    @State private var confirmExport = false
    @State private var reviewing = false
    @State private var selection = BackupImportSelection()
    @State private var exportScope = BackupExportScope.everything
    @State private var includeWidgets = false
    @State private var preparingExport: BackupExportScope?
    @State private var exportName = "Elsepin-Routes-Areas.json"
    @State private var message: String?
    @State private var showingJSONSite = false

    private var inputUnavailable: Bool {
        input.state.isLoading || input.isChoosingFile || preparingExport != nil || exporting
            || replacing || replacement != nil || confirmExport || showingJSONSite
    }

    var body: some View {
        List {
            if !library.isReady || !library.isCurrentWorkspace {
                Section { TripLibraryLoadStatus() }.elsepinSettingsRows()
            }
            Section {
                Button { message = nil; input.chooseFile() } label: {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize { ElsepinSettingsIcon(symbol: "doc") }
                        Text("Choose backup file").foregroundStyle(ElsepinTheme.accent)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.disabled(inputUnavailable)
                let pasteLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                pasteLayout {
                    if !typeSize.isAccessibilitySize { ElsepinSettingsIcon(symbol: "doc.on.clipboard") }
                    Text("Paste backup text")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    BackupPasteControl { provider in message = nil; input.paste(provider) }
                        .disabled(inputUnavailable)
                }.frame(minHeight: 44).padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
                if input.state.isLoading { ProgressView("Analyzing backup…") }
                if input.state.preview != nil {
                    Button("Review selected backup") { reviewing = true }.frame(minHeight: 44)
                        .disabled(inputUnavailable || !library.isCurrentWorkspace ||
                                  (!library.isReady && input.state.preview?.backup.trips.isEmpty != true))
                }
            } header: { Text("Import a backup") } footer: {
                Text("[Optional online JSON viewer](https://json.site).")
                    .font(.footnote).foregroundStyle(.secondary)
                    // Intercept only this help link. Safari never receives backup
                    // contents from the app; choosing a file and copying are manual.
                    .environment(\.openURL, OpenURLAction { url in
                        guard url == BackupJSONBrowser.siteURL else { return .systemAction }
                        guard !inputUnavailable else { return .handled }
                        showingJSONSite = true
                        return .handled
                    })
            }.elsepinSettingsRows()
            if session.savedPinRecoveryCount > 0 || session.recentPinRecoveryCount > 0 {
                Section {
                    NavigationLink { SavedPlaceRecoveryView() } label: {
                        HStack(spacing: 12) {
                            ElsepinSettingsIcon(symbol: "clock.arrow.circlepath")
                            Text("Review recovery copy").foregroundStyle(.primary)
                            Spacer(minLength: 4)
                            Text("\(session.savedPinRecoveryCount + session.recentPinRecoveryCount)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.frame(minHeight: 44)
                    }
                } header: { Text("Unreadable saved-place data") } footer: {
                    Text("The original saved-place data is preserved instead of being erased. Review it, then restore or discard it.")
                }.elsepinSettingsRows()
            }
            if let notice = message ?? input.state.message {
                Section {
                    Text(notice).elsepinSupportingText().textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                }.elsepinSettingsRows()
            }
            Section {
                Picker("Backup contents", selection: $exportScope) {
                    ForEach(BackupExportScope.allCases) { Text($0.title).tag($0) }
                }
                .disabled(inputUnavailable)
                if exportScope != .settings {
                    Toggle(isOn: $includeWidgets) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Include My widgets")
                            Text("Save layout names, colors and tile order. Add widgets to the Home Screen separately.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(inputUnavailable)
                    .accessibilityIdentifier("backup.export.widgets")
                }
                Button { confirmExport = true } label: {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize { ElsepinSettingsIcon(symbol: "square.and.arrow.up") }
                        Text("Export backup")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(ElsepinTheme.accent)
                        Spacer(minLength: 4)
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .disabled(inputUnavailable || !library.isCurrentWorkspace)
                .accessibilityIdentifier("backup.export")
                // A custom popover keeps the question anchored to this row on
                // iPhone and iPad. The system confirmation dialog on iOS 26
                // exposes its action as a nested pair, so a single-match query
                // found two buttons, and it hides Cancel in the compact popover.
                .popover(isPresented: $confirmExport, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Export this backup?").font(.headline)
                        Text("Anyone with this file can read the settings, places and widget names you include. Pairing files and helper keys stay private.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            confirmExport = false
                            message = nil
                            preparingExport = exportScope
                        } label: {
                            Text("Export \(exportScope.title.lowercased())")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(ElsepinTheme.onAccent)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).tint(ElsepinTheme.accent)
                        .accessibilityIdentifier("backup.export.confirm")
                        Button("Cancel", role: .cancel) { confirmExport = false }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .padding(20)
                    .frame(width: 300)
                    .presentationCompactAdaptation(typeSize.isAccessibilitySize ? .sheet : .popover)
                    .onAppear { DeveloperLogStore.shared.record("dialog_requested", ["title": "Export this backup?"]) }
                    .onDisappear { DeveloperLogStore.shared.record("dialog_dismissed", ["title": "Export this backup?"]) }
                }
                if preparingExport != nil { ProgressView("Preparing backup…") }
                if replacing { ProgressView("Saving backup…") }
            } header: { Text("Export a backup") }.elsepinSettingsRows()
            Section {
                SettingsHelp(title: "What's in a backup?", lines: [
                    "Routes, pins and named areas can be selected individually. Existing items keep their current versions.",
                    "Settings show current and imported values. Only checked settings change; unchanged settings are labeled Already the same.",
                    "Pairing, helper access keys, tunnel address, app lock, recent history entries and recovery points stay on this phone.",
                    "The file is readable and can contain saved locations. Nothing is uploaded automatically."
                ])
            }.elsepinSettingsRows()
            Section("Other files") {
                NavigationLink { ConnectionSettingsView() } label: { Label("iPhone pairing file", systemImage: "iphone") }
                NavigationLink { FindMyChecksView() } label: { Label("Find My helper setup", systemImage: "icloud") }
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Import & export").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $reviewing) {
            if let preview = input.state.preview {
                BackupImportReviewView(backup: preview.backup, finished: { result in
                    reviewing = false
                    input.clearPreview()
                    message = result
                }, selection: $selection).id(preview.id)
            }
        }
        .alert("Replace \(exportScope.filename)?", isPresented: Binding(
            get: { replacement != nil }, set: { if !$0 { replacement = nil } }
        ), presenting: replacement) { export in
            Button("Replace", role: .destructive) {
                replacing = true
                Task {
                    defer { replacing = false }
                    do {
                        try await Task.detached(priority: .userInitiated) { try export.replace() }.value
                        message = "Backup exported."
                    } catch { message = error.localizedDescription }
                }
            }
            Button("Save a Copy…") { saveInFiles(export) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This will overwrite the backup in the Elsepin folder on this device.")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: exportName) { result in
            switch result {
            case .success: message = "Backup exported."
            case .failure(let error): message = error.localizedDescription
            }
        }
        .background {
            // Some providers display the exported file but cannot resolve an
            // in-place bookmark. Request a copy and keep the delegate until delivery.
            CopyDocumentPresenter(requested: input.isChoosingFile, types: ImportFileTypes.backupImport,
                                  completion: input.picked)
                .frame(width: 0, height: 0)
        }
        .sheet(isPresented: $showingJSONSite) {
            BackupJSONBrowser()
        }
        .onChange(of: input.state.preview?.id) { _, _ in reviewLoadedPreview() }
        .onChange(of: library.isReady) { _, ready in
            if ready { reviewLoadedPreview() }
        }
        .task(id: preparingExport) {
            if let scope = preparingExport { await prepareBackup(scope) }
        }
        .onDisappear {
            preparingExport = nil
            if !input.isChoosingFile { input.cancelPreparation() }
        }
    }

    private func reviewLoadedPreview() {
        guard library.isCurrentWorkspace, !reviewing,
              let backup = input.state.preview?.backup,
              library.isReady || backup.trips.isEmpty else { return }
        let current = BackupImportContext(preferences: session.backupPreferences,
            places: session.savedPins.map(\.backupPlace), trips: library.trips, areas: session.namedAreas)
        selection = BackupImportReview(backup: backup, current: current).defaultSelection
        reviewing = true
    }

    private func saveInFiles(_ export: PreparedBackupExport) {
        guard library.isCurrentWorkspace else { message = BackupError.exportWorkspaceChanged.localizedDescription; return }
        document = LibraryBackupDocument(data: export.data)
        exportName = export.suggestedName
        exporting = true
    }

    @MainActor
    private func prepareBackup(_ scope: BackupExportScope) async {
        guard library.isCurrentWorkspace else {
            preparingExport = nil
            message = "The data workspace changed. Reopen the backup and try again."
            return
        }
        let workspace = AppDataWorkspace.shared.context
        let categories = scope.categories
        do {
            let withPlaces = categories.contains(.places)
            let pinSource = try session.checkLibrarySources(pins: withPlaces, areas: withPlaces)
            var backup = LibraryBackup(places: pinSource?.values.map(\.backupPlace) ?? [], trips: [],
                preferences: session.backupPreferences, areas: withPlaces ? session.namedAreas : nil).selecting(categories)
            if includeWidgets && scope != .settings {
                guard let layouts = try? SavedWidgetStore.load(from: AppDataWorkspace.defaults) else {
                    throw BackupError.unreadableWidgets
                }
                backup.includeWidgets(layouts, placeIDs: HomeWidgetPublisher.loadPlaceIDs())
            }
            if categories.contains(.trips) { backup.trips = try await library.tripsForBackup() }
            let exportBackup = backup
            let export = try await Task.detached(priority: .userInitiated) {
                try PreparedBackupExport(exportBackup, scope: scope, workspace: workspace,
                                         folder: .documentsDirectory, originalPins: pinSource)
            }.value
            try Task.checkCancellation()
            guard library.isCurrentWorkspace else { throw BackupError.exportWorkspaceChanged }
            if export.canReplace { replacement = export }
            else { saveInFiles(export) }
        } catch {
            guard !Task.isCancelled else { return }
            switch error {
            case BackupError.unreadableAreas, BackupError.unreadablePins:
                message = error.localizedDescription + " You can still export Settings."
            default: message = error.localizedDescription
            }
        }
        preparingExport = nil
    }
}

private struct LibraryBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
