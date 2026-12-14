import SwiftUI
import UIKit
import WidgetKit

/// A trait change updates dynamic colors without replacing the map or its state.
struct ElsepinAppearanceAnchor: UIViewRepresentable {
    let style: ElsepinVisualStyle
    func makeUIView(context: Context) -> Anchor { Anchor(style: style) }
    func updateUIView(_ view: Anchor, context: Context) { view.style = style; view.apply() }
    final class Anchor: UIView {
        var style: ElsepinVisualStyle
        init(style: ElsepinVisualStyle) { self.style = style; super.init(frame: .zero); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        func apply() {
            // traitCollection includes the inherited/default style. Reading an
            // unset traitOverrides entry raises an Objective-C exception on first launch.
            guard let window, window.traitCollection[ElsepinStyleTrait.self] != style.rawValue else { return }
            window.traitOverrides[ElsepinStyleTrait.self] = style.rawValue
        }
    }
}

@MainActor
final class ElsepinIconController: ObservableObject {
    static let shared = ElsepinIconController()
    @Published private(set) var selected = ElsepinIconSelection()
    @Published private(set) var pending: ElsepinIconSelection?
    @Published var error: String?
    private var completionReceived = false
    private var completionFailed = false
    private var lastFailedChoice: ElsepinIconSelection?
    private var failureDescription: String?
    private var resetCompletion: CheckedContinuation<Void, Error>?
    var changing: Bool { pending != nil }
    var supported: Bool { UIApplication.shared.supportsAlternateIcons }

    func refresh() {
        // iOS may deactivate the scene while its icon confirmation is visible.
        // Keep global appearance/navigation stable until that transition ends.
        guard UIApplication.shared.applicationState == .active else { return }
        let name = UIApplication.shared.alternateIconName
        var observed = ElsepinIconSelection.installed(named: name)
        if let requested = pending {
            guard completionReceived else { return }
            let failed = !requested.changeSucceeded(reportedError: completionFailed, installedName: name)
            if !failed { observed = requested }
            lastFailedChoice = failed ? requested : nil
            if failed {
                error = failureDescription ?? "iOS did not confirm the new icon. Reopen Elsepin and try again."
            }
            DeveloperLogStore.shared.record("icon_change_finished", ["success": String(!failed),
                "requested": requested.alternateName ?? "primary", "actual": UIApplication.shared.alternateIconName ?? "primary"])
            pending = nil
            completionReceived = false
            completionFailed = false
            if let continuation = resetCompletion {
                resetCompletion = nil
                if failed { continuation.resume(throwing: IconResetError.unavailable) }
                else { continuation.resume() }
            }
        }
        guard let actual = observed else {
            error = "This installation uses an unrecognized icon. Choose an Elsepin icon to replace it."
            return
        }
        if lastFailedChoice == actual { error = nil; lastFailedChoice = nil }
        if selected != actual { selected = actual }
        SessionPreferences.shared.confirmIcon(actual)
    }

    func choose(_ choice: ElsepinIconSelection) {
        guard !changing else { return }
        guard supported else { error = "This installation does not support changing the Home Screen icon."; return }
        guard UIApplication.shared.alternateIconName != choice.alternateName else { refresh(); return }
        guard UIApplication.shared.applicationState == .active else { return }
        if let name = choice.alternateName {
            let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
            let alternatives = icons?["CFBundleAlternateIcons"] as? [String: Any]
            guard alternatives?[name] != nil else {
                error = "This installation is missing that alternate icon. Reinstall a copy that preserves the app's icons."
                DeveloperLogStore.shared.record("icon_change_missing_metadata", ["icon": name])
                return
            }
        }
        pending = choice
        lastFailedChoice = nil
        completionReceived = false
        completionFailed = false
        error = nil
        failureDescription = nil
        UIApplication.shared.setAlternateIconName(choice.alternateName) { [weak self] failure in
            Task { @MainActor in
                guard let self else { return }
                if let failure {
                    let native = failure as NSError
                    DeveloperLogStore.shared.record("icon_change_error", ["domain": native.domain, "code": String(native.code),
                        "icon": choice.alternateName ?? "primary"])
                    self.failureDescription = native.domain == NSPOSIXErrorDomain && native.code == 35
                        ? "iOS is busy changing the Home Screen. Dismiss any system prompt, then try again."
                        : "iOS couldn’t apply this icon (code \(native.code)). Try again after dismissing the system prompt."
                    // A sideloaded installation can report a transient error while
                    // SpringBoard is applying the requested icon. Never resubmit it.
                    for _ in 0..<8 {
                        if UIApplication.shared.alternateIconName == choice.alternateName { break }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
                self.completionReceived = true
                self.completionFailed = failure != nil
                self.refresh()
            }
        }
    }

    func restoreDefaultForReset() async throws {
        let choice = ElsepinIconSelection()
        guard !changing else { throw IconResetError.unavailable }
        if UIApplication.shared.alternateIconName == choice.alternateName { refresh(); return }
        guard supported, UIApplication.shared.applicationState == .active else { throw IconResetError.unavailable }
        try await withCheckedThrowingContinuation { continuation in
            resetCompletion = continuation
            choose(choice)
        }
    }
    private enum IconResetError: Error { case unavailable }
}

struct ElsepinAppIconPreview: View {
    let selection: ElsepinIconSelection
    var size: CGFloat = 64
    var body: some View {
        Group {
            if let image = UIImage(named: selection.previewName) {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else { ElsepinMark(design: selection.design).fill(ElsepinTheme.accent).padding(10) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.235, style: .continuous))
        .accessibilityHidden(true)
    }
}
