import LocalAuthentication
import SwiftUI
import UIKit

@MainActor
final class AppPrivacyController: NSObject, ObservableObject {
    @Published private(set) var access: PrivacyAccessState
    @Published var error: String?
    private let preferences: SessionPreferences
    private var authenticationContext: LAContext?
    private var resetAuthorization: CheckedContinuation<Bool, Never>?
    private var resetAuthenticated = false
    private var automaticUnlockPending = true
    private weak var contentWindow: UIWindow?
    private var coverWindow: UIWindow?
    private var originalAccessibilityHidden = false
    private var accessibilityCovered = false

    private enum AuthenticationPurpose: Sendable { case unlock, enable, disable }
    var canOpenContent: Bool { access.canOpenContent }

    /// Present only in the app's own unlocked window, underneath the privacy cover.
    var activeContentWindow: UIWindow? {
        guard canOpenContent, contentWindow?.windowScene?.activationState == .foregroundActive else { return nil }
        return contentWindow
    }

    var isAuthenticating: Bool { access.attemptID != nil || resetAuthorization != nil }

    init(preferences: SessionPreferences? = nil) {
        let preferences = preferences ?? .shared
        self.preferences = preferences
        access = PrivacyAccessState(authenticationEnabled: preferences.appLockEnabled)
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneWillDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneDidActivate(_:)), name: UIScene.didActivateNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneDidEnterBackground(_:)), name: UIScene.didEnterBackgroundNotification, object: nil)
        if UIApplication.shared.applicationState == .active { access.becameActive() }
    }

    func attach(to window: UIWindow) {
        guard contentWindow !== window else { refreshCover(); return }
        if accessibilityCovered { contentWindow?.accessibilityElementsHidden = originalAccessibilityHidden }
        accessibilityCovered = false
        coverWindow?.isHidden = true
        contentWindow = window
        guard let scene = window.windowScene else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        let host = UIHostingController(rootView: PrivacyCoverView(controller: self, preferences: preferences))
        host.view.accessibilityViewIsModal = true
        cover.rootViewController = host
        cover.backgroundColor = UIColor(white: 0.07, alpha: 1)
        cover.isHidden = true
        coverWindow = cover
        refreshCover()
        // Present authentication only once the opaque cover belongs to a scene.
        DispatchQueue.main.async { [weak self] in self?.unlockAutomaticallyIfNeeded() }
    }

    func stopPresentingCover() {
        if accessibilityCovered { contentWindow?.accessibilityElementsHidden = originalAccessibilityHidden }
        accessibilityCovered = false
        coverWindow?.isHidden = true
        coverWindow = nil
        contentWindow = nil
    }

    func preferencesChanged() {
        access.setAuthenticationEnabled(preferences.appLockEnabled)
        refreshCover()
    }

    func sceneChanged(_ phase: ScenePhase) {
        switch phase {
        case .active: didBecomeActive()
        case .inactive: willResignActive()
        case .background: didEnterBackground()
        @unknown default: willResignActive()
        }
    }

    @objc private func willResignActive() {
        // Face ID itself temporarily makes the app inactive. Keep that attempt
        // alive and cover immediately; only a real background transition locks.
        access.becameInactive()
        refreshCover()
    }
    @objc private func didBecomeActive() {
        access.becameActive()
        refreshCover()
        finishResetAuthorizationIfActive()
        unlockAutomaticallyIfNeeded()
    }
    @objc private func didEnterBackground() {
        access.enteredBackground()
        automaticUnlockPending = true
        authenticationContext?.invalidate()
        authenticationContext = nil
        resetAuthenticated = false
        let pendingReset = resetAuthorization
        resetAuthorization = nil
        pendingReset?.resume(returning: false)
        refreshCover()
    }
    @objc private func sceneWillDeactivate(_ notification: Notification) {
        guard let scene = notification.object as? UIScene, scene === contentWindow?.windowScene else { return }
        willResignActive()
    }
    @objc private func sceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIScene, scene === contentWindow?.windowScene else { return }
        didBecomeActive()
    }
    @objc private func sceneDidEnterBackground(_ notification: Notification) {
        guard let scene = notification.object as? UIScene, scene === contentWindow?.windowScene else { return }
        didEnterBackground()
    }

    private func unlockAutomaticallyIfNeeded() {
        guard coverWindow != nil, contentWindow?.windowScene?.activationState == .foregroundActive,
              automaticUnlockPending, access.isLocked, access.activity == .active else { return }
        automaticUnlockPending = false
        authenticate(for: .unlock)
    }
    func unlock() { automaticUnlockPending = false; authenticate(for: .unlock) }
    func authorizeReset() async -> Bool {
        guard canOpenContent, !isAuthenticating, UIApplication.shared.applicationState == .active else { return false }
        guard preferences.appLockEnabled else { return true }
        guard let attempt = access.beginAuthentication() else { return false }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel reset"
        authenticationContext = context
        return await withCheckedContinuation { continuation in
            resetAuthorization = continuation
            context.evaluatePolicy(.deviceOwnerAuthentication,
                localizedReason: "Confirm resetting Elsepin, including turning off its app lock.") { [weak self] success, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.access.finishAuthentication(attempt, success: success) else { return }
                    self.authenticationContext = nil
                    self.resetAuthenticated = success
                    self.refreshCover()
                    if success { self.finishResetAuthorizationIfActive() }
                    else {
                        let pending = self.resetAuthorization; self.resetAuthorization = nil
                        pending?.resume(returning: false)
                    }
                }
            }
        }
    }
    private func finishResetAuthorizationIfActive() {
        guard resetAuthenticated, canOpenContent, UIApplication.shared.applicationState == .active,
              let pending = resetAuthorization else { return }
        resetAuthorization = nil; resetAuthenticated = false
        pending.resume(returning: true)
    }
    func setProtectionEnabled(_ enabled: Bool) {
        guard enabled != preferences.appLockEnabled else { return }
        authenticate(for: enabled ? .enable : .disable)
    }

    private func authenticate(for purpose: AuthenticationPurpose) {
        guard let attempt = access.beginAuthentication() else { return }
        error = nil
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var capabilityError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &capabilityError) else {
            _ = access.finishAuthentication(attempt, success: false)
            error = "Device authentication is unavailable. Check your iPhone passcode settings and try again."
            refreshCover()
            return
        }
        authenticationContext = context
        let reason: String
        switch purpose {
        case .unlock: reason = "Unlock Elsepin to view your maps and saved locations."
        case .enable: reason = "Confirm your identity to protect Elsepin."
        case .disable: reason = "Confirm your identity to turn off Elsepin app protection."
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
            Task { @MainActor [weak self] in self?.authenticationFinished(attempt, success: success, purpose: purpose) }
        }
    }

    private func authenticationFinished(_ attempt: UUID, success: Bool, purpose: AuthenticationPurpose) {
        guard access.finishAuthentication(attempt, success: success) else { return }
        authenticationContext = nil
        if success {
            switch purpose {
            case .unlock: break
            case .enable:
                access.setAuthenticationEnabled(true, authenticated: true)
                preferences.appLockEnabled = true
            case .disable:
                access.setAuthenticationEnabled(false, authenticated: true)
                preferences.appLockEnabled = false
            }
            error = nil
        } else {
            error = access.isLocked ? "Elsepin stays locked. Tap Unlock to try again." : "App protection was not changed."
        }
        refreshCover()
    }

    private func refreshCover() {
        let covered = access.needsCover(hideInSwitcher: preferences.hideInAppSwitcher)
        if covered, !accessibilityCovered, let contentWindow {
            contentWindow.endEditing(true)
            originalAccessibilityHidden = contentWindow.accessibilityElementsHidden
            contentWindow.accessibilityElementsHidden = true
            accessibilityCovered = true
        } else if !covered, accessibilityCovered {
            contentWindow?.accessibilityElementsHidden = originalAccessibilityHidden
            accessibilityCovered = false
        }
        // A separate window covers sheets, alerts, importers, and full-screen
        // presentations without dismissing them or stopping the session.
        coverWindow?.isHidden = !covered
        if covered { coverWindow?.layoutIfNeeded() }
    }
}

private struct PrivacyCoverView: View {
    @ObservedObject var controller: AppPrivacyController
    @ObservedObject var preferences: SessionPreferences

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ElsepinAppMark()
                    .environment(\.elsepinIconDesign, preferences.iconSelection.design)
                    .foregroundStyle(ink(.accent))
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("Elsepin")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if controller.access.isLocked, controller.access.activity == .active {
                    Text("Unlock with Face ID or your device passcode.")
                        .font(.body).foregroundStyle(ink(.muted))
                    Button { controller.unlock() } label: {
                        HStack(spacing: 10) {
                            if controller.isAuthenticating {
                                ProgressView().tint(ink(.onAccent)).accessibilityHidden(true)
                            }
                            Text(controller.isAuthenticating ? "Authenticating…" : "Unlock")
                        }
                        .font(.headline)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ink(.onAccent))
                    .background(ink(.accent), in: RoundedRectangle(cornerRadius: 16))
                    .disabled(controller.isAuthenticating)
                    if let error = controller.error {
                        Text(error).font(.footnote)
                    }
                    Text("An active session keeps running while Elsepin is locked.")
                        .font(.footnote).foregroundStyle(ink(.muted))
                } else {
                    Text("App preview hidden")
                        .font(.subheadline).foregroundStyle(ink(.muted))
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ink(.text))
            .padding(24)
            .frame(maxWidth: 380)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .background { ink(.canvas).ignoresSafeArea() }
    }

    private func ink(_ role: ElsepinVisualStyle.Ink) -> Color {
        ElsepinPalette.color(role, style: preferences.visualStyle, dark: true)
    }
}

struct PrivacyWindowAnchor: UIViewRepresentable {
    let controller: AppPrivacyController
    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.controller = controller
        return view
    }
    func updateUIView(_ view: AnchorView, context: Context) {
        view.controller = controller
        if let window = view.window { controller.attach(to: window) }
    }
    final class AnchorView: UIView {
        weak var controller: AppPrivacyController?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { controller?.attach(to: window) }
        }
    }
}
