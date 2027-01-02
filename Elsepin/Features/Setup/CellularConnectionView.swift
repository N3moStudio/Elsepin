import SwiftUI
import UIKit
import Network

/// Connecting, restoring mobile service and sending a location are separate
/// user actions. No callback holds a location or a right to move the phone.
struct CellularConnectionView: View {
    @ObservedObject var connection: SetupConnectionModel
    let useSavedPairing: Bool
    var routePreview = false
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var privacy: AppPrivacyController
    @EnvironmentObject private var reset: AppResetController
    @ObservedObject private var demo = DevModeController.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @AppStorage(CellularHandoff.recoveryKey, store: .standard) private var checkData = false
    @AppStorage(CellularRecovery.airplaneKey, store: .standard) private var checkAirplane = false
    @AppStorage(CellularRecovery.dismissedKey, store: .standard) private var dismissed = false
    @AppStorage(CellularRecovery.guideKey, store: .standard) private var guideStep = 0
    @State private var manual = false
    @State private var phase = Phase.idle
    @State private var confirmation: Intent?
    @State private var openingFailed = false
    @State private var attempt: CellularHandoff?
    @State private var methodRevision: UUID?
    @State private var request: CellularHandoff?
    @State private var work: Task<Void, Never>?
    @State private var dataOnly = false
    @State private var firstFailure: SetupIssue?
    @State private var message: String?
    @State private var stepping = false
    @State private var visible = false
    @State private var sent = false
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @State private var simulatedCancel = true
    #endif

    private enum Phase: Equatable {
        case idle, startVPN, airplaneOn, airplaneOff, wait, warming, restoring, checking, verified, failed
        var busy: Bool { [.wait, .warming, .restoring, .checking].contains(self) }
    }
    private enum Intent: Identifiable {
        case connect, data, pin(UUID, String, UUID)
        var id: String {
            switch self {
            case .connect: return "Connect over cellular?"
            case .data: return "Turn On Cellular Data?"
            case .pin: return "Teleport here once?"
            }
        }
    }

    private var foreground: Bool { visible && scenePhase == .active && privacy.canOpenContent }
    private var personal: Bool { !demo.enabled && !demo.switching && !reset.isResetting }
    private var sessionBusy: Bool {
        session.hasSession || session.clearUnconfirmed || session.clearVerificationPending ||
            session.restoredRouteAwaitingConnection || session.preparingRecovery || session.isBusy ||
            session.isStopping || !session.canChangeTunnelAddress
    }
    private var blockedReason: String? {
        if !personal { return "Return to your personal setup first." }
        if sessionBusy { return "Finish your session before changing VPNs." }
        if !useSavedPairing || !pairing.hasPairingFile { return "Pair this iPhone in Connection first." }
        if TunnelConfig.provider != .localDevVPN || TunnelConfig.targetIP.isEmpty { return "Select LocalDevVPN first." }
        #if ELSEPIN_TUNNEL_SIGNING_CHECK
        if DevelopmentTunnelController.shared.isInUse { return "Disconnect Elsepin VPN first." }
        #endif
        if connection.checking || connection.nativeCheckOutstanding ||
            LocationEngine.setupCheckIsRunning || PairOnDeviceService.nativeWorkOutstanding {
            return "Wait for the current check to finish."
        }
        return nil
    }
    private var context: CellularHandoff.Context {
        .init(pairing: pairing.revision, workspace: AppDataWorkspace.shared.context.generation,
              generation: session.commandGeneration, address: TunnelConfig.targetIP)
    }
    private var current: Bool {
        attempt?.context == context && methodRevision == ConnectionMethods.shared.revision &&
            TunnelConfig.provider == .localDevVPN && personal && !sessionBusy
    }
    private var verified: Bool {
        current && phase == .verified && connection.tunnelDetected &&
            connection.canFinish(pairing: pairing, session: session) && !checkData && !checkAirplane
    }
    private var hasPreview: Bool { !routePreview && session.pinIsPreview && session.pin != nil }
    private var backTitle: String { routePreview ? "Back to route" : hasPreview ? "Back to pin" : "Back to map" }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if session.hasSession || session.clearUnconfirmed || session.isStopping || session.clearVerificationPending {
                    sessionControls
                } else if phase.busy {
                    progress
                } else if phase == .airplaneOn || phase == .airplaneOff {
                    manualStep
                } else if checkData || checkAirplane {
                    recovery
                } else if verified {
                    success
                } else if phase == .failed || phase == .verified {
                    failure
                } else {
                    startOptions
                }
            }
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20).padding(.vertical, 18)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .loggedNavigationTitle("Cellular").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }.accessibilityIdentifier("cellular.done")
        } }
        .alert(confirmation?.id ?? "", isPresented: Binding(get: { confirmation != nil },
            set: { if !$0 { confirmation = nil } }), presenting: confirmation) { intent in
            switch intent {
            case .connect: Button("Connect") { begin(manual: false) }
            case .data: Button("Turn On") { restoreOnly() }
            case .pin(let id, _, let ticket): Button("Teleport") { teleport(id, ticket: ticket) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { intent in
            switch intent {
            case .connect:
                Text("The shortcut briefly turns cellular data off and back on. Leave LocalDevVPN running. Your location won’t change.")
            case .data:
                Text("Ask Shortcuts to turn data on. This won’t change your location or disconnect LocalDevVPN.")
            case .pin(_, let name, _):
                Text("Send “\(name)” once using this connection.")
            }
        }
        .onOpenURL(perform: receive)
        .onAppear { visible = true }
        .onChange(of: scenePhase) { _, value in
            if value == .active {
                connection.refreshTunnel()
                if phase == .startVPN && connection.tunnelDetected && foreground { checkVPN() }
                resumeReturn()
            } else if value == .background && (phase == .warming || phase == .checking) {
                interrupt()
            }
        }
        .onChange(of: privacy.canOpenContent) { _, allowed in if allowed { resumeReturn() } }
        .onChange(of: session.hasSession) { _, hasSession in
            if !hasSession && sent { sent = false; phase = .idle }
        }
        .onDisappear {
            visible = false
            if phase != .verified && phase != .idle { interrupt() }
            if !sent, phase != .verified, let methodRevision {
                ConnectionMethods.shared.cancelSelection(methodRevision)
                self.methodRevision = nil
            }
        }
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(spacing: 10) {
            Text(text).font(.title2.bold()).accessibilityIdentifier("cellular.status")
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                .accessibilityValue(ValidationFixture.cellularHandoff ? LocationEngine.validationProbeTrace : "")
                #endif
            if !detail.isEmpty { Text(detail).foregroundStyle(.secondary) }
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private var method: some View {
        VStack(spacing: 2) {
            Text(manual ? "Airplane Mode" : "Shortcut").font(.headline)
            Text("Experimental").font(.subheadline.weight(.medium)).foregroundStyle(.blue)
        }
    }
    private func choice(_ airplane: Bool) -> some View {
        let label = airplane ? "Airplane Mode" : "Shortcut"
        return Button {
            manual = airplane
            openingFailed = false
            phase = .idle
        } label: {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: airplane ? "airplane" : "square.stack.3d.up.fill").font(.system(size: 21))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.subheadline.weight(.semibold)).fixedSize(horizontal: true, vertical: false)
                    Text("Experimental").font(.caption.weight(.medium)).foregroundStyle(.blue)
                }
            }.padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 54)
                .background(manual == airplane ? Color(uiColor: .secondarySystemGroupedBackground) : .clear, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel("\(label), Experimental")
            .accessibilityAddTraits(manual == airplane ? .isSelected : [])
            .accessibilityIdentifier(airplane ? "cellular.airplane" : "cellular.shortcut")
    }
    @ViewBuilder private var startOptions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { choice(false); choice(true) }
            VStack(spacing: 4) { choice(false); choice(true) }
        }.padding(4).background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 32))
        if let reason = blockedReason {
            Text(reason).foregroundStyle(.secondary)
        }
        if manual {
            Text("Step 1 of 3 · No shortcut needed").font(.subheadline).foregroundStyle(.secondary)
            title("Start LocalDevVPN", "Keep Wi-Fi off. Open LocalDevVPN, start the VPN there, then come back to Elsepin.")
            Label("The next step will end any cellular call.", systemImage: "phone.down.fill")
                .font(.subheadline.weight(.medium)).foregroundStyle(.orange)
            primary("Open LocalDevVPN", "open") { begin(manual: true) }.disabled(blockedReason != nil)
            if phase == .startVPN || connection.tunnelDetected {
                if openingFailed { Text("Open LocalDevVPN manually, then return here.") }
                if let message { Text(message).foregroundStyle(.secondary) }
                secondary("Check LocalDevVPN", "vpn-ready") { checkVPN() }.disabled(blockedReason != nil)
            }
        } else {
            VStack(spacing: 12) {
                primary("Connect over cellular", "connect") { confirmation = .connect }.disabled(blockedReason != nil)
                Text("The shortcut briefly turns cellular data off and back on to start LocalDevVPN.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            NavigationLink { CellularShortcutSetup() } label: {
                HStack {
                    Image(systemName: "square.stack.3d.up").foregroundStyle(.secondary)
                    Text(guideStep > 0 ? "Resume setup" : "Set up shortcut")
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                }.padding(.horizontal, 16).frame(minHeight: 54)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain).accessibilityIdentifier("cellular.instructions")
        }
    }
    @ViewBuilder private var manualStep: some View {
        method
        if phase == .airplaneOn {
            Text("Step 2 of 3").foregroundStyle(.secondary)
            title("Turn on Airplane Mode", "Leave LocalDevVPN running. Open Control Center, turn on Airplane Mode and keep Wi-Fi off. Return to Elsepin to continue.")
            primary("Airplane Mode is on", "airplane-on") { startCheck(first: true) }
            secondary("Cancel", "cancel") { interrupt() }
        } else {
            Text("Step 3 of 3").foregroundStyle(.secondary)
            title("Turn off Airplane Mode", "Turn off Airplane Mode. Make sure Cellular Data is on, then return to Elsepin and tap Finish setup.")
            primary("Finish setup", "finish") {
                guard foreground, current else { interrupt(); return }
                phase = .restoring
                work = Task {
                    let available = await cellularPathAvailable()
                    guard !Task.isCancelled, visible else { return }
                    guard available, current, foreground else {
                        if current { phase = .airplaneOff; message = "Cellular service hasn’t returned. Check Cellular Data and try again." }
                        else { interrupt() }
                        return
                    }
                    checkAirplane = false
                    startCheck(first: false)
                }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
            Text("Keep LocalDevVPN running for the final check.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var progress: some View {
        method
        ProgressView().controlSize(.large)
        switch phase {
        case .wait: title("Waiting for Shortcuts…", "Return to Elsepin when the shortcut finishes.")
        case .restoring: title(manual ? "Waiting for cellular service…" : "Restoring cellular data…", "Keep LocalDevVPN connected.")
        case .warming: title("Checking this iPhone…", manual ? "Keep Airplane Mode on briefly. We’ll tell you when to turn it off." : "Waiting for a response from this iPhone.")
        default: title("Verifying connection…", "Checking LocalDevVPN and this iPhone after service returns.")
        }
        if phase == .checking || phase == .warming { results("Checking…") }
        secondary("Stop waiting", "cancel") { interrupt() }
    }
    @ViewBuilder private var recovery: some View {
        if checkAirplane {
            title("Check Airplane Mode", "If Airplane Mode is on, turn it off in Control Center and make sure Cellular Data is on.")
            primary("Airplane Mode is off", "checked-airplane") {
                checkAirplane = false
                phase = .idle
            }
            secondary("Remind me on the map", "remind") { dismissed = false; returnToMap() }
        } else {
            title("Cellular data may be off", "Open Settings → Cellular and make sure Cellular Data is on.")
            secondary("It’s already on", "checked-data") { checkData = false; phase = .idle }
            primary("Turn On Cellular Data", "data-only") { confirmation = .data }.disabled(!personal)
        }
    }
    private func results(_ service: String) -> some View {
        VStack(spacing: 13) {
            LabeledContent("LocalDevVPN", value: connection.tunnelDetected ? "Detected" : "Not detected")
            Divider()
            LabeledContent("iPhone check", value: service)
                .accessibilityElement(children: .ignore).accessibilityLabel("iPhone check")
                .accessibilityValue(service).accessibilityIdentifier("cellular.service")
        }.padding().background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    @ViewBuilder private var success: some View {
        method
        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
        title("Connected", routePreview ? "Your route hasn’t started. Tap Start route in the preview when you’re ready." :
            hasPreview ? "Your pin is ready. Your location hasn’t changed." : "Your location hasn’t changed.")
        results("Verified")
        if hasPreview, let attempt {
            primary("Teleport once", "teleport") {
                let name = session.previewSpotName?.name ?? session.selectedPinAddress ?? "Dropped pin"
                confirmation = .pin(session.pinSelectionID, name, attempt.id)
            }
        }
        secondary(backTitle, "back") { returnToMap() }
    }
    @ViewBuilder private var failure: some View {
        method
        title(message ?? "Couldn’t verify connection", "Check that LocalDevVPN is running. If it is, try again or open Connection Doctor.")
        primary("Try again", "retry") { message = nil; phase = .idle }
        NavigationLink("Connection Doctor") { ConnectionDoctorView() }
        secondary(backTitle, "back") { returnToMap() }
    }
    @ViewBuilder private var sessionControls: some View {
        if session.isStopping { title("Clearing location…", "") }
        else if session.clearVerificationPending { title("Clear request accepted", "Waiting for a fresh iPhone location.") }
        else if session.clearUnconfirmed || (sent && !session.cellularPinAccepted && !session.isBusy) {
            title(session.clearUnconfirmed ? "Clear not confirmed" : "Pin not confirmed", "Your location may still be simulated.")
        } else if session.cellularPinAccepted {
            title("Pin accepted", "Your iPhone accepted the pin. Other apps may take time to update.")
        } else if session.isBusy { title("Waiting for iPhone…", "") }
        else { title("Session in progress", "Keep LocalDevVPN running until Stop finishes.") }
        if !session.isStopping && !session.clearVerificationPending {
            ConnectionSessionActions(idPrefix: "cellular")
            if !connection.tunnelDetected && TunnelConfig.provider == .localDevVPN {
                secondary("Open LocalDevVPN", "reconnect") { LocalDevVPN.open { openingFailed = true } }
                if openingFailed { Text("Start LocalDevVPN manually, then retry here.") }
            }
        }
        if checkData || checkAirplane { recovery }
    }
    private func primary(_ text: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).frame(maxWidth: .infinity) }
            .buttonStyle(ElsepinActionStyle()).accessibilityIdentifier("cellular." + id)
    }
    private func secondary(_ text: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).frame(maxWidth: .infinity) }
            .buttonStyle(ElsepinActionStyle(kind: .secondary)).accessibilityIdentifier("cellular." + id)
    }

    private func begin(manual: Bool) {
        guard foreground, !phase.busy, blockedReason == nil, !checkData, !checkAirplane,
              ConnectionMethods.shared.beginCellular() else { return }
        methodRevision = ConnectionMethods.shared.revision
        attempt = CellularHandoff(action: .connect, context: context)
        firstFailure = nil
        message = nil
        sent = false
        dataOnly = false
        openingFailed = false
        if manual {
            if connection.wifiAvailable == true { fail("Turn off Wi-Fi first"); return }
            phase = .startVPN
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if ValidationFixture.cellularHandoff { checkVPN(); return }
            #endif
            LocalDevVPN.open { openingFailed = true }
        } else {
            launch(.prepare)
        }
    }

    private func checkVPN() {
        guard foreground, blockedReason == nil else { return }
        guard connection.wifiAvailable != true else { fail("Turn off Wi-Fi first"); return }
        message = nil
        connection.refreshTunnel()
        guard connection.tunnelDetected else {
            message = "LocalDevVPN not detected. Start it in the app and check again."
            return
        }
        if attempt == nil {
            guard ConnectionMethods.shared.beginCellular() else { return }
            methodRevision = ConnectionMethods.shared.revision
            attempt = CellularHandoff(action: .connect, context: context)
        }
        guard current else { interrupt(); return }
        // Record the obligation before displaying the instruction. A crash or
        // dismissal from this point must still offer the way back to service.
        dismissed = false
        checkAirplane = true
        guard UserDefaults.standard.synchronize() else { checkAirplane = false; fail("Couldn’t save setup progress"); return }
        phase = .airplaneOn
    }

    private func interrupt() {
        work?.cancel()
        work = nil
        if phase == .warming || phase == .checking { connection.cancelCheck() }
        if let attempt { LocationEngine.discardPreparedConnection(attempt.id) }
        request = nil
        attempt = nil
        confirmation = nil
        stepping = false
        message = nil
        phase = .idle
    }

    private func fail(_ text: String) {
        interrupt()
        message = text
        phase = .failed
    }

    private func returnToMap() {
        dismiss()
        NotificationCenter.default.post(name: Notification.Name("ElsepinReturnToMap"), object: nil)
    }

    private func restoreOnly() {
        guard foreground, checkData, !phase.busy, personal else { return }
        dataOnly = true
        launch(.data)
    }

    private func launch(_ stage: CellularStage) {
        guard stage == .prepare || stage == .data else { return }
        let outgoing = CellularHandoff(action: stage.action, context: context)
        guard let url = stage.url(for: outgoing) else { fail("Couldn’t open Shortcuts"); return }
        let previous = checkData
        if stage == .prepare {
            guard current, foreground else { interrupt(); return }
            dismissed = false
            checkData = true
            guard UserDefaults.standard.synchronize() else { checkData = false; fail("Couldn’t save setup progress"); return }
        }
        connection.transportDidChange()
        request = outgoing
        stepping = false
        phase = stage == .prepare ? .wait : .restoring
        work = Task {
            do { try await Task.sleep(for: .seconds(CellularHandoff.lifetime)) } catch { return }
            if request == outgoing { interrupt() }
        }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.cellularHandoff {
            let key = simulatedCancel ? "x-cancel" : "x-success"
            simulatedCancel = false
            if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == key })?.value,
               let callback = URL(string: value) { receive(callback) }
            return
        }
        #endif
        openURL(url) { accepted in
            guard !accepted, request == outgoing else { return }
            checkData = previous
            fail("Couldn’t open Shortcuts")
        }
    }

    private func receive(_ url: URL) {
        guard let request, !stepping, let outcome = request.outcome(for: url) else { return }
        guard outcome == .success else { interrupt(); return }
        stepping = true
        resumeReturn()
    }

    private func resumeReturn() {
        guard foreground, stepping, let request else { return }
        guard !request.expired(), request.context == context, personal, dataOnly || current else { interrupt(); return }
        stepping = false
        self.request = nil
        work?.cancel()
        if phase == .wait {
            startCheck(first: true)
        } else {
            // The callback cannot establish that data is back. Confirm a
            // usable cellular path, or leave manual recovery available.
            work = Task {
                let restored = await cellularPathAvailable()
                guard !Task.isCancelled, visible else { return }
                guard restored else { interrupt(); return }
                checkData = false
                if dataOnly { interrupt(); return }
                startCheck(first: false)
            }
        }
    }

    private func cellularPathAvailable() async -> Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.cellularHandoff { return true }
        #endif
        let monitor = NWPathMonitor(requiredInterfaceType: .cellular)
        let paths = AsyncStream<Bool> { continuation in
            monitor.pathUpdateHandler = { path in
                if path.status == .satisfied && path.usesInterfaceType(.cellular) {
                    continuation.yield(true)
                    continuation.finish()
                }
            }
            monitor.start(queue: DispatchQueue(label: "elsepin.cellular.path"))
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) { continuation.finish() }
        }
        defer { monitor.cancel() }
        for await available in paths { return available }
        return false
    }

    private func startCheck(first: Bool) {
        guard current, let id = attempt?.id, foreground, !connection.checking else { interrupt(); return }
        if manual && connection.wifiAvailable == true {
            if first { phase = .airplaneOff; firstFailure = .configurationChanged }
            else { fail("Turn off Wi-Fi and try again") }
            return
        }
        if !first, let firstFailure, !CellularStage.transient(firstFailure) {
            fail(firstFailure.title)
            return
        }
        phase = first ? .warming : .checking
        work = Task {
            // One bounded first pass. The service might only appear after data
            // returns. A native timeout cannot hold the user in Airplane Mode.
            let limit = ProcessInfo.processInfo.systemUptime + (first && manual ? 6 : CellularStage.readinessWindow)
            @MainActor func live() -> Bool { !Task.isCancelled && visible && current && attempt?.id == id }
            func inTime() -> Bool { ProcessInfo.processInfo.systemUptime < limit }
            while live() && inTime() {
                connection.refreshTunnel()
                if connection.tunnelDetected && !connection.nativeCheckOutstanding && foreground { break }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
            guard live() else { if !Task.isCancelled { interrupt() }; return }
            let started = inTime() && blockedReason == nil && connection.tunnelDetected && foreground
            if started {
                // The first check keeps its authenticated service for the
                // user's next command. The second proves a fresh check works.
                connection.startCheck(pairing: pairing, session: session,
                                      retainCellular: first || firstFailure != nil ? id : nil)
                while live() && connection.checking && inTime() {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                }
            }
            guard live() else { if !Task.isCancelled { interrupt() }; return }
            let timeout = connection.checking
            if timeout { connection.cancelCheck() }
            let passed = started && connection.wifiAvailable != true && connection.tunnelDetected &&
                connection.canFinish(pairing: pairing, session: session)
            let issue: SetupIssue? = connection.wifiAvailable == true ? .configurationChanged :
                !started ? .tunnelUnavailable : timeout ? .timedOut : connection.issue
            // A short inactive scene, e.g. Control Center, must not cancel the
            // attempt or open another app while the screen is covered.
            while live() && !foreground {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard live() else { if !Task.isCancelled { interrupt() }; return }
            let stage: CellularStage = first ? .prepare : .data
            switch stage.afterCheck(verified: passed, issue: issue) {
            case .restoreData:
                firstFailure = passed ? nil : (issue ?? .serviceUnavailable)
                if manual { phase = .airplaneOff } else { launch(.data) }
            case .verified:
                phase = .verified
            case .failed:
                fail(issue == .timedOut ? "No response from this iPhone" : issue?.title ?? "Couldn’t verify connection")
            }
        }
    }

    private func teleport(_ id: UUID, ticket: UUID) {
        connection.refreshTunnel()
        guard foreground, attempt?.id == ticket, blockedReason == nil,
              CellularStage.allowsPin(confirmed: id, preview: hasPreview ? session.pinSelectionID : nil,
                                      currentCheck: verified) else { fail("Check your connection again"); return }
        // Consume the confirmation synchronously. The session owns the native
        // result, recovery and Stop even if this screen immediately disappears.
        attempt = nil
        phase = .idle
        sent = session.sendCellularPin(id, pairing: pairing)
        if !sent {
            LocationEngine.discardPreparedConnection(ticket)
            fail("Couldn’t start Teleport")
        }
    }
}

private struct CellularShortcutSetup: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CellularRecovery.guideKey, store: .standard) private var progress = 0
    @State private var copied: String?
    @State private var createFailed = false
    private var step: Int { min(6, max(1, progress)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Experimental").font(.subheadline.weight(.medium)).foregroundStyle(.blue)
                ProgressView(value: Double(step), total: 6)
                Text("Step \(step) of 6").font(.subheadline).foregroundStyle(.secondary)
                instructions
                Button {
                    if step == 6 { progress = 0; dismiss() }
                    else { progress = step + 1; copied = nil }
                } label: { Text(step == 6 ? "Back to Cellular" : "Next").frame(maxWidth: .infinity) }
                    .buttonStyle(ElsepinActionStyle()).accessibilityIdentifier("cellular.next")
                HStack {
                    if step > 1 {
                        Button("Previous step") { progress = step - 1; copied = nil }
                            .frame(minHeight: 44).accessibilityIdentifier("cellular.previous")
                    }
                    Spacer()
                    Button("Finish later") { progress = step; dismiss() }
                        .frame(minHeight: 44).accessibilityIdentifier("cellular.later")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 540, alignment: .leading).padding(22)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .loggedNavigationTitle("Set up shortcut").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var instructions: some View {
        switch step {
        case 1:
            heading("Before you start")
            Text("Pair this iPhone, turn on Cellular Data and keep Wi-Fi off. Make sure you can start LocalDevVPN.")
            Text("You’ll create one shortcut. You don’t need a personal VPN. If another VPN reconnects automatically, pause it first.")
        case 2:
            heading("Name your shortcut")
            Text("Create a new shortcut in Apple Shortcuts. Tap its name, choose Rename and use this exact name.")
            copyValue(CellularStage.shortcutName, id: "name")
            Button("Create a shortcut") {
                if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) { createFailed = !$0 } }
            }.frame(minHeight: 44).accessibilityIdentifier("cellular.create")
            if createFailed { Text("Open Shortcuts and tap + to start.") }
        case 3:
            heading("Check the input")
            Text("Add If. For the input, choose Shortcut Input as Text. Choose “is” and paste this value.")
            copyValue(CellularStage.prepare.rawValue, id: "phase")
            Text("Inside If, above Otherwise, add Set Cellular Data and choose Off.")
        case 4:
            heading("Start LocalDevVPN")
            Text("Below Set Cellular Data, still above Otherwise, add URL and paste this address.")
            copyValue("localdevvpn://enable?scheme=shortcuts", id: "address")
            Text("Add Open URLs using the URL above. Then add Wait and set it to 2 seconds.")
        case 5:
            heading("Turn data back on")
            Text("Between Otherwise and End If, add Set Cellular Data and choose On.")
            Text("Elsepin sends “restore_cellular” here. This branch also turns data on for an empty or unfamiliar input. Leave LocalDevVPN connected.")
        default:
            heading("Save in Shortcuts")
            Text("Check the order before saving. There’s one If and one End If.")
            Text("If Shortcut Input is phase1\n    Set Cellular Data Off\n    URL → Open URLs\n    Wait 2 seconds\nOtherwise\n    Set Cellular Data On\nEnd If")
                .font(.footnote.monospaced()).padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            Text("Save, return to Elsepin and tap Connect over cellular. Review any permission requests in Shortcuts.")
        }
    }
    private func heading(_ text: String) -> some View { Text(text).font(.title2.bold()) }
    private func copyValue(_ value: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.callout.monospaced()).fixedSize(horizontal: false, vertical: true)
            Button {
                UIPasteboard.general.setItems([["public.utf8-plain-text": value]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                copied = id
            } label: {
                Label(copied == id ? "Copied" : id == "address" ? "Copy address" : "Copy",
                      systemImage: copied == id ? "checkmark" : "doc.on.doc").frame(minHeight: 44)
            }.accessibilityIdentifier("cellular.copy." + id)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// One reminder per interrupted action. Hiding it never removes Stop evidence
/// or acknowledges the phone setting. The Cellular screen retains repair.
struct CellularReminder: View {
    @AppStorage(CellularHandoff.recoveryKey, store: .standard) private var checkData = false
    @AppStorage(CellularRecovery.airplaneKey, store: .standard) private var checkAirplane = false
    @AppStorage(CellularRecovery.dismissedKey, store: .standard) private var dismissed = false
    @State private var showing = false

    var body: some View {
        if (checkData || checkAirplane) && !dismissed {
            HStack(spacing: 0) {
                Button { showing = true } label: {
                    Label(checkAirplane ? "Check Airplane Mode" : "Check Cellular Data",
                          systemImage: checkAirplane ? "airplane" : "antenna.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold)).padding(.leading, 16).frame(minHeight: 44)
                }.accessibilityIdentifier("cellular.reminder")
                Button { dismissed = true } label: {
                    Image(systemName: "xmark").font(.footnote.bold()).frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss reminder")
            }
            .buttonStyle(.plain)
            .elsepinGlass(.mapControl, in: Capsule())
            .sheet(isPresented: $showing) { NavigationStack { SavedCellularSettings() } }
        }
    }
}
