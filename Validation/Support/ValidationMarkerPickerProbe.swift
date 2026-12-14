#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Marker probe must never compile into a device app")
#endif
// Passive diagnostic in the disposable validation app; never changes selection.
import SwiftUI
import UIKit

/// Observes existing native targets without changing selection or touch handling.
@MainActor
struct ValidationMarkerPickerProbe: UIViewRepresentable {
    let usage: MapLocationSymbol.Usage
    // A separate read-only handle; the Picker keeps its original Binding unchanged.
    let selection: Binding<MapLocationSymbol.Usage>

    func makeUIView(context: Context) -> Anchor { Anchor(frame: .zero) }
    func updateUIView(_ view: Anchor, context: Context) { view.update(usage, selection: selection) }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.invalidate() }

    final class Anchor: UIView {
        private weak var control: UISegmentedControl?
        private var usage: MapLocationSymbol.Usage?
        private var selection: Binding<MapLocationSymbol.Usage>?
        private var updates = 0
        private var queued = false
        private var attempts = 0
        private var lastMatchCount: Int?
        private var attached = false
        private var invalidated = false
        private var generation = 0
        private let probe = MarkerPickerTrace.nextProbe()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required init?(coder: NSCoder) { fatalError("Programmatic validation anchor") }

        func update(_ value: MapLocationSymbol.Usage, selection: Binding<MapLocationSymbol.Usage>) {
            guard !invalidated else { return }
            self.selection = selection
            updates = min(updates + 1, 65_535)
            let old = usage
            usage = value
            if old != value {
                record(old == nil ? .swiftuiInitial : .swiftuiChanged)
                sampleNextTurn()
            }
            discoverLater()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if attached, control?.window !== window { detach() }
            if window != nil { discoverLater() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if attached, control?.window !== window { detach() }
            discoverLater()
        }

        private func discoverLater() {
            guard !invalidated, MarkerPickerTrace.enabled, window != nil, control == nil,
                  !queued, attempts < 8 else { return }
            queued = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.queued = false
                self.discover()
            }
        }

        private func discover() {
            guard !invalidated, let window, control == nil, attempts < 8 else { return }
            attempts += 1
            // Public UIKit hierarchy only. No target removal, class-name checks,
            // swizzling, window gesture recognizer or private SwiftUI API.
            var stack: [UIView] = [window]
            var matches: [UISegmentedControl] = []
            while let view = stack.popLast() {
                guard !view.isHidden, view.alpha > 0.01 else { continue }
                if let candidate = view as? UISegmentedControl,
                   candidate.numberOfSegments == 2,
                   candidate.titleForSegment(at: 0) == "When stopped",
                   candidate.titleForSegment(at: 1) == "While moving" {
                    matches.append(candidate)
                }
                stack.append(contentsOf: view.subviews)
            }
            let count = min(matches.count, 2)
            if lastMatchCount != count {
                lastMatchCount = count
                record(.discovery, matches: count)
            }
            guard matches.count == 1 else { return }
            let candidate = matches[0]
            control = candidate
            attached = true
            generation += 1
            candidate.addTarget(self, action: #selector(valueChanged(_:forEvent:)), for: .valueChanged)
            record(.attached, matches: 1)
            sampleNextTurn()
        }

        @objc private func valueChanged(_ sender: UISegmentedControl, forEvent event: UIEvent?) {
            guard sender === control else { return }
            record(.nativeChanged, input: MarkerPickerInput.capture(sender, event: event))
            sampleNextTurn()
        }

        private func sampleNextTurn() {
            let expectedGeneration = generation
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.invalidated, self.generation == expectedGeneration,
                      self.control != nil else { return }
                self.record(.nextTurn)
            }
        }

        func detach() {
            guard attached else { return }
            record(.detached)
            control?.removeTarget(self, action: #selector(valueChanged(_:forEvent:)), for: .valueChanged)
            self.control = nil
            attached = false
            generation += 1
            attempts = 0
            lastMatchCount = nil
        }

        func invalidate() {
            invalidated = true
            detach()
            selection = nil
        }

        private func record(_ event: MarkerPickerTrace.Event, matches: Int = -1,
                            input: MarkerPickerInput = .none) {
            guard let usage else { return }
            let native: Int
            if let control {
                native = (-1...1).contains(control.selectedSegmentIndex) ? control.selectedSegmentIndex : 2
            } else { native = -2 }
            MarkerPickerTrace.record(probe: probe, generation: generation, event: event,
                                     native: native, usage: usage == .moving ? "moving" : "held",
                                     live: selection.map { $0.wrappedValue == .moving ? "moving" : "held" } ?? "unavailable",
                                     updates: updates, input: input, matches: matches)
        }
    }
}

/// Fixed synthetic geometry only. Segment widths are UIKit's configured widths,
/// not private subview frames. Physical touch side is never treated as selection.
private struct MarkerPickerInput: Codable, Sendable {
    enum Status: String, Codable, Sendable {
        case notApplicable = "not_applicable", missingEvent = "missing_event"
        case nonTouchEvent = "non_touch_event", noTouches = "no_touches"
        case multipleTouches = "multiple_touches", unrelatedTouch = "unrelated_touch"
        case invalidGeometry = "invalid_geometry", single
    }
    var status: Status = .notApplicable
    var count = 0
    var related = 0
    var phase = -1
    var x = -9_999
    var y = -9_999
    var inside = -1
    var direction = -1
    var proportional = -1
    var width0 = -1
    var width1 = -1

    static let none = Self()

    @MainActor
    static func capture(_ control: UISegmentedControl, event: UIEvent?) -> Self {
        var result = Self()
        result.direction = control.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : 0
        result.proportional = control.apportionsSegmentWidthsByContent ? 1 : 0
        let bounds = control.bounds
        let validBounds = bounds.minX.isFinite && bounds.minY.isFinite
            && bounds.width.isFinite && bounds.height.isFinite
            && bounds.width > 0 && bounds.height > 0
        if validBounds, control.numberOfSegments == 2 {
            func configuredWidth(_ index: Int) -> Int {
                let width = control.widthForSegment(at: index)
                let normalized = width / bounds.width
                guard width.isFinite, width >= 0, normalized.isFinite else { return -1 }
                return Int((min(normalized, 10) * 1_000).rounded())
            }
            result.width0 = configuredWidth(0)
            result.width1 = configuredWidth(1)
        }
        guard let event else { result.status = .missingEvent; return result }
        guard event.type == .touches else { result.status = .nonTouchEvent; return result }
        guard let touches = event.allTouches, !touches.isEmpty else {
            result.status = .noTouches; return result
        }
        result.count = min(touches.count, 2)
        let related = touches.filter { touch in
            guard let view = touch.view else { return false }
            return view === control || view.isDescendant(of: control)
        }
        result.related = min(related.count, 2)
        guard touches.count == 1 else { result.status = .multipleTouches; return result }
        guard let touch = related.first else { result.status = .unrelatedTouch; return result }
        switch touch.phase {
        case .began: result.phase = 0
        case .moved: result.phase = 1
        case .stationary: result.phase = 2
        case .ended: result.phase = 3
        case .cancelled: result.phase = 4
        default: result.phase = 5
        }
        let point = touch.location(in: control)
        let x = (point.x - bounds.minX) / bounds.width
        let y = (point.y - bounds.minY) / bounds.height
        guard validBounds, point.x.isFinite, point.y.isFinite, x.isFinite, y.isFinite else {
            result.status = .invalidGeometry; return result
        }
        result.status = .single
        // Clamping retains a bounded indication of an outside touch. `inside`
        // distinguishes outside points; no exact outside distance is promised.
        result.x = Int((min(max(x, -1), 2) * 1_000).rounded())
        result.y = Int((min(max(y, -1), 2) * 1_000).rounded())
        result.inside = bounds.contains(point) ? 1 : 0
        return result
    }
}

/// Bounded, non-observable, synthetic values only. No SwiftUI state publication.
@MainActor
private enum MarkerPickerTrace {
    enum Event: String, Codable, Sendable {
        case swiftuiInitial = "swiftui_initial", swiftuiChanged = "swiftui_changed"
        case discovery, attached, nativeChanged = "native_changed", nextTurn = "next_turn", detached
    }
    struct Row: Codable, Sendable {
        let sequence: Int
        let probe: Int
        let generation: Int
        let event: Event
        let native: Int
        let usage: String
        let live: String
        let updates: Int
        let input: MarkerPickerInput
        let matches: Int
        let milliseconds: Int
    }
    private static let allowed = ["marker_paged", "marker_active", "marker_idle"]
    private static let journey = ProcessInfo.processInfo.environment["ELSEPIN_MARKER_PROBE_JOURNEY"] ?? ""
    static var enabled: Bool { allowed.contains(journey) }
    private static let started = ProcessInfo.processInfo.systemUptime
    private static let writer = DispatchQueue(label: "elsepin.validation.marker.trace", qos: .utility)
    private static var rows: [Row] = []
    private static var probes = 0

    static func nextProbe() -> Int { probes += 1; return probes }
    static func record(probe: Int, generation: Int, event: Event, native: Int, usage: String,
                       live: String, updates: Int, input: MarkerPickerInput, matches: Int) {
        guard enabled, rows.count < 80 else { return }
        rows.append(Row(sequence: rows.count + 1, probe: probe, generation: generation,
                        event: event, native: native, usage: usage, live: live,
                        updates: updates, input: input, matches: matches,
                        milliseconds: Int((ProcessInfo.processInfo.systemUptime - started) * 1_000)))
        let snapshot = rows
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("marker-probe-\(journey).json")
        // Disk/encoding work is outside native callbacks; FIFO snapshots preserve
        // event order. No polling or periodic logging. Diagnostics are best effort.
        writer.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}
