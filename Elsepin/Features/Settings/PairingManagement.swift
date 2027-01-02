import SwiftUI

/// Pairing management never starts a location session. A saved file and a
/// successful authenticated check are separate facts about the same revision.
struct ManagePairingSheet: View {
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var check = SetupConnectionModel()
    @State private var expanded = false
    @State private var pairHere = false
    @State private var importing = false
    @State private var requestedRevision: UUID?
    @State private var confirmRestore = false
    @State private var confirmRemove = false
    @State private var errorMessage: String?
    @State private var finishingRequest = false
    @State private var height: CGFloat = 320

    private var supportsPairing: Bool {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if ValidationFixture.enabled && ProcessInfo.processInfo.arguments.contains("--pairing-ui-fixture") { return true }
        #endif
        if #available(iOS 27.0, *) { return true }
        return false
    }

    private var wifiReady: Bool { PairOnDeviceView.canPairOnWiFi(check.wifiAvailable) }
    private var nativeWorkerActive: Bool {
        LocationEngine.setupCheckIsRunning || PairOnDeviceService.nativeWorkOutstanding
    }
    private var busy: Bool {
        session.isBusy || session.isStopping || session.clearVerificationPending ||
            check.nativeCheckOutstanding || check.checking || nativeWorkerActive || finishingRequest
    }
    private var canChange: Bool { !session.hasSession && !busy }
    private var hasFile: Bool { pairing.unreadable || pairing.hasPairingFile }
    private var canCheck: Bool {
        pairing.hasPairingFile && !session.clearUnconfirmed && !session.restoredRouteAwaitingConnection
    }
    private var failed: Bool { check.issue != nil && check.issue != .configurationChanged }

    var body: some View {
        NavigationStack {
            ScrollView {
                contents
                    .padding(.horizontal, 18).padding(.vertical, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
                        if measured.isFinite && measured > 0 { height = ceil(measured) + 65 }
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(ElsepinPalette.canvas.ignoresSafeArea())
            .loggedNavigationTitle("Manage pairing").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(isPresented: $pairHere) { PairOnDeviceView() }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents(pairHere || typeSize.isAccessibilitySize ? [.large] : [.height(height), .large])
        .onAppear { pairing.refresh(); check.startMonitoring(refreshPeriodically: false) }
        .onDisappear { check.stopMonitoring() }
        .task(id: nativeWorkerActive) {
            // A cancelled request from another screen may still own the file.
            // Its native gate does not publish an ObservableObject change.
            finishingRequest = nativeWorkerActive
            while nativeWorkerActive {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
            finishingRequest = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                pairing.refresh()
                check.startMonitoring(refreshPeriodically: false)
            } else if phase == .background { check.leftForeground() }
        }
        .onChange(of: pairing.revision) { _, _ in
            check.pairingDidChange()
            expanded = false
            errorMessage = nil
        }
        .sheet(isPresented: $importing) {
            PairingDocumentPicker(onPick: { url in
                importing = false
                guard changeStillAllowed else { return }
                do { try pairing.importPairing(from: url) }
                catch { errorMessage = "Couldn’t import the pairing file. Check the file and try again." }
            }, onCancel: { importing = false }).ignoresSafeArea()
        }
        .alert("Restore previous pairing?", isPresented: $confirmRestore) {
            Button("Restore") {
                guard changeStillAllowed, pairing.canRestorePairing else { return }
                do { try pairing.restorePreviousPairing() }
                catch { errorMessage = "The previous pairing could not be restored." }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the new pairing with your previous one. You can check it afterward.")
        }
        .alert("Remove pairing?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                guard changeStillAllowed, !session.clearUnconfirmed else { return }
                do { try pairing.removePairing() }
                catch { errorMessage = "Couldn’t remove the pairing. Try again." }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(hasFile && pairing.hasRecoveryCopy
                ? "This removes the current and previous pairings. You’ll need to pair again. Your places and routes stay saved."
                : "This removes your pairing. You’ll need to pair again. Your places and routes stay saved.")
        }
    }

    private var changeStillAllowed: Bool { canChange && requestedRevision == pairing.revision }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 14) {
            status.accessibilityIdentifier("connection.pairingStatus")
            if let message = errorMessage ?? pairing.lastError {
                Text(message).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
            }
            if check.checking {
                Button("Cancel check") { check.cancelCheck() }.buttonStyle(ElsepinActionStyle(kind: .row))
            } else if canChange {
                if canCheck && (!pairing.isPairingVerified || pairing.hasRecoveryCopy) {
                    Button {
                        guard canChange, canCheck else { return }
                        errorMessage = nil
                        check.startDoctorCheck(pairing: pairing, session: session)
                    } label: {
                        Text(failed ? "Try again" : "Check pairing").frame(maxWidth: .infinity)
                    }.buttonStyle(ElsepinActionStyle(immediatePress: true))
                    .accessibilityIdentifier("connection.checkPairing")
                }
                VStack(spacing: 0) {
                    if pairing.canRestorePairing {
                        row("Restore previous pairing", "arrow.uturn.backward") {
                            requestedRevision = pairing.revision
                            confirmRestore = true
                        }
                        Divider()
                    }
                    if pairing.hasPairingFile {
                        row("Replace pairing", "arrow.triangle.2.circlepath", arrow: expanded ? "chevron.up" : "chevron.down") {
                            withAnimation(reduceMotion ? nil : .spring(duration: expanded ? 0.28 : 0.44, bounce: expanded ? 0 : 0.15)) {
                                expanded.toggle()
                            }
                        }.accessibilityValue(expanded ? "Expanded" : "Collapsed")
                    }
                    if expanded || !pairing.hasPairingFile {
                        if pairing.hasPairingFile { Divider() }
                        methods
                    }
                }
                .padding(.horizontal, 14)
                .background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if session.clearUnconfirmed {
                    Text("Retry clear on the map before removing the pairing.").elsepinSupportingText(.footnote)
                } else if hasFile || pairing.hasRecoveryCopy {
                    Button(role: .destructive) {
                        requestedRevision = pairing.revision
                        confirmRemove = true
                    } label: {
                        Label("Remove pairing", systemImage: "trash").foregroundStyle(ElsepinTheme.danger)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var methods: some View {
        if supportsPairing {
            row(pairing.unreadable ? "Pair again" : "Pair on this iPhone", "iphone",
                note: wifiReady ? nil : "Connect to Wi-Fi first") {
                guard canChange, wifiReady else { return }
                errorMessage = nil
                pairHere = true
            }
            .disabled(!wifiReady).accessibilityIdentifier("connection.pairOnDevice")
            Divider()
        }
        row("Import pairing file", "square.and.arrow.down") {
            requestedRevision = pairing.revision
            errorMessage = nil
            importing = true
        }.accessibilityIdentifier("connection.importPairing")
        Divider()
        row("Paste pairing file", "doc.on.clipboard") {
            guard canChange else { return }
            errorMessage = nil
            do { try pairing.importPairingFromClipboard() }
            catch { errorMessage = "Couldn’t read the clipboard. Copy the full RPPairing file and try again." }
        }
        if !supportsPairing {
            Text("Create an RPPairing file with idevice_pair on a computer.")
                .elsepinSupportingText(.footnote).padding(.bottom, 12)
        }
    }

    private func row(_ title: String, _ symbol: String, arrow: String = "chevron.right",
                     note: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: arrow).font(.footnote.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.vertical, 5).frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(ElsepinActionStyle(kind: .row))
    }

    @ViewBuilder private var status: some View {
        if busy {
            summary(check.checking ? "Checking pairing…" : "Request in progress",
                    "Wait for the current request to finish before changing pairing.", "clock")
        } else if session.hasSession {
            summary("Session in progress", "Stop spoofing before changing this iPhone’s pairing.", "lock")
        } else if session.clearUnconfirmed {
            summary("Clear not confirmed", "Your location may still be simulated. You can replace the pairing if needed.",
                    "exclamationmark.triangle", ElsepinTheme.statusWarn)
        } else if pairing.unreadable {
            summary("Can’t read pairing", supportsPairing
                    ? "Your file is still saved. Pair again or use a different file."
                    : "Your file is still saved. Use a different file.", "exclamationmark.triangle", ElsepinTheme.statusWarn)
        } else if !pairing.hasPairingFile {
            let help = !supportsPairing ? "Import or paste your pairing file."
                : (wifiReady ? "Pair on Wi-Fi or use a pairing file." : "You can import or paste a file offline.")
            summary("Pair this iPhone", help, wifiReady ? "key" : "wifi.slash")
        } else if pairing.isPairingVerified {
            summary("Pairing verified", "This iPhone passed its last check.", "checkmark.circle", ElsepinTheme.statusGood)
        } else if failed {
            summary("Couldn’t verify pairing", pairing.canRestorePairing
                    ? "Check your connection and try again. Your previous pairing is still saved."
                    : check.issue?.title ?? "Check your connection and try again.", "exclamationmark.triangle", ElsepinTheme.statusWarn)
        } else if pairing.previousPairingRestored {
            summary("Previous pairing restored", "Check the restored pairing before using it.", "arrow.uturn.backward", ElsepinTheme.statusGood)
        } else if pairing.canRestorePairing {
            summary("Check new pairing", "Your previous pairing is saved until this one passes the check.", "doc.badge.clock")
        } else {
            summary("Pairing saved", "Check this pairing when you’re connected.", "key")
        }
    }

    private func summary(_ title: String, _ detail: String, _ symbol: String, _ color: Color = .blue) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ElsepinSettingsIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(color == .blue ? Color.primary : color)
                Text(detail).elsepinSupportingText(.subheadline)
            }
        }.padding(.vertical, 6).accessibilityElement(children: .combine)
    }
}
