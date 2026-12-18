import Foundation
import CoreGraphics
import ImageIO

struct ArtworkRequest: Hashable, Sendable {
    let url: URL
    let pixels: Int

    init(url: URL, displayPixels: CGFloat) {
        self.url = url
        let requested = displayPixels.isFinite ? displayPixels : 0
        pixels = [96, 192, 384, 768, 1024].first { CGFloat($0) >= requested } ?? 1024
    }

    var cacheKey: NSString { "\(pixels):\(url.absoluteString)" as NSString }
}

// The decoded CGImage is immutable. No SwiftUI/UIView state passes to the decoder.
final class ArtworkBitmap: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

@MainActor final class ArtworkRepository {
    static let shared = ArtworkRepository()

    private final class Flight<Value> {
        let task: Task<Value, Error>
        var waiters: Set<UUID> = []
        init(task: Task<Value, Error>) { self.task = task }
    }

    private let session: URLSession
    private let images = NSCache<NSString, ArtworkBitmap>()
    private let sources = NSCache<NSURL, NSData>()
    private var imageTasks: [ArtworkRequest: Flight<ArtworkBitmap>] = [:]
    private var sourceTasks: [URL: Flight<Data>] = [:]

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.httpMaximumConnectionsPerHost = 6
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 15
            self.session = URLSession(configuration: config)
        }
        // Thumbnails do not occupy the same memory as full-resolution covers.
        images.totalCostLimit = 32 * 1024 * 1024
        images.countLimit = 160
        sources.totalCostLimit = 8 * 1024 * 1024
        sources.countLimit = 48
    }

    func clear() {
        for flight in imageTasks.values { flight.task.cancel() }
        for flight in sourceTasks.values { flight.task.cancel() }
        imageTasks.removeAll()
        sourceTasks.removeAll()
        images.removeAllObjects()
        sources.removeAllObjects()
    }

    func cached(_ request: ArtworkRequest) -> ArtworkBitmap? {
        images.object(forKey: request.cacheKey)
    }

    func bitmap(for request: ArtworkRequest) async throws -> ArtworkBitmap {
        try Task.checkCancellation()
        if let image = cached(request) { return image }

        let flight: Flight<ArtworkBitmap>
        if let existing = imageTasks[request] {
            flight = existing
        } else {
            let task = Task {
                let bytes = try await source(for: request.url)
                try Task.checkCancellation()
                let result = try await Self.decode(bytes, pixels: request.pixels)
                try Task.checkCancellation()
                let image = result.image
                images.setObject(result, forKey: request.cacheKey, cost: image.bytesPerRow * image.height)
                return result
            }
            flight = Flight(task: task)
            imageTasks[request] = flight
        }
        let waiter = UUID()
        flight.waiters.insert(waiter)
        return try await withTaskCancellationHandler {
            defer { releaseImage(request, waiter: waiter) }
            let image = try await flight.task.value
            try Task.checkCancellation()
            return image
        } onCancel: { [weak self] in
            Task { @MainActor in self?.releaseImage(request, waiter: waiter) }
        }
    }

    private func source(for url: URL) async throws -> Data {
        try Task.checkCancellation()
        if let bytes = sources.object(forKey: url as NSURL) { return bytes as Data }

        let flight: Flight<Data>
        if let existing = sourceTasks[url] {
            flight = existing
        } else {
            let task = Task {
                let bytes = try await Self.download(url, session: session)
                try Task.checkCancellation()
                sources.setObject(bytes as NSData, forKey: url as NSURL, cost: bytes.count)
                return bytes
            }
            flight = Flight(task: task)
            sourceTasks[url] = flight
        }
        let waiter = UUID()
        flight.waiters.insert(waiter)
        return try await withTaskCancellationHandler {
            defer { releaseSource(url, waiter: waiter) }
            let data = try await flight.task.value
            try Task.checkCancellation()
            return data
        } onCancel: { [weak self] in
            Task { @MainActor in self?.releaseSource(url, waiter: waiter) }
        }
    }

    private func releaseImage(_ request: ArtworkRequest, waiter: UUID) {
        guard let flight = imageTasks[request], flight.waiters.remove(waiter) != nil, flight.waiters.isEmpty else { return }
        imageTasks.removeValue(forKey: request)
        flight.task.cancel()
    }

    private func releaseSource(_ url: URL, waiter: UUID) {
        guard let flight = sourceTasks[url], flight.waiters.remove(waiter) != nil, flight.waiters.isEmpty else { return }
        sourceTasks.removeValue(forKey: url)
        flight.task.cancel()
    }

    private enum ArtworkError: Error { case invalidResponse, oversized, invalidImage }

    private nonisolated static func download(_ url: URL, session: URLSession) async throws -> Data {
        let limit = 5 * 1024 * 1024
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.absoluteString.utf8.count <= 4_096 else {
            throw ArtworkError.invalidResponse
        }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              response.url?.scheme?.lowercased() == "https" else {
            bytes.task.cancel()
            throw ArtworkError.invalidResponse
        }
        guard response.expectedContentLength <= Int64(limit) else {
            bytes.task.cancel()
            throw ArtworkError.oversized
        }
        var data = Data()
        if response.expectedContentLength > 0 { data.reserveCapacity(Int(response.expectedContentLength)) }
        for try await byte in bytes {
            guard data.count < limit else {
                bytes.task.cancel()
                throw ArtworkError.oversized
            }
            data.append(byte)
        }
        return data
    }

    private nonisolated static func decode(_ data: Data, pixels: Int) async throws -> ArtworkBitmap {
        try Task.checkCancellation()
        let noCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, noCache),
              let dimensions = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = dimensions[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = dimensions[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0, height.doubleValue > 0,
              width.doubleValue <= 10_000, height.doubleValue <= 10_000,
              width.doubleValue * height.doubleValue <= 40_000_000 else { throw ArtworkError.invalidImage }
        let settings = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, settings) else { throw ArtworkError.invalidImage }
        return ArtworkBitmap(image)
    }
}
