import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum ManualRotation {
    /// Called only by a user tap. Never follows redirects, records response bodies, or logs URLs.
    static func send(to url: URL) async throws -> Int {
        guard url.scheme?.lowercased() == "https" else { throw AppProblem.link }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let response: URLResponse
        do {
            // Stop at the response headers; the provider's body might echo the secret link or contain arbitrary data.
            (_, response) = try await session.bytes(for: request)
        } catch { throw AppProblem.rotationNetwork }
        guard let http = response as? HTTPURLResponse else { throw AppProblem.rotationNetwork }
        switch http.statusCode {
        case 200...299: return http.statusCode
        case 300...399: throw AppProblem.transport
        default: throw AppProblem.rotationDenied(http.statusCode)
        }
    }
}
