import Foundation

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
    var genresLoaded = false

    func valid(_ preferences: WavePreferences) -> WavePreferences {
        let knownGenres = genresLoaded ? Set(genres.compactMap(\.seed)) : nil
        let knownSettings = settings?.settingRestrictions?.mapValues { restriction in
            Set((restriction.possibleValues ?? []).compactMap { $0.unspecified == true ? nil : $0.serializedSeed })
        }
        return preferences.restricted(availableGenres: knownGenres, availableSettings: knownSettings)
    }
}
