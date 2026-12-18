import Foundation
import XCTest
@testable import Volna

private final class FakePlaybackWave: URLProtocol {
    private static let lock = NSLock()
    private static var log: [String] = []

    static var events: [String] {
        lock.lock(); defer { lock.unlock() }; return log
    }
    static func reset() { lock.lock(); defer { lock.unlock() }; log = [] }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let body: Data
        let status: Int
        let event: String
        switch url.path {
        case "/rotor/session/new":
            event = "startWave"; status = 200
            body = Data(#"{"result":{"radioSessionId":"playback-test-wave","batchId":"local-fixture","sequence":[{"track":{"id":"101","title":"Первый трек"}},{"track":{"id":"102","title":"Второй трек"}},{"track":{"id":"103","title":"Третий трек"}},{"track":{"id":"104","title":"Четвертый трек"}},{"track":{"id":"105","title":"Пятый трек"}}]}}"#.utf8)
        case "/rotor/session/playback-test-wave/feedback":
            let payload = try? JSONSerialization.jsonObject(with: StubURLProtocol.body(of: request)) as? [String: Any]
            event = (payload?["event"] as? [String: Any])?["type"] as? String ?? "unknown"
            status = 200; body = Data(#"{"result":{}}"#.utf8)
        default:
            event = "unexpected"; status = 404; body = Data("{}".utf8)
        }
        Self.lock.lock(); Self.log.append(event); Self.lock.unlock()
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class PlaybackStartupTests: XCTestCase {
    private let fixture = Track(id: "local-playback-check", title: "Проверка", artist: "Тест")

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<350 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(condition(), "Playback did not reach the expected state")
    }

    func testFirstWaveTrackRecoversWithoutAnotherTapOrSkipping() async throws {
        FakePlaybackWave.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakePlaybackWave.self]
        let api = YandexAPI(session: URLSession(configuration: configuration), credentials: AuthTokens(accessToken: "fixture-only", refreshToken: nil, expiresAt: nil))
        let audio = try XCTUnwrap(Bundle.main.url(forResource: "volna-demo", withExtension: "wav"))
        var streamRequests: [String] = []
        let player = PlaybackService(api: api, streamProvider: { song in
            streamRequests.append(song.id.value)
            if streamRequests.count == 1 { throw URLError(.timedOut) }
            return StreamDescriptor(url: audio, preview: false, bitrate: 0)
        })
        defer { player.stop() }
        player.startWave()
        try await waitUntil { player.state == .playing && FakePlaybackWave.events.contains("trackStarted") }
        XCTAssertEqual(streamRequests, ["101", "101"])
        XCTAssertEqual(player.queue.index, 0)
        XCTAssertEqual(player.track?.id.value, "101")
        XCTAssertEqual(FakePlaybackWave.events, ["startWave", "radioStarted", "trackStarted"])
    }

    func testPauseCancelsPendingRecoveryAndKeepsSelection() async throws {
        var streamRequests = 0
        let player = PlaybackService(api: YandexAPI(), streamProvider: { _ in
            streamRequests += 1
            throw URLError(.networkConnectionLost)
        })
        defer { player.stop() }
        player.play([fixture])
        try await waitUntil { player.loadingPlaybackLabel == "Обновляем поток…" }
        player.pause()
        try await Task.sleep(nanoseconds: 650_000_000)
        XCTAssertEqual(streamRequests, 1)
        XCTAssertEqual(player.state, .paused)
        XCTAssertEqual(player.track?.id, fixture.id)
        XCTAssertFalse(player.isPlaybackRequested)
        XCTAssertNil(player.errorMessage)
    }

    func testExhaustionAndProviderRateLimitDoNotAutoAdvance() async throws {
        let next = Track(id: "never-auto-advance", title: "Дальше", artist: "Тест")
        for (error, expected) in [(URLError(.timedOut) as Error, 2), (MusicError.rateLimited as Error, 1)] {
            var requests: [MusicID] = []
            let player = PlaybackService(api: YandexAPI(), streamProvider: { track in requests.append(track.id); throw error })
            player.play([fixture, next])
            try await waitUntil { player.state == .failed }
            XCTAssertEqual(requests, Array(repeating: fixture.id, count: expected))
            XCTAssertEqual(player.queue.index, 0)
            XCTAssertFalse(player.isPlaybackRequested)
            XCTAssertNotNil(player.errorMessage)
            player.stop()
        }
    }

    func testReplacingSelectionRejectsOldResolverEvenIfItCompletesAfterCancellation() async throws {
        let next = Track(id: "new-selection", title: "Смена трека", artist: "Тест")
        var held: CheckedContinuation<StreamDescriptor, Error>?
        var requests: [MusicID] = []
        let player = PlaybackService(api: YandexAPI(), streamProvider: { track in
            requests.append(track.id)
            if track.id == self.fixture.id { return try await withCheckedThrowingContinuation { held = $0 } }
            throw MusicError.forbidden
        })
        defer { held?.resume(throwing: CancellationError()); player.stop() }
        player.play([fixture])
        try await waitUntil { held != nil }
        player.play([next])
        try await waitUntil { player.state == .failed }
        let old = held; held = nil; old?.resume(throwing: URLError(.networkConnectionLost))
        try await Task.sleep(nanoseconds: 650_000_000)
        XCTAssertEqual(requests, [fixture.id, next.id])
        XCTAssertEqual(player.track?.id, next.id)
        XCTAssertEqual(player.errorMessage, "Яндекс не предоставил этому аккаунту доступ к записи.")
    }
}
