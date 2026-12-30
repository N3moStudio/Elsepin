import SwiftUI
import UIKit

struct SpeedSlider: View {
    @Binding var mph: Double
    let mode: TravelMode
    var touchHeight: CGFloat = 44
    @EnvironmentObject private var preferences: SessionPreferences

    var body: some View {
        TrackingSpeedSlider(mph: $mph, unit: preferences.speedUnit, mode: mode, touchHeight: touchHeight)
        .frame(minHeight: touchHeight)
        .background { EdgeBackNavigationPolicy().allowsHitTesting(false) }
        .accessibilityIdentifier("movement.speedSlider")
        .accessibilityLabel("\(mode.title) speed in \(preferences.speedUnit.spokenName)")
        .accessibilityValue(preferences.speedUnit.formatted(mph: mph))
        .accessibilityAdjustableAction { direction in
            let step = mode == .walk || mode == .run ? 0.1 : 1.0
            let current = preferences.speedUnit.value(fromMPH: mph)
            switch direction {
            case .increment: mph = preferences.speedUnit.selectedMPH(current + step, mode: mode)
            case .decrement: mph = preferences.speedUnit.selectedMPH(current - step, mode: mode)
            @unknown default: break
            }
        }
    }
}

/// Keep the native control, accessibility and hit testing. While dragging
/// the thumb, use the current touch as the source for both thumb and speed.
private struct TrackingSpeedSlider: UIViewRepresentable {
    @Binding var mph: Double
    let unit: SpeedUnit
    let mode: TravelMode
    let touchHeight: CGFloat
    @Environment(\.isEnabled) private var enabled
    init(mph: Binding<Double>, unit: SpeedUnit, mode: TravelMode, touchHeight: CGFloat) {
        _mph = mph
        self.unit = unit
        self.mode = mode
        self.touchHeight = touchHeight
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // A taller SwiftUI frame alone just centers the smaller native control.
    // Match its row so the inset movement sheet keeps at least 44 pt after scaling.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISlider, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: max(touchHeight, uiView.intrinsicContentSize.height))
    }

    func makeUIView(context: Context) -> UISlider {
        let slider = SpeedInputSlider()
        slider.onAdjustment = { [weak coordinator = context.coordinator] in
            coordinator?.beginAdjustment()
        }
        slider.isContinuous = true
        let touch = context.coordinator.touch
        touch.cancelsTouchesInView = false
        touch.delaysTouchesBegan = false
        touch.delaysTouchesEnded = false
        touch.onMove = { [weak slider, weak coordinator = context.coordinator] in
            guard let slider, let coordinator else { return }
            coordinator.moved(slider)
        }
        slider.addGestureRecognizer(touch)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.began(_:)), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.ended(_:)), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancelled(_:)), for: .touchCancel)
        return slider
    }
    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.owner = self
        let range = unit.range(for: mode)
        slider.isEnabled = enabled
        if slider.minimumValue != Float(range.lowerBound) { slider.minimumValue = Float(range.lowerBound) }
        if slider.maximumValue != Float(range.upperBound) { slider.maximumValue = Float(range.upperBound) }
        if !slider.isTracking && !context.coordinator.tracking && !context.coordinator.finishing {
            slider.setValue(Float(unit.value(fromMPH: mph)), animated: false)
        }
    }

    static func dismantleUIView(_ slider: UISlider, coordinator: Coordinator) {
        coordinator.finish(slider)
    }

    @MainActor final class Coordinator: NSObject {
        var owner: TrackingSpeedSlider
        init(_ owner: TrackingSpeedSlider) { self.owner = owner }
        let touch = SliderTouch(target: nil, action: nil)
        private var pendingRelease: UUID?
        private var resolvedRelease = false
        private(set) var tracking = false
        var finishing: Bool { pendingRelease != nil }

        func beginAdjustment() {
            resolvedRelease = false
        }

        @objc func began(_ slider: UISlider) {
            finish(slider)
            beginAdjustment()
            tracking = true
            #if ELSEPIN_UI_TESTING
            trace(slider, phase: "begin", selected: owner.mph)
            #endif
        }

        // A single move can produce several native valueChanged events. Use
        // the last actual finger position, even if the native value rebounds.
        func moved(_ slider: UISlider) {
            guard tracking, let position = touch.position(in: slider) else { return }
            slider.setValue(position, animated: false)
            apply(slider, phase: "change")
        }

        @objc func changed(_ slider: UISlider) {
            if resolvedRelease {
                // On iOS 26, animation callbacks can arrive several frames
                // after touch-up. They have no new input. Re-read the binding
                // so they cannot undo a reset or an intervening mode change.
                #if ELSEPIN_UI_TESTING
                let raw = slider.value
                #endif
                slider.setValue(Float(owner.unit.value(fromMPH: owner.mph)), animated: false)
                #if ELSEPIN_UI_TESTING
                if finishing {
                    trace(slider, phase: "change", selected: owner.mph)
                } else {
                    ValidationSpeedSliderTrace.lateCallback(raw: raw, restored: slider.value,
                        binding: owner.unit.value(fromMPH: owner.mph))
                }
                #endif
                return
            }
            if tracking, let position = touch.position(in: slider) {
                slider.setValue(position, animated: false)
            }
            apply(slider, phase: "change")
        }

        @objc func ended(_ slider: UISlider) {
            tracking = false
            let release = UUID()
            pendingRelease = release
            let position = touch.position(in: slider)
            if let edge = touch.endpoint(in: slider) {
                resolvedRelease = true
                slider.setValue(edge == .minimum ? slider.minimumValue : slider.maximumValue, animated: false)
            } else if let position {
                resolvedRelease = true
                slider.setValue(position, animated: false)
            }
            apply(slider, phase: "lift")
            DispatchQueue.main.async { [weak self, weak slider] in
                guard let self, let slider, self.pendingRelease == release else { return }
                self.finish(slider)
            }
        }

        @objc func cancelled(_ slider: UISlider) {
            tracking = false
            pendingRelease = nil
            resolvedRelease = false
            slider.setValue(Float(owner.unit.value(fromMPH: owner.mph)), animated: false)
            #if ELSEPIN_UI_TESTING
            trace(slider, phase: "cancel", selected: owner.mph)
            #endif
        }

        func finish(_ slider: UISlider) {
            guard finishing else { return }
            pendingRelease = nil
            // Keep the completed gesture closed until the next real input.
            #if ELSEPIN_UI_TESTING
            let selected = selectedMPH(slider)
            #endif
            // A new touch can start before the queued reconciliation runs.
            if !slider.isTracking {
                slider.setValue(Float(owner.unit.value(fromMPH: owner.mph)), animated: false)
            }
            #if ELSEPIN_UI_TESTING
            trace(slider, phase: "end", selected: selected)
            #endif
        }

        private func selectedMPH(_ slider: UISlider) -> Double {
            let limits = owner.unit.range(for: owner.mode)
            let value: Double
            if slider.value == slider.minimumValue { value = limits.lowerBound }
            else if slider.value == slider.maximumValue { value = limits.upperBound }
            else { value = Double(slider.value) }
            return owner.unit.selectedMPH(value, mode: owner.mode)
        }

        private func apply(_ slider: UISlider, phase: String) {
            let selected = selectedMPH(slider)
            if selected != owner.mph { owner.mph = selected }
            #if ELSEPIN_UI_TESTING
            trace(slider, phase: phase, selected: selected)
            #endif
        }

        #if ELSEPIN_UI_TESTING
        private func trace(_ slider: UISlider, phase: String, selected: Double) {
            ValidationSpeedSliderTrace.record(phase: phase, slider: slider, fingerX: touch.fingerX,
                requested: owner.unit.value(fromMPH: selected), binding: owner.unit.value(fromMPH: owner.mph))
        }
        #endif
    }
}

/// Keyboard and assistive adjustments can arrive without a touch-down.
/// Allow them to start an edit independently of a previous drag.
private final class SpeedInputSlider: UISlider {
    var onAdjustment: (() -> Void)?

    override func accessibilityIncrement() {
        onAdjustment?()
        super.accessibilityIncrement()
    }

    override func accessibilityDecrement() {
        onAdjustment?()
        super.accessibilityDecrement()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        onAdjustment?()
        super.pressesBegan(presses, with: event)
    }
}

/// Observe real touches without recognizing a gesture or competing with
/// scrolling or Back. Leave track taps and non-touch adjustments to UIKit.
private final class SliderTouch: UIGestureRecognizer {
    private weak var finger: UITouch?
    private var start: CGPoint?
    private var point: CGPoint?
    private var drag: SpeedSliderDrag?
    var onMove: (() -> Void)?
    var fingerX: CGFloat? { point?.x }

    func position(in slider: UISlider) -> Float? {
        guard let point, let fraction = drag?.fraction(at: point.x) else { return nil }
        return slider.minimumValue + Float(fraction) * (slider.maximumValue - slider.minimumValue)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        point = nil
        drag = nil
        guard touches.count == 1, let first = touches.first,
              finger == nil || finger?.phase == .ended || finger?.phase == .cancelled else {
            start = nil
            state = .failed
            return
        }
        finger = first
        let origin = first.location(in: view)
        start = origin
        point = origin
        guard let slider = view as? UISlider, slider.maximumValue > slider.minimumValue else { return }
        let bounds = slider.bounds
        let track = slider.trackRect(forBounds: bounds)
        let thumb = slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.value)
        guard abs(origin.x - thumb.midX) <= max(22, thumb.width / 2) else { return }
        drag = SpeedSliderDrag(startX: origin.x,
            startFraction: Double((slider.value - slider.minimumValue) / (slider.maximumValue - slider.minimumValue)),
            minimumX: slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.minimumValue).midX,
            maximumX: slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.maximumValue).midX)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        point = finger.location(in: view)
        if drag != nil { onMove?() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) { point = finger.location(in: view) }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        start = nil
        point = nil
        drag = nil
        state = .failed
    }

    func endpoint(in slider: UISlider) -> SpeedSliderEndpoint? {
        defer { finger = nil; start = nil; drag = nil }
        guard let start, let point = point ?? finger?.location(in: slider) else { return nil }
        let bounds = slider.bounds
        let track = slider.trackRect(forBounds: bounds)
        let low = slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.minimumValue).midX
        let high = slider.thumbRect(forBounds: bounds, trackRect: track, value: slider.maximumValue).midX
        #if ELSEPIN_UI_TESTING
        if ValidationSpeedSliderTrace.enabled {
            print("SPEED_TOUCH start=\(start.x) end=\(point.x) limits=\(low),\(high) raw=\(slider.value)")
        }
        #endif
        return SpeedSliderEndpoint.reached(from: start, to: point, minimumX: low, maximumX: high)
    }
}

/// On iOS 26, UIKit installs a separate full-content Back recognizer. Leave
/// the native leading-edge recognizer and sheet presentation gestures alone.
struct EdgeBackNavigationPolicy: UIViewControllerRepresentable {
    // A settings destination shares its navigation controller with its parent.
    // A slider can be one of several reusable cells on the same screen.
    var restoreOnExit = false

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.restoreOnExit = restoreOnExit
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.useLeadingEdgeBack()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreBackPan()
    }

    final class Controller: UIViewController {
        var restoreOnExit = false
        private weak var disabledBackPan: UIGestureRecognizer?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            useLeadingEdgeBack()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            useLeadingEdgeBack()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restoreBackPan()
        }

        func restoreBackPan() {
            disabledBackPan?.isEnabled = true
            disabledBackPan = nil
        }

        func useLeadingEdgeBack() {
            if #available(iOS 26.0, *),
               let pan = navigationController?.interactiveContentPopGestureRecognizer, pan.isEnabled {
                if restoreOnExit {
                    guard viewIfLoaded?.window != nil else { return }
                    disabledBackPan = pan
                }
                pan.isEnabled = false
            }
        }
    }
}
