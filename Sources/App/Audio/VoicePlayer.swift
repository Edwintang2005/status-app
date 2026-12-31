import AVFoundation
import MediaPlayer
import Observation
import os

/// Plays one voice memo at a time. Owned per screen rather than globally, so
/// dismissing a screen stops its audio; `play(_:)` with a new file takes over.
/// Leaving the app doesn't: it plays on (the `audio` background mode), with the
/// Lock Screen's controls.
@MainActor
@Observable
final class VoicePlayer {
    /// Which file is loaded, so a list of memos can ask "is it me playing?".
    private(set) var currentURL: URL?
    private(set) var isPlaying = false
    /// `0...1` through the file. Drives the progress fill under the waveform.
    private(set) var progress: Double = 0
    /// Seconds played so far, for the counter next to the waveform.
    private(set) var elapsed: TimeInterval = 0

    @ObservationIgnored private var player: AVAudioPlayer?
    /// The loaded file's moment, for its caption; a draft in the composer has none.
    @ObservationIgnored private var memo: Moment?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// Paused by a call or a spoken direction rather than by hand, so it may pick up after.
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private let log = Logger(subsystem: AppConfig.appGroupID,
                                                 category: "VoicePlayer")

    /// Most recently started instance — used to stop another screen's player
    /// so two memos never talk over each other.
    private static weak var active: VoicePlayer?

    /// Held so `deinit` can unregister them — unremoved block observers
    /// accumulate for the life of the process. Unsafe only for `deinit`, which
    /// runs after the last reference is gone.
    @ObservationIgnored nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init() {
        // A call or unplugged AirPods stops `AVAudioPlayer` underneath us;
        // without these the ticker mistakes that for end-of-file and loses the place.
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init) == .began
            let mayResume = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init)?.contains(.shouldResume) == true
            MainActor.assumeIsolated {
                guard let self else { return }
                if began {
                    if self.isPlaying { self.holdForInterruption() }
                } else if self.interrupted {
                    self.interrupted = false
                    if mayResume, let player = self.player { self.resume(player) }
                }
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated {
                // Headphones unplugged: hold the place, don't blast the speaker.
                // Even if the tick got there first and took it for an interruption.
                guard let self, reason == .oldDeviceUnavailable,
                      self.isPlaying || self.interrupted else { return }
                self.pause()
            }
        })
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func isPlaying(_ url: URL) -> Bool { isPlaying && currentURL == url }

    /// Starts `url`, or resumes it if it's already the loaded file.
    func play(_ url: URL, memo: Moment? = nil) {
        // One memo at a time, across the whole app.
        if let other = Self.active, other !== self { other.stop() }
        Self.active = self

        if currentURL == url, let player {
            resume(player)
            return
        }

        stop()
        do {
            // `.playback` so a memo is audible with the ringer switched off.
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            // Held before `play()`, so a refusal releases the session through `stop()`.
            self.player = player
            guard player.play() else {
                log.error("Couldn't start \(url.lastPathComponent)")
                stop()
                return
            }
            currentURL = url
            self.memo = memo
            isPlaying = true
            progress = 0
            elapsed = 0
            startTicking()
            showNowPlaying()
        } catch {
            log.error("Couldn't play \(url.lastPathComponent): \(error.localizedDescription)")
            // No player took the session, so `stop()` wouldn't release it — and
            // a scrub retries this on every drag sample.
            try? AVAudioSession.sharedInstance().setActive(false,
                                                           options: .notifyOthersOnDeactivation)
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        interrupted = false
        ticker?.cancel()
        ticker = nil
        showNowPlaying()
    }

    private func holdForInterruption() {
        pause()
        interrupted = true
    }

    func toggle(_ url: URL, memo: Moment? = nil) {
        isPlaying(url) ? pause() : play(url, memo: memo)
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        // Only the player that loaded audio may release the session: an idle
        // one (the gallery opening over Home's memo) silenced the other
        // player mid-file, which never learns of it and still shows playing.
        let ownedSession = player != nil
        player?.stop()
        player = nil
        currentURL = nil
        memo = nil
        isPlaying = false
        interrupted = false
        progress = 0
        elapsed = 0
        if ownedSession {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            try? AVAudioSession.sharedInstance().setActive(false,
                                                           options: .notifyOthersOnDeactivation)
        }
    }

    /// Stops whichever memo is playing anywhere — before something else
    /// (a recording) takes the audio session over.
    static func stopActive() {
        active?.stop()
    }

    private func resume(_ player: AVAudioPlayer) {
        // The session may have been deactivated underneath us (a call, another
        // player's stop); without re-activating, `play()` silently returns false.
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            log.error("Couldn't reactivate audio session: \(error.localizedDescription)")
        }
        guard player.play() else {
            // Reset so the next tap goes through the full load path.
            log.error("Resume failed; resetting player.")
            stop()
            return
        }
        isPlaying = true
        interrupted = false
        startTicking()
        showNowPlaying()
    }

    // MARK: - Lock Screen and Control Centre

    /// The caption over their latest picture: the photo widget's, so one taken off
    /// it stays off here too.
    private func showNowPlaying() {
        guard let player else { return }
        _ = Self.remoteCommands
        let store = SharedStore.shared
        let caption = memo?.displayCaption(filterEnabled: store.contentFilterEnabled)
        let picture = store.snapshot.latestPartnerVisualMoment.flatMap { MomentStore.shared.thumbnail(for: $0.id) }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: caption ?? String(localized: "Voice memo"),
            MPMediaItemPropertyArtist: AppConfig.appName,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        info[MPMediaItemPropertyArtwork] = picture.map(Self.artwork) ?? Self.logo
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// MediaPlayer asks for the image off the main thread.
    private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    /// For when there's no picture. On the icon's cream: it's wider than square, and clear behind.
    private static let logo: MPMediaItemArtwork? = UIImage(named: "Logo").map { logo in
        let square = CGRect(x: 0, y: 0, width: 600, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return artwork(UIGraphicsImageRenderer(size: square.size, format: format).image { context in
            UIColor(Theme.cream).setFill()
            context.fill(square)
            let height = 500 * logo.size.height / logo.size.width
            logo.draw(in: CGRect(x: 50, y: (600 - height) / 2, width: 500, height: height))
        })
    }

    /// Registered once, for whichever player is active.
    private static let remoteCommands: Void = {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { @Sendable _ in onActive { $0.play($1) } }
        center.pauseCommand.addTarget { @Sendable _ in onActive { player, _ in player.pause() } }
        center.togglePlayPauseCommand.addTarget { @Sendable _ in onActive { $0.toggle($1) } }
        center.changePlaybackPositionCommand.addTarget { @Sendable event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            return onActive { player, url in
                guard let duration = player.player?.duration, duration > 0 else { return }
                player.seek(url, to: time / duration)
            }
        }
    }()

    /// MediaPlayer doesn't promise the main thread.
    private nonisolated static func onActive(
        _ act: @escaping @MainActor @Sendable (VoicePlayer, URL) -> Void
    ) -> MPRemoteCommandHandlerStatus {
        Task { @MainActor in
            guard let active, let url = active.currentURL else { return }
            act(active, url)
        }
        return .success
    }

    /// Jumps to `fraction` (0...1) of the file — the scrub gesture on a
    /// waveform. Loads and starts `url` if it isn't the current file, so
    /// scrubbing an idle memo begins playback from that point.
    func seek(_ url: URL, to fraction: Double, memo: Moment? = nil) {
        // Ran out since the last tick: settle it as the tick would, or the new
        // head reads there as an interruption and a playing memo pauses.
        if let player, isPlaying, !player.isPlaying, !Self.isMidFile(player) { stop() }
        if currentURL != url || player == nil {
            play(url, memo: memo)
        }
        guard currentURL == url, let player else { return }
        let clamped = max(0, min(fraction, 1))
        // Never place the head exactly at the end — AVAudioPlayer reads that as done.
        let target = min(clamped * player.duration, max(0, player.duration - 0.05))
        player.currentTime = target
        elapsed = target
        progress = player.duration > 0 ? target / player.duration : 0
        // Only the head: a drag lands here on every sample.
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] = target
    }

    /// The ticker and `seek` must read a stopped player the same way.
    private static func isMidFile(_ player: AVAudioPlayer) -> Bool {
        player.currentTime > 0.05 && player.currentTime < player.duration - 0.1
    }

    /// Polled rather than delegate-driven: the same tick has to advance the
    /// progress fill anyway, so it may as well notice the end of the file.
    private func startTicking() {
        // A resume while the model still says playing (a double-tapped play) would orphan the old one.
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.05))
                guard let self, let player = self.player else { return }
                self.elapsed = player.currentTime
                self.progress = player.duration > 0
                    ? min(1, player.currentTime / player.duration)
                    : 0
                if !player.isPlaying {
                    // `pause()` cancels this task but may land past the check;
                    // without this guard a pause reads as end-of-file.
                    guard self.isPlaying else { return }
                    // Stopped mid-file = an interruption whose notification
                    // hasn't landed yet; hold the place. (A genuine end rewinds to 0.)
                    if Self.isMidFile(player) {
                        self.holdForInterruption()
                        return
                    }
                    // Reached the end: let go entirely — a loaded-but-idle
                    // player keeps waveforms drawn as zero-percent-played.
                    self.stop()
                    return
                }
            }
        }
    }
}
