import Foundation

enum ArtistReleaseFeed: String, Sendable {
    case direct = "direct-albums"
    case appearances = "also-albums"
}

enum ArtistReleaseFilter: String, CaseIterable, Identifiable {
    case all, album, single, ep, appearsOn, other
    var id: String { rawValue }
}

enum ArtistReleaseSort: String, CaseIterable, Identifiable {
    case newest, oldest, title
    var id: String { rawValue }
}

/// A catalog date has calendar precision, not a local-time or midnight assumption.
/// Yandex supplies a release date (ISO 8601) or just the release year.
struct ArtistReleaseDate: Equatable, Sendable {
    let year: Int
    let month: Int?
    let day: Int?

    init?(raw: String?, fallbackYear: Int?) {
        if let raw {
            let utf8 = Array(raw.utf8.prefix(11))
            func number(_ range: Range<Int>) -> Int? {
                guard range.upperBound <= utf8.count, utf8[range].allSatisfy({ (48...57).contains($0) }) else { return nil }
                return utf8[range].reduce(0) { $0 * 10 + Int($1 - 48) }
            }
            if utf8.count == 4, let year = number(0..<4), (1...9999).contains(year) {
                self.year = year; month = nil; day = nil
                return
            }
            if utf8.count >= 10, utf8[4] == 45, utf8[7] == 45,
               (utf8.count == 10 || utf8[10] == 84 || utf8[10] == 116),
               let year = number(0..<4), (1...9999).contains(year),
               let month = number(5..<7), (1...12).contains(month),
               let day = number(8..<10) {
                let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
                let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
                if (1...days[month - 1]).contains(day) {
                    self.year = year; self.month = month; self.day = day
                    return
                }
            }
        }
        guard let fallbackYear, (1...9999).contains(fallbackYear) else { return nil }
        year = fallbackYear; month = nil; day = nil
    }

    var dayOfYearOrder: Int? {
        guard let month, let day else { return nil }
        return month * 100 + day
    }

    var label: String {
        guard let day, let month else { return String(year) }
        return String(format: "%02d.%02d.%04d", day, month, year)
    }
}

extension Album {
    var catalogDate: ArtistReleaseDate? { ArtistReleaseDate(raw: releaseDate, fallbackYear: year) }
    var releaseDateLabel: String? { catalogDate?.label }

    /// Does not infer Single/EP from track count, which is not an authoritative type.
    var releaseFilter: ArtistReleaseFilter {
        switch type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "album", "lp": return .album
        case "single": return .single
        case "ep": return .ep
        default: return .other
        }
    }

    var releaseTypeLabel: String? {
        switch releaseFilter {
        case .album: return "Альбом"
        case .single: return "Сингл"
        case .ep: return "EP"
        default: return type?.lowercased() == "compilation" ? "Сборник" : nil
        }
    }
}

struct ArtistReleasePage: Decodable, Sendable {
    struct Pager: Decodable, Sendable {
        let total: Int
        let page: Int
        let perPage: Int
    }

    let albums: [Album]
    let pager: Pager?
    let rawAlbumCount: Int

    private enum CodingKeys: String, CodingKey { case albums, pager }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var source = try container.nestedUnkeyedContainer(forKey: .albums)
        var albums: [Album] = []
        var rawAlbumCount = 0
        while !source.isAtEnd {
            let entry = try source.superDecoder()
            rawAlbumCount += 1
            if let album = try? Album(from: entry), !album.id.value.isEmpty, !album.title.isEmpty {
                albums.append(album)
            }
        }
        self.albums = albums; self.rawAlbumCount = rawAlbumCount
        pager = try? container.decodeIfPresent(Pager.self, forKey: .pager)
    }
}

struct ArtistDiscography: Sendable {
    private struct List: Sendable {
        var preview: [Album]
        var catalog: [Album] = []
        var nextPage: Int?
        var requestFailed = false
        var incomplete = false
        var complete: Bool { nextPage == nil && !incomplete }
        var visible: [Album] {
            // Complete catalog confirms which records belong in this collection. The
            // brief-info listing stays available only when the catalog is partial.
            return complete ? catalog : catalog + preview
        }

        init(preview: [Album], complete: Bool) {
            self.preview = preview
            nextPage = complete ? nil : 0
            if complete {
                var known = Set<MusicID>()
                catalog = preview.filter { known.insert($0.id).inserted }
            }
        }

        mutating func receive(_ page: ArtistReleasePage, requestedPage: Int) {
            guard nextPage == requestedPage else { return }
            requestFailed = false
            // If a server ignored the page parameter, don't admit a foreign page into
            // this result. Retain the prior data and explicitly mark it partial.
            if let pager = page.pager, pager.page != requestedPage {
                nextPage = nil; incomplete = true
                return
            }
            var known = Set(catalog.map(\.id))
            let newAlbums = page.albums.filter { known.insert($0.id).inserted }
            catalog.append(contentsOf: newAlbums)
            guard let pager = page.pager, pager.total >= 0, (1...1_000).contains(pager.perPage) else {
                nextPage = nil; incomplete = true
                return
            }
            if page.rawAlbumCount != page.albums.count { incomplete = true }
            let lastPage = pager.total > 0 ? (pager.total - 1) / pager.perPage : 0
            if requestedPage >= lastPage {
                nextPage = nil
                if catalog.count != pager.total { incomplete = true }
            } else if newAlbums.isEmpty || requestedPage >= 99 {
                nextPage = nil; incomplete = true
            } else {
                nextPage = requestedPage + 1
            }
        }
    }

    private var direct: List
    private var appearances: List

    init(primary: [Album] = [], appearances: [Album] = [], complete: Bool = false) {
        direct = List(preview: primary, complete: complete)
        self.appearances = List(preview: appearances, complete: complete)
    }

    var needsMore: Bool { direct.nextPage != nil || appearances.nextPage != nil }
    var isComplete: Bool { direct.complete && appearances.complete }
    var isPartial: Bool { !needsMore && !isComplete }
    var failedFeeds: Bool { direct.requestFailed || appearances.requestFailed }
    var loadedCount: Int { uniqueCatalog.count }

    func nextPage(for feed: ArtistReleaseFeed) -> Int? {
        switch feed {
        case .direct: return direct.nextPage
        case .appearances: return appearances.nextPage
        }
    }

    mutating func receive(_ page: ArtistReleasePage, feed: ArtistReleaseFeed, requestedPage: Int) {
        switch feed {
        case .direct: direct.receive(page, requestedPage: requestedPage)
        case .appearances: appearances.receive(page, requestedPage: requestedPage)
        }
    }

    mutating func markFailed(_ feed: ArtistReleaseFeed) {
        switch feed {
        case .direct: direct.requestFailed = true
        case .appearances: appearances.requestFailed = true
        }
    }

    private var uniqueCatalog: [(album: Album, appearance: Bool)] {
        var seen = Set<MusicID>()
        let primary = direct.visible.filter { seen.insert($0.id).inserted }
        let guest = appearances.visible.filter { seen.insert($0.id).inserted }
        return primary.map { ($0, false) } + guest.map { ($0, true) }
    }

    func albums(filter: ArtistReleaseFilter = .all, sort: ArtistReleaseSort = .newest) -> [Album] {
        let selected = uniqueCatalog.filter { row in
            filter == .all || (row.appearance ? filter == .appearsOn : row.album.releaseFilter == filter)
        }
        // Compute parsed date keys once per row, not during every comparison.
        let keyed = selected.map { ($0.album, $0.album.catalogDate) }
        return keyed.sorted { first, second in
            if sort != .title {
                switch (first.1, second.1) {
                case let (a?, b?):
                    if a.year != b.year { return sort == .oldest ? a.year < b.year : a.year > b.year }
                    switch (a.dayOfYearOrder, b.dayOfYearOrder) {
                    case let (ad?, bd?) where ad != bd: return sort == .oldest ? ad < bd : ad > bd
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: break
                    }
                case (_?, nil): return true
                case (nil, _?): return false
                default: break
                }
            }
            let titleOrder = first.0.title.localizedStandardCompare(second.0.title)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return first.0.id.value < second.0.id.value
        }.map { $0.0 }
    }

    var latestRelease: Album? { latestRelease(asOf: Date()) }
    var latestReleaseIsCertain: Bool { latestReleaseIsCertain(asOf: Date()) }

    func latestRelease(asOf today: Date) -> Album? {
        let published = uniqueCatalog.filter { !$0.appearance && Self.published($0.album.catalogDate, by: today) }.map(\.album)
        return ArtistDiscography(primary: published, complete: true).albums().first
    }

    func latestReleaseIsCertain(asOf today: Date) -> Bool {
        guard direct.complete, let best = latestRelease(asOf: today)?.catalogDate else { return false }
        let metadata = direct.catalog.map(\.catalogDate)
        // Unknown-year records or multiple same-year releases without a full date
        // make the exact newest claim uncertain, even after catalog pagination ends.
        guard metadata.allSatisfy({ $0 != nil }) else { return false }
        let sameYear = metadata.compactMap { $0 }.filter { $0.year == best.year && Self.published($0, by: today) }
        return sameYear.count == 1 || sameYear.allSatisfy { $0.dayOfYearOrder != nil }
    }

    private static func published(_ candidate: ArtistReleaseDate?, by today: Date) -> Bool {
        guard let candidate else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day], from: today)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return false }
        if candidate.year != year { return candidate.year < year }
        guard let key = candidate.dayOfYearOrder else { return true }
        return key <= month * 100 + day
    }
}
