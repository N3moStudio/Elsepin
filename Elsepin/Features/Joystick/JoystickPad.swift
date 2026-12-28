import SwiftUI

struct JoystickPad: View {
    var radius: CGFloat = 52
    var inputEnabled = true
    var onChange: (CGVector, (() -> Void)?) -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var dragOffset: CGSize = .zero
    @State private var input = JoystickInput()
    @GestureState private var touchActive = false

    private var available: Bool {
        inputEnabled && isEnabled && scenePhase == .active && radius.isFinite && radius > 0
    }
    private var displayRadius: CGFloat { radius.isFinite && radius > 0 ? radius : 52 }

    var body: some View {
#if ELSEPIN_UI_TESTING
        // XCTest taps screen coordinates. Mount the actual accessibility
        // buttons visibly in the isolated nudge check, away from the drag pad.
        if ValidationFixture.scenario == "joystick-presets" { directionButtons }
        else { pad }
#else
        pad
#endif
    }

    private var pad: some View {
        ZStack {
            Color.clear
                .frame(width: displayRadius * 2 + 28, height: displayRadius * 2 + 28)
                .elsepinGlass(.clear, in: Circle())

            Circle()
                .stroke(ElsepinTheme.accent.opacity(0.4), lineWidth: 2)
                .frame(width: displayRadius * 2, height: displayRadius * 2)

            Circle()
                .fill(ElsepinTheme.accent)
                .frame(width: 44, height: 44)
                .shadow(color: ElsepinTheme.accent.opacity(0.45), radius: 8)
                .offset(dragOffset)
        }
        .frame(width: displayRadius * 2 + 28, height: displayRadius * 2 + 28)
        .contentShape(Circle())
        // Measure against the stationary base, never the thumb we're moving.
        // Position relative to its center also makes touching the ring intuitive.
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touchActive) { _, active, _ in active = true }
                .onChanged { value in
                    guard available else { stopMovement(); return }
                    guard input.updateTouch() else { return }
                    let center = radius + 14
                    let vector = JoystickInput.vector(x: Double(value.location.x - center),
                                                      y: Double(value.location.y - center), radius: Double(radius))
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        dragOffset = CGSize(width: CGFloat(vector.x) * radius, height: CGFloat(vector.y) * radius)
                    }
                    onChange(CGVector(dx: CGFloat(vector.x), dy: CGFloat(vector.y)), nil)
                }
                .onEnded { _ in
                    guard input.finishTouch() else { return }
                    finishMovement(animated: available)
                }
        )
        .allowsHitTesting(available)
        .accessibilityLabel("Movement joystick")
        .accessibilityHint("Each direction moves one short step on the map.")
        .accessibilityRepresentation { directionButtons }
#if ELSEPIN_UI_TESTING
        .background {
            if ValidationFixture.joystickViewport || ValidationFixture.scenario == "held-location" {
                ValidationPinchSurface(identifier: "validation.joystickPad", label: "Joystick touch area")
            }
        }
#endif
        .onChange(of: touchActive) { _, active in
            // Unlike onEnded, GestureState also resets when iOS cancels the touch.
            // An ordinary release already finished; it must not stop a newer nudge.
            if !active, input.finishTouch() { finishMovement(animated: available) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in stopMovement() }
        .onAppear { if !touchActive { _ = input.finishTouch() } }
        .onDisappear { stopMovement() }
        .onChange(of: radius) { _, _ in stopMovement() }
        .onChange(of: available) { _, enabled in if !enabled { stopMovement() } }
        .onChange(of: reduceMotion) { _, _ in stopMovement() }
    }

    private var directionButtons: some View {
        VStack {
            directionButton("Move up on map", vector: CGVector(dx: 0, dy: -1))
            HStack {
                directionButton("Move left on map", vector: CGVector(dx: -1, dy: 0))
                Button("Stop movement") { stopMovement(force: true) }
                directionButton("Move right on map", vector: CGVector(dx: 1, dy: 0))
            }
            directionButton("Move down on map", vector: CGVector(dx: 0, dy: 1))
        }.disabled(!available)
    }

    private func directionButton(_ title: String, vector: CGVector) -> some View {
        Button(title) {
            guard available, let id = input.beginNudge() else { return }
            // Only the session times the step. An older completion must
            // never send zero over a newer touch or direction.
            onChange(vector, { _ = input.finishNudge(id) })
        }.frame(minWidth: 44, minHeight: 44)
    }
    private func stopMovement(force: Bool = false) {
        let hadMovement = input.hasMovement
        // Tab and tray transitions can move an idle pad every frame. Avoid
        // writing gesture state back into layout unless there is work to stop.
        guard force || hadMovement || touchActive || dragOffset != .zero else { return }
        input.interrupt(gestureActive: touchActive)
        // The hidden expanded pad must not stop input owned by the compact pad.
        finishMovement(animated: false, notify: force || hadMovement)
    }

    private func finishMovement(animated: Bool, notify: Bool = true) {
        // Stop the movement timer now, independently of the thumb's visual return.
        if notify { onChange(.zero, nil) }
        var transaction = Transaction(animation: animated && !reduceMotion
            ? .spring(response: 0.25, dampingFraction: 1) : nil)
        transaction.disablesAnimations = !animated || reduceMotion
        withTransaction(transaction) { dragOffset = .zero }
    }
}
