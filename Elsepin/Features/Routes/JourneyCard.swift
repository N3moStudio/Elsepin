import Network
import SwiftUI

/// Shared labels and behavior on the map and in the route sheet.
struct RoutePlaybackControls: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dynamicTypeSize) private var typeSize
    var compact = false
    var onStop: () -> Void = {}

    private var pauseTitle: String {
        if session.journey?.state == .pausing { return "Pausing…" }
        return session.routePaused ? "Continue route" : "Pause route"
    }

    var body: some View {
        VStack(spacing: 8) {
            ArrivalControls()
            RouteExtrasControls()
            let controlLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            controlLayout {
                Button {
                    session.stopRoute()
                    onStop()
                } label: {
                    Label(session.routeStopping ? "Ending route…" : "End route", systemImage: "stop.fill")
                        .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                        .frame(maxWidth: typeSize.isAccessibilitySize || !session.routeActive || session.routeStopping ? .infinity : nil, minHeight: 46).contentShape(Rectangle())
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true))
                .disabled(session.isBusy || session.routeStopping)
                if session.routeActive && !session.routeStopping {
                    let request = session.routePauseRequest
                    Button { session.applyRoutePause(request) } label: {
                        Label(pauseTitle, systemImage: session.routePaused ? "play.fill" : "pause.fill")
                            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(ElsepinActionStyle())
                    .disabled(!session.canEditRouteMovement || session.journey?.state == .pausing || (session.routePaused && session.effectivePhase != .active))
                }
            }
            if !compact && session.routeStopping {
                Text("Waiting for the last location update to finish.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct StopNetworkPath: Sendable {
    let status: NWPath.Status
    let usesCellular: Bool
    let usesWiFi: Bool
    let usesEthernet: Bool

    var usesCellularAlone: Bool {
        status == .satisfied && usesCellular && !usesWiFi && !usesEthernet
    }
}

#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
private struct StopNetworkPathOverrideKey: EnvironmentKey {
    static let defaultValue: StopNetworkPath? = nil
}

extension EnvironmentValues {
    var stopNetworkPathOverride: StopNetworkPath? {
        get { self[StopNetworkPathOverrideKey.self] }
        set { self[StopNetworkPathOverrideKey.self] = newValue }
    }
}
#endif

struct StopRequest: Identifiable {
    let id = UUID()
    let target: UUID
    let message: String
}

/// Keep the prompt on a stable parent when the map swaps its travel controls
/// for Reconnect. A new command must never inherit an earlier confirmation.
struct StopConfirmationHost: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var privacy: AppPrivacyController
    @Environment(\.scenePhase) private var scenePhase
    @Binding var pendingStop: StopRequest?
    var isVisible = true

    private var currentTarget: UUID? {
        isVisible && scenePhase == .active ? session.stopConfirmationID : nil
    }

    var body: some View {
        Color.clear
            .fullScreenCover(item: $pendingStop) { request in
                StopConfirmation(message: request.message, cancel: {
                    if pendingStop?.id == request.id { pendingStop = nil }
                }) {
                    guard pendingStop?.id == request.id else { return }
                    pendingStop = nil
                    guard currentTarget == request.target else { return }
                    let film = StopFilm.afterClear(session: session, privacy: privacy)
                    session.stop(pairing: pairing, onCleared: film)
                }
                .presentationBackground(.clear)
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                .onAppear { ValidationFixture.recordStop("presented") }
                .onDisappear { ValidationFixture.recordStop("dismissed") }
                #endif
            }
            .transaction { $0.disablesAnimations = true }
            .onChange(of: currentTarget) { _, target in
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                if let pendingStop, pendingStop.target != target { ValidationFixture.recordStop("invalidated") }
                #endif
                if pendingStop?.target != target { pendingStop = nil }
            }
    }
}

struct StopSpoofingButton<Label: View>: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.scenePhase) private var scenePhase
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @Environment(\.stopNetworkPathOverride) private var pathOverride
    #else
    private let pathOverride: StopNetworkPath? = nil
    #endif
    @State private var monitor: NWPathMonitor?
    @Binding var pendingStop: StopRequest?
    var isVisible = true
    @ViewBuilder let label: () -> Label

    private var observesNetwork: Bool {
        isVisible && scenePhase == .active && session.hasSession && pathOverride == nil
    }

    private var cellularPath: Bool {
        if let pathOverride { return pathOverride.usesCellularAlone }
        guard let path = monitor?.currentPath else { return false }
        return StopNetworkPath(status: path.status, usesCellular: path.usesInterfaceType(.cellular),
                               usesWiFi: path.usesInterfaceType(.wifi),
                               usesEthernet: path.usesInterfaceType(.wiredEthernet)).usesCellularAlone
    }

    private var message: String {
        cellularPath
            ? "Elsepin will ask your iPhone to clear the simulated location. You’re on cellular, so you may need Wi-Fi or a hotspot to start again."
            : "Elsepin will stop movement and ask your iPhone to clear the simulated location."
    }

    var body: some View {
        Button {
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationFixture.recordStop("tap visible=\(isVisible) active=\(scenePhase == .active) pending=\(pendingStop != nil) target=\(session.stopConfirmationID != nil)")
            #endif
            guard isVisible, scenePhase == .active, pendingStop == nil,
                  let target = session.stopConfirmationID else { return }
            pendingStop = StopRequest(target: target, message: message)
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationFixture.recordStop("requested")
            #endif
        } label: { label() }
        .onAppear { updateMonitor() }
        .onChange(of: observesNetwork) { _, _ in updateMonitor() }
        .onDisappear {
            monitor?.cancel()
            monitor = nil
        }
    }

    private func updateMonitor() {
        guard observesNetwork else {
            monitor?.cancel()
            monitor = nil
            return
        }
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "locus.stop.network", qos: .utility))
        self.monitor = monitor
    }
}

/// Stop is shared by the map and Connection Doctor. The system alert applies
/// one tint to both choices, so keep the emphasis local to this panel.
private struct StopConfirmation: View {
    let message: String
    let cancel: () -> Void
    let stop: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea().accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                content.fixedSize(horizontal: false, vertical: true)
                ScrollView { content }
            }
            .frame(maxWidth: 320)
            .background { surface }
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session.stopConfirmation")
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, cancel)
        }
        .interactiveDismissDisabled()
        .onAppear { titleFocused = true }
    }

    @ViewBuilder private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
        if reduceTransparency || contrast == .increased {
            shape.fill(Color(uiColor: .secondarySystemBackground))
        } else if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stop spoofing?")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Text(message)
                    .font(.callout)
            }
            .padding(.horizontal, 14)

            let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button("Stop spoofing", action: stop)
                    .buttonStyle(ChoiceStyle(primary: false))
                Button("Cancel", role: .cancel, action: cancel)
                    .buttonStyle(ChoiceStyle(primary: true))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .foregroundStyle(Color.primary)
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .padding(16)
        .padding(.top, 6)
    }

    private struct ChoiceStyle: ButtonStyle {
        let primary: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(primary ? Color.white : Color.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(primary ? Color(uiColor: .systemBlue) : Color.primary.opacity(0.11), in: Capsule())
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.72 : 1)
        }
    }
}
