import XCTest
@testable import Volna

final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    static var response: (Int, Data) = (200, Data())
    static var receivedAuthorization: String?
    static var handler: ((URLRequest) -> (Int, Data))?
    static var authorizations: [String: String] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.receivedAuthorization = request.value(forHTTPHeaderField: "Authorization")
        Self.authorizations[request.url!.host!] = Self.receivedAuthorization ?? "none"
        let handler = Self.handler
        let fallback = Self.response
        Self.lock.unlock()
        let response = handler?(request) ?? fallback
        let reply = HTTPURLResponse(url: request.url!, statusCode: response.0, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.1)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class APIContractTests: XCTestCase {
    private func api(status: Int = 200, json: String, credentials: AuthTokens? = nil) -> YandexAPI {
        StubURLProtocol.response = (status, Data(json.utf8))
        StubURLProtocol.handler = nil; StubURLProtocol.authorizations = [:]
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return YandexAPI(session: URLSession(configuration: config), credentials: credentials)
    }
    func testSearchDecodesLargeIDAndPaginationWithoutLogin() async throws {
        let api = api(json: #"{"result":{"tracks":{"results":[{"id":9007199254740993,"title":"Тест","artists":[{"id":"7","name":"Артист"}],"durationMs":180000}],"total":21,"perPage":20}}}"#)
        let result = try await api.search("Тест")
        XCTAssertEqual(result.tracks.first?.id.value, "9007199254740993")
        XCTAssertTrue(result.hasMore)
        XCTAssertNil(StubURLProtocol.receivedAuthorization)
    }
    func testForbiddenProducesAccountAccessMessage() async {
        let api = api(status: 403, json: "{}")
        do { _ = try await api.search("test"); XCTFail("Expected access error") }
        catch MusicError.forbidden {} catch { XCTFail("Wrong error: \(error)") }
    }
    func testNoCompatibleStreamDoesNotPretendToPlay() async {
        let api = api(json: #"{"result":[]}"#)
        do { _ = try await api.stream(for: Track(id: "1", title: "Тест", artist: "Тест")); XCTFail("Expected unavailable") }
        catch MusicError.unavailable {} catch { XCTFail("Wrong error: \(error)") }
    }
    func testFullStreamWinsOverPreviewAndTokenNeverGoesToCDN() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        StubURLProtocol.handler = { request in
            if request.url!.host == "api.music.yandex.net" {
                return (200, Data(#"{"result":[{"codec":"mp3","bitrateInKbps":128,"preview":true,"downloadInfoUrl":"https://fixture.yandex.net/preview","direct":true},{"codec":"mp3","bitrateInKbps":320,"preview":false,"downloadInfoUrl":"https://fixture.yandex.net/info","direct":false}]}"#.utf8))
            }
            return (200, Data("<download-info><host>fixture.yandex.net</host><path>/fixture.mp3</path><ts>42</ts><s>abc</s></download-info>".utf8))
        }
        let stream = try await api.stream(for: Track(id: "1", title: "Тест", artist: "Тест"))
        XCTAssertFalse(stream.preview)
        XCTAssertEqual(stream.bitrate, 320)
        XCTAssertEqual(stream.url.host, "fixture.yandex.net")
        XCTAssertTrue(stream.url.path.hasSuffix("/42/fixture.mp3"))
        XCTAssertEqual(StubURLProtocol.authorizations["api.music.yandex.net"], "OAuth fixture-token")
        XCTAssertEqual(StubURLProtocol.authorizations["fixture.yandex.net"], "none")
    }
    func testMissingLRCFallsBackToUnsynchronizedText() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        StubURLProtocol.handler = { request in
            if request.url!.host == "api.music.yandex.net" {
                let format = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "format" })?.value
                if format == "LRC" { return (404, Data("{}".utf8)) }
                return (200, Data(#"{"result":{"downloadUrl":"https://fixture.yandex.net/lyrics"}}"#.utf8))
            }
            return (200, Data("Первое предложение\nВторое предложение".utf8))
        }
        let lyrics = try await api.lyrics(for: Track(id: "1", title: "Тест", artist: "Тест"))
        XCTAssertEqual(lyrics.lines.count, 2)
        XCTAssertFalse(lyrics.synchronized)
        XCTAssertEqual(StubURLProtocol.authorizations["fixture.yandex.net"], "none")
    }
    func testUnexpectedStreamHostIsRejected() async {
        let api = api(json: #"{"result":[{"codec":"mp3","preview":false,"downloadInfoUrl":"https://unrelated.example/audio","direct":true}]}"#)
        do { _ = try await api.stream(for: Track(id: "1", title: "Тест", artist: "Тест")); XCTFail("Expected rejection") }
        catch MusicError.invalidResponse {} catch { XCTFail("Wrong error: \(error)") }
    }
}
