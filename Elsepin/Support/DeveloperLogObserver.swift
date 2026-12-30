import Combine
import Network
import SwiftUI
import UIKit

@MainActor
final class DeveloperLogObserver {
    static let shared = DeveloperLogObserver()
    private var observers: [NSObjectProtocol] = []
    private var subscriptions = Set<AnyCancellable>()
    private var monitors: [NWPathMonitor] = []
    private let monitorLifecycle = DiagnosticMonitorLifecycle()
    private var started = false
    private weak var observedSession: SpoofSession?
    private var energyTask: Task<Void, Never>?
    private var energy = EnergyDiagnostics()
    private var latestScreen = "Unknown"
    private var joystickMarkers = 0
    private var joystickInterpolations = 0
    private var joystickRecenters = 0
    private var joystickCameraChanges = 0
    private var routeTurnCapture: RouteTurnCapture?
    private var routeTurnCaptureTask: Task<Void, Never>?
    var routeTurnCaptureActive: Bool { routeTurnCapture != nil }

    private struct RouteTurnCapture {
        let id = UUID()
        let started = ProcessInfo.processInfo.systemUptime
        var routeID: UUID?
        var lastViewport: TimeInterval = -.infinity
        var samples: [String] = []
        var dropped = 0

        mutating func append(_ kind: String, at time: TimeInterval, values: [Double]) {
            guard samples.count < 192 else { dropped += 1; return }
            let milliseconds = DiagnosticNumber.rounded((time - started) * 1000)
            samples.append(([kind, milliseconds] + values.map(DiagnosticNumber.rounded)).joined(separator: ","))
        }
    }

    @discardableResult
    func startRouteTurnCapture() -> Bool {
        guard DeveloperLogStore.shared.enabled else { return false }
        finishRouteTurnCapture(reason: "restarted")
        let capture = RouteTurnCapture()
        routeTurnCapture = capture
        DeveloperLogStore.shared.record("route_turn_capture_started", ["capture": capture.id.uuidString])
        recordEnergy(reason: "route_turn_capture_start")
        routeTurnCaptureTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.finishRouteTurnCapture(reason: "time_limit")
        }
        return true
    }

    func finishRouteTurnCapture(reason: String) {
        guard let capture = routeTurnCapture else { return }
        routeTurnCaptureTask?.cancel()
        routeTurnCaptureTask = nil
        routeTurnCapture = nil
        let log = DeveloperLogStore.shared
        guard log.enabled else { return }
        let id = capture.id.uuidString
        for start in stride(from: 0, to: capture.samples.count, by: 8) {
            let end = min(start + 8, capture.samples.count)
            log.record("route_turn_capture_samples", ["capture": id, "index": String(start),
                "samples": capture.samples[start..<end].joined(separator: "\n")])
        }
        log.record("route_turn_capture_finished", ["capture": id, "reason": reason,
            "route": capture.routeID?.uuidString ?? "none", "samples": String(capture.samples.count),
            "omitted": String(capture.dropped),
            "columns_write": "kind,elapsed_ms,from_metres,to_metres,interval_ms,latency_ms,turns,vertices,truncated,chord_error_metres,cruise_mph_rounded,smooth",
            "columns_map": "kind,elapsed_ms,metres,marker_x,marker_y,center_offset_metres,zoom_metres,heading,following"])
        recordEnergy(reason: "route_turn_capture_end")
    }

    func recordRouteTurnWrite(route: PlannedRoute, from: Double, to: Double, dispatch: TimeInterval,
                              accepted: TimeInterval, interval: TimeInterval, cruise: Double, smooth: Bool) {
        guard routeTurnCapture != nil else { return }
        if routeTurnCapture?.routeID == nil { routeTurnCapture?.routeID = route.id }
        guard routeTurnCapture?.routeID == route.id else {
            finishRouteTurnCapture(reason: "route_replaced")
            return
        }
        let span = route.track.turnSpan(from: from, to: to)
        routeTurnCapture?.append("write", at: accepted,
            values: [from, to, interval * 1000, (accepted - dispatch) * 1000, Double(span.turns),
                     Double(span.examined), span.truncated ? 1 : 0, span.chordError, cruise / 0.44704, smooth ? 1 : 0])
    }

    func mayRecordRouteTurnViewport(routeID: UUID) -> Bool {
        guard let capture = routeTurnCapture, capture.routeID == routeID else { return false }
        return ProcessInfo.processInfo.systemUptime - capture.lastViewport >= 0.25
    }

    func recordRouteTurnViewport(metres: Double, marker: CGPoint, offset: Double, zoom: Double,
                                 heading: Double, following: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        routeTurnCapture?.lastViewport = now
        routeTurnCapture?.append("map", at: now,
            values: [metres, Double(marker.x), Double(marker.y), offset, zoom, heading, following ? 1 : 0])
    }

    func start(session: SpoofSession) {
        guard !started else { return }; started = true
        observedSession = session
        updateEnergySampling()
        updateDiagnosticMonitors()
        DeveloperLogStore.shared.record("observation_started", ["device": UIDevice.current.model])
        let names: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "app_active"),
            (UIApplication.willResignActiveNotification, "app_inactive"),
            (UIApplication.didEnterBackgroundNotification, "app_background"),
            (UIApplication.willEnterForegroundNotification, "app_foreground"),
            (UIApplication.willTerminateNotification, "termination_callback_received"),
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "protected_data_unavailable"),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "protected_data_available"),
            (UIApplication.didReceiveMemoryWarningNotification, "memory_warning"),
            (ProcessInfo.thermalStateDidChangeNotification, "thermal_state_changed"),
            (.NSProcessInfoPowerStateDidChange, "low_power_changed")
        ]
        for (name, event) in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                DeveloperLogStore.shared.record(event, [
                    "low_power": String(ProcessInfo.processInfo.isLowPowerModeEnabled),
                    "thermal_state": String(ProcessInfo.processInfo.thermalState.rawValue)
                ])
                DeveloperLogStore.shared.maintenance(flush: true)
                Task { @MainActor in
                    if name == UIApplication.willResignActiveNotification || name == UIApplication.didEnterBackgroundNotification {
                        Self.shared.stopEnergySampling()
                        Self.shared.finishRouteTurnCapture(reason: "app_inactive")
                    } else {
                        Self.shared.updateEnergySampling()
                        Self.shared.updateDiagnosticMonitors()
                    }
                    if name == ProcessInfo.thermalStateDidChangeNotification { Self.shared.recordEnergy(reason: "thermal_changed") }
                }
            })
        }
        // Recording changes are also delivered by DeveloperLogStore.setEnabled.
        observers.append(NotificationCenter.default.addObserver(forName: .developerLoggingDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in
                Self.shared.updateDiagnosticMonitors()
                Self.shared.updateEnergySampling()
                if !DeveloperLogStore.shared.enabled { Self.shared.finishRouteTurnCapture(reason: "logging_disabled") }
            }
        })
        session.$status.removeDuplicates().sink { status in
            DeveloperLogStore.shared.record("session_status", ["phase": status.phase.rawValue])
        }.store(in: &subscriptions)
        session.$lastError.removeDuplicates().sink { error in
            if let error { DeveloperLogStore.shared.record("session_warning", ["message": error]) }
        }.store(in: &subscriptions)
        session.$travelMode.removeDuplicates().sink {
            DeveloperLogStore.shared.record("travel_mode_changed", ["mode": $0.rawValue])
        }.store(in: &subscriptions)
        session.$routePaused.removeDuplicates().sink {
            DeveloperLogStore.shared.record("route_pause_changed", ["paused": String($0)])
        }.store(in: &subscriptions)
        session.$journey.map { $0?.state }.removeDuplicates().sink { state in
            DeveloperLogStore.shared.record("route_state_changed", ["state": state.map { String(describing: $0) } ?? "none"])
        }.store(in: &subscriptions)
        session.$joystickActive.removeDuplicates().sink {
            DeveloperLogStore.shared.record("joystick_changed", ["active": String($0)])
        }.store(in: &subscriptions)
    }

    func updateEnergySampling() {
        guard DeveloperLogStore.shared.enabled, UIApplication.shared.applicationState == .active else {
            stopEnergySampling(); return
        }
        guard energyTask == nil else { return }
        recordEnergy(reason: "foreground")
        energyTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
                guard let self else { return }
                guard DeveloperLogStore.shared.enabled, UIApplication.shared.applicationState == .active else {
                    self.stopEnergySampling(); return
                }
                self.recordEnergy(reason: "interval")
            }
        }
    }

    func updateDiagnosticMonitors() {
        let recording = DeveloperLogStore.shared.enabled
        SystemDiagnosticCollector.shared.update(recording: recording)
        let needed = DiagnosticMonitorPolicy.observesNetwork(
            loggingEnabled: recording,
            appActive: UIApplication.shared.applicationState == .active)
        monitorLifecycle.update(enabled: needed, start: { startNetworkMonitors(token: $0) }, stop: { stopNetworkMonitors() })
    }

    /// Network observations never change session status or gate Stop/writes.
    /// A Wi-Fi path being available is not proof of a developer connection.
    private func startNetworkMonitors(token: UUID) {
        guard monitors.isEmpty else { return }
        for (label, monitor) in [("default", NWPathMonitor()), ("wifi", NWPathMonitor(requiredInterfaceType: .wifi))] {
            monitor.pathUpdateHandler = { path in
                guard DeveloperLogStore.shared.enabled else { return }
                let interfaces = [NWInterface.InterfaceType.wifi, .cellular, .wiredEthernet, .loopback, .other]
                    .filter { path.usesInterfaceType($0) }.map { String(describing: $0) }.joined(separator: ",")
                let details = ["monitor": label,
                    "status": String(describing: path.status), "interfaces": interfaces,
                    "expensive": String(path.isExpensive), "constrained": String(path.isConstrained),
                    "meaning": "Observed path only; does not identify an Airplane Mode toggle or VPN health."]
                Task { @MainActor in
                    guard Self.shared.monitorLifecycle.accepts(token) else { return }
                    DeveloperLogStore.shared.record("network_path_changed", details)
                }
            }
            monitor.start(queue: DispatchQueue(label: "locus.log.network.\(label)", qos: .utility))
            monitors.append(monitor)
        }
    }

    private func stopNetworkMonitors() {
        guard !monitors.isEmpty else { return }
        for monitor in monitors {
            monitor.pathUpdateHandler = nil
            monitor.cancel()
        }
        monitors.removeAll()
    }

    // Counters use the existing opt-in foreground sampling window. Gesture and
    // camera callbacks never write a log entry or start a timer themselves.
    func observedJoystickMarker(interpolated: Bool) {
        guard energyTask != nil else { return }
        joystickMarkers += 1
        if interpolated { joystickInterpolations += 1 }
    }

    func observedJoystickCameraChange() {
        guard energyTask != nil else { return }
        joystickCameraChanges += 1
    }

    func requestedJoystickRecenter() {
        guard energyTask != nil else { return }
        joystickRecenters += 1
    }

    private func resetJoystickCounts() {
        joystickMarkers = 0
        joystickInterpolations = 0
        joystickRecenters = 0
        joystickCameraChanges = 0
    }

    private func stopEnergySampling() {
        energyTask?.cancel(); energyTask = nil; energy.reset()
        resetJoystickCounts()
    }

    private var lastMapEnergy = Date.distantPast
    /// Bounded, opt-in snapshots around the reported map exits, not a frame loop.
    func recordMapEnergy(reason: String) {
        guard DeveloperLogStore.shared.enabled, Date().timeIntervalSince(lastMapEnergy) >= 5 else { return }
        lastMapEnergy = Date()
        recordEnergy(reason: reason)
    }
    func recordEnergy(reason: String) {
        guard DeveloperLogStore.shared.enabled else { return }
        var values = energy.sample()
        values.merge(observedSession?.energySnapshot ?? [:], uniquingKeysWith: { _, new in new })
        values["joystick_marker_inputs"] = String(joystickMarkers)
        values["joystick_interpolations_requested"] = String(joystickInterpolations)
        values["joystick_automatic_recenters"] = String(joystickRecenters)
        values["joystick_camera_callbacks"] = String(joystickCameraChanges)
        resetJoystickCounts()
        values["reason"] = reason
        values["screen"] = latestScreen
        DeveloperLogStore.shared.record("energy_snapshot", values)
    }

    func recordScreen(_ title: String, opened: Bool) {
        if opened { latestScreen = title }
        DeveloperLogStore.shared.record(opened ? "screen_opened" : "screen_closed", ["screen": title])
    }

    func snapshot(session: SpoofSession) {
        guard DeveloperLogStore.shared.enabled else { return }
        // Foreground and minute snapshots must leave the energy sampling window intact.
        DeveloperLogStore.shared.record("session_snapshot", ["phase": session.effectivePhase.rawValue,
            "has_session": String(session.hasSession), "route_active": String(session.routeActive),
            "route_paused": String(session.routePaused), "busy": String(session.isBusy),
            "last_accepted": session.lastConfirmedAt?.ISO8601Format() ?? "none",
            "battery_level": String(UIDevice.current.batteryLevel),
            "low_power": String(ProcessInfo.processInfo.isLowPowerModeEnabled)])
    }
}

/// Passive observation on Elsepin's own window. No swizzling, keyboard text,
/// accessibility labels, or touches from other apps. Never wins a gesture.
struct DeveloperTouchAnchor: UIViewRepresentable {
    @AppStorage(DeveloperLogStore.enabledKey, store: .standard) private var recording = false
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ uiView: Anchor, context: Context) { uiView.recording = recording }
    static func dismantleUIView(_ uiView: Anchor, coordinator: ()) { uiView.detach() }

    final class Anchor: UIView {
        private weak var observedWindow: UIWindow?
        private var observer: PassiveTouches?
        var recording = false {
            didSet { if recording != oldValue { syncWindow() } }
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            syncWindow()
        }
        private func syncWindow() {
            let target = recording ? window : nil
            guard observedWindow !== target else { return }
            detach()
            guard let window = target else { return }
            let recognizer = PassiveTouches(target: nil, action: nil)
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            window.addGestureRecognizer(recognizer)
            observedWindow = window; observer = recognizer
        }
        func detach() {
            if let observer { observedWindow?.removeGestureRecognizer(observer) }
            observer = nil; observedWindow = nil
        }
    }

    final class PassiveTouches: UIGestureRecognizer {
        private var active: Set<UITouch> = []
        private var start: CGPoint = .zero
        private var started = Date()
        private var maximumTouches = 0
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if active.isEmpty, let touch = touches.first {
                start = touch.location(in: view); started = Date()
                DeveloperLogStore.shared.record("touch_began", ["x": DiagnosticNumber.rounded(Double(start.x)), "y": DiagnosticNumber.rounded(Double(start.y))])
            }
            active.formUnion(touches); maximumTouches = max(maximumTouches, active.count)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, cancelled: false) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, cancelled: true) }
        private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
            active.subtract(touches)
            guard active.isEmpty else { return }
            let end = touches.first?.location(in: view) ?? start
            DeveloperLogStore.shared.record(cancelled ? "touch_cancelled" : "touch_ended", [
                "x": DiagnosticNumber.rounded(Double(end.x)), "y": DiagnosticNumber.rounded(Double(end.y)), "fingers": String(maximumTouches),
                "duration_ms": DiagnosticNumber.rounded(Date().timeIntervalSince(started) * 1000),
                "kind": hypot(end.x - start.x, end.y - start.y) < 12 ? "tap_or_hold" : "gesture"
            ])
            state = .failed
        }
        override func reset() { super.reset(); active.removeAll(); maximumTouches = 0 }
    }
}

extension View {
    func loggedNavigationTitle(_ title: String, source: String = #fileID, line: Int = #line) -> some View {
        navigationTitle(title)
            .onAppear {
                DeveloperLogObserver.shared.recordScreen(title, opened: true)
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                ValidationScreens.record(source: source, line: line)
                #endif
            }
            .onDisappear { DeveloperLogObserver.shared.recordScreen(title, opened: false) }
    }

    func loggedAlert<A: View, M: View>(_ title: String, isPresented: Binding<Bool>,
                                      @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
        alert(title, isPresented: isPresented, actions: actions, message: message)
            .onChange(of: isPresented.wrappedValue, initial: true) { wasShown, shown in
                guard shown || wasShown else { return }
                DeveloperLogStore.shared.record(shown ? "alert_requested" : "alert_dismissed", ["title": title])
            }
    }

    /// Match SwiftUI's actions-only alert API as well as its message variant.
    /// Both forms use the same presentation logging above.
    func loggedAlert<A: View>(_ title: String, isPresented: Binding<Bool>,
                              @ViewBuilder actions: () -> A) -> some View {
        loggedAlert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func loggedConfirmationDialog<A: View, M: View>(_ title: String, isPresented: Binding<Bool>,
        titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: message)
            .onChange(of: isPresented.wrappedValue, initial: true) { wasShown, shown in
                guard shown || wasShown else { return }
                DeveloperLogStore.shared.record(shown ? "dialog_requested" : "dialog_dismissed", ["title": title])
            }
    }

    func loggedConfirmationDialog<A: View>(_ title: String, isPresented: Binding<Bool>,
        titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View {
        loggedConfirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: { EmptyView() })
    }
}
