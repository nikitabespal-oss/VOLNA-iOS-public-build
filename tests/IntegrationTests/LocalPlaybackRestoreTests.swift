import Foundation
import XCTest
@testable import Volna

@MainActor final class LocalPlaybackRestoreTests: XCTestCase {
    func testRestoreShowsSavedSelectionWithoutStartingOrResolvingAudio() async throws {
        let suite = "volna-restore-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalPlaybackStore(defaults: defaults)
        var queue = PlaybackQueue()
        let song = Track(id: "local-playback-fixture", title: "Тестовый трек", artist: "Исполнитель")
        queue.replace([song]); queue.repeatMode = .one
        store.saveQueue(try XCTUnwrap(queue.snapshot(at: 16.5)), scope: "account:test")
        var fetches = 0
        let service = PlaybackService(api: YandexAPI(), preferences: AppPreferences(defaults: defaults), streamProvider: { _ in
            fetches += 1
            throw MusicError.unavailable
        }, localStore: store)
        service.setLocalScope("account:test")
        await Task.yield()
        XCTAssertEqual(service.track?.id, song.id)
        XCTAssertEqual(service.presentationPosition(), 16.5)
        XCTAssertEqual(service.state, .paused)
        XCTAssertEqual(service.queue.repeatMode, .one)
        XCTAssertFalse(service.isPlaybackRequested)
        XCTAssertEqual(fetches, 0)
        service.setLocalScope("account:other")
        XCTAssertNil(service.track)
        XCTAssertTrue(service.moments.isEmpty)
        XCTAssertEqual(fetches, 0)
    }
}
