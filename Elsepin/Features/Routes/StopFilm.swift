import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Capture the actual presenting window before Stop removes the journey card.
/// No new key window, navigation pop or competing sheet in Connection Doctor.
struct StopFilmOrigin: UIViewRepresentable {
    private final class Source { weak var view: UIView? }
    private let source = Source()

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        source.view = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) { source.view = uiView }

    func afterClear(session: SpoofSession, privacy: AppPrivacyController) -> () -> Void {
        let workspace = AppDataWorkspace.shared.context
        return { [weak window = source.view?.window, weak session, weak privacy] in
            guard let window, let session, let privacy, privacy.canOpenContent,
                  window.windowScene?.activationState == .foregroundActive,
                  !session.hasSession, !session.clearUnconfirmed,
                  workspace.generation == AppDataWorkspace.shared.context.generation,
                  let url = Bundle.main.url(forResource: "StopDaisies", withExtension: "mp4")
            else { return }
            let film = StopFilmView(url: url, defaults: workspace.defaults)
            film.present(in: window, session: session, privacy: privacy)
        }
    }
}

@MainActor
private final class StopFilmView: UIView {
    private var playback: StopFilmPlayback
    private let player: AVPlayer
    private var observers = Set<AnyCancellable>()
    private var running = false
    private var watchdog: Task<Void, Never>?
    private weak var session: SpoofSession?

    override class var layerClass: AnyClass { AVPlayerLayer.self }

    init(url: URL, defaults: UserDefaults) {
        playback = StopFilmPlayback(defaults: defaults)
        player = AVPlayer(url: url)
        player.allowsExternalPlayback = false
        super.init(frame: .zero)
        backgroundColor = .black
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let video = layer as? AVPlayerLayer
        video?.videoGravity = .resizeAspect
        video?.player = player
        accessibilityViewIsModal = true
        accessibilityIdentifier = "session.stopFilm"
        let description = UIView()
        description.isAccessibilityElement = true
        description.accessibilityLabel = "White daisies bloom above scrolling code. Music plays for 15 seconds."
        description.accessibilityIdentifier = "session.daisies"
        description.isUserInteractionEnabled = false
        addSubview(description)
        if playback.canSkip { addSkip() }
    }

    required init?(coder: NSCoder) { nil }

    func present(in window: UIWindow, session: SpoofSession, privacy: AppPrivacyController) {
        guard let item = player.currentItem else { return }
        self.session = session
        frame = window.bounds
        subviews.first?.frame = bounds
        window.addSubview(self)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(ended), name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        center.addObserver(self, selector: #selector(dismissFilm), name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        center.addObserver(self, selector: #selector(dismissFilm), name: UIScene.didDisconnectNotification, object: window.windowScene)
        session.$clearUnconfirmed.filter { $0 }.sink { [weak self] _ in self?.dismissFilm() }.store(in: &observers)
        // Respect the ringer switch and mix with existing audio.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        privacy.$access.map(\.canOpenContent).removeDuplicates().sink { [weak self] allowed in
            self?.setPlaying(allowed)
        }.store(in: &observers)
        UIAccessibility.post(notification: .screenChanged, argument: subviews.first)
        watchdog = Task { [weak self, weak session] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self else { return }
                // A corrupt resource or stalled decoder must never trap the user.
                guard let session, !session.hasSession, !session.isStopping, !session.clearUnconfirmed,
                      self.player.currentItem?.status != .failed,
                      !self.playback.stalled(at: self.player.currentTime().seconds,
                                             uptime: ProcessInfo.processInfo.systemUptime,
                                             playing: self.running)
                else { self.dismissFilm(); return }
            }
        }
    }

    private func addSkip() {
        var style = UIButton.Configuration.tinted()
        style.title = "Skip"
        style.baseForegroundColor = .white
        style.baseBackgroundColor = .white
        style.cornerStyle = .capsule
        let skip = UIButton(configuration: style)
        skip.accessibilityIdentifier = "session.skipFilm"
        skip.addTarget(self, action: #selector(dismissFilm), for: .touchUpInside)
        skip.translatesAutoresizingMaskIntoConstraints = false
        addSubview(skip)
        NSLayoutConstraint.activate([
            skip.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -18),
            skip.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -6),
            skip.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            skip.widthAnchor.constraint(greaterThanOrEqualToConstant: 78)
        ])
    }

    private func setPlaying(_ allowed: Bool) {
        running = allowed
        if allowed { player.play() }
        else {
            player.pause()
            _ = playback.stalled(at: 0, uptime: 0, playing: false)
        }
    }

    @objc private func ended() {
        guard let item = player.currentItem else { dismissFilm(); return }
        let visible = running && window?.windowScene?.activationState == .foregroundActive
            && session?.clearUnconfirmed == false && (layer as? AVPlayerLayer)?.isReadyForDisplay == true
        playback.reachedEnd(at: player.currentTime().seconds, duration: item.duration.seconds, visible: visible)
        dismissFilm()
    }

    override func accessibilityPerformEscape() -> Bool {
        guard playback.canSkip else { return false }
        dismissFilm()
        return true
    }

    @objc private func dismissFilm() {
        watchdog?.cancel()
        observers.removeAll()
        NotificationCenter.default.removeObserver(self)
        player.pause()
        player.replaceCurrentItem(with: nil)
        removeFromSuperview()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}
