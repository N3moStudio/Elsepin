import AVFoundation
import Combine
import UIKit

/// Resolve the unlocked content window after the clear. The confirming
/// card and its presentation can already be gone by then.
@MainActor
enum StopFilm {
    static func afterClear(session: SpoofSession, privacy: AppPrivacyController) -> () -> Void {
        let workspace = AppDataWorkspace.shared.context
        return { [weak session, weak privacy] in
            guard let session, let privacy, let window = privacy.activeContentWindow,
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
    private var previousAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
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
        guard running != allowed else { return }
        running = allowed
        let audio = AVAudioSession.sharedInstance()
        if allowed {
            // The film uses media volume, including in Silent Mode. Keep other
            // apps' audio playing and never change the user's volume.
            let previous = (audio.category, audio.mode, audio.categoryOptions)
            do {
                try audio.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
                previousAudio = previous
                try audio.setActive(true)
            } catch {
                DeveloperLogStore.shared.record("stop_film_audio_unavailable", [:])
            }
            player.play()
        } else {
            player.pause()
            _ = playback.stalled(at: 0, uptime: 0, playing: false)
            defer { previousAudio = nil }
            // Pairing or another player can take over the shared session.
            guard let previousAudio, audio.category == .playback, audio.mode == .moviePlayback else { return }
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(previousAudio.0, mode: previousAudio.1, options: previousAudio.2)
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
        setPlaying(false)
        player.replaceCurrentItem(with: nil)
        removeFromSuperview()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}
