import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class ArtistDiscographyTests: XCTestCase {
    private func page(_ json: String) throws -> ArtistReleasePage {
        try JSONDecoder().decode(ArtistReleasePage.self, from: Data(json.utf8))
    }
    private func album(_ id: String, _ title: String, date: String? = nil, year: Int? = nil, type: String? = nil) -> Album {
        Album(id: MusicID(id), title: title, year: year, type: type, releaseDate: date)
    }
    private func ids(_ result: [Album]) -> [String] { result.map(\.id.value) }

    func testOwnAppearancesAndDatesAreNotConfused() throws {
        let own = [
            album("10", "Zeta", date: "2025-03-16T00:00:00+03:00", type: "single"),
            album("11", "Alpha", date: "2025-12-01", type: "album"),
            album("12", "Beta", year: 2025, type: "ep"),
            album("13", "No date"),
            album("14", "Future", date: "2099-01-01", type: "single"),
        ]
        let guest = [own[0], album("15", "Earlier guest", date: "2024-12-31", type: "single")]
        let catalog = ArtistDiscography(primary: own, appearances: guest, complete: true)
        XCTAssertEqual(catalog.loadedCount, 6)
        XCTAssertEqual(ids(catalog.albums(filter: .appearsOn)), ["15"])
        XCTAssertEqual(ids(catalog.albums(filter: .ep)), ["12"])
        XCTAssertEqual(ids(catalog.albums(filter: .single)), ["14", "10"])
        XCTAssertEqual(ids(catalog.albums(sort: .newest)), ["14", "11", "10", "12", "15", "13"])
        XCTAssertEqual(ids(catalog.albums(sort: .oldest)), ["15", "10", "11", "12", "14", "13"])
        XCTAssertEqual(ids(catalog.albums(sort: .title)), ["11", "12", "15", "14", "13", "10"])
        let today = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-04-01T00:00:00Z"))
        XCTAssertEqual(catalog.latestRelease(asOf: today)?.id.value, "11")
        XCTAssertFalse(catalog.latestReleaseIsCertain(asOf: today))
        let precise = ArtistDiscography(primary: [own[0], own[1], own[4]], appearances: guest, complete: true)
        XCTAssertTrue(precise.latestReleaseIsCertain(asOf: today))
        let guestOnly = ArtistDiscography(primary: [own[3], own[4]], appearances: guest, complete: true)
        XCTAssertNil(guestOnly.latestRelease(asOf: today))
    }

    func testDatesPreserveCalendarDayAndReadLegacyAlbumJSON() throws {
        let legacy = try JSONDecoder().decode(Album.self, from: Data(#"{"id":7,"title":"Legacy","year":2024}"#.utf8))
        XCTAssertEqual(legacy.releaseDateLabel, "2024")
        let current = try JSONDecoder().decode(Album.self, from: Data(#"{"id":"7","title":"Current","year":"2024","releaseDate":"2024-02-29T23:19:42.123-08:00","type":"single"}"#.utf8))
        XCTAssertEqual(current.releaseDateLabel, "29.02.2024")
        XCTAssertEqual(current.releaseFilter, .single)
        XCTAssertEqual(try JSONDecoder().decode(Album.self, from: JSONEncoder().encode(current)), current)
        XCTAssertEqual(album("7", "Bad day", date: "2023-02-29", year: 2001).releaseDateLabel, "2001")
        XCTAssertNil(album("7", "Bad JSON field", date: "2026-10-10no").releaseDateLabel)
        XCTAssertNil(album("7", "Year absent", year: 0).releaseDateLabel)
        XCTAssertEqual(album("7", "Unknown", type: "unknowntype").releaseFilter, .other)
    }

    func testContinuesEachFeedOnlyWithItsValidPager() throws {
        let sample = album("99", "Preview-only")
        var catalog = ArtistDiscography(primary: [sample])
        let first = try page(#"{"albums":[{"id":1,"title":"First"}],"pager":{"total":2,"page":0,"perPage":1}}"#)
        let second = try page(#"{"albums":[{"id":2,"title":"Second"}],"pager":{"total":2,"page":1,"perPage":1}}"#)
        let empty = try page(#"{"albums":[],"pager":{"total":0,"page":0,"perPage":20}}"#)
        catalog.receive(first, feed: .direct, requestedPage: 0)
        catalog.markFailed(.appearances)
        XCTAssertTrue(catalog.failedFeeds)
        XCTAssertEqual(catalog.nextPage(for: .direct), 1)
        XCTAssertEqual(catalog.nextPage(for: .appearances), 0)
        XCTAssertEqual(catalog.loadedCount, 2)
        catalog.receive(empty, feed: .appearances, requestedPage: 0)
        catalog.receive(second, feed: .direct, requestedPage: 1)
        XCTAssertFalse(catalog.needsMore)
        XCTAssertFalse(catalog.failedFeeds)
        XCTAssertTrue(catalog.isComplete)
        XCTAssertEqual(ids(catalog.albums()), ["1", "2"])
    }

    func testStopsRepeatedWrongOrMalformedPagesAndNeverMeansAll() throws {
        let data = try page(#"{"albums":[{"id":1,"title":"Sample"},null,{"id":9,"error":"not-found"}]}"#)
        XCTAssertEqual(data.rawAlbumCount, 3)
        XCTAssertEqual(data.albums.count, 1)
        let empty = try page(#"{"albums":[],"pager":{"total":0,"page":0,"perPage":20}}"#)
        var noPager = ArtistDiscography()
        noPager.receive(data, feed: .direct, requestedPage: 0)
        noPager.receive(empty, feed: .appearances, requestedPage: 0)
        XCTAssertTrue(noPager.isPartial)
        XCTAssertFalse(noPager.isComplete)
        XCTAssertEqual(ids(noPager.albums()), ["1"])
        let first = try page(#"{"albums":[{"id":1,"title":"First"}],"pager":{"total":20,"page":0,"perPage":1}}"#)
        let repetition = try page(#"{"albums":[{"id":1,"title":"First"}],"pager":{"total":20,"page":1,"perPage":1}}"#)
        for repeatedPage in [first, repetition] {
            var repeated = ArtistDiscography()
            repeated.receive(first, feed: .direct, requestedPage: 0)
            repeated.receive(empty, feed: .appearances, requestedPage: 0)
            repeated.receive(repeatedPage, feed: .direct, requestedPage: 1)
            XCTAssertTrue(repeated.isPartial)
            XCTAssertEqual(ids(repeated.albums()), ["1"])
        }
    }
}
