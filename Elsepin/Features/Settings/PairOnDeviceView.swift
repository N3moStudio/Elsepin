import SwiftUI

struct PairOnDeviceView: View {
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss

    @ScaledMetric(relativeTo: .largeTitle) private var codeSize: CGFloat = 44
    @StateObject private var host = PairOnDeviceService()

    private var wifiReady: Bool { Self.canPairOnWiFi(session.wifiAvailable) }
    private var canStart: Bool {
        wifiReady && !session.hasSession && !session.isBusy && !session.isStopping && !session.clearVerificationPending
    }

    static func canPairOnWiFi(_ available: Bool?) -> Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.enabled {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--missing-pairing-fixture") && args.contains("--stop-wifi") { return true }
        }
        #endif
        return available == true
    }

    // Push from the stable parent, never present another sheet from a lazy list row.
    var body: some View {
        scrollContent
        .elsepinScreen().loggedNavigationTitle("Pair on this iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(host.isBusy)
        .navigationBarBackButtonHidden(host.isBusy)
        .onChange(of: session.hasSession) { _, active in
            if active { host.resetToIdle() }
        }

    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !wifiReady && !host.isBusy && host.phase != .succeeded {
                    Label("Join Wi-Fi or another device’s hotspot to start a new connection.", systemImage: "wifi.slash")
                        .elsepinSupportingText()
                }
                status
                if !host.isBusy && host.phase != .succeeded {
                    steps
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actions
                .padding(.horizontal, 20).padding(.vertical, 8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(ElsepinPalette.canvas)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            step(1, title: "Start pairing", detail: "Allow Local Network and Location when asked.")
            step(2, title: "Pair in iPhone Settings", detail: settingsInstructions)
            step(3, title: "Enter the six-digit code", detail: codeInstructions)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var settingsInstructions: String {
        "Open Privacy & Security › Developer Mode › Pair with Elsepin. Use your iPhone passcode only if asked for it."
    }

    private var codeInstructions: String {
        "When Settings asks for a pairing code, use the latest code from Elsepin. Hold the Dynamic Island or return here to see it."
    }

    private func step(_ n: Int, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n).").font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(ElsepinTheme.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).elsepinSupportingText()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(n) of 3. \(title). \(detail)")
    }

    @ViewBuilder
    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch host.phase {
            case .idle:
                EmptyView()
            case .stopping:
                ProgressView("Finishing the previous pairing attempt…")
            case .advertising:
                ProgressView(host.retryingPairing ? "Waiting for a new attempt…" : "Waiting for iPhone Settings…")
                if host.retryingPairing {
                    Text("Dismiss the error and tap Pair with Elsepin again in Developer Mode. The previous code expired.")
                        .elsepinSupportingText()
                } else { Text(settingsInstructions).elsepinSupportingText() }
                Text(codeInstructions).elsepinSupportingText()
                Text("Keep Elsepin running while you pair.").elsepinSupportingText(.footnote)
            case .deviceConnected:
                ProgressView("Preparing your pairing code…")
            case .awaitingPIN(let pin):
                Text("Use this when Settings asks for a pairing code").font(.headline)
                Text(pin)
                    .font(.system(size: codeSize, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.5).tracking(4)
                    .monospacedDigit()
                    .foregroundStyle(ElsepinTheme.accent)
                    .textSelection(.enabled)
                    .accessibilityLabel("Pairing code \(pin.map(String.init).joined(separator: " "))")
                    .privacySensitive()
            case .succeeded:
                Label("iPhone paired", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ElsepinTheme.statusGood)
                Text("Connect your local tunnel before starting a session.").elsepinSupportingText()
            case .failed(let message):
                Label("Pairing failed", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                    .foregroundStyle(ElsepinTheme.statusWarn)
                Text(message).elsepinSupportingText()
            }
            if preferences.liveActivities, host.isBusy {
                ActivityAvailabilityRow(controller: session.activity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var actions: some View {
        switch host.phase {
        case .idle, .failed:
            Button {
                guard canStart, !LocationEngine.setupCheckIsRunning else { return }
                host.acknowledgeFailure()
                host.start(pairingStore: pairing, preferences: preferences)
            } label: {
                Text(host.phase == .idle ? "Start pairing" : "Try again")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(ElsepinActionStyle())
            .disabled(!canStart)
        case .succeeded:
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(ElsepinActionStyle())
        case .stopping, .advertising, .deviceConnected, .awaitingPIN:
            Button("Stop pairing") { host.resetToIdle() }
                .elsepinRowAction()
        }
    }
}
