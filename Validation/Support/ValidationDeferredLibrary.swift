#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Deferred-library fixture must never compile into a device app")
#endif
import Foundation
import SwiftUI

/// No sleeps: the UI test chooses when the actual file read may finish.
private actor ValidationLibraryReadGate {
    private var released = false
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]

    func wait() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else if released { continuation.resume() }
                else { waiters[id] = continuation }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    func release() {
        released = true
        let pending = Array(waiters.values)
        waiters.removeAll()
        for continuation in pending { continuation.resume() }
    }
}

@MainActor private final class ValidationDeferredLibraryState: ObservableObject {
    let library: TripLibrary
    private let gate: ValidationLibraryReadGate
    private let source: URL
    private let original: Data
    private let selectedWidgets: [String]
    private let primaryWidget: String?
    @Published private(set) var protectionResult = "not_checked"

    static let bookmarkGate = ValidationLibraryReadGate()

    init() {
        let gate = ValidationFixture.deferredBookmark ? Self.bookmarkGate : ValidationLibraryReadGate()
        self.gate = gate
        let source = AppDataWorkspace.shared.context.file("Trips.json")
        self.source = source
        guard let original = try? Data(contentsOf: source), !original.isEmpty else {
            preconditionFailure("The deferred library requires the disposable seeded route")
        }
        self.original = original
        selectedWidgets = UserDefaults.standard.stringArray(forKey: "locus.widget.selected") ?? []
        primaryWidget = UserDefaults.standard.string(forKey: "locus.widget.primary")
        library = TripLibrary(deferredLoad: true, loader: { source in
            do {
                try await gate.wait()
                try Task.checkCancellation()
                return .success(try TripLibraryDocument.snapshot(from: source))
            } catch { return .failure(error) }
        })
    }

    private var widgetsUnchanged: Bool {
        UserDefaults.standard.stringArray(forKey: "locus.widget.selected") == selectedWidgets
            && UserDefaults.standard.string(forKey: "locus.widget.primary") == primaryWidget
    }

    // Drive a second owner against the one disposable route only. The
    // foreground Library keeps the old snapshot until its user taps Retry.
    private var competingBytes: Data?
    private func checkConflict() -> String {
        guard library.isCurrentWorkspace, library.trips.count == 1, let row = library.trips.first else { return "wrong_seed" }
        guard let competingBytes else {
            guard library.isReady, row.name == "Riverside walk",
                  (try? Data(contentsOf: source)) == original else { return "wrong_seed" }
            let editor = TripLibrary()
            editor.rename(row, to: "Newer walk")
            guard editor.isReady, editor.error == nil,
                  let bytes = try? Data(contentsOf: source), let changed = try? TripLibraryDocument.decode(bytes),
                  changed.trips.first?.name == "Newer walk", changed.revisions.map(\.trip) == [row] else { return "seed_failed" }
            self.competingBytes = bytes
            return "second_owner_saved"
        }
        guard let bytes = try? Data(contentsOf: source) else { return "missing_file" }
        if bytes == competingBytes {
            if library.recoveringEdit && !library.isReady && row.name == "Riverside walk" { return "blocked_unchanged" }
            if library.isReady && row.name == "Newer walk" { return "reloaded_unchanged" }
        } else if library.isReady, let saved = try? TripLibraryDocument.decode(bytes),
                  saved.trips == [row], saved.revisions.map(\.trip.name) == ["Newer walk", "Riverside walk"] {
            return "draft_and_history_saved"
        }
        return "unexpected_write"
    }

    func checkWriteProtection() {
        if ValidationFixture.scenario == "home-library-loading",
           ProcessInfo.processInfo.arguments.contains("--saved-route-conflict") {
            protectionResult = checkConflict()
            return
        }
        if library.isReady {
            protectionResult = widgetsUnchanged && (try? Data(contentsOf: source)) == original
                ? "ready_and_unchanged" : "protection_failed"
            return
        }
        let saved = library.save(route: ValidationFixture.route, name: "Premature route",
                                 mode: .walk, speed: 1.4, smooth: false)
        let unchanged = (try? Data(contentsOf: source)) == original
        protectionResult = !saved && unchanged && widgetsUnchanged ? "blocked_and_unchanged" : "protection_failed"
        // The negative mutation probe bypasses disabled production controls.
        // Clear only its expected diagnostic before continuing the loading UI.
        if !saved && unchanged { library.error = nil }
    }

    func finishLoading() async { await gate.release() }
}

/// Count ready callbacks from the actual root. Never inspect private contents
/// or require a signed widget. The demo publisher itself continues to skip work.
@MainActor
final class ValidationLibraryTrace: ObservableObject {
    static let shared = ValidationLibraryTrace()
    let enabled = ProcessInfo.processInfo.arguments.contains("--trace-library-ready")
    @Published private(set) var reports: [String] = []

    func record(trips: Int) {
        guard enabled else { return }
        let source = AppDataWorkspace.shared.isDemo ? "demo" : "personal"
        reports.append("\(source)-\(trips)")
    }
}

struct ValidationWorkspaceRoot: View {
    @Binding var shortcut: ElsepinShortcut?
    @Binding var details: Bool
    @ObservedObject private var demo = DevModeController.shared
    @EnvironmentObject private var reset: AppResetController

    var body: some View {
        // Mirror the production workspace identity, including a fresh deferred load.
        RootView(incomingShortcut: $shortcut, incomingSessionDetails: $details)
            .id(reset.revision.uuidString + demo.revision.uuidString)
            .disabled(reset.isResetting || demo.switching)
    }
}

struct ValidationDeferredLibraryRoot: View {
    @Binding var incomingShortcut: ElsepinShortcut?
    @Binding var incomingSessionDetails: Bool
    @StateObject private var fixture = ValidationDeferredLibraryState()

    // Start the real file read only after the first tap has offered a new save.
    static func bookmarkOffered() {
        guard ValidationFixture.deferredBookmark else { return }
        Task { await ValidationDeferredLibraryState.bookmarkGate.release() }
    }

    var body: some View {
        let root = RootView(incomingShortcut: $incomingShortcut,
                            incomingSessionDetails: $incomingSessionDetails,
                            tripLibrary: fixture.library)
        if ValidationFixture.deferredBookmark {
            root
        } else {
            root.safeAreaInset(edge: .top) {
                VStack(spacing: 4) {
                    HStack {
                        Button("Check load protection") { fixture.checkWriteProtection() }
                            .accessibilityIdentifier("validation.checkLibraryProtection")
                        Button("Finish library load") { Task { await fixture.finishLoading() } }
                            .accessibilityIdentifier("validation.finishLibraryLoad")
                    }
                    .buttonStyle(.bordered)
                    Text(fixture.protectionResult)
                        .accessibilityIdentifier("validation.libraryProtection")
                }
                .padding(.top, 24)
                .background(.background)
            }
        }
    }
}
