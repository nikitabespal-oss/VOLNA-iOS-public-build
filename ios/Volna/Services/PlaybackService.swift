import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum PlaybackState: Equatable { case idle, preparing, buffering, playing, paused, ended, failed }

private enum PlaybackPreparation: Equatable {
    case selection, resume, manualRetry, automaticRetry, compatibleFormat
}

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
    @Published private(set) var playbackDiagnostic: String?
    @Published private(set) var offersImmediateRetry = true
    private let player = AVPlayer()
    private let api: YandexAPI
    private let preferences: AppPreferences
    private let streamProvider: ((Track) async throws -> StreamDescriptor)?
    private let compatibleProvider: ((Track, PlaybackStreamIdentity) async throws -> StreamDescriptor)?
    private let inspectReadyStream: ((PlaybackStreamIdentity?) -> Error?)?
    private let localStore: LocalPlaybackStore
    private var localScope: String?
    private var checkpointTime: TimeInterval = 0
    private var clockReady = false
    @Published private(set) var sleepDeadline: Date?
    private var sleepTask: Task<Void, Never>?
    private var preparation: Task<Void, Never>?
    private var itemReadiness: Task<Void, Never>?
    private var startupWatchdog: Task<Void, Never>?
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
    private var retryBudget = PlaybackRetryBudget()
    private var activeStreamIdentity: PlaybackStreamIdentity?
    private var rejectedStreamIdentity: PlaybackStreamIdentity?
    private var rejectedStreamCode: String?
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
    var loadingPlaybackLabel: String? {
        guard busy else { return nil }
        if advanceAfterRefill { return "Загружаем продолжение Волны…" }
        if retryBudget.recovery == .alternativeFormat { return "Пробуем другой формат…" }
        if retryBudget.hasRetried { return "Обновляем поток…" }
        return state == .preparing ? "Подключаем поток…" : "Загружаем аудио…"
    }

    init(api: YandexAPI, preferences: AppPreferences? = nil, streamProvider: ((Track) async throws -> StreamDescriptor)? = nil,
         compatibleProvider: ((Track, PlaybackStreamIdentity) async throws -> StreamDescriptor)? = nil,
         inspectReadyStream: ((PlaybackStreamIdentity?) -> Error?)? = nil,
         localStore: LocalPlaybackStore = LocalPlaybackStore()) {
        self.api = api
        self.preferences = preferences ?? AppPreferences()
        self.streamProvider = streamProvider
        self.compatibleProvider = compatibleProvider
        self.inspectReadyStream = inspectReadyStream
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
                guard let self, self.track != nil, self.clockReady, !self.advanceAfterRefill,
                      self.player.currentItem?.status == .readyToPlay, self.state != .failed, self.state != .ended else { return }
                guard self.wantsToPlay else { return }
                switch self.player.timeControlStatus {
                case .playing:
                    self.startupWatchdog?.cancel(); self.startupWatchdog = nil
                    self.state = .playing
                    if !self.reportedStart {
                        self.reportedStart = true
                        self.reportRadio("trackStarted", song: self.track)
                        self.refillWaveIfNeeded()
                    }
                case .waitingToPlayAtSpecifiedRate: self.state = .buffering
                // Item replacement and seeking also report paused; neither cancels Play intent.
                case .paused: break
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
        advance(automatic: automatic, autoplay: true)
    }
    private func advance(automatic: Bool = false, autoplay: Bool) {
        guard !advanceAfterRefill else { return }
        reportRadio(automatic ? "trackFinished" : "skip", song: track, played: listenedSeconds)
        if automatic, !preferences.settings.autoAdvance, queue.repeatMode != .one {
            player.pause(); wantsToPlay = false; state = .ended; updateNowPlaying(); checkpoint(force: true); return
        }
        guard queue.next(automatic: automatic) != nil else {
            if isWave {
                advanceAfterRefill = true
                player.pause(); wantsToPlay = autoplay; state = autoplay ? .buffering : .paused
                refillWaveIfNeeded(force: true)
                return
            }
            if automatic { player.pause(); wantsToPlay = false; state = .ended; updateNowPlaying(); checkpoint(force: true) }
            return
        }
        prepareCurrent(autoplay: autoplay); refillWaveIfNeeded()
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
            advance(autoplay: resume)
            return
        case .previous:
            guard queue.index > 0 || queue.repeatMode == .all else { return }
            guard queue.previous() != nil else { return }
        }
        reportRadio("skip", song: track, played: listenedSeconds)
        prepareCurrent(autoplay: resume)
    }
    func toggle() {
        if wantsToPlay { pause() } else { requestPlay() }
    }
    private func requestPlay() {
        if wantsToPlay { return }
        if advanceAfterRefill || (isWave && waveLoading && track == nil) {
            wantsToPlay = true; state = .buffering; return
        }
        guard track != nil else { return }
        if state == .failed || state == .ended { retryCurrent(); return }
        guard clockReady, player.currentItem?.status == .readyToPlay else {
            prepareCurrent(resumeAt: position, reason: .resume); return
        }
        wantsToPlay = true
        startReadyItem(request: requestID)
    }
    func pause() {
        wantsToPlay = false; resumeAfterInterruption = false
        startupWatchdog?.cancel(); startupWatchdog = nil
        if !clockReady { cancelAttempt() }
        player.pause()
        if track != nil || isWave { state = .paused; updateNowPlaying(); checkpoint(force: true) }
    }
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
        checkpoint(force: true)
        if clearSleepTimer { setSleepTimer(minutes: nil) }
        reportRadio("skip", song: track, played: listenedSeconds)
        clearRadio()
        cancelAttempt(); artworkTask?.cancel()
        track = nil; position = 0; duration = 0; state = .idle; preview = false
        queue.replace([]); errorMessage = nil; playbackDiagnostic = nil; offersImmediateRetry = true; resumeAfterInterruption = false
        activeStreamIdentity = nil; rejectedStreamIdentity = nil; rejectedStreamCode = nil
        wantsToPlay = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateCommandAvailability()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func cancelAttempt() {
        requestID = UUID(); clockReady = false
        preparation?.cancel(); preparation = nil
        itemReadiness?.cancel(); itemReadiness = nil
        startupWatchdog?.cancel(); startupWatchdog = nil
        clearItemNotifications(); itemObservation = nil
        player.pause(); player.replaceCurrentItem(with: nil)
        clearTemporaryAudio()
    }

    private func prepareCurrent(resumeAt: Double = 0, reason: PlaybackPreparation = .selection, autoplay: Bool = true) {
        guard let song = queue.current else { return }
        cancelAttempt(); artworkTask?.cancel()
        let expected = requestID
        let session = api.sessionIdentity
        if reason == .selection { reportedStart = false; listenedSeconds = 0 }
        if reason != .automaticRetry && reason != .compatibleFormat {
            retryBudget = PlaybackRetryBudget(); rejectedStreamIdentity = nil; rejectedStreamCode = nil
        }
        activeStreamIdentity = nil
        track = song; position = resumeAt; duration = song.duration; preview = false
        wantsToPlay = autoplay; state = autoplay ? .preparing : .paused
        errorMessage = nil; playbackDiagnostic = nil; offersImmediateRetry = true
        lastTick = ProcessInfo.processInfo.systemUptime
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateNowPlaying(); updateCommandAvailability()
        checkpoint(force: true)
        loadLockScreenArtwork(song, request: expected)
        guard autoplay else { return }
        armStartupWatchdog(request: expected, seconds: 26)
        preparation = Task { [weak self] in
            guard let self else { return }
            let background = UIApplication.shared.beginBackgroundTask(withName: "VOLNA audio") { [weak self] in
                Task { @MainActor in
                    guard let self, expected == self.requestID else { return }
                    // The system is ending our background time; do not start a new task here.
                    self.fail("Подготовка аудио прервалась в фоне. Открой VOLNA и повтори запуск.",
                              diagnostic: self.diagnostic(issue: .cancelled, phase: "background-expired"))
                }
            }
            defer {
                if expected == requestID { preparation = nil }
                if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            }
            do {
                if reason == .automaticRetry { try await Task.sleep(nanoseconds: 350_000_000) }
                try Task.checkCancellation()
                guard expected == requestID, session == api.sessionIdentity, wantsToPlay else { return }
                let stream: StreamDescriptor
                if reason == .compatibleFormat {
                    guard let failed = rejectedStreamIdentity else { throw MusicError.noCompatibleStream }
                    if let compatibleProvider { stream = try await compatibleProvider(song, failed) }
                    else { stream = try await api.compatibleStream(for: song, excluding: failed) }
                }
                else if let streamProvider { stream = try await streamProvider(song) }
                else if song.id.value.hasPrefix("demo-") {
                    guard let url = Bundle.main.url(forResource: "volna-demo", withExtension: "wav") else { throw MusicError.unavailable }
                    stream = StreamDescriptor(url: url, preview: false, bitrate: 0)
                } else { stream = try await api.stream(for: song) }
                var installedStream = false
                defer {
                    if stream.temporary, !installedStream { try? FileManager.default.removeItem(at: stream.url) }
                }
                try Task.checkCancellation()
                guard expected == requestID, session == api.sessionIdentity, wantsToPlay else { return }
                if reason == .compatibleFormat, let failed = rejectedStreamIdentity {
                    guard !stream.temporary, stream.identity?.isAlternative(to: failed) == true else { throw MusicError.noCompatibleStream }
                }
                activeStreamIdentity = stream.identity
                preview = stream.preview
                temporaryAudio = stream.temporary ? stream.url : nil
                let item: AVPlayerItem
                if !stream.temporary, stream.url.scheme?.lowercased() == "https",
                   let mime = stream.identity?.format.mimeHint(pathExtension: stream.url.pathExtension) {
                    // This is an Apple parser hint, not an HTTP header, byte conversion or auth change.
                    item = AVPlayerItem(asset: AVURLAsset(url: stream.url, options: [AVURLAssetOverrideMIMETypeKey: mime]))
                } else {
                    item = AVPlayerItem(url: stream.url)
                }
                itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    Task { @MainActor in
                        self?.observeCurrentItem(item, request: expected, resumeAt: resumeAt)
                    }
                }
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, expected == self.requestID, self.clockReady, self.player.currentItem === item else { return }
                        self.handleEndOfItem()
                    }
                })
                itemNotifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
                    let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                    Task { @MainActor in
                        guard let self, expected == self.requestID, self.player.currentItem === item else { return }
                        self.handleItemIssue(error ?? item.error, item: item, request: expected)
                    }
                })
                player.replaceCurrentItem(with: item)
                installedStream = true
                armStartupWatchdog(request: expected, seconds: 16)
                observeCurrentItem(item, request: expected, resumeAt: resumeAt)
            } catch is CancellationError {} catch {
                guard !Task.isCancelled, expected == requestID, session == api.sessionIdentity else { return }
                handleIssue(classify(error), request: expected, phase: reason == .compatibleFormat ? "compatible-resolver" : "resolver", code: diagnosticCode(error))
            }
        }
    }

    private func observeCurrentItem(_ item: AVPlayerItem, request: UUID, resumeAt: Double) {
        guard request == requestID, player.currentItem === item, wantsToPlay else { return }
        switch item.status {
        case .failed:
            handleItemIssue(item.error, item: item, request: request)
        case .readyToPlay:
            guard !clockReady, itemReadiness == nil else { return }
            if let error = inspectReadyStream?(activeStreamIdentity) {
                handleItemIssue(error, item: item, request: request); return
            }
            itemReadiness = Task { [weak self] in
                guard let self else { return }
                defer { if request == requestID { itemReadiness = nil } }
                guard !Task.isCancelled, request == requestID, player.currentItem === item, wantsToPlay else { return }
                if resumeAt > 0 {
                    // A marker from a full rendition must not silently skip a newly restricted preview.
                    let knownDuration = item.duration.seconds
                    var end = knownDuration.isFinite && knownDuration > 0 ? knownDuration : nil
                    if end == nil, let mediaDuration = try? await item.asset.load(.duration), mediaDuration.seconds.isFinite, mediaDuration.seconds > 0 {
                        end = mediaDuration.seconds
                    }
                    guard !Task.isCancelled, request == requestID, player.currentItem === item, wantsToPlay else { return }
                    let target = (end.map { resumeAt >= $0 } ?? preview) ? 0 : resumeAt
                    position = target
                    if target > 0 {
                        let moved = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                        guard !Task.isCancelled, request == requestID, player.currentItem === item, wantsToPlay else { return }
                        guard moved else { handleIssue(.transient, request: request, phase: "seek"); return }
                    }
                }
                let readyDuration = item.duration.seconds
                if readyDuration.isFinite, readyDuration > 0 { duration = readyDuration }
                clockReady = true
                checkpoint(force: true)
                startReadyItem(request: request)
            }
        default: break
        }
    }

    private func startReadyItem(request: UUID) {
        guard request == requestID, clockReady, wantsToPlay, player.currentItem?.status == .readyToPlay else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            state = .buffering; updateNowPlaying()
            armStartupWatchdog(request: request, seconds: 16)
            // Unlike playImmediately, normal Play lets the player wait for sufficient data.
            player.play()
        } catch { handleIssue(.device, request: request, phase: "audio-session", code: "OS:\((error as NSError).code)") }
    }

    private func armStartupWatchdog(request: UUID, seconds: UInt64) {
        startupWatchdog?.cancel()
        startupWatchdog = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            guard let self, request == self.requestID, self.wantsToPlay else { return }
            if self.player.timeControlStatus == .playing { return }
            let item = self.player.currentItem
            let logged = self.providerHTTPStatus(item).map(PlaybackStartupIssue.http)
            self.handleIssue(logged ?? .transient, request: request, phase: item == nil ? "resolver-timeout" : "buffer-timeout", code: self.providerHTTPStatus(item).map { "HTTP:\($0)" })
        }
    }

    func startWave(seeds: [String] = ["user:onyourwave"]) {
        let played = Array(queue.tracks.suffix(80).map(\.playbackID))
        stop(clearSleepTimer: false)
        isWave = true; waveLoading = true; radioSeeds = seeds
        wantsToPlay = true; state = .preparing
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
                prepareCurrent(autoplay: wantsToPlay)
            } catch is CancellationError {} catch {
                guard expected == radioGeneration else { return }
                errorMessage = "Моя волна: " + error.localizedDescription
                wantsToPlay = false; state = .failed; isWave = false
            }
        }
    }
    func activateWave(seeds: [String]) {
        if !isWave { startWave(seeds: seeds); return }
        if state == .failed {
            if track != nil { retryCurrent() } else { startWave(seeds: seeds) }
            return
        }
        if waveLoading && track == nil { requestPlay(); return }
        if state == .preparing || state == .buffering {
            requestPlay()
            return
        }
        toggle()
    }
    func retryCurrent() {
        guard track != nil, queue.current != nil, !busy else { return }
        advanceAfterRefill = false
        let resume = duration > 0 && position >= duration - 0.5 ? 0 : position
        prepareCurrent(resumeAt: resume, reason: .manualRetry)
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
                    if queue.next() != nil { prepareCurrent(autoplay: resume) }
                }
                updateCommandAvailability()
            } catch is CancellationError {} catch {
                guard expected == radioGeneration else { return }
                errorMessage = "Не удалось продолжить волну: " + error.localizedDescription
                if advanceAfterRefill { advanceAfterRefill = false; player.pause(); wantsToPlay = false; state = .failed }
            }
        }
    }
    // A preview or truncated response is not a completed song. Keep the queue position.
    func handleEndOfItem() {
        guard wantsToPlay, let song = track, state != .failed, state != .ended else { return }
        let actualDuration = player.currentItem?.duration.seconds ?? duration
        switch PlaybackCompletionPolicy.result(expected: song.duration, actual: actualDuration, preview: preview) {
        case .complete: next(automatic: true)
        case .preview:
            fail("Доступен только фрагмент. VOLNA оставила трек в плеере.", diagnostic: diagnostic(issue: .unavailable, phase: "preview-ended"))
        case .truncated:
            handleIssue(.transient, request: requestID, phase: "truncated-item")
        }
    }

    private func providerHTTPStatus(_ item: AVPlayerItem?) -> Int? {
        let statuses = item?.errorLog()?.events.suffix(8).map(\.errorStatusCode).filter { (400...599).contains($0) } ?? []
        return statuses.last(where: { [401, 403, 429, 451].contains($0) }) ?? statuses.last
    }

    private func classify(_ error: Error?, item: AVPlayerItem? = nil, depth: Int = 0) -> PlaybackStartupIssue {
        let logged = providerHTTPStatus(item).map(PlaybackStartupIssue.http)
        if let logged, [.unauthorized, .forbidden, .rateLimited].contains(logged) { return logged }
        guard let error else { return logged ?? (item == nil ? .unavailable : .transient) }
        if error is CancellationError { return .cancelled }
        if let music = error as? MusicError {
            switch music {
            case .unauthorized, .auth: return .unauthorized
            case .forbidden: return .forbidden
            case .rateLimited: return .rateLimited
            case .http(let status): return .http(status)
            case .unavailable, .noLyrics: return .unavailable
            case .invalidResponse: return .invalidDescriptor
            case .noCompatibleStream: return .noCompatibleFormat
            }
        }
        if error is DecodingError, item == nil { return .invalidDescriptor }
        let detail = error as NSError
        if let network = error as? URLError { return .network(network.code) }
        let nested: PlaybackStartupIssue?
        if depth < 3, let underlying = detail.userInfo[NSUnderlyingErrorKey] as? Error {
            nested = classify(underlying, depth: depth + 1)
        } else { nested = nil }
        if detail.domain == AVFoundationErrorDomain {
            switch detail.code {
            case AVError.Code.contentIsNotAuthorized.rawValue, AVError.Code.contentIsProtected.rawValue,
                 AVError.Code.applicationIsNotAuthorized.rawValue: return .forbidden
            default: break
            }
        }
        if let nested, [.forbidden, .unauthorized, .rateLimited, .offline, .cancelled, .transient].contains(nested) { return nested }
        if let logged { return logged }
        if detail.domain == AVFoundationErrorDomain {
            switch detail.code {
            case AVError.Code.decoderNotFound.rawValue, AVError.Code.fileFormatNotRecognized.rawValue,
                 AVError.Code.formatUnsupported.rawValue, AVError.Code.fileFailedToParse.rawValue,
                 AVError.Code.failedToParse.rawValue, AVError.Code.decodeFailed.rawValue: return .unsupported
            case AVError.Code.mediaServicesWereReset.rawValue: return .device
            default: break
            }
        }
        if let nested, nested != .unavailable { return nested }
        if detail.domain == AVFoundationErrorDomain, item != nil {
            switch detail.code {
            case AVError.Code.failedToLoadMediaData.rawValue, AVError.Code.failedToLoadSampleData.rawValue,
                 AVError.Code.serverIncorrectlyConfigured.rawValue: return .transient
            default: break
            }
        }
        return .unavailable
    }

    private func diagnosticCode(_ error: Error?, item: AVPlayerItem? = nil) -> String? {
        if let status = providerHTTPStatus(item) { return "HTTP:\(status)" }
        if let music = error as? MusicError, case .http(let status) = music { return "HTTP:\(status)" }
        guard let error else { return nil }
        let code = error as NSError
        if code.domain == AVFoundationErrorDomain { return "AV:\(code.code)" }
        if code.domain == NSURLErrorDomain { return "URL:\(code.code)" }
        if code.domain == NSOSStatusErrorDomain { return "OS:\(code.code)" }
        return nil
    }

    private func diagnostic(issue: PlaybackStartupIssue, phase: String, code: String? = nil) -> String {
        var fields = ["VOLNA playback", "stage=\(phase)", "reason=\(issue)"]
        if let code { fields.append("code=\(code)") }
        if let source = activeStreamIdentity { fields.append("format=\(source.format.rawValue)"); fields.append("transport=\(source.transport.rawValue)") }
        if let rejectedStreamIdentity { fields.append("initial-format=\(rejectedStreamIdentity.format.rawValue)") }
        if let rejectedStreamCode { fields.append("initial-code=\(rejectedStreamCode)") }
        if let recovery = retryBudget.recovery { fields.append("recovery=\(recovery)") }
        return fields.joined(separator: " | ")
    }

    private func handleItemIssue(_ error: Error?, item: AVPlayerItem, request: UUID) {
        let issue = classify(error, item: item)
        handleIssue(issue, request: request, phase: "audio-item", code: diagnosticCode(error, item: item), allowFormatChange: true)
    }

    private func handleIssue(_ issue: PlaybackStartupIssue, request: UUID, phase: String, code: String? = nil, allowFormatChange: Bool = false) {
        guard request == requestID, wantsToPlay else { return }
        let alternate = allowFormatChange && (streamProvider == nil || compatibleProvider != nil) ? activeStreamIdentity : nil
        if let recovery = retryBudget.take(issue, activeIntent: wantsToPlay, alternateAvailable: alternate != nil) {
            switch recovery {
            case .refresh: prepareCurrent(resumeAt: presentationPosition(), reason: .automaticRetry)
            case .alternativeFormat:
                rejectedStreamIdentity = alternate
                rejectedStreamCode = code
                prepareCurrent(resumeAt: presentationPosition(), reason: .compatibleFormat)
            }
            return
        }
        let info = diagnostic(issue: issue, phase: phase, code: code)
        let message: String
        var retry = true
        switch issue {
        case .cancelled: pause(); return
        case .offline: message = "Нет интернета. Проверь подключение и повтори запуск."
        case .unauthorized: message = "Сессия Яндекса завершилась. Войди снова, чтобы слушать."; retry = false
        case .forbidden:
            message = phase == "compatible-resolver"
                ? "iPhone не прочитал первый формат. Яндекс не разрешил другой вариант записи."
                : "Яндекс не предоставил этому аккаунту доступ к записи."
            retry = false
        case .rateLimited: message = "Яндекс временно ограничил запросы. Попробуй немного позже."; retry = false
        case .invalidDescriptor: message = "Яндекс вернул данные потока, которые VOLNA не смогла прочитать."; retry = false
        case .unsupported: message = "iPhone не смог прочитать формат этой записи."; retry = false
        case .noCompatibleFormat: message = "Яндекс не предложил другой совместимый формат этой записи."; retry = false
        case .device: message = "iPhone не смог включить аудио. Проверь устройство вывода и повтори запуск."
        case .transient: message = "Не удалось подключить поток после повторной попытки."
        case .unavailable: message = "Не удалось открыть аудио этого трека."
        }
        fail(message, diagnostic: info, offersRetry: retry)
    }
    private func fail(_ message: String, diagnostic: String? = nil, offersRetry: Bool = true) {
        wantsToPlay = false; cancelAttempt(); state = .failed; errorMessage = message
        playbackDiagnostic = diagnostic; offersImmediateRetry = offersRetry
        updateNowPlaying(); checkpoint(force: true)
    }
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
                    let resume = self.wantsToPlay
                    self.pause()
                    self.resumeAfterInterruption = resume
                } else {
                    let shouldResume = self.resumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                    self.resumeAfterInterruption = false
                    if shouldResume { self.requestPlay() }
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
        commands.append((center.playCommand, center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.requestPlay() }; return .success }))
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
