import Foundation

public struct MusicID: Codable, Hashable, Sendable, CustomStringConvertible {
    public let value: String
    public var description: String { value }
    public init(_ value: String) { self.value = value }
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) { value = string }
        else { value = String(try container.decode(Int64.self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

public struct Artist: Codable, Identifiable, Hashable, Sendable {
    public let id: MusicID
    public let name: String
    public var cover: ArtistCover?
    public var description: ArtistDescription?
    public init(id: String, name: String) {
        self.id = MusicID(id); self.name = name
    }
    public var artworkURL: URL? { Artwork.url(cover?.uri) }
}

public struct ArtistCover: Codable, Hashable, Sendable { public let uri: String? }
public struct ArtistDescription: Codable, Hashable, Sendable { public let text: String? }

public struct Album: Codable, Identifiable, Hashable, Sendable {
    public let id: MusicID
    public let title: String
    public let coverUri: String?
    public let artists: [Artist]?
    public let year: Int?
    public let type: String?
    public let releaseDate: String?
    public var volumes: [[Track]]?
    public var artworkURL: URL? { Artwork.url(coverUri) }

    public init(id: MusicID, title: String, coverUri: String? = nil, artists: [Artist]? = nil,
                year: Int? = nil, type: String? = nil, releaseDate: String? = nil, volumes: [[Track]]? = nil) {
        self.id = id; self.title = title; self.coverUri = coverUri; self.artists = artists
        self.year = year; self.type = type; self.releaseDate = releaseDate; self.volumes = volumes
    }

    private enum CodingKeys: String, CodingKey { case id, title, coverUri, artists, year, type, releaseDate, volumes }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(MusicID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        coverUri = try c.decodeIfPresent(String.self, forKey: .coverUri)
        artists = try c.decodeIfPresent([Artist].self, forKey: .artists)
        year = (try? c.decode(Int.self, forKey: .year)) ?? (try? c.decode(String.self, forKey: .year)).flatMap(Int.init)
        type = try? c.decode(String.self, forKey: .type)
        releaseDate = try? c.decode(String.self, forKey: .releaseDate)
        volumes = try c.decodeIfPresent([[Track]].self, forKey: .volumes)
    }
}

public struct Track: Codable, Identifiable, Hashable, Sendable {
    public let id: MusicID
    public let title: String
    public let artists: [Artist]?
    public let albums: [Album]?
    public let durationMs: Double?
    public let coverUri: String?
    public let contentWarning: String?
    public let available: Bool?
    public var creditedArtists: [Artist] {
        var known = Set<MusicID>()
        return (artists ?? []).filter { known.insert($0.id).inserted }
    }
    public var artistName: String { creditedArtists.map(\.name).joined(separator: ", ") }
    public var duration: Double { (durationMs ?? 0) / 1000 }
    public var artworkURL: URL? { Artwork.url(coverUri ?? albums?.first?.coverUri) }
    public var playbackID: String {
        if let album = albums?.first { return "\(id.value):\(album.id.value)" }
        return id.value
    }
    public init(id: String, title: String, artist: String, duration: Double = 180, coverUri: String? = nil, artistID: String = "demo-artist", additionalArtists: [Artist] = []) {
        self.id = MusicID(id); self.title = title
        artists = [Artist(id: artistID, name: artist)] + additionalArtists
        albums = nil; durationMs = duration * 1000
        self.coverUri = coverUri; contentWarning = nil; available = true
    }

    /// Only catalog references and display text. A restored track always resolves a fresh
    /// stream through the signed-in account; URLs, album volumes and tokens are never stored.
    public init(localReference track: Track) {
        id = track.id; title = String(track.title.prefix(200))
        artists = track.creditedArtists.prefix(12).map { Artist(id: $0.id.value, name: String($0.name.prefix(120))) }
        albums = (track.albums?.first).map { [Album(id: $0.id, title: String($0.title.prefix(200)), coverUri: nil, artists: nil, year: $0.year, type: nil, volumes: nil)] }
        durationMs = track.durationMs.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        coverUri = nil; contentWarning = track.contentWarning; available = track.available
    }
}

public struct Playlist: Codable, Identifiable, Sendable {
    public var id: String { "\(owner.uid.value):\(kind.value)" }
    public let kind: MusicID
    public let title: String
    public let trackCount: Int?
    public let owner: Owner
    public let cover: Cover?
    public let tracks: [PlaylistItem]?
    public var artworkURL: URL? { Artwork.url(cover?.uri ?? cover?.itemsUri?.first) }
    public struct Owner: Codable, Sendable { public let uid: MusicID; public let name: String? }
    public struct Cover: Codable, Sendable { public let uri: String?; public let itemsUri: [String]? }
}

public struct PlaylistItem: Codable, Sendable {
    public let id: MusicID?
    public let albumId: MusicID?
    public let track: Track?
    public var playbackID: String? {
        guard let id else { return nil }
        return albumId.map { "\(id):\($0)" } ?? id.value
    }
}

public struct SearchPage: Sendable {
    public var tracks: [Track] = []
    public var artists: [Artist] = []
    public var albums: [Album] = []
    public var playlists: [Playlist] = []
    public var hasMore = false
    public init() {}
}

public enum Artwork {
    public static func url(_ uri: String?, size: Int = 600) -> URL? {
        guard let uri, !uri.isEmpty else { return nil }
        let path = uri.replacingOccurrences(of: "%%", with: "\(size)x\(size)")
        let raw = path.hasPrefix("https://") ? path : "https://" + path.replacingOccurrences(of: "http://", with: "")
        guard let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }
}

public enum MusicLink: Equatable, Sendable {
    case track(String), album(String), artist(String), playlist(owner: String, kind: String)
    public init?(url: URL) {
        guard let host = url.host?.lowercased(), ["music.yandex.ru", "music.yandex.com", "music.yandex.kz", "music.yandex.by"].contains(host) else { return nil }
        let p = url.pathComponents.filter { $0 != "/" }
        if p.count == 4, p[0] == "album", p[2] == "track" { self = .track(p[3]) }
        else if p.count == 2, p[0] == "track" { self = .track(p[1]) }
        else if p.count == 2, p[0] == "album" { self = .album(p[1]) }
        else if p.count == 2, p[0] == "artist" { self = .artist(p[1]) }
        else if p.count == 4, p[0] == "users", p[2] == "playlists" { self = .playlist(owner: p[1], kind: p[3]) }
        else { return nil }
    }
}
