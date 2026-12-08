import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum PlaybackState: Equatable { case idle, preparing, buffering, playing, paused, ended, failed }

@MainActor final class PlaybackService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var state: PlaybackState = .idle
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var queue = PlaybackQueue()
    @Published private(set) var preview = false
    @Published var errorMessage: String?
    private let player = AVPlayer()
    private let api: YandexAPI
    private var preparation: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var tick: Any?
    private var playerObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var notifications: [NSObjectProtocol] = []
    private var itemNotifications: [NSObjectProtocol] = []
    private var commands: [(MPRemoteCommand, Any)] = []
    private var resumeAfterInterruption = false
    private var requestID = UUID()
    private var wantsToPlay = false
    private var recoveryCount = 0
    var isPlaying: Bool { state == .playing || state == .buffering }
    var busy: Bool { state == .preparing || state == .buffering }

    init(api: YandexAPI) {
        self.api = api
        player.automaticallyWaitsToMinimizeStalling = true
        tick = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, time.seconds.isFinite else { return }
                self.position = max(0, time.seconds)
                if let length = self.player.currentItem?.duration.seconds, length.isFinite, length > 0, abs(length - self.duration) > 0.1 {
                    self.duration = length; self.updateNowPlaying()
                }
            }
        }
        playerObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.track != nil, self.state != .failed, self.state != .ended else { return }
                switch self.player.timeControlStatus {
                case .playing: self.state = .playing
                case .waitingToPlayAtSpecifiedRate: self.state = .buffering
                case .paused: if self.state != .preparing { self.state = .paused }
                @unknown default: break
                }
                self.updateNowPlaying()
            }
        }
        configureAudioNotifications()
        configureCommands()
        updateCommandAvailability()
    }
    func play(_ tracks: [Track], at index: Int = 0) {
        guard !tracks.isEmpty else { return }
        queue.replace(tracks, startingAt: index)
        prepareCurrent()
    }
    func select(_ index: Int) { if queue.select(index) != nil { prepareCurrent() } }
    func next(automatic: Bool = false) {
        guard queue.next(automatic: automatic) != nil else {
            if automatic { player.pause(); state = .ended; updateNowPlaying() }
            return
        }
        prepareCurrent()
    }
    func previous(restartCurrent: Bool = true) {
        if restartCurrent, position > 3 { seek(to: 0); return }
        if queue.previous() != nil { prepareCurrent() }
    }
    func swipe(_ intent: TrackSwipe) {
        let resume = wantsToPlay && state != .ended
        switch intent {
        case .next: guard queue.next() != nil else { return }
        case .previous:
            guard queue.index > 0 || queue.repeatMode == .all else { return }
            guard queue.previous() != nil else { return }
        }
        prepareCurrent()
        if !resume { pause() }
    }
    func toggle() {
        if isPlaying || state == .preparing { pause() }
        else if state == .failed { prepareCurrent(resumeAt: position) }
        else if track != nil {
            do {
                wantsToPlay = true
                try AVAudioSession.sharedInstance().setActive(true)
                if state == .ended { seek(to: 0) }
                state = .buffering
                player.play()
            } catch { fail("Не удалось включить аудио на iPhone.") }
        }
    }
    func pause() { wantsToPlay = false; resumeAfterInterruption = false; player.pause(); state = .paused; updateNowPlaying() }
    func seek(to value: Double) {
        guard value.isFinite, duration.isFinite, duration > 0, player.currentItem != nil else { return }
        let target = min(max(0, value), duration)
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
    }
    func toggleShuffle() { queue.toggleShuffle() }
    func cycleRepeat() {
        switch queue.repeatMode { case .off: queue.repeatMode = .all; case .all: queue.repeatMode = .one; case .one: queue.repeatMode = .off }
    }
    func stop() {
        preparation?.cancel(); artworkTask?.cancel(); requestID = UUID()
        player.pause(); player.replaceCurrentItem(with: nil)
        track = nil; position = 0; duration = 0; state = .idle; preview = false
        queue.replace([]); errorMessage = nil; resumeAfterInterruption = false
        wantsToPlay = false
        clearItemNotifications(); itemObservation = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateCommandAvailability()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func prepareCurrent(resumeAt: Double = 0, recovering: Bool = false) {
        guard let song = queue.current else { return }
        preparation?.cancel(); artworkTask?.cancel(); clearItemNotifications(); itemObservation = nil
        player.pause(); player.replaceCurrentItem(with: nil)
        requestID = UUID(); let expected = requestID
        track = song; position = resumeAt; duration = song.duration; preview = false; state = .preparing; errorMessage = nil
        wantsToPlay = true
        if !recovering { recoveryCount = 0 }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateNowPlaying(); updateCommandAvailability()
        preparation = Task { [weak self] in
            guard let self else { return }
            do {
                let stream: StreamDescriptor
                if song.id.value.hasPrefix("demo-") {
                    guard let url = Bundle.main.url(forResource: "volna-demo", withExtension: "wav") else { throw MusicError.unavailable }
                    stream = StreamDescriptor(url: url, preview: false, bitrate: 0)
                } else { stream = try await api.stream(for: song) }
                try Task.checkCancellation()
                guard expected == requestID else { return }
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                preview = stream.preview
                let item = AVPlayerItem(url: stream.url)
                itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                    Task { @MainActor in
                        guard let self, expected == self.requestID else { return }
                        if item.status == .failed { self.recover(request: expected) }
                    }
                }
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in guard let self, expected == self.requestID else { return }; self.next(automatic: true) }
                })
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in guard let self, expected == self.requestID else { return }; self.recover(request: expected) }
                })
                player.replaceCurrentItem(with: item)
                if resumeAt > 0 {
                    _ = await player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
                    try Task.checkCancellation()
                    guard expected == requestID else { return }
                }
                if wantsToPlay { player.play() } else { state = .paused }
                loadLockScreenArtwork(song, request: expected)
            } catch is CancellationError {} catch {
                guard expected == requestID else { return }
                fail(error.localizedDescription)
            }
        }
    }
    private func recover(request: UUID) {
        guard request == requestID else { return }
        guard wantsToPlay, recoveryCount < 1 else {
            fail("Воспроизведение прервалось. Нажми play, чтобы попробовать снова."); return
        }
        recoveryCount += 1
        prepareCurrent(resumeAt: position, recovering: true)
    }
    private func fail(_ message: String) { player.pause(); state = .failed; errorMessage = message; updateNowPlaying() }
    private func clearItemNotifications() { itemNotifications.forEach(NotificationCenter.default.removeObserver); itemNotifications.removeAll() }
    private func updateNowPlaying() {
        guard let track else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.artistName
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = state == .playing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func loadLockScreenArtwork(_ song: Track, request: UUID) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = nil
        guard let url = song.artworkURL else { return }
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled, let picture = UIImage(data: data), let self, self.requestID == request else { return }
            let artwork = MPMediaItemArtwork(boundsSize: picture.size) { _ in picture }
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
        }
    }
    private func configureAudioNotifications() {
        notifications.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in
                guard let self, let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                if type == .began {
                    self.resumeAfterInterruption = self.isPlaying || self.state == .preparing
                    self.wantsToPlay = false
                    self.player.pause(); self.state = .paused; self.updateNowPlaying()
                } else {
                    let shouldResume = self.resumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                    self.resumeAfterInterruption = false
                    if shouldResume { self.toggle() }
                }
            }
        })
        notifications.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { Task { @MainActor in self?.pause() } }
        })
    }
    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()
        commands.append((center.playCommand, center.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.toggle() } }; return .success }))
        commands.append((center.pauseCommand, center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }))
        commands.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }))
        commands.append((center.nextTrackCommand, center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }))
        commands.append((center.previousTrackCommand, center.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }))
        commands.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }; return .success
        }))
    }
    private func updateCommandAvailability() {
        commands.forEach { $0.0.isEnabled = track != nil }
    }
}
