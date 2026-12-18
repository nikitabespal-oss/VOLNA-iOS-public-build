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
    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var result = Data(), buffer = [UInt8](repeating: 0, count: 2048)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            result.append(contentsOf: buffer.prefix(count))
        }
        return result
    }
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
    func testWaveUsesJSONSeedsAndDoesNotCheckPlus() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/rotor/session/new")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "OAuth fixture-token")
            let body = try? JSONSerialization.jsonObject(with: StubURLProtocol.body(of: request)) as? [String: Any]
            XCTAssertEqual(body?["seeds"] as? [String], ["user:onyourwave", "settingDiversity:discover"])
            XCTAssertEqual(body?["queue"] as? [String], [])
            return (200, Data(#"{"result":{"radioSessionId":"session-1","batchId":"batch-1","sequence":[{"track":{"id":"101","title":"Рекомендация"}}]}}"#.utf8))
        }
        let batch = try await api.startWave(seeds: ["user:onyourwave", "settingDiversity:discover"])
        XCTAssertEqual(batch.radioSessionId, "session-1")
        XCTAssertEqual(batch.tracks.map(\.id.value), ["101"])
    }

    func testCompatibleStreamRequestsDifferentAuthorizedCodecWithoutChangingPreference() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        api.audioQuality = .high
        var requests: [(String, String)] = []
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/get-file-info")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "OAuth fixture-token")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let codecs = query.first(where: { $0.name == "codecs" })?.value ?? ""
            let quality = query.first(where: { $0.name == "quality" })?.value ?? ""
            XCTAssertEqual(query.first(where: { $0.name == "transports" })?.value, "raw")
            XCTAssertEqual(query.first(where: { $0.name == "trackId" })?.value, "101")
            requests.append((codecs, quality))
            if codecs == "aac-mp4,aac,mp3" {
                return (200, Data(#"{"result":{"downloadInfo":{"trackId":"101","codec":"aac-mp4","transport":"raw","url":"https://fixture.yandex.net/first?sig=one"}}}"#.utf8))
            }
            return (200, Data(#"{"result":{"downloadInfo":{"trackId":"101","codec":"mp3","transport":"raw","url":"https://fixture.yandex.net/other?sig=two"}}}"#.utf8))
        }
        let track = Track(id: "101", title: "Тест", artist: "Тест")
        let first = try await api.stream(for: track)
        let original = try XCTUnwrap(first.identity)
        let second = try await api.compatibleStream(for: track, excluding: original)
        XCTAssertEqual(second.identity?.format, .mp3)
        XCTAssertTrue(second.identity?.isAlternative(to: original) == true)
        XCTAssertEqual(requests.map { $0.0 }, ["aac-mp4,aac,mp3", "mp3,aac"])
        XCTAssertEqual(requests.map { $0.1 }, ["hq", "nq"])
        XCTAssertEqual(api.audioQuality, .high)
    }

    func testCompatibleCatalogPrefersDifferentFullRenditionOverDuplicateOrPreview() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        StubURLProtocol.handler = { request in
            if request.url?.path == "/tracks/101/download-info" {
                return (200, Data(#"{"result":[{"codec":"mp3","bitrateInKbps":320,"direct":true,"downloadInfoUrl":"https://fixture.yandex.net/first?sig=c"},{"codec":"mp3","bitrateInKbps":256,"direct":true,"preview":true,"downloadInfoUrl":"https://fixture.yandex.net/preview"},{"codec":"aac","bitrateInKbps":192,"direct":true,"preview":false,"downloadInfoUrl":"https://fixture.yandex.net/alternate"}]}"#.utf8))
            }
            let asksAll = request.url?.absoluteString.contains("aac-mp4") == true
            let codec = asksAll ? "aac-mp4" : "mp3"
            let sig = asksAll ? "a" : "b"
            let json = "{\"result\":{\"downloadInfo\":{\"trackId\":\"101\",\"codec\":\"\(codec)\",\"transport\":\"raw\",\"url\":\"https://fixture.yandex.net/first?sig=\(sig)\"}}}"
            return (200, Data(json.utf8))
        }
        let track = Track(id: "101", title: "Тест", artist: "Тест")
        let first = try await api.stream(for: track)
        let original = try XCTUnwrap(first.identity)
        let next = try await api.compatibleStream(for: track, excluding: original)
        XCTAssertEqual(next.url.path, "/alternate")
        XCTAssertEqual(next.identity?.format, .aac)
        XCTAssertFalse(next.preview)
    }

    func testCompatibleAccessDenialDoesNotTryAnotherEndpoint() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        var requests: [String] = []
        StubURLProtocol.handler = { request in requests.append(request.url?.path ?? ""); return (403, Data("{}".utf8)) }
        let failed = PlaybackStreamIdentity(format: .aacMP4, transport: .direct, fingerprint: "source-a")
        do {
            _ = try await api.compatibleStream(for: Track(id: "101", title: "Тест", artist: "Тест"), excluding: failed)
            XCTFail("No substitute after access denial")
        } catch MusicError.forbidden {} catch { XCTFail("Unexpected error: \(error)") }
        XCTAssertEqual(requests, ["/get-file-info"])
    }

    func testInitialAccessDenialDoesNotTryAnotherTransportOrEndpoint() async throws {
        for status in [403, 451] {
            let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
            api.audioQuality = .high
            var requests: [String] = []
            StubURLProtocol.handler = { request in requests.append(request.url?.path ?? ""); return (status, Data("{}".utf8)) }
            do {
                _ = try await api.stream(for: Track(id: "101", title: "Тест", artist: "Тест"))
                XCTFail("No substitute after initial access denial")
            } catch MusicError.forbidden {} catch { XCTFail("Unexpected error: \(error)") }
            XCTAssertEqual(requests, ["/get-file-info"])
        }
    }

    func testStandardInitialRequestPrefersMP3ButHonorsProviderSelectedAAC() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        var requests = 0
        StubURLProtocol.handler = { request in
            requests += 1
            XCTAssertEqual(request.url?.path, "/get-file-info")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertEqual(query.first(where: { $0.name == "codecs" })?.value, "mp3,aac-mp4,aac")
            XCTAssertEqual(query.first(where: { $0.name == "quality" })?.value, "nq")
            return (200, Data(#"{"result":{"downloadInfo":{"trackId":"101","codec":"aac-mp4","transport":"raw","url":"https://fixture.yandex.net/provider-asset"}}}"#.utf8))
        }
        let chosen = try await api.stream(for: Track(id: "101", title: "Тест", artist: "Тест"))
        XCTAssertEqual(chosen.identity?.format, .aacMP4)
        XCTAssertEqual(requests, 1)
    }
    func testWaveRefillAndFeedbackContracts() async throws {
        let api = api(json: "{}")
        StubURLProtocol.handler = { request in
            let body = try? JSONSerialization.jsonObject(with: StubURLProtocol.body(of: request)) as? [String: Any]
            if request.url?.path.hasSuffix("/tracks") == true {
                XCTAssertEqual(body?["queue"] as? [String], ["101:11"])
                return (200, Data(#"{"result":{"batchId":"batch-2","sequence":[],"unknownSession":true}}"#.utf8))
            }
            XCTAssertEqual(request.url?.path, "/rotor/session/session-1/feedback")
            XCTAssertEqual(body?["batchId"] as? String, "batch-1")
            let event = body?["event"] as? [String: Any]
            XCTAssertEqual(event?["type"] as? String, "skip")
            XCTAssertEqual(event?["trackId"] as? String, "101")
            XCTAssertEqual(event?["totalPlayedSeconds"] as? Double, 12.5)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            XCTAssertNotNil(formatter.date(from: event?["timestamp"] as? String ?? ""))
            return (200, Data(#"{"result":{}}"#.utf8))
        }
        let batch = try await api.waveTracks(session: "session-1", queue: ["101:11"])
        XCTAssertEqual(batch.unknownSession, true)
        try await api.waveFeedback(session: "session-1", batch: "batch-1", type: "skip", track: "101", played: 12.5)
    }
    func testRecommendationsDecodePersonalPlaylistsAndIgnoreUnknownEntities() async throws {
        let api = api(json: #"{"result":{"blocks":[{"id":"personal","title":"Для тебя","entities":[{"type":"personal-playlist","data":{"playlist":{"kind":1,"title":"Плейлист дня","owner":{"uid":7}}}},{"type":"unknown","data":{}},{"type":"album","data":{"id":"3","title":"Новый релиз"}}]}]}}"#)
        let sections = try await api.recommendations(user: "7")
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].playlists.first?.title, "Плейлист дня")
        XCTAssertEqual(sections[0].albums.first?.id.value, "3")
    }
    func testGuestChartUsesNestedPlaylistFromLiveAPIShape() async throws {
        let api = api(json: #"{"result":{"title":"Чарт","chart":{"kind":1,"title":"Чарт","owner":{"uid":7},"tracks":[{"track":{"id":"101","title":"Трек"}}]}}}"#)
        let sections = try await api.recommendations()
        XCTAssertEqual(sections.first?.tracks.first?.id.value, "101")
        XCTAssertNil(StubURLProtocol.receivedAuthorization)
    }
    func testModernRawStreamWorksWithoutPlusStatusAndKeepsClientSignatureHeader() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/get-file-info")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Yandex-Music-Client"), "YandexMusicDesktopAppWindows/5.95.0")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertEqual(query.first { $0.name == "transports" }?.value, "raw")
            XCTAssertEqual(query.first { $0.name == "quality" }?.value, "nq")
            XCTAssertFalse(query.first { $0.name == "sign" }?.value?.isEmpty ?? true)
            return (200, Data(#"{"result":{"downloadInfo":{"trackId":"101","codec":"mp3","bitrate":192,"transport":"raw","url":"https://fixture.yandex.net/full.mp3"}}}"#.utf8))
        }
        let stream = try await api.stream(for: Track(id: "101", title: "Тест", artist: "Тест"))
        XCTAssertFalse(stream.preview)
        XCTAssertEqual(stream.url.path, "/full.mp3")
    }
    func testUnavailableHighQualityFallsBackToStandardFullStream() async throws {
        let api = api(json: "{}", credentials: AuthTokens(accessToken: "fixture-token", refreshToken: nil, expiresAt: nil))
        api.audioQuality = .high
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/get-file-info")
            let quality = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "quality" }?.value
            if quality == "hq" { return (403, Data("{}".utf8)) }
            return (200, Data(#"{"result":{"downloadInfo":{"trackId":"101","codec":"mp3","bitrate":192,"transport":"raw","url":"https://fixture.yandex.net/full.mp3"}}}"#.utf8))
        }
        let stream = try await api.stream(for: Track(id: "101", title: "Тест", artist: "Тест"))
        XCTAssertFalse(stream.preview)
        XCTAssertEqual(stream.bitrate, 192)
    }
}
