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
    @Published private var change: ElsepinIconChange?
    var pending: ElsepinIconSelection? { change?.choice }
    @Published var error: String?
    private var lastFailedChoice: ElsepinIconSelection?
    private var failureDescription: String?
    private var resetCompletion: CheckedContinuation<Void, Error>?
    var changing: Bool { pending != nil }
    var supported: Bool { UIApplication.shared.supportsAlternateIcons }

    func refresh() {
        let active = UIApplication.shared.applicationState == .active
        guard active || changing else { return }
        let name = UIApplication.shared.alternateIconName
        var observed = ElsepinIconSelection.installed(named: name)
        if let change {
            let requested = change.choice
            let outcome = change.outcome(installedName: name, active: active, now: ProcessInfo.processInfo.systemUptime)
            guard outcome != .waiting else { return }
            let failed = outcome == .failed
            if !failed { observed = requested }
            lastFailedChoice = failed ? requested : nil
            if failed {
                error = failureDescription ?? "iOS did not confirm the new icon. Reopen Elsepin and try again."
            }
            DeveloperLogStore.shared.record("icon_change_finished", ["success": String(!failed),
                "requested": requested.alternateName ?? "primary", "actual": UIApplication.shared.alternateIconName ?? "primary"])
            self.change = nil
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
        guard ElsepinIconSelection.installed(named: UIApplication.shared.alternateIconName) != choice else { refresh(); return }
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
        let request = ElsepinIconChange(choice: choice, started: ProcessInfo.processInfo.systemUptime)
        change = request
        lastFailedChoice = nil
        error = nil
        failureDescription = nil
        UIApplication.shared.setAlternateIconName(choice.alternateName) { [weak self] failure in
            Task { @MainActor in
                guard let self, self.change?.id == request.id else { return }
                if let failure {
                    let native = failure as NSError
                    DeveloperLogStore.shared.record("icon_change_error", ["domain": native.domain, "code": String(native.code),
                        "icon": choice.alternateName ?? "primary"])
                    self.failureDescription = native.domain == NSPOSIXErrorDomain && native.code == 35
                        ? "iOS is busy changing the Home Screen. Dismiss any system prompt, then try again."
                        : "iOS couldn’t apply this icon (code \(native.code)). Try again after dismissing the system prompt."
                }
                self.change?.reportedError = failure != nil
                self.refresh()
            }
        }
        // An icon alert can deactivate the scene without a background transition.
        // Also cover missing callbacks and reset requests without a visible picker.
        Task { @MainActor [weak self] in
            while self?.change?.id == request.id {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self, self.change?.id == request.id else { return }
                self.refresh()
            }
        }
    }

    func restoreDefaultForReset() async throws {
        let choice = ElsepinIconSelection()
        guard !changing else { throw IconResetError.unavailable }
        if ElsepinIconSelection.installed(named: UIApplication.shared.alternateIconName) == choice { refresh(); return }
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

/// Reuse each approved finish, including the metallic edges, without placing
/// a second rounded tile inside the map's glass search control.
struct ElsepinMapIcon: View {
    let selection: ElsepinIconSelection
    let size: CGFloat

    var body: some View {
        Group {
            if let image = UIImage(named: selection.previewName) {
                let mask = MapIconMask(design: selection.design)
                let light = selection.finish == .dark || ElsepinIconDesign.additions.contains(selection.design)
                Image(uiImage: image)
                    .resizable().interpolation(.high)
                    .clipShape(mask)
                    .scaleEffect(mask.zoom)
                    .shadow(color: (light ? Color.black : .white).opacity(0.58), radius: 0.8, y: 0.4)
            } else {
                ElsepinMark(design: selection.design).fill(ElsepinTheme.accent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct MapIconMask: Shape {
    let design: ElsepinIconDesign

    // The original previews have considerably more padding than Jumpgate.
    var zoom: CGFloat {
        switch design {
        case .glacier, .afterhours: return 1.85
        case .porcelain: return 2.3
        case .emberSwitchpath: return 1.04
        default: return 1.20
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch design {
        case .prismJumpgate, .ionJumpgate, .titaniumJumpgate:
            // All three finishes use the same contours in the 256 pt preview.
            p.addLines([CGPoint(x: 47, y: 102), CGPoint(x: 49, y: 99), CGPoint(x: 124, y: 41),
                        CGPoint(x: 128, y: 41), CGPoint(x: 141, y: 53), CGPoint(x: 141, y: 68),
                        CGPoint(x: 91, y: 112), CGPoint(x: 91, y: 139), CGPoint(x: 109, y: 157),
                        CGPoint(x: 109, y: 165), CGPoint(x: 86, y: 185), CGPoint(x: 81, y: 185),
                        CGPoint(x: 47, y: 155)])
            p.closeSubpath()
            p.addLines([CGPoint(x: 111, y: 188), CGPoint(x: 162, y: 145), CGPoint(x: 162, y: 133),
                        CGPoint(x: 185, y: 115), CGPoint(x: 186, y: 88), CGPoint(x: 191, y: 86),
                        CGPoint(x: 209, y: 103), CGPoint(x: 209, y: 153), CGPoint(x: 207, y: 156),
                        CGPoint(x: 131, y: 215), CGPoint(x: 126, y: 215), CGPoint(x: 111, y: 201)])
            p.closeSubpath()
            p.addEllipse(in: CGRect(x: 139, y: 76, width: 34, height: 34))
        case .emberSwitchpath:
            p.move(to: CGPoint(x: 44, y: 177))
            p.addLine(to: CGPoint(x: 109, y: 177))
            p.addQuadCurve(to: CGPoint(x: 128, y: 159), control: CGPoint(x: 128, y: 177))
            p.addLine(to: CGPoint(x: 128, y: 118))
            p.addQuadCurve(to: CGPoint(x: 149, y: 99), control: CGPoint(x: 128, y: 99))
            p.addLine(to: CGPoint(x: 214, y: 99))
            p = p.strokedPath(StrokeStyle(lineWidth: 27, lineCap: .round))
            p.addEllipse(in: CGRect(x: 197, y: 47, width: 31, height: 31))
        case .glacier, .afterhours, .porcelain:
            // Match the foreground paths and rotations in Brand/AppearanceIcons.
            let rotation: CGFloat
            if design == .glacier {
                rotation = 2
                p.addLines([CGPoint(x: 3, y: 11), CGPoint(x: 22, y: 2),
                            CGPoint(x: 13, y: 21), CGPoint(x: 11, y: 13)])
                p.closeSubpath()
            } else if design == .porcelain {
                rotation = 0
                p.addLines([CGPoint(x: 13, y: 5), CGPoint(x: 19, y: 5), CGPoint(x: 19, y: 11)])
                p.move(to: CGPoint(x: 19, y: 5))
                p.addLine(to: CGPoint(x: 5, y: 19))
            } else {
                rotation = -12
                for start in [-33.5, 146.5] {
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: 12, y: 12), radius: 10,
                               startAngle: .degrees(start), endAngle: .degrees(start + 133.5), clockwise: false)
                    p.addPath(arc)
                }
                p.addEllipse(in: CGRect(x: 9, y: 9, width: 6, height: 6))
                p.addEllipse(in: CGRect(x: 17, y: 3, width: 4, height: 4))
                p.addEllipse(in: CGRect(x: 3, y: 17, width: 4, height: 4))
            }
            let scale = rect.width * 43 / 90 / 24
            let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: rotation * .pi / 180)
                .scaledBy(x: scale, y: scale).translatedBy(x: -12, y: -12)
            return p.strokedPath(StrokeStyle(lineWidth: design == .porcelain ? 2.4 : 2,
                                             lineCap: .round, lineJoin: .round)).applying(transform)
        }
        return p.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 256, y: rect.height / 256))
    }
}
