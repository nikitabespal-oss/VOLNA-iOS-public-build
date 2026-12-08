import Foundation

public enum RepeatMode: String, CaseIterable, Sendable { case off, all, one }

public struct PlaybackQueue: Sendable {
    public private(set) var tracks: [Track] = []
    public private(set) var index: Int = 0
    public var repeatMode: RepeatMode = .off
    public private(set) var shuffled = false
    private var original: [Track] = []
    public var current: Track? { tracks.indices.contains(index) ? tracks[index] : nil }
    public init() {}
    public mutating func replace(_ tracks: [Track], startingAt index: Int = 0) {
        self.tracks = tracks; original = tracks
        self.index = tracks.isEmpty ? 0 : min(max(0, index), tracks.count - 1)
        shuffled = false
    }
    @discardableResult public mutating func next(automatic: Bool = false) -> Track? {
        guard !tracks.isEmpty else { return nil }
        if automatic, repeatMode == .one { return current }
        if index + 1 < tracks.count { index += 1; return current }
        if repeatMode == .all { index = 0; return current }
        return nil
    }
    @discardableResult public mutating func previous() -> Track? {
        guard !tracks.isEmpty else { return nil }
        if index > 0 { index -= 1 }
        else if repeatMode == .all { index = tracks.count - 1 }
        return current
    }
    @discardableResult public mutating func select(_ index: Int) -> Track? {
        guard tracks.indices.contains(index) else { return nil }
        self.index = index; return current
    }
    public mutating func append(_ additions: [Track]) {
        var known = Set(tracks.map(\.id))
        let fresh = additions.filter { known.insert($0.id).inserted }
        tracks += fresh; original += fresh
    }
    public mutating func toggleShuffle() {
        guard let current else { return }
        if shuffled {
            tracks = original
            index = tracks.firstIndex(where: { $0.id == current.id }) ?? 0
        } else {
            tracks = [current] + tracks.enumerated().filter { $0.offset != index }.map(\.element).shuffled()
            index = 0
        }
        shuffled.toggle()
    }
}
