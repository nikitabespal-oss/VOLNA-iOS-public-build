import Foundation
import SwiftUI
import Combine

@MainActor final class AppModel: ObservableObject {
    let api: YandexAPI
    let playback: PlaybackService
    let preferences: AppPreferences
    let lyricsStore: LyricsStore
    @Published var account: AccountStatus?
    @Published var isDemo = false
    @Published var likedTracks: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var likedIDs: Set<String> = []
    @Published var libraryLoading = false
    @Published var hasMoreLikes = false
    @Published var libraryError: String?
    @Published var recommendations: [RecommendationSection] = []
    @Published var recommendationsLoading = false
    @Published var recommendationsError: String?
    @Published private(set) var wavePreferences: WavePreferences
    @Published private(set) var waveRecipeBook: WaveRecipeBook
    private let waveDefaults: UserDefaults
    @Published var waveCatalog = WaveCatalog()
    @Published var waveOptionsLoading = false
    @Published var waveOptionsError: String?
    private var recommendationRequest = UUID()
    @Published var message: String?
    @Published var loginPresented = false
    @Published var playerPresented = false
    @Published var lyricsPresented = false
    @Published var lyrics: LyricsDocument?
    @Published var lyricsLoading = false
    @Published var lyricsError: String?
    @Published var deviceCode: DeviceCode?
    @Published var loginBusy = false
    @Published var loginError: String?
    @Published var recent: [Track] = []
    @Published var searchHistory: [String] = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    private var loginTask: Task<Void, Never>?
    private var sessionVersion = UUID()
    private var loginAttempt = UUID()
    private var pendingLikes: Set<String> = []
    private var likeReferences: [String] = []
    private var loadedLikeReferences = 0
    var likeReferenceProgress: Int { loadedLikeReferences }
    private var libraryTask: Task<Void, Never>?
    private var moreLikesTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var trackObservation: AnyCancellable?
    private var queueObservation: AnyCancellable?
    private var preferencesObservation: AnyCancellable?
    private var lyricsTrack: MusicID?

    init(api providedAPI: YandexAPI? = nil, preferences providedPreferences: AppPreferences? = nil, waveDefaults: UserDefaults = .standard) {
        self.waveDefaults = waveDefaults
        wavePreferences = WavePreferences.load(defaults: waveDefaults)
        waveRecipeBook = WaveRecipeBook.load(defaults: waveDefaults)
        let api = providedAPI ?? YandexAPI()
        let preferences = providedPreferences ?? AppPreferences()
        self.api = api; self.preferences = preferences
        playback = PlaybackService(api: api, preferences: preferences)
        lyricsStore = LyricsStore(api: api)
        trackObservation = playback.$track.removeDuplicates { $0?.id == $1?.id }.sink { [weak self] song in
            Task { @MainActor in self?.trackChanged(song) }
        }
        queueObservation = playback.$queue.sink { [weak self] queue in
            Task { @MainActor in self?.prefetchLyrics(queue) }
        }
        preferencesObservation = preferences.$settings.sink { [weak api] value in api?.audioQuality = value.audioQuality }
    }
    func restore() async {
        do {
            try api.restore()
            guard api.signedIn else { return }
            let expected = sessionVersion
            let status = try await api.account()
            guard expected == sessionVersion else { return }
            account = status
            lyricsStore.setScope(status.account.uid.value)
            playback.setLocalScope("account:\(status.account.uid.value)")
            await loadLibrary()
        } catch { message = error.localizedDescription }
    }
    func beginLogin() {
        cancelLogin()
        let attempt = loginAttempt
        loginBusy = true; loginError = nil
        loginTask = Task { [weak self] in
            guard let self else { return }
            do {
                let code = try await api.requestDeviceCode()
                try Task.checkCancellation(); deviceCode = code
                let tokens = try await api.pollDeviceCode(code)
                try Task.checkCancellation()
                try await finishLogin(tokens)
            } catch is CancellationError {} catch { if attempt == loginAttempt { loginError = error.localizedDescription } }
            if attempt == loginAttempt { loginBusy = false }
        }
    }
    func cancelLogin() { loginAttempt = UUID(); loginTask?.cancel(); loginTask = nil; deviceCode = nil; loginBusy = false }
    func login(token: String) async {
        cancelLogin(); loginBusy = true; loginError = nil
        let attempt = loginAttempt
        defer { if attempt == loginAttempt { loginBusy = false } }
        do { try await finishLogin(AuthTokens(accessToken: token.trimmingCharacters(in: .whitespacesAndNewlines), refreshToken: nil, expiresAt: nil)) }
        catch { if attempt == loginAttempt { loginError = error.localizedDescription } }
    }
    private func finishLogin(_ tokens: AuthTokens) async throws {
        let expected = loginAttempt
        let status = try await api.validate(tokens)
        try Task.checkCancellation()
        guard loginAttempt == expected else { throw CancellationError() }
        cancelSessionWork(); playback.stop(); isDemo = false
        try api.install(tokens)
        // Commit the new session without carrying demonstration or previous-account data.
        likedTracks = []; likedIDs = []; playlists = []; recent = []
        resetRecommendations()
        likeReferences = []; loadedLikeReferences = 0; hasMoreLikes = false
        loginTask = nil; loginBusy = false
        sessionVersion = UUID(); account = status; loginPresented = false; deviceCode = nil
        lyricsStore.setScope(status.account.uid.value)
        playback.setLocalScope("account:\(status.account.uid.value)")
        await loadLibrary()
    }
    func loadLibrary() async {
        if let libraryTask { await libraryTask.value; return }
        if let moreLikesTask { await moreLikesTask.value }
        guard account != nil, !isDemo else { return }
        let expected = sessionVersion
        let task = Task<Void, Never> { [weak self] in guard let self else { return }; await self.fetchLibrary() }
        libraryTask = task
        await task.value
        if expected == sessionVersion { libraryTask = nil }
    }
    private func fetchLibrary() async {
        guard let user = account?.account.uid.value, !isDemo else { return }
        let expected = sessionVersion
        libraryLoading = true; libraryError = nil
        defer { if expected == sessionVersion { libraryLoading = false } }
        async let collections = api.playlists(user: user)
        do {
            let allIDs = try await api.likedIDs(user: user)
            let songs = try await api.tracks(Array(allIDs.prefix(200)))
            guard expected == sessionVersion else { return }
            likeReferences = allIDs; loadedLikeReferences = min(200, allIDs.count)
            hasMoreLikes = loadedLikeReferences < allIDs.count
            likedIDs = Set(allIDs.map { String($0.split(separator: ":")[0]) })
            likedTracks = songs
        } catch is CancellationError {} catch {
            if expected == sessionVersion { libraryError = "Любимые треки: " + error.localizedDescription }
        }
        do {
            let lists = try await collections
            guard expected == sessionVersion else { return }
            playlists = lists
        } catch is CancellationError {} catch {
            guard expected == sessionVersion else { return }
            let detail = "Плейлисты: " + error.localizedDescription
            libraryError = libraryError.map { $0 + "\n" + detail } ?? detail
        }
    }
    func loadMoreLikes() async {
        if let moreLikesTask { await moreLikesTask.value; return }
        guard hasMoreLikes, !libraryLoading else { return }
        let expected = sessionVersion
        let task = Task<Void, Never> { [weak self] in guard let self else { return }; await self.fetchMoreLikes() }
        moreLikesTask = task
        await task.value
        if expected == sessionVersion { moreLikesTask = nil }
    }
    private func fetchMoreLikes() async {
        guard account != nil, hasMoreLikes, !libraryLoading, !isDemo else { return }
        libraryLoading = true; libraryError = nil; let expected = sessionVersion
        defer { if expected == sessionVersion { libraryLoading = false } }
        do {
            let remaining = Array(likeReferences.dropFirst(loadedLikeReferences).prefix(200))
            let songs = try await api.tracks(remaining)
            guard expected == sessionVersion else { return }
            loadedLikeReferences += remaining.count
            hasMoreLikes = loadedLikeReferences < likeReferences.count
            likedTracks += songs.filter { song in !likedTracks.contains { $0.id == song.id } }
        } catch is CancellationError {} catch { if expected == sessionVersion { libraryError = error.localizedDescription } }
    }
    func toggleLike(_ song: Track) async {
        guard !pendingLikes.contains(song.id.value) else { return }
        guard isDemo || account != nil else { loginPresented = true; return }
        let expected = sessionVersion
        pendingLikes.insert(song.id.value)
        defer { pendingLikes.remove(song.id.value) }
        let wasLiked = likedIDs.contains(song.id.value)
        if wasLiked { likedIDs.remove(song.id.value) } else { likedIDs.insert(song.id.value) }
        do {
            if let user = account?.account.uid.value, !isDemo { try await api.setLike(song, user: user, liked: !wasLiked) }
            guard expected == sessionVersion else { return }
            playback.waveLike(song, liked: !wasLiked)
            if wasLiked { likedTracks.removeAll { $0.id == song.id } }
            else if !likedTracks.contains(where: { $0.id == song.id }) { likedTracks.insert(song, at: 0) }
        } catch {
            guard expected == sessionVersion else { return }
            if wasLiked { likedIDs.insert(song.id.value) } else { likedIDs.remove(song.id.value) }
            message = error.localizedDescription
        }
    }
    func play(_ songs: [Track], at index: Int = 0) {
        guard songs.indices.contains(index) else { return }
        playback.play(songs, at: index)
        let song = songs[index]
        recent.removeAll { $0.id == song.id }; recent.insert(song, at: 0)
        recent = Array(recent.prefix(30))
    }
    func startWave(seeds: [String]? = nil) {
        if isDemo { play(Demo.tracks); return }
        guard account != nil else { loginPresented = true; return }
        playback.startWave(seeds: seeds ?? wavePreferences.seeds)
    }
    func activateWave() {
        if isDemo {
            if playback.busy { return }
            if playback.track != nil { playback.toggle() } else { play(Demo.tracks) }
            return
        }
        guard account != nil else { loginPresented = true; return }
        playback.activateWave(seeds: wavePreferences.seeds)
    }
    func applyWavePreferences(_ preferences: WavePreferences) {
        wavePreferences = waveCatalog.valid(preferences)
        wavePreferences.save(defaults: waveDefaults)
    }
    var waveRecipes: [WaveRecipe] { waveRecipeBook.recipes }
    @discardableResult func saveWaveRecipe(_ name: String, preferences: WavePreferences) -> Bool {
        guard waveRecipeBook.add(name, preferences: waveCatalog.valid(preferences)) else { return false }
        waveRecipeBook.save(defaults: waveDefaults)
        return true
    }
    @discardableResult func renameWaveRecipe(_ id: UUID, to name: String) -> Bool {
        guard waveRecipeBook.rename(id, to: name) else { return false }
        waveRecipeBook.save(defaults: waveDefaults)
        return true
    }
    func removeWaveRecipe(_ id: UUID) {
        waveRecipeBook.remove(id)
        waveRecipeBook.save(defaults: waveDefaults)
    }
    func useWaveRecipe(_ recipe: WaveRecipe, start: Bool = false) {
        applyWavePreferences(recipe.preferences)
        if start { startWave() }
    }
    func loadWaveOptions() async {
        guard !waveOptionsLoading else { return }
        waveOptionsLoading = true; waveOptionsError = nil
        let expected = sessionVersion
        defer { waveOptionsLoading = false }
        async let settings = api.waveSettings()
        async let genres = api.waveGenres()
        do {
            let payload = try await settings
            guard expected == sessionVersion else { return }
            waveCatalog.settings = payload
        } catch { if expected == sessionVersion { waveOptionsError = error.localizedDescription } }
        do {
            let values = try await genres
            guard expected == sessionVersion else { return }
            waveCatalog.genres = values; waveCatalog.genresLoaded = true
        } catch { if expected == sessionVersion { waveOptionsError = error.localizedDescription } }
    }
    func loadRecommendations() async {
        guard !isDemo else { return }
        let expected = sessionVersion
        let request = UUID(); recommendationRequest = request
        recommendationsLoading = true; recommendationsError = nil
        defer { if recommendationRequest == request { recommendationsLoading = false } }
        do {
            let sections = try await api.recommendations(user: account?.account.uid.value)
            try Task.checkCancellation()
            guard expected == sessionVersion, request == recommendationRequest else { return }
            recommendations = sections
        } catch is CancellationError {} catch {
            if expected == sessionVersion, request == recommendationRequest { recommendationsError = error.localizedDescription }
        }
    }
    private func resetRecommendations() {
        recommendationRequest = UUID(); recommendations = []
        recommendationsLoading = false; recommendationsError = nil
    }
    func loadLyrics(for song: Track?) async {
        lyricsError = nil
        guard let song else { lyricsLoading = false; return }
        if lyricsTrack == song.id, lyrics != nil { return }
        if lyricsTrack != song.id { lyrics = nil; lyricsTrack = song.id }
        if let cached = lyricsStore.cached(song) { lyrics = cached; lyricsLoading = false; return }
        lyricsLoading = true
        let expected = sessionVersion
        defer { if playback.track?.id == song.id, expected == sessionVersion { lyricsLoading = false } }
        do {
            let document = try await lyricsStore.document(for: song, demo: isDemo, persist: preferences.settings.storeLyrics)
            try Task.checkCancellation()
            guard playback.track?.id == song.id, expected == sessionVersion else { return }
            lyrics = document
        } catch is CancellationError {} catch {
            guard playback.track?.id == song.id, expected == sessionVersion else { return }
            lyricsError = error.localizedDescription
        }
    }
    private func trackChanged(_ song: Track?) {
        lyricsTask?.cancel()
        lyricsTrack = song?.id; lyrics = song.flatMap { lyricsStore.cached($0) }; lyricsError = nil
        guard let song else { lyricsLoading = false; return }
        recent.removeAll { $0.id == song.id }; recent.insert(song, at: 0); recent = Array(recent.prefix(30))
        guard preferences.settings.preloadLyrics else { lyricsLoading = false; return }
        lyricsLoading = lyrics == nil
        lyricsTask = Task { [weak self] in await self?.loadLyrics(for: song) }
    }
    private func prefetchLyrics(_ queue: PlaybackQueue) {
        prefetchTask?.cancel()
        guard preferences.settings.preloadLyrics, isDemo || account != nil,
              queue.tracks.indices.contains(queue.index + 1) else { return }
        let song = queue.tracks[queue.index + 1]
        let demo = isDemo, persist = preferences.settings.storeLyrics
        prefetchTask = Task { [lyricsStore] in _ = try? await lyricsStore.document(for: song, demo: demo, persist: persist) }
    }
    private func cancelSessionWork() {
        libraryTask?.cancel(); moreLikesTask?.cancel(); lyricsTask?.cancel(); prefetchTask?.cancel()
        libraryTask = nil; moreLikesTask = nil; lyricsTask = nil; prefetchTask = nil
    }
    func signOut() {
        let wasDemo = isDemo
        cancelLogin(); cancelSessionWork(); sessionVersion = UUID(); playback.stop(); lyricsStore.setScope("anonymous")
        playback.setLocalScope(nil)
        account = nil; likedTracks = []; playlists = []; likedIDs = []; recent = []
        resetRecommendations()
        likeReferences = []; loadedLikeReferences = 0; hasMoreLikes = false
        lyrics = nil; lyricsError = nil; libraryError = nil; libraryLoading = false
        playerPresented = false; lyricsPresented = false; isDemo = false
        if wasDemo { api.resetMemory(); message = nil }
        else { do { try api.signOut() } catch { message = error.localizedDescription } }
    }
    func enterDemo() {
        cancelLogin(); cancelSessionWork(); sessionVersion = UUID(); playback.stop(); api.resetMemory(); lyricsStore.setScope("demo")
        account = nil; playlists = []; recent = []; likeReferences = []
        resetRecommendations()
        loadedLikeReferences = 0; hasMoreLikes = false; libraryLoading = false
        libraryError = nil; lyrics = nil; lyricsError = nil; message = nil
        playerPresented = false; lyricsPresented = false
        isDemo = true; loginPresented = false
        playback.setLocalScope("demo", restore: false)
        likedTracks = Demo.tracks; likedIDs = Set(Demo.tracks.map(\.id.value)); recent = Demo.tracks
    }
    func rememberSearch(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !query.hasPrefix("https://") else { return }
        searchHistory.removeAll { $0 == query }; searchHistory.insert(query, at: 0)
        searchHistory = Array(searchHistory.prefix(10))
        UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
    }
}

enum Demo {
    static let tracks = [
        Track(id: "demo-1", title: "Лунный свет", artist: "Север", duration: 24, artistID: "demo-north", additionalArtists: [Artist(id: "demo-orbit", name: "Орбита")]),
        Track(id: "demo-2", title: "После дождя", artist: "Тихий океан", duration: 24, artistID: "demo-ocean"),
        Track(id: "demo-3", title: "Медленно", artist: "Орбита", duration: 24, artistID: "demo-orbit")
    ]
}
