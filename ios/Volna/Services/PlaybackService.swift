import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum PlaybackState: Equatable { case idle, preparing, buffering, playing, paused, ended, failed }

@MainActor final class PlaybackService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var state: PlaybackState = .idle
    let clock = PlaybackClock()
    var position: Double {
        get { clock.position }
        set { clock.position = newValue }
    }
    @Published private(set) var duration: Double = 0
    @Published private(set) var queue = PlaybackQueue()
    @Published private(set) var preview = false
    @Published private(set) var isWave = false
    @Published private(set) var waveLoading = false
    @Published private(set) var moments: [TrackMoment] = []
    @Published private(set) var hasSavedManualQueue = false
    @Published private(set) var canUseLocalFeatures = false
    @Published var errorMessage: String?
    private let player = AVPlayer()
    private let api: YandexAPI
    private let preferences: AppPreferences
    private let streamProvider: ((Track) async throws -> StreamDescriptor)?
    private let localStore: LocalPlaybackStore
    private var localScope: String?
    private var checkpointTime: TimeInterval = 0
    private var clockReady = false
    @Published private(set) var sleepDeadline: Date?
    private var sleepTask: Task<Void, Never>?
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
    private var radioSession: String?
    private var radioSeeds = ["user:onyourwave"]
    private var radioBatches: [String: String] = [:]
    private var radioGeneration = UUID()
    private var radioTask: Task<Void, Never>?
    private var feedbackTail: Task<Void, Never>?
    private var advanceAfterRefill = false
    private var reportedStart = false
    private var listenedSeconds = 0.0
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var temporaryAudio: URL?
    var isPlaybackRequested: Bool { wantsToPlay }
    var isPlaying: Bool { state == .playing || state == .buffering }
    var busy: Bool { state == .preparing || state == .buffering }

    init(api: YandexAPI, preferences: AppPreferences? = nil, streamProvider: ((Track) async throws -> StreamDescriptor)? = nil,
         localStore: LocalPlaybackStore = LocalPlaybackStore()) {
        self.api = api
        self.preferences = preferences ?? AppPreferences()
        self.streamProvider = streamProvider
        self.localStore = localStore
        player.automaticallyWaitsToMinimizeStalling = true
        tick = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.clockReady, self.player.currentItem != nil, time.seconds.isFinite else { return }
                let activeTime = self.player.currentTime().seconds
                guard activeTime.isFinite else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.player.rate > 0 { self.listenedSeconds += min(1, max(0, now - self.lastTick)) }
                self.lastTick = now
                self.position = max(0, activeTime)
                if let length = self.player.currentItem?.duration.seconds, length.isFinite, length > 0, abs(length - self.duration) > 0.1 {
                    self.duration = length; self.updateNowPlaying()
                }
                if self.player.rate > 0 { self.checkpoint() }
            }
        }
        playerObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.track != nil, self.state != .failed, self.state != .ended else { return }
                switch self.player.timeControlStatus {
                case .playing:
                    self.state = .playing
                    if !self.reportedStart {
                        self.reportedStart = true
                        self.reportRadio("trackStarted", song: self.track)
                        self.refillWaveIfNeeded()
                    }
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

    func setLocalScope(_ scope: String?, restore: Bool = true) {
        if localScope != scope && (track != nil || isWave) { stop() }
        localScope = scope; canUseLocalFeatures = scope != nil; checkpointTime = 0
        moments = scope.map { localStore.moments(scope: $0) } ?? []
        hasSavedManualQueue = scope.flatMap { localStore.queue(scope: $0) } != nil
        if restore { restoreManualQueue() }
    }

    func restoreManualQueue() {
        guard let localScope, let snapshot = localStore.queue(scope: localScope) else { return }
        var restored = PlaybackQueue()
        guard restored.restore(snapshot), let song = restored.current else { return }
        stop(clearSleepTimer: false)
        queue = restored; track = song
        position = snapshot.position.isFinite ? min(max(0, snapshot.position), song.duration > 0 ? song.duration : 86_400) : 0
        duration = song.duration; state = .paused; wantsToPlay = false
        // Never start a stream or activate the audio session during a restore.
        updateNowPlaying(); updateCommandAvailability()
    }

    func playNext(_ song: Track) {
        guard canUseLocalFeatures, !isWave else { return }
        let empty = queue.current == nil
        queue.insertNext(song)
        if empty { track = song; duration = song.duration; position = 0; state = .paused; updateNowPlaying(); updateCommandAvailability() }
        checkpoint(force: true)
    }

    func removeUpcoming(_ offsets: IndexSet) {
        guard canUseLocalFeatures, !isWave else { return }
        queue.removeUpcoming(at: offsets); checkpoint(force: true)
    }

    func moveUpcoming(_ offsets: IndexSet, to destination: Int) {
        guard canUseLocalFeatures, !isWave else { return }
        queue.moveUpcoming(from: offsets, to: destination); checkpoint(force: true)
    }

    func saveMoment(name: String, trackID: String, position: Double) {
        guard let localScope, let track, track.playbackID == trackID, let moment = TrackMoment(track: track, position: position, name: name) else { return }
        moments.insert(moment, at: 0)
        if moments.count > 250 { moments.removeLast(moments.count - 250) }
        localStore.saveMoments(moments, scope: localScope)
    }

    func renameMoment(_ id: UUID, to value: String) {
        let name = TrackMoment.cleanName(value)
        guard let localScope, !name.isEmpty, let row = moments.firstIndex(where: { $0.id == id }) else { return }
        moments[row].name = name; localStore.saveMoments(moments, scope: localScope)
    }

    func deleteMoments(_ ids: Set<UUID>) {
        guard let localScope, !ids.isEmpty else { return }
        moments.removeAll { ids.contains($0.id) }; localStore.saveMoments(moments, scope: localScope)
    }

    func playMoment(_ id: UUID) {
        guard canUseLocalFeatures, let moment = moments.first(where: { $0.id == id }) else { return }
        if track?.playbackID == moment.track.playbackID, player.currentItem != nil, clockReady, state != .failed, state != .ended {
            seek(to: moment.position)
            if !isPlaying { toggle() }
            return
        }
        if queue.current?.playbackID != moment.track.playbackID {
            if isWave {
                reportRadio("skip", song: track, played: listenedSeconds)
                clearRadio(); queue.replace([moment.track])
            }
            else if let selected = queue.entries.firstIndex(where: { $0.track.playbackID == moment.track.playbackID }) { _ = queue.select(selected) }
            else {
                let hasCurrent = queue.current != nil
                queue.insertNext(moment.track)
                if hasCurrent { _ = queue.next() }
            }
        }
        prepareCurrent(resumeAt: moment.position)
    }

    private func checkpoint(force: Bool = false) {
        guard let localScope, !isWave else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - checkpointTime >= 8, let snapshot = queue.snapshot(at: state == .ended ? 0 : position) else { return }
        checkpointTime = now
        localStore.saveQueue(snapshot, scope: localScope)
        if !hasSavedManualQueue { hasSavedManualQueue = true }
    }
    func play(_ tracks: [Track], at index: Int = 0) {
        guard !tracks.isEmpty else { return }
        reportRadio("skip", song: track, played: listenedSeconds)
        clearRadio()
        queue.replace(tracks, startingAt: index)
        prepareCurrent()
    }
    func select(_ index: Int) {
        guard queue.tracks.indices.contains(index) else { return }
        reportRadio("skip", song: track, played: listenedSeconds)
        if queue.select(index) != nil { prepareCurrent(); refillWaveIfNeeded() }
    }
    func next(automatic: Bool = false) {
        guard !advanceAfterRefill else { return }
        reportRadio(automatic ? "trackFinished" : "skip", song: track, played: listenedSeconds)
        if automatic, !preferences.settings.autoAdvance, queue.repeatMode != .one {
            player.pause(); wantsToPlay = false; state = .ended; updateNowPlaying(); checkpoint(force: true); return
        }
        guard queue.next(automatic: automatic) != nil else {
            if isWave {
                advanceAfterRefill = true
                player.pause(); state = .buffering
                refillWaveIfNeeded(force: true)
                return
            }
            if automatic { player.pause(); state = .ended; updateNowPlaying(); checkpoint(force: true) }
            return
        }
        prepareCurrent(); refillWaveIfNeeded()
    }
    func previous(restartCurrent: Bool = true) {
        if restartCurrent, position > 3 { seek(to: 0); return }
        reportRadio("skip", song: track, played: listenedSeconds)
        if queue.previous() != nil { prepareCurrent() }
    }
    func swipe(_ intent: TrackSwipe) {
        let resume = wantsToPlay && state != .ended
        switch intent {
        case .next:
            next()
            if !resume { pause() }
            return
        case .previous:
            guard queue.index > 0 || queue.repeatMode == .all else { return }
            guard queue.previous() != nil else { return }
        }
        reportRadio("skip", song: track, played: listenedSeconds)
        prepareCurrent()
        if !resume { pause() }
    }
    func toggle() {
        if isPlaying || state == .preparing { pause() }
        else if state == .failed { retryCurrent() }
        else if track != nil, player.currentItem == nil { prepareCurrent(resumeAt: position) }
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
    func pause() { wantsToPlay = false; resumeAfterInterruption = false; player.pause(); state = .paused; updateNowPlaying(); checkpoint(force: true) }
    func presentationPosition() -> Double {
        guard clockReady, player.currentItem != nil else { return position }
        let time = player.currentTime().seconds
        return time.isFinite ? max(0, time) : position
    }
    func seek(to value: Double) {
        guard value.isFinite, duration.isFinite, duration > 0, track != nil else { return }
        guard state != .preparing else { return }
        let target = min(max(0, value), duration)
        position = target
        checkpoint(force: true)
        guard player.currentItem != nil else { updateNowPlaying(); return }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
    }
    func toggleShuffle() { guard !isWave else { return }; queue.toggleShuffle(); checkpoint(force: true) }
    func cycleRepeat() {
        guard !isWave else { return }
        switch queue.repeatMode { case .off: queue.repeatMode = .all; case .all: queue.repeatMode = .one; case .one: queue.repeatMode = .off }
        checkpoint(force: true)
    }
    func stop(clearSleepTimer: Bool = true) {
        checkpoint(force: true); clockReady = false
        if clearSleepTimer { setSleepTimer(minutes: nil) }
        reportRadio("skip", song: track, played: listenedSeconds)
        clearRadio()
        preparation?.cancel(); artworkTask?.cancel(); requestID = UUID()
        player.pause(); player.replaceCurrentItem(with: nil)
        clearTemporaryAudio()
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
        clockReady = false
        preparation?.cancel(); artworkTask?.cancel(); clearItemNotifications(); itemObservation = nil
        player.pause(); player.replaceCurrentItem(with: nil)
        clearTemporaryAudio()
        requestID = UUID(); let expected = requestID
        track = song; position = resumeAt; duration = song.duration; preview = false; state = .preparing; errorMessage = nil
        wantsToPlay = true
        if !recovering { reportedStart = false; listenedSeconds = 0 }
        lastTick = ProcessInfo.processInfo.systemUptime
        if !recovering { recoveryCount = 0 }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateNowPlaying(); updateCommandAvailability()
        checkpoint(force: true)
        preparation = Task { [weak self] in
            guard let self else { return }
            let background = UIApplication.shared.beginBackgroundTask(withName: "VOLNA audio") { [weak self] in
                Task { @MainActor in
                    guard let self, expected == self.requestID else { return }
                    self.preparation?.cancel()
                    self.fail("Подготовка аудио заняла слишком долго. Нажми play, чтобы повторить.")
                }
            }
            defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
            do {
                let stream: StreamDescriptor
                if let streamProvider { stream = try await streamProvider(song) }
                else if song.id.value.hasPrefix("demo-") {
                    guard let url = Bundle.main.url(forResource: "volna-demo", withExtension: "wav") else { throw MusicError.unavailable }
                    stream = StreamDescriptor(url: url, preview: false, bitrate: 0)
                } else { stream = try await api.stream(for: song) }
                var installedStream = false
                defer {
                    if stream.temporary, !installedStream || Task.isCancelled || expected != requestID { try? FileManager.default.removeItem(at: stream.url) }
                }
                try Task.checkCancellation()
                guard expected == requestID else { return }
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                preview = stream.preview
                temporaryAudio = stream.temporary ? stream.url : nil
                let item = AVPlayerItem(url: stream.url)
                item.preferredForwardBufferDuration = 2
                itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                    Task { @MainActor in
                        guard let self, expected == self.requestID else { return }
                        if item.status == .failed { self.recover(request: expected) }
                    }
                }
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in guard let self, expected == self.requestID else { return }; self.handleEndOfItem() }
                })
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in guard let self, expected == self.requestID else { return }; self.recover(request: expected) }
                })
                player.replaceCurrentItem(with: item)
                installedStream = true
                if resumeAt > 0 {
                    // A marker from a full rendition must not silently skip a newly restricted preview.
                    let mediaDuration = try? await item.asset.load(.duration)
                    try Task.checkCancellation()
                    guard expected == requestID else { return }
                    let end = (mediaDuration?.seconds).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
                    let target = (end.map { resumeAt >= $0 } ?? preview) ? 0 : resumeAt
                    position = target
                    _ = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                    try Task.checkCancellation()
                    guard expected == requestID else { return }
                }
                clockReady = true
                if wantsToPlay { player.playImmediately(atRate: 1) } else { state = .paused }
                checkpoint(force: true)
                loadLockScreenArtwork(song, request: expected)
            } catch is CancellationError {} catch {
                guard expected == requestID else { return }
                fail(error.localizedDescription)
            }
        }
    }

    func startWave(seeds: [String] = ["user:onyourwave"]) {
        let played = Array(queue.tracks.suffix(80).map(\.playbackID))
        stop(clearSleepTimer: false)
        isWave = true; waveLoading = true; radioSeeds = seeds
        let expected = radioGeneration
        radioTask = Task { [weak self] in
            guard let self else { return }
            defer { if expected == radioGeneration { waveLoading = false; radioTask = nil } }
            do {
                var batch = try await api.startWave(seeds: seeds, queue: played)
                try Task.checkCancellation()
                guard expected == radioGeneration else { return }
                guard let session = batch.radioSessionId else { throw MusicError.invalidResponse }
                if batch.tracks.isEmpty {
                    let more = try await api.waveTracks(session: session, queue: played)
                    try Task.checkCancellation()
                    guard expected == radioGeneration else { return }
                    batch = RadioBatch(radioSessionId: session, batchId: more.batchId, sequence: more.sequence, unknownSession: more.unknownSession, terminated: more.terminated)
                }
                guard !batch.tracks.isEmpty else { throw MusicError.unavailable }
                radioSession = session
                rememberBatch(batch)
                queue.replace(batch.tracks)
                queue.repeatMode = .off
                reportRadio("radioStarted")
                prepareCurrent()
            } catch is CancellationError {} catch {
                guard expected == radioGeneration else { return }
                errorMessage = "Моя волна: " + error.localizedDescription
                state = .failed; isWave = false
            }
        }
    }
    func activateWave(seeds: [String]) {
        if !isWave { startWave(seeds: seeds); return }
        if state == .failed {
            if track != nil { retryCurrent() } else { startWave(seeds: seeds) }
            return
        }
        if waveLoading && track == nil { return }
        if state == .preparing || state == .buffering {
            wantsToPlay = true
            if player.currentItem != nil { player.playImmediately(atRate: 1) }
            return
        }
        toggle()
    }
    func retryCurrent() {
        guard track != nil, queue.current != nil else { return }
        advanceAfterRefill = false
        let resume = duration > 0 && position >= duration - 0.5 ? 0 : position
        prepareCurrent(resumeAt: resume)
    }
    func waveLike(_ song: Track, liked: Bool) { reportRadio(liked ? "like" : "unlike", song: song) }
    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel(); sleepTask = nil; sleepDeadline = nil
        guard let minutes, minutes > 0 else { return }
        sleepDeadline = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000) } catch { return }
            guard let self else { return }
            self.pause(); self.sleepDeadline = nil; self.sleepTask = nil
        }
    }
    private func clearRadio() {
        radioGeneration = UUID(); radioTask?.cancel(); radioTask = nil
        radioSession = nil; radioBatches = [:]; advanceAfterRefill = false
        isWave = false; waveLoading = false
    }
    private func rememberBatch(_ batch: RadioBatch) {
        for song in batch.tracks { radioBatches[song.id.value] = batch.batchId }
    }
    private func reportRadio(_ type: String, song: Track? = nil, played: Double? = nil) {
        guard isWave, let session = radioSession else { return }
        if type != "radioStarted", song == nil { return }
        let batch = song.flatMap { radioBatches[$0.id.value] } ?? radioBatches.values.first
        let previous = feedbackTail
        let identity = api.sessionIdentity
        feedbackTail = Task { [api] in
            await previous?.value
            guard api.sessionIdentity == identity else { return }
            try? await api.waveFeedback(session: session, batch: batch, type: type, track: song?.id.value, played: played)
        }
    }
    private func refillWaveIfNeeded(force: Bool = false) {
        guard isWave, let session = radioSession, radioTask == nil,
              force || queue.tracks.count - queue.index <= 3 else { return }
        let expected = radioGeneration
        waveLoading = true
        radioTask = Task { [weak self] in
            guard let self else { return }
            defer { if expected == radioGeneration { waveLoading = false; radioTask = nil } }
            do {
                let known = Array(queue.tracks.suffix(80).map(\.playbackID))
                var batch = try await api.waveTracks(session: session, queue: known)
                try Task.checkCancellation()
                guard expected == radioGeneration else { return }
                if batch.unknownSession == true {
                    batch = try await api.startWave(seeds: radioSeeds, queue: known)
                    try Task.checkCancellation()
                    guard expected == radioGeneration, let newSession = batch.radioSessionId else { throw MusicError.unavailable }
                    radioSession = newSession
                    rememberBatch(batch); reportRadio("radioStarted")
                }
                let count = queue.tracks.count
                rememberBatch(batch); queue.append(batch.tracks)
                guard queue.tracks.count > count else { throw MusicError.unavailable }
                errorMessage = nil
                if advanceAfterRefill {
                    advanceAfterRefill = false
                    let resume = wantsToPlay
                    if queue.next() != nil { prepareCurrent(); if !resume { pause() } }
                }
                updateCommandAvailability()
            } catch is CancellationError {} catch {
                guard expected == radioGeneration else { return }
                errorMessage = "Не удалось продолжить волну: " + error.localizedDescription
                if advanceAfterRefill { advanceAfterRefill = false; player.pause(); state = .failed }
            }
        }
    }
    // A preview or truncated response is not a completed song. Keep the queue position.
    func handleEndOfItem() {
        guard let song = track, state != .failed, state != .ended else { return }
        let actualDuration = player.currentItem?.duration.seconds ?? duration
        switch PlaybackCompletionPolicy.result(expected: song.duration, actual: actualDuration, preview: preview) {
        case .complete: next(automatic: true)
        case .preview:
            fail("Доступен только фрагмент. Трек оставлен в плеере — можно повторить или переключить вручную.")
        case .truncated:
            recover(request: requestID)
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
    private func fail(_ message: String) { player.pause(); wantsToPlay = false; state = .failed; errorMessage = message; updateNowPlaying() }
    private func clearItemNotifications() { itemNotifications.forEach(NotificationCenter.default.removeObserver); itemNotifications.removeAll() }
    private func clearTemporaryAudio() {
        if let temporaryAudio { try? FileManager.default.removeItem(at: temporaryAudio) }
        temporaryAudio = nil
    }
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
        notifications.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.checkpoint(force: true) }
        })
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
