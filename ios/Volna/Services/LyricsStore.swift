import Foundation
import CryptoKit

@MainActor final class LyricsStore {
    private let api: YandexAPI
    private var memory: [String: LyricsDocument] = [:]
    private var order: [String] = []
    private struct Pending { let id: UUID; let task: Task<LyricsDocument, Error> }
    private var pending: [String: Pending] = [:]
    private var generation = UUID()
    private var scope = "anonymous"
    private let root: URL
    init(api: YandexAPI, directory: URL? = nil) {
        self.api = api
        root = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("VOLNA-Lyrics", isDirectory: true)
    }
    func setScope(_ scope: String) {
        guard self.scope != scope else { return }
        generation = UUID(); pending.values.forEach { $0.task.cancel() }; pending = [:]; memory = [:]; order = []
        self.scope = scope
    }
    func cached(_ song: Track) -> LyricsDocument? { memory[song.playbackID] }
    func document(for song: Track, demo: Bool, persist: Bool) async throws -> LyricsDocument {
        let key = song.playbackID
        if let value = memory[key] { return value }
        let file = fileURL(key)
        if persist, let data = try? Data(contentsOf: file), data.count < 2_000_000,
           let value = try? JSONDecoder().decode(LyricsDocument.self, from: data) {
            remember(value, key: key); return value
        }
        let expected = generation
        let task: Task<LyricsDocument, Error>
        let requestID: UUID
        if let existing = pending[key] { task = existing.task; requestID = existing.id }
        else {
            requestID = UUID()
            task = Task { [api] in
                if demo, song.id.value.hasPrefix("demo-"), let url = Bundle.main.url(forResource: "volna-demo", withExtension: "lrc") {
                    return LyricsParser.parse(try String(contentsOf: url, encoding: .utf8))
                }
                return try await api.lyrics(for: song)
            }
            pending[key] = Pending(id: requestID, task: task)
        }
        defer { if generation == expected, pending[key]?.id == requestID { pending[key] = nil } }
        let value = try await task.value
        guard generation == expected else { throw CancellationError() }
        remember(value, key: key)
        if persist, let data = try? JSONEncoder().encode(value), data.count < 2_000_000 {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            trimDisk(file.deletingLastPathComponent())
        }
        return value
    }
    func clear() {
        generation = UUID(); pending.values.forEach { $0.task.cancel() }; pending = [:]; memory = [:]; order = []
        guard let scopes = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for directory in scopes {
            guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == "json" { try? FileManager.default.removeItem(at: file) }
        }
    }
    var diskBytes: Int64 {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "json" }.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
    private func remember(_ value: LyricsDocument, key: String) {
        memory[key] = value; order.removeAll { $0 == key }; order.append(key)
        while order.count > 40 { memory[order.removeFirst()] = nil }
    }
    private func fileURL(_ key: String) -> URL {
        let scopeHash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        let keyHash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(scopeHash, isDirectory: true).appendingPathComponent(keyHash + ".json")
    }
    private func trimDisk(_ directory: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = files.filter { $0.pathExtension == "json" }.sorted {
            ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        for file in sorted.prefix(max(0, sorted.count - 100)) { try? FileManager.default.removeItem(at: file) }
    }
}
