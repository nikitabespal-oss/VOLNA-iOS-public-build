import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class QueueAndModelsTests: XCTestCase {
    private let songs = (1...3).map { Track(id: String($0), title: "Трек \($0)", artist: "Тест") }
    func testEndDoesNotLoopUnlessRequested() {
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 2)
        XCTAssertNil(queue.next(automatic: true))
        queue.repeatMode = .all
        XCTAssertEqual(queue.next()?.id.value, "1")
        queue.repeatMode = .one
        XCTAssertEqual(queue.next(automatic: true)?.id.value, "1")
        XCTAssertEqual(queue.next()?.id.value, "2")
    }
    func testShufflePreservesCurrentAndRestoresOriginal() {
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        queue.toggleShuffle()
        XCTAssertEqual(queue.current?.id.value, "2")
        XCTAssertEqual(Set(queue.tracks.map(\.id)).count, 3)
        queue.toggleShuffle()
        XCTAssertEqual(queue.tracks.map(\.id.value), ["1", "2", "3"])
        XCTAssertEqual(queue.index, 1)
    }
    func testRadioRefillPreservesCurrentTrackAndFiltersDuplicates() {
        var queue = PlaybackQueue()
        queue.replace(Array(songs.prefix(2)), startingAt: 1)
        queue.append([songs[1], songs[2], songs[2]])
        XCTAssertEqual(queue.current?.id.value, "2")
        XCTAssertEqual(queue.tracks.map(\.id.value), ["1", "2", "3"])
        XCTAssertEqual(queue.next()?.id.value, "3")
    }
    func testIDsAcceptLargeIntegersAndStringsWithoutRounding() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(MusicID.self, from: Data("9007199254740993".utf8)).value, "9007199254740993")
        XCTAssertEqual(try decoder.decode(MusicID.self, from: Data("\"123:456\"".utf8)).value, "123:456")
    }
    func testCollaboratorsStayInCreditOrderWithoutDuplicateDestinations() throws {
        let song = try JSONDecoder().decode(Track.self, from: Data(#"{"id":"1","title":"Совместный трек","artists":[{"id":"11","name":"Первый"},{"id":"22","name":"Второй"},{"id":"11","name":"Первый"}]}"#.utf8))
        XCTAssertEqual(song.creditedArtists.map(\.id.value), ["11", "22"])
        XCTAssertEqual(song.artistName, "Первый, Второй")
    }
    func testLinksRequireYandexHostAndCorrectStructure() throws {
        XCTAssertEqual(MusicLink(url: try XCTUnwrap(URL(string: "https://music.yandex.ru/album/1/track/2"))), .track("2"))
        XCTAssertEqual(MusicLink(url: try XCTUnwrap(URL(string: "https://music.yandex.ru/track/2"))), .track("2"))
        XCTAssertNil(MusicLink(url: try XCTUnwrap(URL(string: "https://evil.example/album/1/track/2"))))
        XCTAssertNil(MusicLink(url: try XCTUnwrap(URL(string: "https://music.yandex.ru/album/1/track/2/extra"))))
    }
}
