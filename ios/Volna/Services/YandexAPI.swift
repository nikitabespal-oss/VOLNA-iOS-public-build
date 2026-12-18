import Foundation
import CryptoKit

enum MusicError: LocalizedError {
    case unauthorized, forbidden, unavailable, noCompatibleStream, noLyrics, invalidResponse, rateLimited, http(Int), auth(String)
    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Войди в Яндекс, чтобы продолжить. Сессия могла завершиться."
        case .forbidden: return "Яндекс не предоставил доступ к этому материалу для текущего аккаунта."
        case .unavailable: return "У этого трека нет доступного для воспроизведения потока."
        case .noCompatibleStream: return "Яндекс не предложил другой совместимый формат."
        case .noLyrics: return "У этого трека пока нет доступного текста."
        case .invalidResponse: return "Яндекс вернул ответ в неподдерживаемом формате."
        case .rateLimited: return "Слишком много запросов. Попробуй немного позже."
        case .http(let code): return "Не удалось загрузить данные (\(code)). Попробуй ещё раз."
        case .auth(let message): return message
        }
    }
}

struct AccountStatus: Decodable {
    let account: Account
    struct Account: Decodable { let uid: MusicID; let displayName: String?; let login: String? }
}
struct StreamDescriptor {
    let url: URL; let preview: Bool; let bitrate: Int; let temporary: Bool
    let identity: PlaybackStreamIdentity?
    init(url: URL, preview: Bool, bitrate: Int, temporary: Bool = false, identity: PlaybackStreamIdentity? = nil) {
        self.url = url; self.preview = preview; self.bitrate = bitrate; self.temporary = temporary
        self.identity = identity
    }
}
private struct APIEnvelope<V: Decodable>: Decodable { let result: V }
struct DeviceCode: Decodable {
    let deviceCode: String; let userCode: String; let verificationURL: URL
    let expiresIn: Int; let interval: Int
    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code", userCode = "user_code", verificationURL = "verification_url"
        case verificationURI = "verification_uri", expiresIn = "expires_in", interval
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceCode = try c.decode(String.self, forKey: .deviceCode)
        userCode = try c.decode(String.self, forKey: .userCode)
        verificationURL = try c.decodeIfPresent(URL.self, forKey: .verificationURL) ?? c.decode(URL.self, forKey: .verificationURI)
        expiresIn = try c.decode(Int.self, forKey: .expiresIn)
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 5
    }
}
struct ArtistPage: Decodable {
    let artist: Artist
    let albums: [Album]?
    let alsoAlbums: [Album]?
    let similarArtists: [Artist]?
    let popularTracks: [Track]?
}

@MainActor final class YandexAPI {
    var audioQuality = AudioQuality.standard
    private let session: URLSession
    private let storage: TokenStorage
    private var tokens: AuthTokens?
    private var generation = UUID()
    private var refreshTask: Task<AuthTokens, Error>?
    // Public interoperability parameters published by MarshalX/yandex-music-api.
    // These are not VOLNA server secrets or user credentials.
    private let clientID = "23cabbbdc6cd418abb4b39c32c41195d"
    private let deviceClientParameter = "53bc75238f0c4d08a118e51fe9203300"

    init(session: URLSession? = nil, credentials: AuthTokens? = nil, storage: TokenStorage? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.urlCache = nil
        self.session = session ?? URLSession(configuration: configuration)
        self.tokens = credentials
        self.storage = storage ?? KeychainTokenStorage()
    }
    var signedIn: Bool { tokens != nil }
    var sessionIdentity: UUID { generation }
    func restore() throws { tokens = try storage.read() }
    func install(_ tokens: AuthTokens) throws {
        try storage.save(tokens)
        self.tokens = tokens; generation = UUID()
    }
    func signOut() throws {
        resetMemory()
        try storage.clear()
    }
    func resetMemory() {
        // Demo sessions must never read or delete the user's saved credentials.
        tokens = nil; generation = UUID(); refreshTask?.cancel(); refreshTask = nil
    }
    func account() async throws -> AccountStatus { try await request("account/status") }
    func validate(_ credentials: AuthTokens) async throws -> AccountStatus {
        var req = URLRequest(url: URL(string: "https://api.music.yandex.net/account/status")!)
        req.setValue("OAuth " + credentials.accessToken, forHTTPHeaderField: "Authorization")
        let (data, response) = try await self.data(for: req)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw MusicError.invalidResponse }
        try check(http.statusCode)
        return try JSONDecoder().decode(APIEnvelope<AccountStatus>.self, from: data).result
    }

    func requestDeviceCode() async throws -> DeviceCode {
        let (data, _) = try await oauth("device/code", form: [
            "client_id": clientID, "device_id": UUID().uuidString, "device_name": "VOLNA iPhone"
        ])
        return try JSONDecoder().decode(DeviceCode.self, from: data)
    }
    func pollDeviceCode(_ code: DeviceCode) async throws -> AuthTokens {
        let deadline = Date().addingTimeInterval(Double(code.expiresIn))
        var interval = max(1, code.interval)
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            let (data, status) = try await oauth("token", form: [
                "grant_type": "device_code", "code": code.deviceCode,
                "client_id": clientID, "client_secret": deviceClientParameter
            ])
            if status == 200 { return try decodeTokens(data) }
            let failure = try? JSONDecoder().decode(OAuthFailure.self, from: data)
            switch failure?.error {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "access_denied": throw MusicError.auth("Вход отменён на стороне Яндекса.")
            case "expired_token": throw MusicError.auth("Код истёк. Запроси новый код входа.")
            default: throw MusicError.auth("Яндекс не разрешил вход этим способом. Можно войти со своим OAuth-токеном.")
            }
        }
        throw MusicError.auth("Код истёк. Запроси новый код входа.")
    }
    func search(_ text: String, type: String = "all", page: Int = 0) async throws -> SearchPage {
        struct Group<T: Decodable>: Decodable { let results: [T]?; let total: Int?; let perPage: Int? }
        struct Result: Decodable {
            let tracks: Group<Track>?; let artists: Group<Artist>?; let albums: Group<Album>?; let playlists: Group<Playlist>?
        }
        let result: Result = try await request("search", query: ["text": text, "type": type, "page": String(page), "nocorrect": "false"])
        var output = SearchPage()
        output.tracks = result.tracks?.results ?? []; output.artists = result.artists?.results ?? []
        output.albums = result.albums?.results ?? []; output.playlists = result.playlists?.results ?? []
        output.hasMore = (page + 1) * (result.tracks?.perPage ?? 20) < (result.tracks?.total ?? 0)
        return output
    }
    func tracks(_ ids: [String]) async throws -> [Track] {
        guard !ids.isEmpty else { return [] }
        var output: [Track] = []
        for start in stride(from: 0, to: ids.count, by: 100) {
            try Task.checkCancellation()
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            let items: [Track] = try await request("tracks", method: "POST", form: ["track-ids": batch.joined(separator: ",")])
            output += items
        }
        let byID = Dictionary(output.map { ($0.id.value, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[String($0.split(separator: ":")[0])] }
    }
    func likedIDs(user: String) async throws -> [String] {
        struct Result: Decodable { let library: Library; struct Library: Decodable { let tracks: [PlaylistItem] } }
        let result: Result = try await request("users/\(segment(user))/likes/tracks")
        return result.library.tracks.compactMap(\.playbackID)
    }
    func playlists(user: String) async throws -> [Playlist] { try await request("users/\(segment(user))/playlists/list") }
    func playlist(user: String, kind: String) async throws -> Playlist { try await request("users/\(segment(user))/playlists/\(segment(kind))") }
    func album(_ id: String) async throws -> Album { try await request("albums/\(segment(id))/with-tracks") }
    func artist(_ id: String) async throws -> ArtistPage { try await request("artists/\(segment(id))/brief-info") }

    /// One user-driven step, using the provider's pager independently for own
    /// releases and appearances. Don't replace either list with an empty result on failure.
    func artistDiscography(_ id: String, current: ArtistDiscography) async throws -> ArtistDiscography {
        let expected = generation
        let direct = current.nextPage(for: .direct)
        let appearances = current.nextPage(for: .appearances)
        async let directResult = artistReleasePage(id, page: direct, feed: .direct)
        async let appearancesResult = artistReleasePage(id, page: appearances, feed: .appearances)
        let pages = await (directResult, appearancesResult)
        try Task.checkCancellation()
        guard generation == expected else { throw CancellationError() }
        var result = current
        if let direct {
            if let value = pages.0 { result.receive(value, feed: .direct, requestedPage: direct) }
            else { result.markFailed(.direct) }
        }
        if let appearances {
            if let value = pages.1 { result.receive(value, feed: .appearances, requestedPage: appearances) }
            else { result.markFailed(.appearances) }
        }
        return result
    }

    private func artistReleasePage(_ id: String, page: Int?, feed: ArtistReleaseFeed) async -> ArtistReleasePage? {
        guard let page else { return nil }
        // Parameters are the regular artist catalog endpoints' paging contract.
        return try? await request("artists/\(segment(id))/\(feed.rawValue)", query: [
            "page": String(page), "page-size": "20", "sort-by": "year",
        ])
    }
    func recommendations(user: String? = nil) async throws -> [RecommendationSection] {
        if let user {
            let landing: RecommendationLanding = try await request("landing3", query: ["blocks": "personalplaylists,new-releases,new-playlists,chart", "eitherUserId": user])
            return landing.sections
        }
        struct Chart: Decodable { let title: String?; let chart: Playlist }
        let chart: Chart = try await request("landing3/chart")
        return [RecommendationSection(id: "chart", title: chart.title ?? "Чарт", tracks: (chart.chart.tracks ?? []).compactMap(\.track))]
    }
    func waveSettings() async throws -> WaveSettingsPayload { try await request("rotor/wave/settings", query: ["seeds": "user:onyourwave"]) }
    func waveGenres() async throws -> [WaveStation] {
        struct Entry: Decodable { let station: WaveStation? }
        let entries: [Entry] = try await request("rotor/stations/list", query: ["language": "ru"])
        var known: Set<String> = []
        return entries.compactMap(\.station).filter { station in
            guard station.id?.type == "genre", let seed = station.seed else { return false }
            return known.insert(seed).inserted
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func startWave(seeds: [String], queue: [String] = []) async throws -> RadioBatch {
        try await request("rotor/session/new", method: "POST", json: ["seeds": seeds, "queue": queue, "includeTracksInResponse": true, "includeWaveModel": false])
    }
    func waveTracks(session: String, queue: [String]) async throws -> RadioBatch {
        try await request("rotor/session/\(segment(session))/tracks", method: "POST", json: ["queue": queue])
    }
    func waveFeedback(session: String, batch: String?, type: String, track: String? = nil, played: Double? = nil) async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var event: [String: Any] = ["type": type, "timestamp": formatter.string(from: Date())]
        if let track { event["trackId"] = track }
        if let played { event["totalPlayedSeconds"] = max(0, played) }
        var body: [String: Any] = ["event": event, "from": "radio-mobile-user-onyourwave"]
        if let batch { body["batchId"] = batch }
        struct Ack: Decodable {}
        let _: Ack = try await request("rotor/session/\(segment(session))/feedback", method: "POST", json: body)
    }
    func setLike(_ track: Track, user: String, liked: Bool) async throws {
        struct Result: Decodable { let revision: Int? }
        let _: Result = try await request("users/\(segment(user))/likes/tracks/\(liked ? "add-multiple" : "remove")", method: "POST", form: ["track-ids": track.playbackID])
    }

    func stream(for track: Track) async throws -> StreamDescriptor {
        if signedIn {
            let qualities = audioQuality == .high ? ["hq", "nq"] : ["nq"]
            let formats = audioQuality == .high ? PlaybackAudioFormat.allCases : PlaybackAudioFormat.initialRequestOrder
            for quality in qualities {
                for transport in ["raw", "encraw"] {
                    try Task.checkCancellation()
                    do { return try await fileStream(for: track, transport: transport, quality: quality, formats: formats) }
                    catch is CancellationError { throw CancellationError() }
                    catch MusicError.rateLimited { throw MusicError.rateLimited }
                    catch MusicError.unauthorized { throw MusicError.unauthorized }
                    catch MusicError.forbidden { throw MusicError.forbidden }
                    catch let error as URLError where error.code == .notConnectedToInternet { throw error }
                    catch { try Task.checkCancellation() /* Other authorized transport/quality may be available. */ }
                }
            }
        }
        try Task.checkCancellation()
        return try await catalogStream(for: track)
    }

    /// Ask only for an alternate native codec on the existing authorized raw transport. If
    /// none is available, consult the existing catalog list once, preserving its preview flags.
    func compatibleStream(for track: Track, excluding failed: PlaybackStreamIdentity) async throws -> StreamDescriptor {
        try Task.checkCancellation()
        if signedIn {
            do {
                return try await fileStream(for: track, transport: "raw", quality: "nq", formats: failed.format.alternatives, excluding: failed)
            } catch MusicError.unavailable {} catch MusicError.noCompatibleStream {} catch MusicError.http(404) {} catch MusicError.http(400) {}
        }
        try Task.checkCancellation()
        return try await catalogStream(for: track, excluding: failed)
    }

    private struct ListedStream: Decodable {
        let codec: String; let bitrateInKbps: Int?; let preview: Bool?
        let downloadInfoUrl: String; let direct: Bool?
    }

    private func catalogStream(for track: Track, excluding failed: PlaybackStreamIdentity? = nil) async throws -> StreamDescriptor {
        let variants: [ListedStream] = try await request("tracks/\(segment(track.playbackID))/download-info")
        let supported = variants.filter { variant in
            guard let format = PlaybackAudioFormat(rawValue: variant.codec.lowercased()) else { return false }
            guard let failed else { return true }
            guard failed.format != format else { return false }
            if variant.direct == true, let url = try? trustedURL(variant.downloadInfoUrl) {
                return streamIdentity(url, format: format, transport: .catalog).isAlternative(to: failed)
            }
            return true
        }
        let ranked = supported.sorted { leftVariant, rightVariant in
            if (leftVariant.preview ?? false) != (rightVariant.preview ?? false) { return !(leftVariant.preview ?? false) }
            if let failed {
                let formats = failed.format.alternatives
                let left = formats.firstIndex { $0.rawValue == leftVariant.codec.lowercased() } ?? formats.count
                let right = formats.firstIndex { $0.rawValue == rightVariant.codec.lowercased() } ?? formats.count
                if left != right { return left < right }
            }
            return (leftVariant.bitrateInKbps ?? 0) > (rightVariant.bitrateInKbps ?? 0)
        }
        guard let variant = ranked.first, let format = PlaybackAudioFormat(rawValue: variant.codec.lowercased()) else {
            throw failed == nil ? MusicError.unavailable : MusicError.noCompatibleStream
        }
        let source = try trustedURL(variant.downloadInfoUrl)
        if variant.direct == true {
            let identity = streamIdentity(source, format: format, transport: .catalog)
            if let failed, !identity.isAlternative(to: failed) { throw MusicError.noCompatibleStream }
            return StreamDescriptor(url: source, preview: variant.preview ?? false, bitrate: variant.bitrateInKbps ?? 0, identity: identity)
        }
        let data = try await externalData(source)
        let parser = StreamXML()
        let fields = try parser.decode(data)
        guard let host = fields["host"], let path = fields["path"], path.hasPrefix("/"), let timestamp = fields["ts"], let salt = fields["s"] else { throw MusicError.invalidResponse }
        // Compatibility with the public download-info XML protocol. This does not change account entitlements.
        let bytes = Data(("XGRlBW9FXlekgbPrRHuSiA" + String(path.dropFirst()) + salt).utf8)
        let signature = Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let url = try trustedURL("https://\(host)/get-mp3/\(signature)/\(timestamp)\(path)")
        let identity = streamIdentity(url, format: format, transport: .catalog)
        if let failed, !identity.isAlternative(to: failed) { throw MusicError.noCompatibleStream }
        return StreamDescriptor(url: url, preview: variant.preview ?? false, bitrate: variant.bitrateInKbps ?? 0, identity: identity)
    }

    private func streamIdentity(_ url: URL, format: PlaybackAudioFormat, transport: PlaybackStreamTransport) -> PlaybackStreamIdentity {
        var path = url.path
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count > 3, parts[0] == "get-mp3", parts[1].count == 32, !parts[2].isEmpty, parts[2].allSatisfy(\.isNumber) {
            path = "/get-mp3/" + parts.dropFirst(3).joined(separator: "/")
        }
        // Signed query parameters and the legacy signing prefix are not media identity.
        let key = (url.host?.lowercased() ?? "") + path
        let fingerprint = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return PlaybackStreamIdentity(format: format, transport: transport, fingerprint: fingerprint)
    }

    private func fileStream(for track: Track, transport: String, quality: String,
                            formats: [PlaybackAudioFormat],
                            excluding failed: PlaybackStreamIdentity? = nil) async throws -> StreamDescriptor {
        struct File: Decodable {
            let trackId: MusicID; let codec: String; let bitrate: Int?
            let transport: String; let url: String; let key: String?
            let preview: Bool?
        }
        struct Result: Decodable { let downloadInfo: File }
        let timestamp = String(Int(Date().timeIntervalSince1970))
        let codecs = formats.map(\.rawValue)
        let message = timestamp + track.id.value + quality + codecs.joined() + transport
        let key = SymmetricKey(data: Data("kzqU4XhfCaY6B6JTHODeq5".utf8))
        let signature = Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)).base64EncodedString().dropLast()
        let result: Result = try await request("get-file-info", query: ["ts": timestamp, "trackId": track.id.value,
            "quality": quality, "codecs": codecs.joined(separator: ","), "transports": transport, "sign": String(signature)],
            headers: ["X-Yandex-Music-Client": "YandexMusicDesktopAppWindows/5.95.0"])
        let file = result.downloadInfo
        guard file.trackId == track.id, let format = PlaybackAudioFormat(rawValue: file.codec.lowercased()), formats.contains(format) else { throw MusicError.unavailable }
        let url = try trustedURL(file.url)
        if file.transport == "raw" {
            let identity = streamIdentity(url, format: format, transport: .direct)
            if let failed, !identity.isAlternative(to: failed) { throw MusicError.noCompatibleStream }
            return StreamDescriptor(url: url, preview: file.preview ?? false, bitrate: file.bitrate ?? 0, identity: identity)
        }
        if failed != nil { throw MusicError.noCompatibleStream }
        guard file.transport == "encraw", let key = file.key else { throw MusicError.unavailable }
        // The key is supplied by the service for this file, never guessed or persisted.
        let audio = try await temporaryAudio(from: url, key: key, codec: file.codec)
        return StreamDescriptor(url: audio, preview: file.preview ?? false, bitrate: file.bitrate ?? 0,
                                temporary: true, identity: streamIdentity(url, format: format, transport: .existingTemporary))
    }

    private func temporaryAudio(from url: URL, key: String, codec: String) async throws -> URL {
        let (download, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: download) }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https" else { throw MusicError.invalidResponse }
        try check(http.statusCode)
        let attributes = try FileManager.default.attributesOfItem(atPath: download.path)
        guard let length = attributes[.size] as? NSNumber, length.intValue > 0, length.intValue <= 48_000_000 else { throw MusicError.unavailable }
        let suffix = codec.hasSuffix("-mp4") ? "m4a" : codec
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("volna-audio-" + UUID().uuidString).appendingPathExtension(suffix)
        do {
            try await Task.detached(priority: .userInitiated) {
                let encrypted = try Data(contentsOf: download, options: .mappedIfSafe)
                let decoded = try AudioCipher.decrypt(encrypted, hexKey: key)
                try decoded.write(to: output, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }.value
            try Task.checkCancellation()
            return output
        } catch { try? FileManager.default.removeItem(at: output); throw error }
    }

    func lyrics(for track: Track) async throws -> LyricsDocument {
        guard tokens != nil else { throw MusicError.unauthorized }
        struct Descriptor: Decodable { let downloadUrl: String }
        for format in ["LRC", "TEXT"] {
            let timestamp = String(Int(Date().timeIntervalSince1970))
            let key = SymmetricKey(data: Data("p93jhgh689SBReK6ghtw62".utf8))
            let sign = Data(HMAC<SHA256>.authenticationCode(for: Data((track.id.value + timestamp).utf8), using: key)).base64EncodedString()
            do {
                let info: Descriptor = try await request("tracks/\(segment(track.id.value))/lyrics", query: ["format": format, "timeStamp": timestamp, "sign": sign])
                let data = try await externalData(trustedURL(info.downloadUrl))
                guard let text = String(data: data, encoding: .utf8) else { throw MusicError.invalidResponse }
                let document = LyricsParser.parse(text)
                if !document.isEmpty { return document }
            } catch MusicError.http(404) { continue }
            catch MusicError.forbidden { if format == "TEXT" { throw MusicError.forbidden } }
        }
        throw MusicError.noLyrics
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", query: [String: String] = [:], form: [String: String]? = nil, json: [String: Any]? = nil, headers: [String: String] = [:], retry: Bool = true) async throws -> T {
        let expected = generation
        try await refreshIfNeeded()
        guard generation == expected else { throw CancellationError() }
        var components = URLComponents(string: "https://api.music.yandex.net/" + path)!
        if !query.isEmpty { components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: components.url!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ru", forHTTPHeaderField: "Accept-Language")
        req.setValue("YandexMusicAndroid/24023621", forHTTPHeaderField: "X-Yandex-Music-Client")
        req.setValue("VOLNA/0.3 (iOS)", forHTTPHeaderField: "User-Agent")
        for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        if let tokens { req.setValue("OAuth " + tokens.accessToken, forHTTPHeaderField: "Authorization") }
        if let form { req.httpBody = formData(form); req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type") }
        if let json { req.httpBody = try JSONSerialization.data(withJSONObject: json); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await self.data(for: req)
        try Task.checkCancellation()
        guard expected == generation else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw MusicError.invalidResponse }
        if http.statusCode == 401, retry, tokens?.refreshToken != nil {
            try await refreshIfNeeded(force: true)
            return try await request(path, method: method, query: query, form: form, json: json, headers: headers, retry: false)
        }
        if method == "GET", retry, [429, 502, 503, 504].contains(http.statusCode) {
            let delay = min(10, max(1, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "2") ?? 2))
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard expected == generation else { throw CancellationError() }
            return try await request(path, method: method, query: query, form: form, json: json, headers: headers, retry: false)
        }
        try check(http.statusCode)
        return try JSONDecoder().decode(APIEnvelope<T>.self, from: data).result
    }
    private func refreshIfNeeded(force: Bool = false) async throws {
        guard let tokens, let refresh = tokens.refreshToken,
              force || (tokens.expiresAt.map { $0 < Date().addingTimeInterval(30) } ?? false) else { return }
        if let refreshTask {
            let expected = generation
            let updated = try await refreshTask.value
            guard expected == generation else { throw CancellationError() }
            self.tokens = updated
            return
        }
        let expected = generation
        let task = Task { [self] () throws -> AuthTokens in
            let (data, status) = try await oauth("token", form: ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID, "client_secret": deviceClientParameter])
            guard status == 200 else { throw MusicError.unauthorized }
            return try decodeTokens(data, previousRefresh: refresh)
        }
        refreshTask = task
        defer { refreshTask = nil }
        let updated = try await task.value
        guard generation == expected else { throw CancellationError() }
        try storage.save(updated); self.tokens = updated
    }
    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await session.data(for: request) }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
    }
    private func oauth(_ path: String, form: [String: String]) async throws -> (Data, Int) {
        var req = URLRequest(url: URL(string: "https://oauth.yandex.ru/" + path)!)
        req.httpMethod = "POST"; req.httpBody = formData(form)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await self.data(for: req)
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse else { throw MusicError.invalidResponse }
        if path != "token" { try check(response.statusCode) }
        return (data, response.statusCode)
    }
    private func decodeTokens(_ data: Data, previousRefresh: String? = nil) throws -> AuthTokens {
        struct Result: Decodable {
            let access_token: String; let refresh_token: String?; let expires_in: Double?
        }
        let value = try JSONDecoder().decode(Result.self, from: data)
        return AuthTokens(accessToken: value.access_token, refreshToken: value.refresh_token ?? previousRefresh, expiresAt: value.expires_in.map { Date().addingTimeInterval($0) })
    }
    private struct OAuthFailure: Decodable { let error: String }
    private func check(_ status: Int) throws {
        switch status {
        case 200...299: return
        case 401: throw MusicError.unauthorized
        case 403, 451: throw MusicError.forbidden
        case 429: throw MusicError.rateLimited
        default: throw MusicError.http(status)
        }
    }
    private func formData(_ values: [String: String]) -> Data {
        var c = URLComponents()
        c.queryItems = values.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
    }
    private func segment(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":-_."))) ?? "" }
    private func trustedURL(_ value: String) throws -> URL {
        let normalized = value.hasPrefix("http://") ? "https://" + value.dropFirst(7) : value
        guard let url = URL(string: String(normalized)), url.scheme == "https", let host = url.host?.lowercased(),
              ["yandex.net", "yandex.ru", "yandex.com", "yandexmusic.net", "yandexcloud.net"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { throw MusicError.invalidResponse }
        return url
    }
    private func externalData(_ url: URL) async throws -> Data {
        // Never send the OAuth token to CDN / lyrics storage hosts.
        let (data, response) = try await self.data(for: URLRequest(url: url))
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https" else { throw MusicError.invalidResponse }
        try check(http.statusCode)
        guard data.count <= 5_000_000 else { throw MusicError.invalidResponse }
        return data
    }
}

private final class StreamXML: NSObject, XMLParserDelegate {
    private var fields: [String: String] = [:]
    private var element = ""
    func decode(_ data: Data) throws -> [String: String] {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false; parser.delegate = self
        guard parser.parse() else { throw MusicError.invalidResponse }
        return fields
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) { element = elementName }
    func parser(_ parser: XMLParser, foundCharacters string: String) { fields[element, default: ""] += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { element = "" }
}
