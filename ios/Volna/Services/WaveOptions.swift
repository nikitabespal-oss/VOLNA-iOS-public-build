import Foundation

struct WavePreferences: Codable, Equatable {
    var genres: Set<String> = []
    var settings: [String: String] = [:]
    var seeds: [String] { ["user:onyourwave"] + genres.sorted() + settings.keys.sorted().compactMap { settings[$0] } }
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "wavePreferences"), let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "wavePreferences") } }
}

struct WaveStation: Decodable, Identifiable {
    let name: String
    let id: Identifier?
    struct Identifier: Decodable, Hashable { let type: String; let tag: String }
    var seed: String? { id.map { $0.type + ":" + $0.tag } }
}

struct WaveSettingsPayload: Decodable {
    let settingRestrictions: [String: Restriction]?
    let blocks: [Block]?
    struct Restriction: Decodable {
        let name: String?
        let possibleValues: [Choice]?
    }
    struct Choice: Decodable, Identifiable {
        let name: String
        let serializedSeed: String?
        let unspecified: Bool?
        var id: String { serializedSeed ?? name }
    }
    struct Block: Decodable { let items: [WaveStation]? }
}

struct WaveCatalog {
    var settings: WaveSettingsPayload?
    var genres: [WaveStation] = []
}
