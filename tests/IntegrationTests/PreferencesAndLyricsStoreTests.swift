import XCTest
@testable import Volna

private final class RequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Int] = [:]
    func increment(_ key: String) { lock.lock(); defer { lock.unlock() }; values[key, default: 0] += 1 }
    func count(_ key: String) -> Int { lock.lock(); defer { lock.unlock() }; return values[key, default: 0] }
}

private final class CancelledRequestProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.cancelled)) }
    override func stopLoading() {}
}

@MainActor final class PreferencesAndLyricsStoreTests: XCTestCase {
    func testStylePersistsAndImportClampsValues() throws {
        let suite = "volna-preferences-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        preferences.settings.accent = .violet
        preferences.settings.miniShape = .square
        preferences.addPreset("  Мой стиль  ")
        let restored = AppPreferences(defaults: defaults)
        XCTAssertEqual(restored.settings.accent, .violet)
        XCTAssertEqual(restored.presets.first?.name, "Мой стиль")
        var invalid = restored.settings
        invalid.lyricsSize = 1_000; invalid.coverRadius = -40; invalid.waveSpeed = 100
        try restored.importPreset(JSONEncoder().encode(invalid))
        XCTAssertEqual(restored.settings.lyricsSize, 44)
        XCTAssertEqual(restored.settings.coverRadius, 0)
        XCTAssertEqual(restored.settings.waveSpeed, 2)
        let roundTrip = try JSONDecoder().decode(AppearanceSettings.self, from: restored.exportPreset())
        XCTAssertEqual(roundTrip, restored.settings)
    }

    func testNetworkCancellationIsNotAnErrorMessage() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CancelledRequestProtocol.self]
        let api = YandexAPI(session: URLSession(configuration: configuration))
        do { _ = try await api.search("Тест"); XCTFail("Expected cancellation") }
        catch is CancellationError {} catch { XCTFail("Cancellation must be normalized: \(error)") }
    }

    func testLyricsCoalesceCacheAndSeparateAccounts() async throws {
        let counter = RequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            if request.url?.host == "api.music.yandex.net" {
                counter.increment("metadata")
                Thread.sleep(forTimeInterval: 0.05)
                return (200, Data(#"{"result":{"downloadUrl":"https://fixture.yandex.net/words"}}"#.utf8))
            }
            counter.increment("text")
            return (200, Data("[00:01.00]Строка текста".utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let api = YandexAPI(session: URLSession(configuration: configuration), credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("volna-lyrics-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LyricsStore(api: api, directory: directory)
        store.setScope("account-one")
        let song = Track(id: "101", title: "Тест", artist: "Тест")
        async let first = store.document(for: song, demo: false, persist: true)
        async let second = store.document(for: song, demo: false, persist: true)
        let pair = try await (first, second)
        XCTAssertEqual(pair.0, pair.1)
        XCTAssertEqual(counter.count("metadata"), 1)
        XCTAssertEqual(counter.count("text"), 1)
        let restored = LyricsStore(api: api, directory: directory)
        restored.setScope("account-one")
        let disk = try await restored.document(for: song, demo: false, persist: true)
        XCTAssertEqual(disk, pair.0)
        XCTAssertEqual(counter.count("text"), 1)
        restored.setScope("account-two")
        _ = try await restored.document(for: song, demo: false, persist: true)
        XCTAssertEqual(counter.count("text"), 2)
        XCTAssertGreaterThan(restored.diskBytes, 0)
        restored.clear()
        XCTAssertEqual(restored.diskBytes, 0)
    }

    func testViewCancellationDoesNotAbortCollectionAndDuplicateLoadsCoalesce() async throws {
        let counter = RequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/users/7/likes/tracks":
                counter.increment("likes")
                Thread.sleep(forTimeInterval: 0.1)
                return (200, Data(#"{"result":{"library":{"tracks":[{"id":"101"}]}}}"#.utf8))
            case "/tracks": return (200, Data(#"{"result":[{"id":"101","title":"Любимый трек"}]}"#.utf8))
            case "/users/7/playlists/list": return (200, Data(#"{"result":[]}"#.utf8))
            default: return (404, Data("{}".utf8))
            }
        }
        defer { StubURLProtocol.handler = nil }
        let model = AppModel(api: YandexAPI(session: URLSession(configuration: configuration)))
        model.account = try JSONDecoder().decode(AccountStatus.self, from: Data(#"{"account":{"uid":"7"}}"#.utf8))
        let view = Task { await model.loadLibrary() }
        try await Task.sleep(nanoseconds: 20_000_000)
        view.cancel()
        await model.loadLibrary()
        await view.value
        XCTAssertEqual(counter.count("likes"), 1)
        XCTAssertEqual(model.likedTracks.map(\.id.value), ["101"])
        XCTAssertNil(model.libraryError)
        XCTAssertFalse(model.libraryLoading)
    }

    func testLyricsStartBeforeOpeningPlayer() async throws {
        let model = AppModel()
        model.enterDemo(); model.play(Demo.tracks); model.playback.pause()
        for _ in 0..<100 {
            if model.lyrics != nil { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(model.lyrics)
        XCTAssertFalse(model.playerPresented)
        model.signOut()
    }

    func testRepeatedWaveStartDuringPreparationDoesNotPauseAndEmptyBatchIsRefilled() async throws {
        let counter = RequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            switch request.url?.path {
            case "/rotor/session/new":
                counter.increment("new")
                Thread.sleep(forTimeInterval: 0.05)
                return (200, Data(#"{"result":{"radioSessionId":"session-1","batchId":"b1","sequence":[]}}"#.utf8))
            case "/rotor/session/session-1/tracks":
                counter.increment("more")
                return (200, Data(#"{"result":{"batchId":"b2","sequence":[{"track":{"id":"101","title":"Первый трек","available":false}}]}}"#.utf8))
            default: return (200, Data(#"{"result":{}}"#.utf8))
            }
        }
        defer { StubURLProtocol.handler = nil }
        let api = YandexAPI(session: URLSession(configuration: configuration))
        let playback = PlaybackService(api: api, streamProvider: { _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
            throw MusicError.unavailable
        })
        playback.activateWave(seeds: ["user:onyourwave"])
        playback.activateWave(seeds: ["user:onyourwave"])
        for _ in 0..<100 {
            if playback.state == .preparing { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(playback.track?.id.value, "101")
        XCTAssertEqual(counter.count("new"), 1)
        XCTAssertEqual(counter.count("more"), 1)
        playback.activateWave(seeds: ["user:onyourwave"])
        XCTAssertEqual(playback.state, .preparing)
        XCTAssertTrue(playback.isPlaybackRequested)
        playback.stop(); api.resetMemory()
        try await Task.sleep(nanoseconds: 100_000_000)
    }

    func testWaveKeepsFailedTrackAndRetriesItWithoutCreatingAnotherSession() async throws {
        let counter = RequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            if request.url?.path == "/rotor/session/new" {
                counter.increment("new")
                return (200, Data(#"{"result":{"radioSessionId":"session-1","batchId":"b1","sequence":[{"track":{"id":"101","title":"Первый"}},{"track":{"id":"102","title":"Второй"}}]}}"#.utf8))
            }
            return (200, Data(#"{"result":{}}"#.utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let api = YandexAPI(session: URLSession(configuration: configuration))
        let playback = PlaybackService(api: api, streamProvider: { song in
            counter.increment("audio-" + song.id.value)
            throw MusicError.unavailable
        })
        playback.startWave()
        for _ in 0..<200 {
            if playback.state == .failed { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(playback.track?.id.value, "101")
        XCTAssertEqual(playback.queue.index, 0)
        XCTAssertEqual(playback.state, .failed)
        XCTAssertEqual(counter.count("audio-102"), 0)
        playback.activateWave(seeds: ["user:onyourwave"])
        for _ in 0..<200 {
            if playback.state == .failed { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(playback.track?.id.value, "101")
        XCTAssertEqual(counter.count("audio-101"), 2)
        XCTAssertEqual(counter.count("audio-102"), 0)
        XCTAssertEqual(counter.count("new"), 1)
        playback.next() // Only an explicit Next action changes the selected song.
        XCTAssertEqual(playback.track?.id.value, "102")
        playback.stop(); api.resetMemory()
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    func testPreviewEndingKeepsCurrentTrackInsteadOfAdvancing() async throws {
        let api = YandexAPI()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "volna-demo", withExtension: "wav"))
        let playback = PlaybackService(api: api, streamProvider: { _ in StreamDescriptor(url: url, preview: true, bitrate: 0) })
        playback.play(Demo.tracks)
        for _ in 0..<500 {
            if playback.preview { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(playback.preview)
        let selected = playback.track?.id
        playback.handleEndOfItem()
        XCTAssertEqual(playback.track?.id, selected)
        XCTAssertEqual(playback.queue.index, 0)
        XCTAssertEqual(playback.state, .failed)
        playback.stop()
    }

}
