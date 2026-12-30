#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Map validation probes must never compile into a device app")
#endif
import MapKit
import SwiftUI
import UIKit
import Darwin
import Combine

@MainActor enum ValidationGestureTrace {
    // Avoid writing preferences and invalidating the map inside a recognizer
    // delegate. Deliver one in-memory trace after the input has settled.
    static let events = CurrentValueSubject<String, Never>("")
    static func record(_ value: String) {
        events.send(String((events.value + " | " + value).suffix(1800)))
    }
}

struct ValidationGestureTraceView: View {
    @State private var trace = "No gesture events"
    var body: some View {
        if !ProcessInfo.processInfo.arguments.contains("--guided-capture") {
            Text(trace).font(.system(size: 8)).lineLimit(8)
                .accessibilityIdentifier("validation.gestureTrace").allowsHitTesting(false)
                .onReceive(ValidationGestureTrace.events.debounce(for: .milliseconds(650), scheduler: RunLoop.main)) {
                    if !$0.isEmpty { trace = $0 }
                }
        }
    }
}

/// Records the production map's actual filtered pins. Counters advance only in
/// its continuous callback, never in its settled callback or synthetic engine.
@MainActor final class ValidationPinVisibilityProbe: ObservableObject {
    // Exercise the same cached map filter with both representations of the
    // date line. Keep the synthetic samples out of the live camera counters.
    let dateLinePins: String = {
        let view = SavedPinMapViewport()
        let pins = [
            SavedPlace(name: "E", latitude: 0, longitude: 179.999),
            SavedPlace(name: "Far", latitude: 0, longitude: 0),
            SavedPlace(name: "W", latitude: 0, longitude: -179.999),
            SavedPlace(name: "North", latitude: 1, longitude: -179.999)
        ]
        let world = MKMapRect.world
        return [world.minX, world.maxX, world.midX].map { x in
            view.deferMeasurement(rect: MKMapRect(x: x - 2000, y: world.midY - 2000, width: 4000, height: 4000))
            return view.visiblePins(pins).map(\.name).joined()
        }.joined(separator: "/")
    }()
    @Published var width: Double = 0
    @Published var pins = 0
    @Published var liveShows = 0
    @Published var liveHides = 0
    @Published var settled = 0
    func record(width: Double?, pins: Int, continuous: Bool) {
        if continuous {
            if self.pins == 0 && pins > 0 { liveShows += 1 }
            if self.pins > 0 && pins == 0 { liveHides += 1 }
        }
        let miles = (width ?? 0) / SavedPinVisibility.metersPerMile
        if self.width != miles { self.width = miles }
        if self.pins != pins { self.pins = pins }
    }
    @Published private(set) var requested = ""
    private var remainingAdjustments = 0

    func request(_ action: String) {
        requested = action
        remainingAdjustments = action == "edge" ? 3 : 0
    }

    // MapKit may pad a requested map rect. Calibrate the *camera* against
    // its settled ground span; every reported width still comes from the map.
    func nextEdgeDistance(widthMeters: Double?) -> CLLocationDistance? {
        guard remainingAdjustments > 0, let widthMeters, widthMeters.isFinite, widthMeters > 0,
              let settledCamera else { return nil }
        let ratio = 0.9 * SavedPinVisibility.metersPerMile / widthMeters
        guard abs(ratio - 1) > 0.008 else { remainingAdjustments = 0; return nil }
        remainingAdjustments -= 1
        return settledCamera.distance * min(4, max(0.25, ratio))
    }

    private(set) var settledCamera: MapCamera?
    func didSettle(camera: MapCamera) {
        settledCamera = camera
        settled += 1
    }
}

/// Time the real menu action independently of XCTest's wait for idleness.
/// Read back once on the map without publishing state during the transition.
@MainActor
final class ValidationJoystickSettingsTrace: NSObject {
    private(set) static var current: ValidationJoystickSettingsTrace?
    private weak var session: SpoofSession?
    private let start = ProcessInfo.processInfo.systemUptime
    private var queued = -1
    private var tab = -1
    private var row = -1
    private var ageAtRequest = -1
    private var departure: (point: CLLocationCoordinate2D, epoch: Int, receipt: Date)?
    private var returnSummary = ""
    private var phasesReport = ""
    var report: String { phasesReport + returnSummary }

    private var elapsed: Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
    private var confirmationAge: Int {
        guard let date = session?.lastConfirmedAt else { return -1 }
        return Int(max(0, -date.timeIntervalSinceNow) * 1000)
    }

    static func begin(session: SpoofSession) -> ValidationJoystickSettingsTrace? {
        guard ValidationFixture.enabled, ValidationFixture.joystickViewport else { return nil }
        let trace = ValidationJoystickSettingsTrace()
        trace.session = session
        trace.ageAtRequest = trace.confirmationAge
        if let point = session.simulated, let receipt = session.lastConfirmedAt {
            trace.departure = (point, session.commandGeneration, receipt)
        }
        current = trace
        return trace
    }

    func returnedToMap() {
        guard returnSummary.isEmpty, let session, let departure, let point = session.simulated,
              let receipt = session.lastConfirmedAt else { return }
        let stationary = point.latitude == departure.point.latitude && point.longitude == departure.point.longitude
        let sameSession = session.commandGeneration == departure.epoch && session.joystickActive && session.isSpoofing
        let lifetime = SessionTiming.evidenceLifetime(checkSeconds: session.preferences.connectionCheckSeconds)
        // Export durations and comparisons only, never coordinates or identifiers.
        let values = [elapsed, confirmationAge, Int(lifetime * 1000), receipt > departure.receipt ? 1 : 0,
                      stationary ? 1 : 0, sameSession ? 1 : 0]
        returnSummary = "#" + values.map { String($0) }.joined(separator: "|")
    }

    // First invocation and count before row appearance. Some views are
    // lazy or already realized. A missing invocation is reported as -1.
    enum Phase: String, CaseIterable {
        case tabContent, settingsBody, listContent, destination, summary, timeline
    }
    private var phases: [Phase: (first: Int, count: Int)] = [:]
    private var turn = -1

    func mark(_ phase: Phase) {
        guard row < 0 else { return }
        let prior = phases[phase]
        phases[phase] = (prior?.first ?? elapsed, (prior?.count ?? 0) + 1)
    }

    func willSetTab() { queued = elapsed }
    func didSetTab() {
        tab = elapsed
        DispatchQueue.main.async { [self] in turn = elapsed }
    }

    func connectionAppeared() {
        guard row < 0 else { return }
        row = elapsed
        let link = CADisplayLink(target: self, selector: #selector(firstPulse(_:)))
        link.add(to: .main, forMode: .common)
    }

    // A refresh opportunity after row appearance, not proof of pixel delivery.
    @objc private func firstPulse(_ link: CADisplayLink) {
        link.invalidate()
        let pulse = elapsed
        DispatchQueue.main.async { [self] in
            let times = [queued, tab, row, pulse, elapsed, ageAtRequest, confirmationAge]
            let phases = Phase.allCases.map { phase in
                let marker = self.phases[phase]
                return "\(phase.rawValue)_ms=\(marker?.first ?? -1) \(phase.rawValue)_n=\(marker?.count ?? 0)"
            }
            phasesReport = times.map { String($0) }.joined(separator: "|") +
                ";post_tab_turn_ms=\(turn) " + phases.joined(separator: " ")
        }
    }
}

@MainActor
final class ValidationJoystickViewportProbe: ObservableObject {
    @Published private(set) var reading = ""

    func record(camera: MapCamera, coordinate: CLLocationCoordinate2D,
                marker: CGPoint?, mapFrame: CGRect, manual: Bool) {
        let values: [Double] = [camera.centerCoordinate.latitude, camera.centerCoordinate.longitude,
            coordinate.latitude, coordinate.longitude, camera.distance, camera.heading,
            marker.map { Double($0.x + mapFrame.minX) } ?? -10_000,
            marker.map { Double($0.y + mapFrame.minY) } ?? -10_000, manual ? 1 : 0]
        guard values.allSatisfy(\.isFinite) else { return }
        reading = values.map { String($0) }.joined(separator: "|")
    }
}

struct ValidationJoystickViewportControls: View {
    @ObservedObject var probe: ValidationJoystickViewportProbe
    let setCloseCamera: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button("Close test camera", action: setCloseCamera)
                .font(.caption)
                .padding(8)
                .accessibilityIdentifier("validation.joystickCloseCamera")
            Text("Joystick camera evidence")
                .font(.caption2)
                .accessibilityLabel(probe.reading)
                .accessibilityValue(Text(verbatim: ValidationJoystickSettingsTrace.current?.report ?? ""))
                .accessibilityIdentifier("validation.joystickViewport")
        }
    }
}

struct ValidationPinVisibilityControls: View {
    @ObservedObject var probe: ValidationPinVisibilityProbe
    let move: (String) -> Void
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(probe.requested.isEmpty ? "Ready" : probe.requested)
                    .accessibilityIdentifier("validation.pinRequest")
                Text(String(format: "%.1f", probe.settledCamera?.heading ?? -1))
                    .accessibilityIdentifier("validation.pinHeading")
                Text(String(format: "%.3f", probe.width)).accessibilityIdentifier("validation.pinWidth")
                Text(String(probe.pins)).accessibilityIdentifier("validation.pinCount")
                Text(String(probe.liveShows)).accessibilityIdentifier("validation.pinLiveShows")
                Text(String(probe.liveHides)).accessibilityIdentifier("validation.pinLiveHides")
                Text(String(probe.settled)).accessibilityIdentifier("validation.pinSettled")
                Text(probe.dateLinePins).accessibilityIdentifier("validation.pinDateLine")
            }
            HStack {
                ForEach(["near", "edge", "rotate", "feet", "miles"], id: \.self) { action in
                    Button { move(action) } label: {
                        Text(action).frame(width: 54, height: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("validation.pin." + action)
                }
            }
        }.font(.system(size: 10)).padding(4).background(.yellow).foregroundStyle(.black)
    }
}

struct ValidationMapZoomControls: View {
    let settled: String
    let cameraRequests: Int
    let workloadCount: Int
    let visiblePins: Int
    let move: (Double) -> Void
    @State private var trialStart: ProcessUsage?
    @State private var usageReport = "Not sampled"
    @State private var sampleRequests = 0

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Button {
                    trialStart = nil
                    usageReport = "Not sampled"
                    move(850)
                } label: {
                    buttonLabel("Near")
                }.accessibilityIdentifier("validation.mapZoom.near")
                Button {
                    usageReport = "Not sampled"
                    trialStart = ProcessUsage.read()
                    move(18_000)
                } label: {
                    buttonLabel("Wide")
                }.accessibilityIdentifier("validation.mapZoom.wide")
                Button {
                    sampleRequests += 1
                    finishSample()
                } label: {
                    buttonLabel("End sample")
                }
                .accessibilityIdentifier("validation.mapZoom.finishSample")
                .accessibilityValue(usageReport)
            }
            HStack(spacing: 8) {
                Text(settled.isEmpty ? "pending" : settled)
                    .accessibilityIdentifier("validation.mapZoom.settled")
                Text(String(workloadCount)).accessibilityIdentifier("validation.mapZoom.workload")
                Text(String(visiblePins)).accessibilityIdentifier("validation.mapZoom.visiblePins")
                Text(String(cameraRequests)).accessibilityIdentifier("validation.mapZoom.cameraRequests")
                Text(String(sampleRequests)).accessibilityIdentifier("validation.mapZoom.sampleRequests")
            }.monospacedDigit()
        }
        .font(.caption)
        .buttonStyle(.plain)
        .padding(.horizontal, 8).padding(.bottom, 6)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func buttonLabel(_ title: String) -> some View {
        Text(title).padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private func finishSample() {
        defer { trialStart = nil }
        guard let start = trialStart, let end = ProcessUsage.read(),
              end.uptimeNanoseconds > start.uptimeNanoseconds,
              end.cpuMicroseconds >= start.cpuMicroseconds,
              end.peakRSSBytes >= start.peakRSSBytes else {
            usageReport = "Invalid app process snapshot"
            return
        }
        let elapsedMicroseconds = (end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000
        usageReport = "\(start.cpuMicroseconds),\(end.cpuMicroseconds),\(start.peakRSSBytes),\(end.peakRSSBytes),\(elapsedMicroseconds)"
    }

    private struct ProcessUsage {
        let cpuMicroseconds: Int64
        let peakRSSBytes: Int64
        let uptimeNanoseconds: UInt64

        static func read() -> Self? {
            var usage = rusage()
            guard getrusage(RUSAGE_SELF, &usage) == 0,
                  let user = microseconds(usage.ru_utime),
                  let system = microseconds(usage.ru_stime),
                  usage.ru_maxrss > 0 else { return nil }
            let (cpu, overflow) = user.addingReportingOverflow(system)
            guard !overflow else { return nil }
            return Self(cpuMicroseconds: cpu, peakRSSBytes: Int64(usage.ru_maxrss),
                        uptimeNanoseconds: DispatchTime.now().uptimeNanoseconds)
        }

        private static func microseconds(_ time: timeval) -> Int64? {
            let seconds = Int64(time.tv_sec), micros = Int64(time.tv_usec)
            guard seconds >= 0, (0..<1_000_000).contains(micros) else { return nil }
            let (whole, secondsOverflow) = seconds.multipliedReportingOverflow(by: 1_000_000)
            let (total, sumOverflow) = whole.addingReportingOverflow(micros)
            return secondsOverflow || sumOverflow ? nil : total
        }
    }
}

/// Expose physical bounds without intercepting touches on the map or joystick.
struct ValidationPinchSurface: UIViewRepresentable {
    var identifier = "validation.pinchSurface"
    var label = "Map pinch test area"

    final class Surface: UIView {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = label
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ uiView: Surface, context: Context) {}
}
