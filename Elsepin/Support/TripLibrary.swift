import Combine
import Foundation

@MainActor
final class TripLibrary: ObservableObject {
    @Published private(set) var trips: [SavedTrip] = []
    @Published private(set) var revisions: [TripRevision] = []
    @Published var error: String?
    private(set) var lastSavedID: UUID?
    // These drafts never leave this workspace or survive an explicit clear.
    private var unsavedNames: [UUID: String] = [:]
    private(set) var recoveringEdit = false
    func pendingName(for id: UUID) -> String? { isCurrentWorkspace ? unsavedNames[id] : nil }
    func discardPendingName(for id: UUID) { unsavedNames[id] = nil }
    typealias LoadState = TripLibraryLoadGate.Phase
    typealias Loader = @Sendable (URL) async -> Result<TripLibraryDocument.Snapshot, Error>

    @Published private var loadGate: TripLibraryLoadGate
    private let workspace: AppDataWorkspace.Context
    private let loader: Loader
    private var loadTask: Task<Void, Never>?
    private var loadWorker: Task<Result<TripLibraryDocument.Snapshot, Error>, Never>?
    private var selectionTask: Task<Void, Never>?
    @Published private(set) var preparingTripID: UUID?
    var loadState: LoadState { loadGate.phase }
    var isCurrentWorkspace: Bool { workspace.generation == AppDataWorkspace.shared.context.generation }
    var isReady: Bool { isCurrentWorkspace && loadGate.isReady }
    private var file: URL { workspace.file("Trips.json") }

    /// Temporary tools and fixtures retain their synchronous snapshots. The
    /// Root-owned library opts in, then starts its read from the view's task.
    init(deferredLoad: Bool = false, loader: @escaping Loader = { source in
        Result { try TripLibraryDocument.snapshot(from: source) }
    }) {
        let captured = AppDataWorkspace.shared.context
        workspace = captured
        self.loader = loader
        loadGate = TripLibraryLoadGate(workspaceGeneration: captured.generation, file: captured.file("Trips.json"))
        if !deferredLoad, let request = loadGate.begin(currentWorkspace: captured.generation) {
            finishLoad(Result { try TripLibraryDocument.snapshot(from: file) }, request: request)
        }
    }

    deinit {
        loadTask?.cancel()
        loadWorker?.cancel()
        selectionTask?.cancel()
    }

    /// Build only the tapped Library row. The planner receives this exact
    /// route, including its timing cache, without a second pass over the track.
    func prepareTrip(_ id: UUID, onReady: @escaping (SavedTrip, PlannedRoute) -> Void) {
        guard isReady, !DevModeController.shared.switching,
              let trip = trips.first(where: { $0.id == id }) else { return }
        cancelSelection()
        guard let request = loadGate.select(id, currentWorkspace: AppDataWorkspace.shared.context.generation) else { return }
        selectionTask = Task { [weak self] in
            let progress = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self, self.loadGate.accepts(request, currentWorkspace: AppDataWorkspace.shared.context.generation) else { return }
                self.preparingTripID = id
            }
            defer { progress.cancel() }
            let worker = Task.detached(priority: .userInitiated) { () -> PlannedRoute? in
                guard !Task.isCancelled, let route = trip.plannedRoute, !Task.isCancelled else { return nil }
                _ = route.estimate(mode: trip.mode, speed: SpeedConversion.metresPerSecond(mph: trip.speedMPH),
                                   smooth: trip.smoothMovement)
                return Task.isCancelled ? nil : route
            }
            let route = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            if let route, !Task.isCancelled { await route.prepareMapProjection() }
            guard let self, !Task.isCancelled, self.loadGate.selection == request else { return }
            let current = self.loadGate.accepts(request, currentWorkspace: AppDataWorkspace.shared.context.generation)
            self.loadGate.cancelSelection()
            self.preparingTripID = nil
            self.selectionTask = nil
            guard current, !DevModeController.shared.switching else { return }
            guard let route else { self.error = "This saved route could not be opened."; return }
            onReady(trip, route)
        }
    }

    func cancelSelection(for id: UUID? = nil) {
        guard let current = loadGate.selection, id == nil || current.tripID == id else { return }
        selectionTask?.cancel()
        selectionTask = nil
        preparingTripID = nil
        loadGate.cancelSelection()
    }

    func loadIfNeeded() async {
        if let task = loadTask {
            await task.value
            return
        }
        guard let request = loadGate.begin(currentWorkspace: AppDataWorkspace.shared.context.generation) else { return }
        let source = file
        let read = loader
        let worker = Task.detached(priority: .userInitiated) { await read(source) }
        loadWorker = worker
        let task = Task { [weak self] in
            let result = await worker.value
            guard !Task.isCancelled else { return }
            self?.finishLoad(result, request: request)
        }
        loadTask = task
        // A disappearing view may cancel its waiter, but must not cancel a
        // shared load another view still needs. Reset explicitly invalidates it.
        await task.value
    }

    func retryLoading() {
        guard loadGate.retry(currentWorkspace: AppDataWorkspace.shared.context.generation) else { return }
        error = nil
        Task { [weak self] in await self?.loadIfNeeded() }
    }

    private func finishLoad(_ result: Result<TripLibraryDocument.Snapshot, Error>, request: TripLibraryLoadGate.Request) {
        var next = loadGate
        let snapshot = try? result.get()
        guard next.finish(request, loaded: snapshot?.revision,
                          currentWorkspace: AppDataWorkspace.shared.context.generation) else { return }
        if next.isReady, let snapshot {
            trips = snapshot.document?.trips ?? []
            revisions = snapshot.document?.revisions ?? []
            recoveringEdit = false
            error = nil
        } else {
            error = "Saved trips could not be read. The original file was kept; no trips will be overwritten."
        }
        loadGate = next
        loadTask = nil
        loadWorker = nil
    }

    private func readyForMutation() -> Bool {
        if recoveringEdit && !isReady { return false }
        do {
            try loadGate.requireWritable(currentWorkspace: AppDataWorkspace.shared.context.generation)
            return true
        } catch TripLibraryLoadGate.AccessError.workspaceChanged {
            self.error = "The data workspace changed. Reopen the library and try again."
        } catch TripLibraryLoadGate.AccessError.loading {
            self.error = "Saved trips are still loading. Please try again when they are ready."
        } catch {
            self.error = "The saved-trip file could not be read, so it has not been overwritten."
        }
        return false
    }

    // A failed save never publishes the proposed document. Keep the old rows
    // and draft until a user-initiated reload obtains the new disk revision.
    private func requireReload(_ gate: TripLibraryLoadGate, _ failure: Error) {
        cancelSelection()
        recoveringEdit = true
        error = failure as? TripLibraryLoadGate.AccessError == .commitUnverified
            ? "Saved routes changed."
            : "Saved routes changed. Your edit hasn’t been saved."
        loadGate = gate
    }

    /// Used before effects outside Trips.json. Persist checks again at commit.
    func verifyBeforeLinkedEdit() -> Bool {
        guard readyForMutation() else { return false }
        var next = loadGate
        do {
            try next.verify(currentWorkspace: AppDataWorkspace.shared.context.generation)
            return true
        } catch {
            if !next.isReady { requireReload(next, error) }
            return false
        }
    }

    private func cancelPendingLoad() {
        loadTask?.cancel()
        loadWorker?.cancel()
        loadTask = nil
        loadWorker = nil
    }

    func tripsForBackup() async throws -> [SavedTrip] {
        guard isCurrentWorkspace else { throw BackupError.exportWorkspaceChanged }
        let source = file
        let invalidation = loadGate.invalidation
        let worker = Task.detached(priority: .userInitiated) {
            Result { try TripLibraryDocument.read(from: source)?.trips }
        }
        let snapshot = await worker.value
        try Task.checkCancellation()
        guard isCurrentWorkspace, loadGate.invalidation == invalidation else { throw BackupError.exportWorkspaceChanged }
        switch snapshot {
        case .success(let stored?):
            return stored
        case .success(nil):
            guard trips.isEmpty, loadState != .failed else { throw BackupError.missingTrips }
            return []
        case .failure:
            throw BackupError.unreadableTrips
        }
    }

    @discardableResult
    func save(route: PlannedRoute, name: String, mode: TravelMode, speed: Double, smooth: Bool, arrival: ArrivalChoice = .stay, favorite: Bool? = nil, replacingID: UUID? = nil) -> Bool {
        guard readyForMutation() else { return false }
        let replacingIndex = trips.firstIndex { $0.id == replacingID }
        guard replacingID == nil || replacingIndex != nil else {
            error = "This trip is no longer saved."
            return false
        }
        guard trips.count < 50 || replacingIndex != nil else { error = "You have 50 saved trips. Remove one before saving another."; return false }
        let title = NameLimit.normalized(name)
        let existingName = replacingIndex.map { trips[$0].name }
        // Distinguish a deliberate title from a generated destination, including
        // when an imported name happens to equal the destination.
        var draft = route.saveNameDraft(saved: existingName)
        if !title.isEmpty {
            let generated = existingName == nil && !route.hasExplicitName && title == route.destination.name
            draft.input = generated ? NameLimit.route.suggestion(title) : title
        } else if existingName != nil {
            error = "Enter a name for this route."
            return false
        }
        let storedTitle = draft.value
        guard draft.canSave else {
            error = NameLimit.route.tooLongMessage
            return false
        }
        var trip = SavedTrip(name: storedTitle,
            mode: mode, speedMPH: mode.clampedSpeedMPH(speed), smoothMovement: smooth,
            originName: route.origin.name, destinationName: route.destination.name, points: route.track.points,
            source: route.source, instructions: route.instructions, stops: route.stops, calculatedAt: route.calculatedAt,
            travelSections: route.travelSections.isEmpty ? nil : route.travelSections, arrival: arrival,
            pathSpans: route.pathSpans.isEmpty ? nil : route.pathSpans)
        guard trip.isValid else { error = "This trip could not be saved. Check the route and stops."; return false }
        if let replacingIndex {
            trip.id = trips[replacingIndex].id
            trip.folder = trips[replacingIndex].folder
            trip.favorite = trips[replacingIndex].favorite
            if let favorite { trip.favorite = favorite }
            var updated = trips
            updated[replacingIndex] = trip
            let saved = write(updated)
            if saved { lastSavedID = trip.id }
            return saved
        }
        trip.favorite = favorite
        let saved = write([trip] + trips)
        if saved { lastSavedID = trip.id }
        return saved
    }

    func rename(_ trip: SavedTrip, to name: String) {
        guard readyForMutation() else { return }
        let title = NameLimit.normalized(name)
        guard !title.isEmpty, let index = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        guard NameLimit.route.acceptsSave(title, replacing: trips[index].name) else {
            error = NameLimit.route.tooLongMessage
            return
        }
        // An unchanged name still has to verify this owner and its file.
        // Compare stored bytes so even a Unicode spelling change is saved.
        if title.utf8.elementsEqual(trips[index].name.utf8) {
            guard verifyBeforeLinkedEdit() else {
                if recoveringEdit { unsavedNames[trip.id] = name }
                return
            }
            cancelSelection()
            error = nil
            unsavedNames[trip.id] = nil
            return
        }
        var updated = trips
        updated[index].name = title
        if write(updated, reason: .name) { unsavedNames[trip.id] = nil }
        else if recoveringEdit { unsavedNames[trip.id] = name }
    }
    func renameLinkedPlace(_ place: SavedPlace, to text: String) {
        guard readyForMutation() else { return }
        let name = NameLimit.normalized(text)
        // Propagate only a name the pin rules already accepted. This keeps a
        // legacy label intact instead of clipping it to a new limit.
        guard !name.isEmpty, NameLimit.pin.acceptsSave(name, replacing: place.name) else { return }
        let point = RoutePoint(place.coordinate)
        var updated = trips
        for i in updated.indices {
            guard let track = RouteTrack(updated[i].points) else { continue }
            if updated[i].originName == place.name, track.point(at: 0).distance(to: point) <= 5 { updated[i].originName = name }
            if updated[i].destinationName == place.name, track.point(at: track.length).distance(to: point) <= 5 { updated[i].destinationName = name }
            for j in updated[i].stops.indices {
                if updated[i].stops[j].name == place.name, track.point(at: updated[i].stops[j].metres).distance(to: point) <= 5 {
                    updated[i].stops[j].name = name
                }
            }
        }
        if updated != trips { _ = write(updated, reason: .labels) }
    }

    func toggleFavorite(_ trip: SavedTrip) {
        guard readyForMutation() else { return }
        guard let index = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        var updated = trips
        updated[index].favorite = !updated[index].isFavorite
        _ = persist(TripLibraryDocument(trips: updated, revisions: revisions))
    }

    @discardableResult
    func saveRecent(_ trip: SavedTrip, name: String) -> Bool {
        guard readyForMutation() else { return false }
        var saved = trip
        saved.name = NameLimit.normalized(name)
        guard !saved.name.isEmpty else { error = "Enter a name for this route."; return false }
        guard NameLimit.route.acceptsSave(saved.name, replacing: trip.name) else {
            error = NameLimit.route.tooLongMessage
            return false
        }
        guard saved.isValid else { error = "Enter a name for this route."; return false }
        if let current = trips.first(where: { $0.id == saved.id }) {
            rename(current, to: saved.name)
            return error == nil
        }
        guard trips.count < 50 else { error = "Remove a route before saving another."; return false }
        let success = write([saved] + trips)
        if success { unsavedNames[trip.id] = nil }
        else if recoveringEdit { unsavedNames[trip.id] = name }
        return success
    }

    func remove(_ trip: SavedTrip) {
        guard verifyBeforeLinkedEdit() else { return }
        guard let current = trips.first(where: { $0.id == trip.id }), current == trip else { return }
        let bin = RecentlyDeletedStore.shared
        guard let deletedID = bin.keep(.trip(current)) else { error = bin.error; return }
        if !write(trips.filter { $0.id != trip.id }) { _ = bin.remove(deletedID) }
        else { unsavedNames[trip.id] = nil }
    }
    @discardableResult
    func replaceDrawnPath(_ trip: SavedTrip, points: [RoutePoint]) -> Bool {
        guard readyForMutation() else { return false }
        guard let index = trips.firstIndex(where: { $0.id == trip.id }), trips[index] == trip,
              let changed = DrawnPathEdit.replacing(trip, with: points) else {
            error = "Couldn't save this edit. Reopen the saved trip and check its path."; return false
        }
        var updated = trips
        updated[index] = changed
        return write(updated, reason: .path)
    }

    /// Called only after the user confirms clearing explicitly saved trips.
    @discardableResult
    func clearAll() -> Bool {
        guard isCurrentWorkspace else { return false }
        guard RecentlyDeletedStore.shared.clear(kind: "Saved trip") else { error = RecentlyDeletedStore.shared.error; return false }
        do {
            try clearStoredTrips()
            return true
        } catch {
            self.error = "Saved trips could not be deleted. Please try again."
            return false
        }
    }

    /// App-wide wipe handles Recently Deleted as its own separately reported step.
    func resetAll() throws {
        guard isCurrentWorkspace else { throw CocoaError(.userCancelled) }
        try clearStoredTrips()
    }

    private func clearStoredTrips() throws {
        cancelSelection()
        cancelPendingLoad()
        var next = loadGate
        do {
            try next.clear(currentWorkspace: AppDataWorkspace.shared.context.generation)
        } catch {
            loadGate = next
            throw error
        }
        RouteReminderStore.shared.clearLibrary(Set(trips.map(\.id)))
        trips = []
        revisions = []
        lastSavedID = nil
        unsavedNames.removeAll()
        recoveringEdit = false
        error = nil
        loadGate = next
    }

    @discardableResult
    func merge(_ incoming: [SavedTrip]) throws -> Bool {
        guard readyForMutation() else { return false }
        let merged = try LibraryMerge.trips(local: trips, incoming: incoming)
        guard merged.allSatisfy(\.isValid) else { throw BackupError.invalid }
        return write(merged)
    }
    /// A local restore uses normal library limits, including the full
    /// document byte limit. The smaller JSON transfer limits do not apply.
    func restoreDeleted(_ incoming: [SavedTrip]) -> Bool {
        write(trips + incoming)
    }
    func move(_ trip: SavedTrip, folder: String) {
        guard readyForMutation() else { return }
        guard let index = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        var updated = trips
        let value = String(folder.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        updated[index].folder = value.isEmpty ? nil : value
        _ = write(updated, reason: .folder)
    }
    func duplicate(_ trip: SavedTrip) -> SavedTrip? {
        guard readyForMutation() else { return nil }
        guard trips.count < 50 else { error = "Remove a trip before making another copy."; return nil }
        guard let current = trips.first(where: { $0.id == trip.id }) else { error = "This trip is no longer saved."; return nil }
        let copy = current.duplicated(existingNames: Set(trips.map(\.name)))
        guard write([copy] + trips) else { return nil }
        lastSavedID = copy.id
        DeveloperLogStore.shared.record("saved_trip_duplicated", ["source": current.id.uuidString, "copy": copy.id.uuidString])
        return copy
    }
    func history(for tripID: UUID) -> [TripRevision] { revisions.filter { $0.trip.id == tripID } }

    @discardableResult
    func restoreRevision(_ revisionID: UUID, for tripID: UUID, expected: SavedTrip) -> Bool {
        guard readyForMutation() else { return false }
        do {
            let document = TripLibraryDocument(trips: trips, revisions: revisions)
            let restored = try document.restoring(revisionID, tripID: tripID, expected: expected)
            guard persist(restored) else { return false }
            DeveloperLogStore.shared.record("saved_trip_version_restored", ["trip": tripID.uuidString, "revision": revisionID.uuidString])
            return true
        } catch {
            self.error = "The trip changed or that version is no longer available. Reopen its history and try again."
            return false
        }
    }

    @discardableResult
    func clearHistory(for tripID: UUID) -> Bool {
        guard readyForMutation() else { return false }
        return persist(TripLibraryDocument(trips: trips, revisions: revisions.filter { $0.trip.id != tripID }))
    }

    private func write(_ updated: [SavedTrip], reason: TripEditReason = .route) -> Bool {
        guard readyForMutation() else { return false }
        do {
            let document = TripLibraryDocument(trips: trips, revisions: revisions)
            return persist(try document.updating(to: updated, reason: reason))
        } catch { self.error = "Could not save this trip and its earlier version. Your saved trips were kept."; return false }
    }

    private func persist(_ document: TripLibraryDocument) -> Bool {
        guard isCurrentWorkspace else { error = "The data workspace changed. Reopen the library and try again."; return false }
        guard readyForMutation() else { return false }
        var next = loadGate
        do {
            try next.persist(document, currentWorkspace: AppDataWorkspace.shared.context.generation)
            cancelSelection()
            next.cancelSelection()
            loadGate = next
            if document.trips.count < trips.count {
                let removed = Set(trips.map(\.id)).subtracting(document.trips.map(\.id))
                RouteReminderStore.shared.cancel(removed)
            }
            trips = document.trips
            revisions = document.revisions
            error = nil
            return true
        } catch {
            if !next.isReady { requireReload(next, error) }
            else { self.error = "Could not save trips and edit history. Your original file was kept. Free storage or clear earlier versions and try again." }
            return false
        }
    }
}

extension SavedTrip {
    var plannedRoute: PlannedRoute? {
        guard let track = validatedTrack, let first = points.first, let last = points.last else { return nil }
        return PlannedRoute(name: name, hasExplicitName: true, origin: RoutePlace(name: originName, coordinate: first.coordinate),
            destination: RoutePlace(name: destinationName, coordinate: last.coordinate), coordinates: points.map(\.coordinate),
            track: track, source: source, distance: track.length,
            notices: ["Saved path. Directions are not recalculated when you open this trip."],
            appleTravelTime: nil, instructions: instructions, calculatedAt: calculatedAt, stops: stops, storedMode: mode,
            travelSections: travelSections ?? [], pathSpans: pathSpans ?? [])
    }
}

extension PlannedRoute {
    func saveNameDraft(saved: String? = nil) -> RouteNameDraft {
        RouteNameDraft(origin: origin.name, destination: destination.name, saved: saved,
                       explicit: hasExplicitName ? name : nil)
    }

    func savedTrip(name: String, mode: TravelMode, speed: Double, smooth: Bool, arrival: ArrivalChoice) -> SavedTrip {
        SavedTrip(name: String(name.prefix(120)), mode: mode, speedMPH: mode.clampedSpeedMPH(speed),
            smoothMovement: smooth, originName: origin.name, destinationName: destination.name,
            points: track.points, source: source, instructions: instructions, stops: stops,
            calculatedAt: calculatedAt, travelSections: travelSections.isEmpty ? nil : travelSections, arrival: arrival,
            pathSpans: pathSpans.isEmpty ? nil : pathSpans)
    }
}

extension SpoofSession {
    /// Called only from the playback worker after a confirmed arrival.
    func recordCompletedTrip(_ plan: PlannedRoute) {
        guard activeRoute?.id == plan.id, journey?.state == .arrived,
              let summary = tripRun.finish(name: plan.name), canRecordTrips, !completedHistoryReadFailed else { return }
        completedTrips = CompletedTrip.kept([summary] + completedTrips, retention: preferences.recentHistoryRetention,
                                            enabled: preferences.saveRecentLocations)
        persistCompletedTrips()
    }

    private func persistCompletedTrips() {
        let context = AppDataWorkspace.shared.context
        let snapshot = completedTrips
        RecentRouteStore.saveCompleted(snapshot, in: context) { [weak self] in
            guard let self, AppDataWorkspace.shared.context.generation == context.generation,
                  self.completedTrips == snapshot else { return }
            self.lastError = "Couldn’t save trip history on this iPhone."
        }
    }

    func refreshCompletedTrips() {
        if !preferences.saveRecentLocations { tripRun.stopRecording() }
        let kept = CompletedTrip.kept(completedTrips, retention: preferences.recentHistoryRetention,
                                      enabled: preferences.saveRecentLocations)
        guard completedTrips != kept else { return }
        completedTrips = kept
        persistCompletedTrips()
    }

    func reloadCompletedTrips() {
        completedTrips = []
        completedHistoryReadFailed = false
        do {
            guard preferences.saveRecentLocations else { try clearCompletedTrips(); return }
            completedTrips = try RecentRouteStore.loadCompleted(in: AppDataWorkspace.shared.context)
            refreshCompletedTrips()
        } catch {
            completedHistoryReadFailed = true
            lastError = "Couldn’t read trip history. Clear recent pins and routes in Privacy & history to remove it."
        }
    }

    func clearCompletedTrips() throws {
        if !preferences.saveRecentLocations { tripRun.stopRecording() }
        try RecentRouteStore.replaceCompleted([], in: AppDataWorkspace.shared.context)
        completedTrips = []
        completedHistoryReadFailed = false
    }

    func deleteCompletedTrips(_ ids: Set<UUID>, workspace: UUID) {
        let context = AppDataWorkspace.shared.context
        guard context.generation == workspace, !DevModeController.shared.switching else { return }
        let kept = completedTrips.filter { !ids.contains($0.id) }
        do {
            try RecentRouteStore.replaceCompleted(kept, in: context)
            completedTrips = kept
        } catch { lastError = "Couldn’t delete trip history. Try again." }
    }
}
