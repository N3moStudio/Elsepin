import SwiftUI

struct PairOnDeviceView: View {
    enum Mode {
        /// Settings sheet — Close toolbar, dismiss on Done.
        case sheet
        /// First-run setup — no toolbar; calls `onFinished` after success.
        case embedded
    }

    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss

    @ScaledMetric(relativeTo: .largeTitle) private var codeSize: CGFloat = 44
    @StateObject private var host = PairOnDeviceService()

    var mode: Mode = .sheet
    var onFinished: (() -> Void)?

    var body: some View {
        Group {
            if mode == .sheet {
                NavigationStack {
                    scrollContent
                        .elsepinScreen().loggedNavigationTitle("Pair on this iPhone")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") {
                                    host.resetToIdle()
                                    dismiss()
                                }
                            }
                        }
                }
            } else {
                scrollContent
            }
        }
        .onChange(of: host.phase) { _, phase in
            if case .succeeded = phase {
                pairing.refresh()
            }
        }
        .onDisappear { host.resetToIdle() }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                status
                if !host.isBusy && host.phase != .succeeded {
                    steps
                }
            }
            .padding(mode == .embedded ? 16 : 20)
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
        "Go to Privacy & Security › Developer Mode › Pair with Elsepin. Tap Pair and enter your iPhone passcode."
    }

    private var codeInstructions: String {
        "Touch and hold the Dynamic Island for the code, or check the pairing notification or this screen. Enter it in the second Settings prompt."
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
                ProgressView("Waiting for iPhone Settings…")
                Text(settingsInstructions).elsepinSupportingText()
                Text(codeInstructions).elsepinSupportingText()
                Text("Keep Elsepin running while you pair.").elsepinSupportingText(.footnote)
            case .deviceConnected:
                ProgressView("Preparing your pairing code…")
            case .awaitingPIN(let pin):
                Text("Enter this code in the second Settings prompt").font(.headline)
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
                guard !session.hasSession, !session.isBusy else { return }
                host.acknowledgeFailure()
                host.start(pairingStore: pairing, preferences: preferences)
            } label: {
                Text(host.phase == .idle ? "Start pairing" : "Try again")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(ElsepinActionStyle())
            .disabled(session.hasSession || session.isBusy)
        case .succeeded:
            Button {
                if let onFinished {
                    onFinished()
                } else {
                    dismiss()
                }
            } label: {
                Text(mode == .embedded ? "Continue" : "Done")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(ElsepinActionStyle())
        case .stopping, .advertising, .deviceConnected, .awaitingPIN:
            Button("Stop pairing") { host.resetToIdle() }
                .elsepinRowAction()
        }
    }
}
