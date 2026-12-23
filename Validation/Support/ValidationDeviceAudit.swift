#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("The location readback probe requires the disposable simulator app")
#endif
import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Only fixed test steps cross the simulator boundary, never phone data or credentials.
enum ValidationDeviceAudit {
    static let directory = URL.cachesDirectory.appending(path: "DeviceAudit", directoryHint: .isDirectory)

    static func mark(_ name: String, data: Data = Data()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: name), options: .atomic)
    }
}

/// Independent of the map, session marker and location-engine adapter.
@MainActor
private final class ReadbackReceiver: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var latest: CLLocation?

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.startUpdatingLocation()
    }
    func stop() { manager.stopUpdatingLocation() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        Task { @MainActor in self.latest = fix }
    }
    func matches(_ point: CLLocation, since: Date) -> Bool {
        guard let fix = latest, fix.horizontalAccuracy >= 0, fix.timestamp >= since else { return false }
        return point.distance(from: fix) < 10
    }
}

struct ValidationLocationAudit: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @StateObject private var receiver = ReadbackReceiver()

    var body: some View {
        Text("Simulator location readback").task { await run() }
    }

    private func waitFor(_ predicate: () -> Bool) async throws {
        for _ in 0..<600 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Check.timeout
    }

    private enum Check: Error { case timeout, busy, failed }

    private func run() async {
        guard ValidationFixture.enabled else { return }
        receiver.start()
        defer { receiver.stop() }
        var stage = "start"
        do {
            // Public landmarks only. The host cannot supply a location to this app.
            let points = [CLLocation(latitude: 40.7580, longitude: -73.9855),
                          CLLocation(latitude: 40.6892, longitude: -74.0445)]
            for (index, point) in points.enumerated() {
                stage = "teleport-\(index)"
                guard session.teleport(to: point.coordinate, pairing: pairing) else { throw Check.busy }
                try await waitFor {
                    guard let value = session.simulated, !session.isBusy, session.isSpoofing else { return false }
                    return CLLocation(latitude: value.latitude, longitude: value.longitude).distance(from: point) < 1
                }
                stage = "readback-\(index)"
                let since = Date()
                try ValidationDeviceAudit.mark("set-\(index)")
                try await waitFor { receiver.matches(point, since: since) }
                try ValidationDeviceAudit.mark("received-\(index)")
            }
            stage = "stop"
            session.stop(pairing: pairing)
            try await waitFor { session.clearWasAccepted && !session.clearUnconfirmed && !session.hasSession }
            guard !session.isSpoofing else { throw Check.failed }
            try ValidationDeviceAudit.mark("stopped")
        } catch {
            if session.hasSession { session.stop(pairing: pairing) }
            try? ValidationDeviceAudit.mark("failed-" + stage)
        }
    }
}

/// A mount check with visual evidence. Separate XCTest journeys cover the taps.
struct ValidationScreenCatalog: View {
    let routes: Bool
    @EnvironmentObject private var session: SpoofSession
    @StateObject private var planner = RoutePlanner()

    private struct Entry {
        let id: String
        let view: @MainActor () -> AnyView
    }

    private var entries: [Entry] { routes ? routeEntries : settingsEntries }

    private var routeEntries: [Entry] {
        let route = ValidationFixture.route
        let start = route.origin.coordinate
        let region = MKCoordinateRegion(center: start, latitudinalMeters: 1200, longitudinalMeters: 1200)
        return [
            Entry(id: "origin") { AnyView(RoutePlaceSearchSheet(title: "Starting point", allowsDeviceOrigin: true) { _ in }) },
            Entry(id: "search-region") { AnyView(PlaceSearchAreaPicker(initialRegion: region) { _ in }) },
            Entry(id: "recalculate") { AnyView(NavigationStack { RouteRecalculationSheet(mode: .drive) { _ in } }) },
            Entry(id: "leg-speed") {
                AnyView(RouteSectionChoiceSheet(title: "Start to destination",
                    choice: .init(mode: .cycle, speedMPH: 12)) { _, _, _ in })
            },
            Entry(id: "wait") { AnyView(StopDurationSheet(name: "Test garden", seconds: 30, stopCount: 2) { _, _ in nil }) },
            Entry(id: "route-map") { AnyView(RouteWaypointEditor(route: route, stops: []) { _, _, _ in }) },
            Entry(id: "add-stop") { AnyView(AddPathStopSheet(route: route) { _, _, _ in nil }) },
            Entry(id: "practice") { AnyView(RoutePracticeSheet(route: route, mode: .walk, speed: 1.4, smooth: true)) },
            Entry(id: "continuation") { AnyView(NextRouteEditor(source: route, existing: nil) { _ in }) },
            Entry(id: "import") { AnyView(NavigationStack { MapsRouteImportView() }.environmentObject(planner)) },
            Entry(id: "reminders") { AnyView(NavigationStack { RouteReminderList(trip: nil) }) },
            Entry(id: "trip-history") { AnyView(NavigationStack { CompletedTripHistoryView() }) },
            Entry(id: "pin") { AnyView(PinEditor(draft: PinDraft(place: nil, center: start, selectedCoordinate: start))) },
            Entry(id: "area") { AnyView(NamedAreaEditor(draft: NamedAreaDraft(area: nil, center: start)) { _ in false }) },
            Entry(id: "marker") { AnyView(NavigationStack { MarkerAppearanceSettings(usage: .moving, mode: .cycle) }) },
            Entry(id: "clash") { AnyView(NavigationStack { ClashMiSetupView {} }) },
            Entry(id: "flag") { AnyView(ProblemMomentSheet(moment: ProblemMoment())) },
            Entry(id: "notices") { AnyView(NavigationStack { ElsepinAcknowledgmentsView() }) },
        ]
    }

    private var settingsEntries: [Entry] {
        SettingsDestination.allCases.filter { $0 != .tutorial }.map { item in
            Entry(id: item.rawValue) { AnyView(SettingsView().auditDestination(item)) }
        } + [
            Entry(id: "details") { AnyView(ConnectionDetailsView()) },
            Entry(id: "doctor") { AnyView(ConnectionDoctorView()) },
            Entry(id: "tunnel") { AnyView(DevelopmentTunnelSettingsView()) },
            Entry(id: "pair") { AnyView(PairOnDeviceView()) },
            Entry(id: "windows") { AnyView(ServiceChecksView()) },
            Entry(id: "cloud") { AnyView(RemoteFindMyView()) },
            Entry(id: "timeline") { AnyView(SessionTimelineView()) },
            Entry(id: "reliability") { AnyView(ReliabilityTestView()) },
            Entry(id: "app-icon") { AnyView(AppIconSettingsView()) },
            Entry(id: "my-widgets") { AnyView(MyWidgetsView()) },
            Entry(id: "recently-deleted") { AnyView(RecentlyDeletedView()) },
        ]
    }
    @State private var index = 0

    var body: some View {
        let entry = entries[index]
        Group {
            if routes { entry.view() }
            else { NavigationStack { entry.view() } }
        }
        .id(entry.id)
        .task(id: entry.id) {
            guard ValidationFixture.enabled else { return }
            do {
                try await Task.sleep(for: .milliseconds(1250))
                guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }),
                    window.bounds.width > 0, window.bounds.height > 0 else {
                    try ValidationDeviceAudit.mark("failed-window-" + entry.id)
                    return
                }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let render = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
                let data = render.pngData { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                try Task.checkCancellation()
                guard entry.id == entries[index].id else { return }
                guard !session.hasSession, !session.isBusy else {
                    try ValidationDeviceAudit.mark("failed-unexpected-session-" + entry.id)
                    return
                }
                try ValidationDeviceAudit.mark(entry.id + ".png", data: data)
                if index + 1 == entries.count {
                    try ValidationDeviceAudit.mark("catalog-complete")
                } else {
                    index += 1
                }
            } catch is CancellationError {
                return
            } catch {
                try? ValidationDeviceAudit.mark("failed-capture-" + entry.id)
            }
        }
    }
}
