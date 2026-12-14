import SwiftUI
import UIKit

struct SpeedSlider: View {
    @Binding var mph: Double
    let mode: TravelMode
    @EnvironmentObject private var preferences: SessionPreferences

    var body: some View {
        TrackingSpeedSlider(mph: $mph, unit: preferences.speedUnit, mode: mode)
        .frame(minHeight: 44)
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

/// UIKit owns the thumb for the entire gesture. Map acknowledgements and
/// rounded speed labels can redraw SwiftUI without repositioning a held thumb.
private struct TrackingSpeedSlider: UIViewRepresentable {
    @Binding var mph: Double
    let unit: SpeedUnit
    let mode: TravelMode
    @Environment(\.isEnabled) private var enabled
    init(mph: Binding<Double>, unit: SpeedUnit, mode: TravelMode) {
        _mph = mph
        self.unit = unit
        self.mode = mode
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.isContinuous = true
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.ended(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return slider
    }
    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.owner = self
        let range = unit.range(for: mode)
        slider.isEnabled = enabled
        if slider.minimumValue != Float(range.lowerBound) { slider.minimumValue = Float(range.lowerBound) }
        if slider.maximumValue != Float(range.upperBound) { slider.maximumValue = Float(range.upperBound) }
        if !slider.isTracking { slider.setValue(Float(unit.value(fromMPH: mph)), animated: false) }
    }

    @MainActor final class Coordinator: NSObject {
        var owner: TrackingSpeedSlider
        init(_ owner: TrackingSpeedSlider) { self.owner = owner }
        @objc func changed(_ slider: UISlider) { apply(slider, phase: "change") }
        @objc func ended(_ slider: UISlider) { apply(slider, phase: "end") }
        private func apply(_ slider: UISlider, phase: String) {
            let limits = owner.unit.range(for: owner.mode)
            let value: Double
            if slider.value == slider.minimumValue { value = limits.lowerBound }
            else if slider.value == slider.maximumValue { value = limits.upperBound }
            else { value = Double(slider.value) }
            let selected = owner.unit.selectedMPH(value, mode: owner.mode)
            if selected != owner.mph { owner.mph = selected }
            #if ELSEPIN_UI_TESTING
            ValidationSpeedSliderTrace.record(phase: phase, thumb: Double(slider.value),
                requested: owner.unit.value(fromMPH: selected), binding: owner.unit.value(fromMPH: owner.mph))
            #endif
        }
    }
}

/// On iOS 26, UIKit installs a separate full-content Back recognizer. Leave
/// the native leading-edge recognizer and sheet presentation gestures alone.
private struct EdgeBackNavigationPolicy: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.useLeadingEdgeBack()
    }

    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            useLeadingEdgeBack()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            useLeadingEdgeBack()
        }

        func useLeadingEdgeBack() {
            if #available(iOS 26.0, *) {
                navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = false
            }
        }
    }
}
