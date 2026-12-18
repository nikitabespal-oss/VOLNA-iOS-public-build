import XCTest
@testable import Volna

@MainActor final class ArtistDiscographyAPITests: XCTestCase {
    func testRealArtistRoutesLoadAndContinueIndependentlyThroughExistingClient() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        var requests: [(path: String, page: String)] = []
        let requestLock = NSLock()
        StubURLProtocol.response = (418, Data())
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let page = query.first(where: { $0.name == "page" })?.value ?? ""
            requestLock.withLock { requests.append((path, page)) }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "OAuth fixture")
            if path.hasSuffix("/brief-info") {
                return (200, Data(#"{"result":{"artist":{"id":7,"name":"Fixture Artist"},"albums":[{"id":20,"title":"Teaser"}]}}"#.utf8))
            }
            XCTAssertEqual(query.first(where: { $0.name == "page-size" })?.value, "20")
            XCTAssertEqual(query.first(where: { $0.name == "sort-by" })?.value, "year")
            switch (path, page) {
            case ("/artists/7/direct-albums", "0"):
                return (200, Data(#"{"result":{"albums":[{"id":20,"title":"December","releaseDate":"2025-12-20","type":"single"}],"pager":{"total":2,"page":0,"perPage":1}}}"#.utf8))
            case ("/artists/7/direct-albums", "1"):
                return (200, Data(#"{"result":{"albums":[{"id":21,"title":"September","releaseDate":"2025-09-11","type":"album"}],"pager":{"total":2,"page":1,"perPage":1}}}"#.utf8))
            case ("/artists/7/also-albums", "0"):
                return (200, Data(#"{"result":{"albums":[{"id":30,"title":"Featuring","releaseDate":"2025-12-21"}],"pager":{"total":1,"page":0,"perPage":20}}}"#.utf8))
            default: return (500, Data())
            }
        }
        defer { StubURLProtocol.handler = nil }
        let api = YandexAPI(session: URLSession(configuration: config), credentials: AuthTokens(accessToken: "fixture", refreshToken: nil, expiresAt: nil))
        let artist = try await api.artist("7")
        XCTAssertEqual(artist.artist.id.value, "7")
        var catalog = ArtistDiscography(primary: artist.albums ?? [], appearances: artist.alsoAlbums ?? [])
        catalog = try await api.artistDiscography("7", current: catalog)
        XCTAssertTrue(catalog.needsMore)
        XCTAssertEqual(catalog.nextPage(for: .direct), 1)
        XCTAssertNil(catalog.nextPage(for: .appearances))
        catalog = try await api.artistDiscography("7", current: catalog)
        XCTAssertTrue(catalog.isComplete)
        XCTAssertEqual(catalog.loadedCount, 3)
        XCTAssertEqual(catalog.latestRelease?.id.value, "20")
        XCTAssertEqual(catalog.albums(filter: .appearsOn).first?.id.value, "30")
        let snapshot = requestLock.withLock { requests }
        XCTAssertEqual(snapshot.filter { $0.path.hasSuffix("/also-albums") }.map { $0.page }, ["0"])
        XCTAssertEqual(snapshot.filter { $0.path.hasSuffix("/direct-albums") }.map { $0.page }, ["0", "1"])
    }

    func testForbiddenFeedRetainsBriefInfoAndRetriesOnlyUnfinishedFeed() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            if request.url?.path.hasSuffix("/direct-albums") == true { return (403, Data()) }
            return (200, Data(#"{"result":{"albums":[],"pager":{"total":0,"page":0,"perPage":20}}}"#.utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let api = YandexAPI(session: URLSession(configuration: config))
        let brief = Album(id: MusicID("60"), title: "Known release", year: 2024)
        let state = try await api.artistDiscography("7", current: ArtistDiscography(primary: [brief]))
        XCTAssertEqual(state.albums().map(\.id.value), ["60"])
        XCTAssertTrue(state.failedFeeds)
        XCTAssertFalse(state.isComplete)
        XCTAssertEqual(state.nextPage(for: .direct), 0)
        XCTAssertNil(state.nextPage(for: .appearances))
    }
}
