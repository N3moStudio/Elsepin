#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Test-only import fixtures")
#endif
import SwiftUI

struct ValidationImportHarness: View {
    @EnvironmentObject private var session: SpoofSession
    @StateObject private var model = GPXImportReviewModel(loader: { url in
        if url.lastPathComponent == "large.gpx" {
            // Generating the sample must not block the tap or the review's Cancel action.
            let expected = try await GPXImporter.runCancellable {
                let points = ValidationImportHarness.largePath()
                let data = Data(GPXDocument.export(points).utf8)
                try Task.checkCancellation()
                try data.write(to: url, options: .atomic)
                return points
            }
            let document = try await GPXImporter.load(from: url)
            guard document.points == expected else { throw CocoaError(.fileReadCorruptFile) }
            return document
        }
        // Keep the read in flight while XCTest checks and captures the loading view.
        if url.lastPathComponent == "slow.gpx" { try await Task.sleep(for: .seconds(30)) }
        return try await GPXImporter.load(from: url)
    })
    @StateObject private var planner = RoutePlanner()
    @State private var draft: PlannedRoute?
    @State private var preservedDrafts = 0
    @State private var result = "Preparing draft"
    @State private var pending: GPXSelection?
    @State private var recoveryResult = ""
    static let valid = "<gpx><trk><name>Garden path</name><trkseg><trkpt lat='40.768' lon='-73.981'/><trkpt lat='40.770' lon='-73.975'/></trkseg></trk><rte><name>Second path</name><rtept lat='40.770' lon='-73.975'/><rtept lat='40.779' lon='-73.970'/></rte></gpx>"
    var body: some View {
        NavigationStack {
            List {
                Text(result).accessibilityIdentifier("import.result")
                    .accessibilityValue("Verified cancellations: \(preservedDrafts)")
                Button("Open GPX") { load("valid.gpx", Self.valid) }
                Button("Open large GPX") { load("large.gpx") }
                Button("Check recovery edge cases") { checkRecoveryEdges() }
                Button("Open broken GPX") { load("broken.gpx", "<gpx><trk>") }
                Button("Open slow GPX") { load("slow.gpx", Self.valid) }
                NavigationLink("Recovery copies") { SavedPlaceRecoveryView() }
                Button("Check recovery persisted") {
                    if ProcessInfo.processInfo.arguments.contains("--expired-recent-recovery") {
                        recoveryResult = expiredRestorePreservesHistory()
                            ? "Empty restore refused. History and original kept."
                            : "Expired recovery check failed"
                        return
                    }
                    let live = SavedPlace.load(key: "locus.favorites")
                    if live.map(\.name) == ["Validated recovery place"], SavedPlace.recoveryCopyCount(key: "locus.favorites") == 1 {
                        recoveryResult = "Validated place restored and other copy kept"
                    } else {
                        recoveryResult = SavedPlace.hasRecovery(key: "locus.favorites") ? "Recovery remains" : "Recovery discarded after reload"
                    }
                }
                Text(recoveryResult)
            }.navigationTitle("Import validation")
            .onAppear(perform: prepareDraft)
            .sheet(isPresented: $model.isPresented, onDismiss: finishReview) {
                GPXImportReviewView(model: model) { pending = $0 }
                    .environment(\.dynamicTypeSize, ValidationFixture.largeText ? .accessibility5 : .large)
                    .frame(maxWidth: ProcessInfo.processInfo.arguments.contains("--narrow") ? 320 : .infinity)
            }
        }
    }
    private func prepareDraft() {
        guard draft == nil else { return }
        planner.useCustom(ValidationFixture.points, source: .drawn, name: "Creek walk")
        planner.addPathStop(name: "Bridge", fraction: 0.5, wait: 45)
        planner.draftSpeedMPH = 3.5
        planner.draftSmoothMovement = true
        draft = planner.selectedRoute
        result = draftIsIntact ? "Creek walk ready" : "Draft setup failed"
    }

    private var draftIsIntact: Bool {
        guard let draft, let current = planner.selectedRoute, let stop = draft.stops.first else { return false }
        return current.id == draft.id && current.name == "Creek walk" && current.source == .drawn
            && current.track.points == draft.track.points && current.stops == draft.stops
            && stop.name == "Bridge" && stop.waitSeconds == 45 && planner.waypoints.map(\.id) == [stop.id]
            && planner.draftMode == .walk && planner.draftSpeedMPH == 3.5 && planner.draftSmoothMovement
            && planner.isPresented && planner.error == nil
    }

    private func finishReview() {
        model.cancel()
        defer { pending = nil }
        guard draftIsIntact else { result = "Draft changed before import"; return }
        guard let selection = pending else {
            preservedDrafts += 1
            result = "Existing route preserved"
            return
        }
        let points = selection.points
        planner.useCustom(points.map(\.coordinate), source: .gpx, name: selection.name)
        guard let route = planner.selectedRoute, route.id != draft?.id, route.name == selection.name,
              RoutePoint(route.origin.coordinate) == points.first, RoutePoint(route.destination.coordinate) == points.last,
              route.source == .gpx, route.stops.isEmpty, planner.waypoints.isEmpty else {
            result = "Planner import failed"
            return
        }
        if points.count > 80_000 {
            result = verifyLargeRoute(route, original: points)
                ? "Large GPX saved and reopened; all corners preserved" : "Large GPX persistence failed"
        } else {
            result = "Imported \(points.count) points into planner"
        }
    }

    private nonisolated static func largePath() -> [RoutePoint] {
        // Four right-angle turns, followed by the long final leg that exhausts
        // the sampling budget. Use whole microdegrees for the GPX precision.
        var points: [RoutePoint] = []
        points.reserveCapacity(90_001)
        var latitude = 39_999_990, longitude = -73_000_000
        for (north, east) in [(10, 0), (0, 10), (10, 0), (0, -10)] {
            for _ in 0..<22_500 {
                latitude += north
                longitude += east
                points.append(RoutePoint(latitude: Double(latitude) / 1_000_000, longitude: Double(longitude) / 1_000_000))
            }
        }
        points.append(RoutePoint(latitude: 45, longitude: -73))
        return points
    }

    private func verifyLargeRoute(_ route: PlannedRoute, original: [RoutePoint]) -> Bool {
        let library = TripLibrary()
        guard original.count == 90_001, route.track.points.count <= 100_000,
              library.save(route: route, name: "Large GPX QA", mode: .walk, speed: 3, smooth: false),
              let savedID = library.lastSavedID,
              let reopened = TripLibrary().trips.first(where: { $0.id == savedID }),
              reopened.name == "Large GPX QA", reopened.source == .gpx,
              reopened.points == route.track.points else { return false }
        // Inserted samples are allowed. Every original vertex must still occur
        // in order in both the planner's geometry and the reopened file.
        var vertex = 0
        for point in route.coordinates where vertex < original.count {
            if RoutePoint(point) == original[vertex] { vertex += 1 }
        }
        guard vertex == original.count else { return false }
        vertex = 0
        for point in reopened.points where vertex < original.count {
            if point == original[vertex] { vertex += 1 }
        }
        return vertex == original.count
    }

    /// Exercise the production restore boundary even when the UI hides Restore.
    private func expiredRestorePreservesHistory() -> Bool {
        let store = AppDataWorkspace.defaults
        let current = session.recents
        guard session.preferences.saveRecentLocations, session.preferences.recentHistoryRetention == .oneDay,
              current.map(\.name) == ["Current recent"],
              let preview = session.recentPinRecovery, preview.places.isEmpty,
              let live = store.data(forKey: "locus.recents"),
              let original = store.data(forKey: "locus.recents.recovery"),
              let decoded = try? JSONDecoder().decode([SavedPlace].self, from: original),
              decoded.map(\.name) == ["Expired recent"],
              !session.restoreRecentPinRecovery(preview),
              let export = session.recentPinRecoveryExport,
              let json = try? JSONSerialization.jsonObject(with: export) as? [String: Any] else { return false }
        return session.recents == current && SavedPlace.load(key: "locus.recents") == current
            && store.data(forKey: "locus.recents") == live
            && store.data(forKey: "locus.recents.recovery") == original
            && (json["copiesBase64"] as? [String]) == [original.base64EncodedString()]
    }

    private func checkRecoveryEdges() {
        let defaults = AppDataWorkspace.defaults
        let key = "validation.recovery.edges"
        do {
            let tooMany = (0..<1_001).map { SavedPlace(name:"Place \($0)",latitude:40+Double($0)*0.00001,longitude:-73) }
            let original = try JSONEncoder().encode(tooMany)
            defaults.set(original,forKey:key+".recovery")
            let refused = SavedPlace.recovery(key: key) == nil
                && defaults.data(forKey:key+".recovery") == original && defaults.data(forKey:key) == nil
            let good = Array(tooMany.prefix(1))
            defaults.set(try JSONEncoder().encode(good),forKey:key+".recovery")
            let broken = Data("damaged history container".utf8)
            defaults.set(broken,forKey:key+".recovery.history")
            let exported = SavedPlace.exportRecovery(key:key)
            let json = try JSONSerialization.jsonObject(with: exported ?? Data()) as? [String:Any]
            let raw = (json?["copiesBase64"] as? [String]) ?? []
            let restored = SavedPlace.recovery(key: key).flatMap { SavedPlace.restoreRecovery($0, key: key) } == good
            let kept = SavedPlace.recoveryCopyCount(key:key) == 1
                && SavedPlace.exportRecovery(key:key) != nil
            let now = Date()
            let recent = tooMany.prefix(30).map { value -> SavedPlace in
                var copy = value
                copy.visitedAt = now.addingTimeInterval(-2 * 86_400)
                return copy
            }
            let recentRaw = try JSONEncoder().encode(recent)
            defaults.set(recentRaw, forKey: "locus.recents.recovery")
            let preview = SavedPlace.recentRecovery(retention: .oneWeek, now: now)
            let stricterLimitRefused = preview.flatMap {
                SavedPlace.restoreRecentRecovery($0, retention: .oneDay, now: now)
            } == nil && defaults.data(forKey: "locus.recents") == nil
            let capped = preview?.places.count == 20
                && preview.flatMap { SavedPlace.restoreRecentRecovery($0, retention: .oneWeek, now: now) } == preview?.places
                && defaults.data(forKey: "locus.recents.recovery") == recentRaw

            defaults.set(try JSONEncoder().encode(good), forKey: key + ".recovery")
            let selected = SavedPlace.recovery(key: key)
            let replacement = try JSONEncoder().encode(Array(tooMany.dropFirst().prefix(1)))
            defaults.set(replacement, forKey: key + ".recovery")
            let replacementRefused = selected != nil
                && selected.flatMap { SavedPlace.restoreRecovery($0, key: key) } == nil
                && SavedPlace.load(key: key) == good && defaults.data(forKey: key + ".recovery") == replacement
            recoveryResult = refused && restored && kept && capped && stricterLimitRefused && replacementRefused
                && raw.contains(broken.base64EncodedString())
                ? "Recovery limits and raw copies preserved" : "Recovery edge validation failed"
        } catch { recoveryResult=error.localizedDescription }
    }
    private func load(_ name: String, _ text: String? = nil) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            if let text { try Data(text.utf8).write(to: url) }
            result = "Review in progress"
            model.start(url)
        } catch { result = error.localizedDescription }
    }
}
