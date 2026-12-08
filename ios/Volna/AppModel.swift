import Foundation
import SwiftUI

@MainActor final class AppModel: ObservableObject {
    let api: YandexAPI
    let playback: PlaybackService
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
    @Published var wavePreferences = WavePreferences.load()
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

    init(api providedAPI: YandexAPI? = nil) {
        let api = providedAPI ?? YandexAPI()
        self.api = api; playback = PlaybackService(api: api)
    }
    func restore() async {
        do {
            try api.restore()
            guard api.signedIn else { return }
            let expected = sessionVersion
            let status = try await api.account()
            guard expected == sessionVersion else { return }
            account = status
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
        playback.stop(); isDemo = false
        try api.install(tokens)
        // Commit the new session without carrying demonstration or previous-account data.
        likedTracks = []; likedIDs = []; playlists = []; recent = []
        resetRecommendations()
        likeReferences = []; loadedLikeReferences = 0; hasMoreLikes = false
        loginTask = nil; loginBusy = false
        sessionVersion = UUID(); account = status; loginPresented = false; deviceCode = nil
        await loadLibrary()
    }
    func loadLibrary() async {
        guard let user = account?.account.uid.value, !isDemo else { return }
        let expected = sessionVersion
        libraryLoading = true; libraryError = nil
        defer { if expected == sessionVersion { libraryLoading = false } }
        do {
            async let ids = api.likedIDs(user: user)
            async let collections = api.playlists(user: user)
            let allIDs = try await ids
            let songs = try await api.tracks(Array(allIDs.prefix(200)))
            guard expected == sessionVersion else { return }
            likeReferences = allIDs; loadedLikeReferences = min(200, allIDs.count)
            hasMoreLikes = loadedLikeReferences < allIDs.count
            likedIDs = Set(allIDs.map { String($0.split(separator: ":")[0]) })
            likedTracks = songs
            do {
                let lists = try await collections
                guard expected == sessionVersion else { return }
                playlists = lists
            } catch {
                guard expected == sessionVersion else { return }
                libraryError = "Треки загружены, но плейлисты пока недоступны: " + error.localizedDescription
            }
        } catch is CancellationError {} catch { if expected == sessionVersion { libraryError = error.localizedDescription } }
    }
    func loadMoreLikes() async {
        guard account != nil, hasMoreLikes, !libraryLoading, !isDemo else { return }
        libraryLoading = true; let expected = sessionVersion
        defer { if expected == sessionVersion { libraryLoading = false } }
        do {
            let remaining = Array(likeReferences.dropFirst(loadedLikeReferences).prefix(200))
            let songs = try await api.tracks(remaining)
            guard expected == sessionVersion else { return }
            loadedLikeReferences += remaining.count
            hasMoreLikes = loadedLikeReferences < likeReferences.count
            likedTracks += songs.filter { song in !likedTracks.contains { $0.id == song.id } }
        } catch { if expected == sessionVersion { libraryError = error.localizedDescription } }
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
    func applyWavePreferences(_ preferences: WavePreferences) {
        wavePreferences = preferences; preferences.save()
        if account != nil || isDemo { startWave() }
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
            waveCatalog.genres = values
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
        lyrics = nil; lyricsError = nil
        guard let song else { lyricsLoading = false; return }
        lyricsLoading = true
        defer { if playback.track?.id == song.id { lyricsLoading = false } }
        do {
            let document: LyricsDocument
            if isDemo, song.id.value.hasPrefix("demo-"), let file = Bundle.main.url(forResource: "volna-demo", withExtension: "lrc") {
                document = LyricsParser.parse(try String(contentsOf: file, encoding: .utf8))
            } else { document = try await api.lyrics(for: song) }
            try Task.checkCancellation()
            guard playback.track?.id == song.id else { return }
            lyrics = document
        } catch is CancellationError {} catch {
            guard playback.track?.id == song.id else { return }
            lyricsError = error.localizedDescription
        }
    }
    func signOut() {
        let wasDemo = isDemo
        cancelLogin(); sessionVersion = UUID(); playback.stop()
        account = nil; likedTracks = []; playlists = []; likedIDs = []; recent = []
        resetRecommendations()
        likeReferences = []; loadedLikeReferences = 0; hasMoreLikes = false
        lyrics = nil; lyricsError = nil; libraryError = nil; libraryLoading = false
        playerPresented = false; lyricsPresented = false; isDemo = false
        if wasDemo { api.resetMemory(); message = nil }
        else { do { try api.signOut() } catch { message = error.localizedDescription } }
    }
    func enterDemo() {
        cancelLogin(); sessionVersion = UUID(); playback.stop(); api.resetMemory()
        account = nil; playlists = []; recent = []; likeReferences = []
        resetRecommendations()
        loadedLikeReferences = 0; hasMoreLikes = false; libraryLoading = false
        libraryError = nil; lyrics = nil; lyricsError = nil; message = nil
        playerPresented = false; lyricsPresented = false
        isDemo = true; loginPresented = false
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
        Track(id: "demo-1", title: "Лунный свет", artist: "Север", duration: 24),
        Track(id: "demo-2", title: "После дождя", artist: "Тихий океан", duration: 24),
        Track(id: "demo-3", title: "Медленно", artist: "Орбита", duration: 24)
    ]
}
