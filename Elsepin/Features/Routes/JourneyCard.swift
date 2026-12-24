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
            if !compact && session.routeRerouting {
                HStack {
                    ProgressView("Finding a new route…")
                    Spacer()
                    Button { session.cancelReroute() } label: {
                        Text("Cancel").padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.font(.caption)
            }
            let controlLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            controlLayout {
                if session.routeActive && !session.routeStopping {
                    Button { session.toggleRoutePause() } label: {
                        Label(pauseTitle, systemImage: session.routePaused ? "play.fill" : "pause.fill")
                            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(ElsepinActionStyle())
                    .disabled(!session.canEditRouteMovement || session.journey?.state == .pausing || (session.routePaused && session.effectivePhase != .active))
                }
                Button {
                    session.stopRoute()
                    onStop()
                } label: {
                    Label(session.routeStopping ? "Ending route…" : "End route", systemImage: "stop.fill")
                        .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
                }
                .buttonStyle(ElsepinActionStyle(kind: .secondary))
                .disabled(session.isBusy || session.routeStopping)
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

struct StopSpoofingButton<Label: View>: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.scenePhase) private var scenePhase
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @Environment(\.stopNetworkPathOverride) private var pathOverride
    #else
    private let pathOverride: StopNetworkPath? = nil
    #endif
    @State private var monitor: NWPathMonitor?
    @State private var pendingStop: Int?
    let isVisible: Bool
    let label: () -> Label

    init(isVisible: Bool = true, @ViewBuilder label: @escaping () -> Label) {
        self.isVisible = isVisible
        self.label = label
    }

    private var observesNetwork: Bool {
        isVisible && scenePhase == .active && session.hasSession && pathOverride == nil
    }

    private var canWarn: Bool {
        isVisible && scenePhase == .active && session.hasSession && !session.isStopping
    }

    private var cellularPath: Bool {
        if let pathOverride { return pathOverride.usesCellularAlone }
        guard let path = monitor?.currentPath else { return false }
        return StopNetworkPath(status: path.status, usesCellular: path.usesInterfaceType(.cellular),
                               usesWiFi: path.usesInterfaceType(.wifi),
                               usesEthernet: path.usesInterfaceType(.wiredEthernet)).usesCellularAlone
    }

    private var presentAsSheet: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--stop-sheet")
        #else
        false
        #endif
    }

    private var message: String {
        cellularPath
            ? "Elsepin will ask your iPhone to clear the simulated location. You’re on cellular, so you may need Wi-Fi or a hotspot to start again."
            : "Elsepin will stop movement and ask your iPhone to clear the simulated location."
    }

    private var confirmationRole: ButtonRole? {
        if #available(iOS 26.0, *) { return .confirm }
        return nil
    }

    @ViewBuilder private func choices(_ generation: Int) -> some View {
        Button("Cancel", role: .cancel) { pendingStop = nil }
        Button("Stop spoofing", role: confirmationRole) {
            pendingStop = nil
            guard canWarn, session.commandGeneration == generation else { return }
            session.stop(pairing: pairing)
        }
    }

    private var confirmation: Binding<Bool> {
        Binding(get: { pendingStop != nil }, set: { if !$0 { pendingStop = nil } })
    }

    var body: some View {
        let stop = Button {
            guard canWarn else { return }
            pendingStop = session.commandGeneration
        } label: { label() }
        Group {
            if presentAsSheet {
                stop.confirmationDialog("Stop spoofing?", isPresented: confirmation, titleVisibility: .visible,
                                        presenting: pendingStop, actions: choices) { _ in Text(message) }
            } else {
                stop.alert("Stop spoofing?", isPresented: confirmation,
                           presenting: pendingStop, actions: choices) { _ in Text(message) }
            }
        }
        // Keep the system confirmation blue across map and Settings themes.
        .tint(Color(uiColor: .systemBlue))
        .onAppear { updateMonitor() }
        .onChange(of: observesNetwork) { _, _ in updateMonitor() }
        .onChange(of: session.commandGeneration) { _, _ in pendingStop = nil }
        .onChange(of: canWarn) { _, canWarn in if !canWarn { pendingStop = nil } }
        .onDisappear {
            pendingStop = nil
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
