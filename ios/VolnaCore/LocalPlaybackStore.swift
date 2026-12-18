import Foundation

public struct TrackMoment: Codable, Identifiable, Sendable {
    public let id: UUID
    public let track: Track
    public let position: Double
    public var name: String

    public init?(track: Track, position: Double, name: String) {
        guard position.isFinite, (0...86_400).contains(position) else { return nil }
        let name = Self.cleanName(name)
        guard !name.isEmpty else { return nil }
        id = UUID(); self.track = Track(localReference: track)
        self.position = track.duration > 0 ? min(track.duration, position) : position
        self.name = name
    }

    public static func cleanName(_ input: String) -> String {
        String(input.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }
}

/// Local metadata only. Explicit scope avoids carrying anyone's listening between accounts.
public struct LocalPlaybackStore {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func moments(scope: String) -> [TrackMoment] {
        let saved: [TrackMoment] = read("moments", scope: scope) ?? []
        return Array(saved.filter { $0.position.isFinite && (0...86_400).contains($0.position) && !TrackMoment.cleanName($0.name).isEmpty }.prefix(250))
    }

    public func saveMoments(_ moments: [TrackMoment], scope: String) {
        write(Array(moments.prefix(250)), kind: "moments", scope: scope)
    }

    public func queue(scope: String) -> ManualQueueSnapshot? { read("queue", scope: scope) }
    public func saveQueue(_ snapshot: ManualQueueSnapshot, scope: String) { write(snapshot, kind: "queue", scope: scope) }

    private func key(_ kind: String, _ scope: String) -> String {
        let suffix = scope.utf8.map { String(format: "%02x", $0) }.joined()
        return "localPlayback.v1.\(kind).\(suffix)"
    }

    private func read<Value: Decodable>(_ kind: String, scope: String) -> Value? {
        guard !scope.isEmpty, let data = defaults.data(forKey: key(kind, scope)), data.count <= 1_500_000 else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func write<Value: Encodable>(_ value: Value, kind: String, scope: String) {
        guard !scope.isEmpty, let data = try? JSONEncoder().encode(value), data.count <= 1_500_000 else { return }
        defaults.set(data, forKey: key(kind, scope))
    }
}
