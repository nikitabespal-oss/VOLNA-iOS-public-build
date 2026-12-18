import Foundation

public enum RepeatMode: String, CaseIterable, Codable, Equatable, Sendable { case off, all, one }

public struct QueueEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let track: Track
    init(id: UUID = UUID(), track: Track) { self.id = id; self.track = track }
}

public struct ManualQueueSnapshot: Codable, Sendable {
    public let entries: [QueueEntry]
    public let originalOrder: [UUID]
    public let currentID: UUID
    public let repeatMode: RepeatMode
    public let shuffled: Bool
    public let position: Double
}

public struct PlaybackQueue: Sendable {
    public private(set) var entries: [QueueEntry] = []
    public var tracks: [Track] { entries.map(\.track) }
    public private(set) var index: Int = 0
    public var repeatMode: RepeatMode = .off
    public private(set) var shuffled = false
    private var original: [UUID] = []
    public var current: Track? { entries.indices.contains(index) ? entries[index].track : nil }
    public init() {}

    public mutating func replace(_ tracks: [Track], startingAt index: Int = 0) {
        entries = tracks.map { QueueEntry(track: $0) }; original = entries.map(\.id)
        self.index = entries.isEmpty ? 0 : min(max(0, index), entries.count - 1)
        shuffled = false
    }

    @discardableResult public mutating func next(automatic: Bool = false) -> Track? {
        guard !entries.isEmpty else { return nil }
        if automatic, repeatMode == .one { return current }
        if index + 1 < entries.count { index += 1; return current }
        if repeatMode == .all { index = 0; return current }
        return nil
    }

    @discardableResult public mutating func previous() -> Track? {
        guard !entries.isEmpty else { return nil }
        if index > 0 { index -= 1 }
        else if repeatMode == .all { index = entries.count - 1 }
        return current
    }

    @discardableResult public mutating func select(_ index: Int) -> Track? {
        guard entries.indices.contains(index) else { return nil }
        self.index = index; return current
    }

    /// Radio batches are separate from manual insertion and retain the original duplicate policy.
    public mutating func append(_ additions: [Track]) {
        var known = Set(entries.map { $0.track.id })
        let fresh = additions.filter { known.insert($0.id).inserted }.map { QueueEntry(track: $0) }
        entries += fresh; original += fresh.map(\.id)
    }

    public mutating func insertNext(_ track: Track) {
        guard !entries.isEmpty else { replace([track]); return }
        let from = entries.indices.dropFirst(index + 1).first { entries[$0].track.playbackID == track.playbackID }
        let entry = from.map { entries.remove(at: $0) } ?? QueueEntry(track: track)
        entries.insert(entry, at: index + 1)
        guard shuffled, let currentOffset = original.firstIndex(of: entries[index].id) else {
            original = entries.map(\.id); return
        }
        original.removeAll { $0 == entry.id }
        let currentID = entries[index].id
        let updatedIndex = original.firstIndex(of: currentID) ?? min(currentOffset, max(0, original.count - 1))
        original.insert(entry.id, at: min(original.count, updatedIndex + 1))
    }

    /// Index sets here are relative to the upcoming section. The playing item/history never move.
    public mutating func removeUpcoming(at offsets: IndexSet) {
        let first = index + 1
        guard first < entries.count else { return }
        var removed: Set<UUID> = []
        for offset in offsets.reversed() where offset < entries.count - first {
            removed.insert(entries.remove(at: first + offset).id)
        }
        original.removeAll { removed.contains($0) }
    }

    public mutating func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        let first = index + 1
        guard first < entries.count else { return }
        var upcoming = Array(entries.dropFirst(first))
        guard (0...upcoming.count).contains(destination), !offsets.isEmpty,
              offsets.allSatisfy({ upcoming.indices.contains($0) }) else { return }
        let selected = offsets.map { upcoming[$0] }
        for offset in offsets.reversed() { upcoming.remove(at: offset) }
        let insert = destination - offsets.filter { $0 < destination }.count
        upcoming.insert(contentsOf: selected, at: insert)
        entries.replaceSubrange(first..., with: upcoming)
        if shuffled {
            // Reflect explicit edits among the same upcoming slots, retaining earlier history.
            let upcomingIDs = Set(upcoming.map(\.id))
            var ordering = upcoming.map(\.id).makeIterator()
            original = original.map { upcomingIDs.contains($0) ? (ordering.next() ?? $0) : $0 }
        } else { original = entries.map(\.id) }
    }

    public mutating func toggleShuffle() {
        guard entries.indices.contains(index) else { return }
        let current = entries[index]
        if shuffled {
            let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            entries = original.compactMap { byID[$0] }
            index = entries.firstIndex { $0.id == current.id } ?? 0
        } else {
            entries = [current] + entries.filter { $0.id != current.id }.shuffled()
            index = 0
        }
        shuffled.toggle()
    }

    public func snapshot(at position: Double) -> ManualQueueSnapshot? {
        guard entries.indices.contains(index) else { return nil }
        // Keep at most 400 references, including the current song, without changing the live queue.
        let start = min(max(0, index - 40), max(0, entries.count - 400))
        let window = entries.dropFirst(start).prefix(400)
        let ids = Set(window.map(\.id))
        return ManualQueueSnapshot(entries: window.map { QueueEntry(id: $0.id, track: Track(localReference: $0.track)) },
                                   originalOrder: original.filter { ids.contains($0) }, currentID: entries[index].id,
                                   repeatMode: repeatMode, shuffled: shuffled,
                                   position: position.isFinite ? min(86_400, max(0, position)) : 0)
    }

    @discardableResult public mutating func restore(_ value: ManualQueueSnapshot) -> Bool {
        guard value.entries.count <= 400, let cursor = value.entries.firstIndex(where: { $0.id == value.currentID }) else { return false }
        let identities = Set(value.entries.map(\.id))
        guard identities.count == value.entries.count else { return false }
        let order = Set(value.originalOrder)
        let validOrder = order == identities && order.count == value.originalOrder.count
        entries = value.entries.map { QueueEntry(id: $0.id, track: Track(localReference: $0.track)) }
        original = validOrder ? value.originalOrder : entries.map(\.id)
        index = cursor; repeatMode = value.repeatMode; shuffled = value.shuffled && validOrder
        return true
    }
}
