import XCTest
import UIKit
@testable import Volna

private final class ArtworkFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var files: [URL: Data] = [:]
    private static var reads: [URL: Int] = [:]

    static func register(_ data: Data, at url: URL) {
        lock.lock(); defer { lock.unlock() }
        files[url] = data
    }

    static func count(_ url: URL) -> Int {
        lock.lock(); defer { lock.unlock() }
        return reads[url, default: 0]
    }

    static func clear(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        files.removeValue(forKey: url)
        reads.removeValue(forKey: url)
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "cover-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        let data = Self.files[url]
        Self.reads[url, default: 0] += 1
        Self.lock.unlock()
        let status = data == nil ? 404 : 200
        let headers = ["Content-Type": "image/png", "Content-Length": String(data?.count ?? 0)]
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let data { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor final class ArtworkRepositoryTests: XCTestCase {
    private func fixtureURL() throws -> URL {
        try XCTUnwrap(URL(string: "https://cover-fixture.invalid/\(UUID().uuidString)"))
    }

    private func repository() -> ArtworkRepository {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ArtworkFixtureProtocol.self]
        config.urlCache = nil
        return ArtworkRepository(session: URLSession(configuration: config))
    }

    private func cover() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 520, height: 520), format: format).pngData {
            $0.cgContext.setFillColor(UIColor.purple.cgColor)
            $0.cgContext.fill(CGRect(x: 0, y: 0, width: 520, height: 520))
        }
    }

    func testArtworkSharesDownloadAcrossSizesAndCachesDecodedImages() async throws {
        let url = try fixtureURL()
        ArtworkFixtureProtocol.register(cover(), at: url)
        defer { ArtworkFixtureProtocol.clear(url) }
        let cache = repository()
        let small = ArtworkRequest(url: url, displayPixels: 86)
        let large = ArtworkRequest(url: url, displayPixels: 495)
        async let avatar = cache.bitmap(for: small)
        async let player = cache.bitmap(for: large)
        let (thumb, full) = try await (avatar, player)
        XCTAssertLessThanOrEqual(thumb.image.width, 96)
        XCTAssertGreaterThan(full.image.width, thumb.image.width)
        XCTAssertEqual(ArtworkFixtureProtocol.count(url), 1)
        XCTAssertTrue(cache.cached(small) === thumb)
        let revisited = try await cache.bitmap(for: small)
        XCTAssertTrue(revisited === thumb)
        XCTAssertEqual(ArtworkFixtureProtocol.count(url), 1)
    }

    func testInvalidDataAndDifferentURLDoNotReplaceAnExistingCover() async throws {
        let first = try fixtureURL(), wrong = try fixtureURL()
        ArtworkFixtureProtocol.register(cover(), at: first)
        ArtworkFixtureProtocol.register(Data("not an image".utf8), at: wrong)
        defer { ArtworkFixtureProtocol.clear(first); ArtworkFixtureProtocol.clear(wrong) }
        let cache = repository()
        let visible = ArtworkRequest(url: first, displayPixels: 40)
        let bad = ArtworkRequest(url: wrong, displayPixels: 40)
        let bitmap = try await cache.bitmap(for: visible)
        do {
            _ = try await cache.bitmap(for: bad)
            XCTFail("Invalid image data must not be cached")
        } catch { }
        XCTAssertNil(cache.cached(bad))
        XCTAssertTrue(cache.cached(visible) === bitmap)
    }
}
