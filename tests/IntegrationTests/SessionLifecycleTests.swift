import XCTest
@testable import Volna

@MainActor private final class MemoryTokens: TokenStorage {
    var tokens: AuthTokens? = AuthTokens(accessToken: "saved-account-fixture", refreshToken: nil, expiresAt: nil)
    var reads = 0, writes = 0, deletions = 0
    func read() throws -> AuthTokens? { reads += 1; return tokens }
    func save(_ tokens: AuthTokens) throws { writes += 1; self.tokens = tokens }
    func clear() throws { deletions += 1; tokens = nil }
}

@MainActor final class SessionLifecycleTests: XCTestCase {
    func testDemoNeverTouchesSavedCredentials() async {
        let storage = MemoryTokens()
        let model = AppModel(api: YandexAPI(storage: storage))
        model.enterDemo()
        XCTAssertTrue(model.isDemo)
        XCTAssertNil(model.message)
        model.signOut()
        XCTAssertEqual(storage.reads + storage.writes + storage.deletions, 0)
        XCTAssertEqual(storage.tokens?.accessToken, "saved-account-fixture")
    }

    func testDismissingSuccessfulDeviceLoginDoesNotCancelLibraryOrKeepDemoTracks() async throws {
        StubURLProtocol.authorizations = [:]
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            let body: String
            switch path {
            case "/device/code":
                body = #"{"device_code":"fixture","user_code":"ABCD","verification_url":"https://ya.ru/device","expires_in":30,"interval":1}"#
            case "/token": body = #"{"access_token":"signed-in-fixture","expires_in":3600}"#
            case "/account/status": body = #"{"result":{"account":{"uid":"7","displayName":"Пользователь"}}}"#
            case "/users/7/likes/tracks":
                Thread.sleep(forTimeInterval: 0.15)
                body = #"{"result":{"library":{"tracks":[{"id":"101"}]}}}"#
            case "/tracks": body = #"{"result":[{"id":"101","title":"Личный трек","artists":[{"id":"8","name":"Артист"}]}]}"#
            case "/users/7/playlists/list": body = #"{"result":[]}"#
            default: return (404, Data("{}".utf8))
            }
            return (200, Data(body.utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let storage = MemoryTokens()
        let model = AppModel(api: YandexAPI(session: URLSession(configuration: configuration), storage: storage))
        model.enterDemo()
        model.beginLogin()
        for _ in 0..<400 {
            if model.account != nil { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(model.account)
        model.cancelLogin() // Same callback as the login sheet's onDismiss.
        for _ in 0..<200 {
            if !model.libraryLoading { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(model.isDemo)
        XCTAssertEqual(model.likedTracks.map(\.id.value), ["101"])
        XCTAssertTrue(model.recent.isEmpty)
        XCTAssertEqual(storage.tokens?.accessToken, "signed-in-fixture")
        XCTAssertNil(model.libraryError)
    }
}
