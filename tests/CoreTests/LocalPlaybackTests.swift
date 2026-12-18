import Foundation
import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class LocalPlaybackTests: XCTestCase {
    private let songs = (1...6).map { Track(id: String($0), title: "Трек \($0)", artist: "Тест") }

    func testEditUpcomingKeepsPlayingTrackAndDoesNotDuplicateAnExistingNext() {
        var queue = PlaybackQueue()
        queue.replace(Array(songs.prefix(5)), startingAt: 1)
        let currentID = queue.entries[1].id
        queue.insertNext(songs[4]); queue.insertNext(songs[4])
        XCTAssertEqual(queue.tracks.map(\.id.value), ["1", "2", "5", "3", "4"])
        queue.moveUpcoming(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(queue.tracks.map(\.id.value), ["1", "2", "3", "4", "5"])
        var removals = IndexSet(integer: 1); removals.insert(200)
        queue.removeUpcoming(at: removals)
        XCTAssertEqual(queue.tracks.map(\.id.value), ["1", "2", "3", "5"])
        XCTAssertEqual(queue.entries[queue.index].id, currentID)
        XCTAssertEqual(queue.current?.id.value, "2")
        XCTAssertEqual(queue.next()?.id.value, "3")
    }

    func testSnapshotRestoresShuffleRepeatSelectionAndDoesNotResurrectAnEditedRow() throws {
        var queue = PlaybackQueue()
        queue.replace(Array(songs.prefix(5)), startingAt: 1)
        queue.repeatMode = .all; queue.toggleShuffle()
        queue.insertNext(songs[5]); queue.removeUpcoming(at: IndexSet(integer: 1)); queue.moveUpcoming(from: IndexSet(integer: 0), to: 3)
        let expected = queue.entries.map(\.id)
        let snapshot = try XCTUnwrap(queue.snapshot(at: 16.25))
        let restoredValue = try JSONDecoder().decode(ManualQueueSnapshot.self, from: JSONEncoder().encode(snapshot))
        var restored = PlaybackQueue()
        XCTAssertTrue(restored.restore(restoredValue))
        XCTAssertEqual(restored.entries.map(\.id), expected)
        XCTAssertEqual(restored.current?.id.value, "2")
        XCTAssertEqual(restored.repeatMode, .all)
        XCTAssertTrue(restored.shuffled)
        XCTAssertEqual(restoredValue.position, 16.25)
        restored.toggleShuffle()
        XCTAssertEqual(Set(restored.entries.map(\.id)), Set(expected))
        XCTAssertEqual(restored.current?.id.value, "2")
    }

    func testLocalSnapshotKeepsCatalogVersionButNeverPersistsRemoteURLsOrNestedAlbums() throws {
        let track = try JSONDecoder().decode(Track.self, from: Data(#"{"id":"7","title":"Track","coverUri":"media.example/secret-path?token=redacted","albums":[{"id":"12","title":"Version","coverUri":"media.example/secret-album","volumes":[[{"id":"40","title":"Secret sibling"}]]}],"artists":[{"id":"6","name":"Singer","cover":{"uri":"media.example/secret-artist"}}]}"#.utf8))
        let reference = Track(localReference: track)
        XCTAssertEqual(reference.playbackID, "7:12")
        XCTAssertEqual(reference.creditedArtists.map(\.name), ["Singer"])
        XCTAssertNil(reference.artworkURL)
        let moment = try XCTUnwrap(TrackMoment(track: track, position: 16, name: " Дроп "))
        XCTAssertEqual(moment.name, "Дроп")
        let text = String(decoding: try JSONEncoder().encode(moment), as: UTF8.self)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("secret"))
        XCTAssertNil(TrackMoment(track: track, position: .nan, name: "Дроп"))
        XCTAssertNil(TrackMoment(track: track, position: 16, name: " "))
    }

    func testAccountAndDemoStoreAreIsolated() throws {
        let suite = "volna-local-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalPlaybackStore(defaults: defaults)
        let moment = try XCTUnwrap(TrackMoment(track: songs[0], position: 16, name: "Дроп"))
        store.saveMoments([moment], scope: "account:1")
        var queue = PlaybackQueue()
        queue.replace(songs)
        store.saveQueue(try XCTUnwrap(queue.snapshot(at: 16)), scope: "account:1")
        XCTAssertEqual(store.moments(scope: "account:1").first?.id, moment.id)
        XCTAssertEqual(store.queue(scope: "account:1")?.position, 16)
        XCTAssertNil(store.queue(scope: "demo"))
        XCTAssertTrue(store.moments(scope: "account:2").isEmpty)
        store.saveMoments([], scope: "account:1")
        XCTAssertTrue(store.moments(scope: "account:1").isEmpty)
    }
}
