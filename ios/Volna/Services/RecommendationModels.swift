import Foundation

struct RadioBatch: Decodable {
    let radioSessionId: String?
    let batchId: String?
    let sequence: [Item]?
    let unknownSession: Bool?
    let terminated: Bool?
    struct Item: Decodable { let track: Track? }
    var tracks: [Track] { (sequence ?? []).compactMap(\.track).filter { $0.available != false } }
}

struct RecommendationSection: Identifiable {
    let id: String
    let title: String
    var tracks: [Track] = []
    var albums: [Album] = []
    var playlists: [Playlist] = []
    var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && playlists.isEmpty }
}

struct RecommendationLanding: Decodable {
    let blocks: [Block]
    struct Block: Decodable {
        let id: String
        let title: String?
        let entities: [Entity]
    }
    struct Entity: Decodable {
        let track: Track?
        let album: Album?
        let playlist: Playlist?
        enum CodingKeys: String, CodingKey { case type, data }
        private struct Personal: Decodable { let playlist: Playlist? }
        private struct Chart: Decodable { let track: Track? }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let type = try values.decode(String.self, forKey: .type)
            album = type == "album" ? try? values.decode(Album.self, forKey: .data) : nil
            if type == "personal-playlist" { playlist = (try? values.decode(Personal.self, forKey: .data))?.playlist }
            else { playlist = type == "playlist" ? try? values.decode(Playlist.self, forKey: .data) : nil }
            if type == "chart-item" { track = (try? values.decode(Chart.self, forKey: .data))?.track }
            else { track = type == "track" ? try? values.decode(Track.self, forKey: .data) : nil }
        }
    }
    var sections: [RecommendationSection] {
        blocks.map { block in
            RecommendationSection(id: block.id, title: block.title ?? "Для тебя",
                tracks: block.entities.compactMap(\.track), albums: block.entities.compactMap(\.album),
                playlists: block.entities.compactMap(\.playlist))
        }.filter { !$0.isEmpty }
    }
}
