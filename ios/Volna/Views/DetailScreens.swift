import SwiftUI

enum CollectionSource: Hashable { case album(String), playlist(user: String, kind: String), likes }

enum CollectionSort: String, CaseIterable {
    case original, title, artist
    var label: String {
        switch self {
        case .original: return "По порядку"
        case .title: return "По названию"
        case .artist: return "По исполнителю"
        }
    }
}

struct CollectionScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences
    let source: CollectionSource
    @State private var title = ""
    @State private var subtitle = ""
    @State private var cover: URL?
    @State private var tracks: [Track] = []
    @State private var album: Album?
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var sort = CollectionSort.original
    @State private var loadGeneration = UUID()

    private var baseTracks: [Track] { source == .likes ? model.likedTracks : tracks }
    private var collectionCover: URL? { source == .likes ? model.likedTracks.first?.artworkURL : cover }
    private var displayedError: String? { source == .likes ? model.libraryError : error }
    private var isLoading: Bool { loading || (source == .likes && model.libraryLoading) }
    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var kind: String {
        switch source {
        case .album: return album?.releaseTypeLabel ?? "Релиз"
        case .playlist: return "Плейлист"
        case .likes: return "Избранное"
        }
    }
    private var artworkSeed: String {
        switch source {
        case .album(let id): return id
        case .playlist(let user, let id): return user + ":" + id
        case .likes: return "liked-tracks"
        }
    }
    private var artworkGlyph: String {
        switch source {
        case .album: return "record.circle"
        case .playlist: return "music.note.list"
        case .likes: return "heart"
        }
    }
    private var visibleTracks: [Track] {
        let term = searchTerm
        let filtered = term.isEmpty ? baseTracks : baseTracks.filter {
            $0.title.localizedCaseInsensitiveContains(term) || $0.artistName.localizedCaseInsensitiveContains(term)
        }
        switch sort {
        case .original: return filtered
        case .title: return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return filtered.sorted { $0.artistName.localizedStandardCompare($1.artistName) == .orderedAscending }
        }
    }

    var body: some View {
        let visible = visibleTracks
        TrackingScrollView(isDetail: true) {
            VStack(alignment: .leading, spacing: 22) {
                if !title.isEmpty {
                    collectionHeader
                    playActions(visible)
                }
                if !baseTracks.isEmpty {
                    trackControls(visible.count)
                    if !visible.isEmpty { trackList(visible) }
                }
                if isLoading {
                    ProgressView("Загружаем записи…").font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: title.isEmpty ? .center : .leading)
                        .padding(.top, title.isEmpty ? 72 : 0)
                }
                if let displayedError {
                    EditorialCatalogQuietState(title: "Не удалось загрузить записи", detail: displayedError, icon: "wifi.exclamationmark")
                    Button { Task { await load(refresh: true) } } label: {
                        Label("Повторить загрузку", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                } else if !isLoading, visible.isEmpty {
                    EditorialCatalogQuietState(
                        title: searchTerm.isEmpty ? "Здесь пока тихо" : "Ничего не найдено",
                        detail: searchTerm.isEmpty
                            ? (source == .likes ? "Добавь любимые композиции в коллекцию." : "Для этой коллекции пока нет доступных записей.")
                            : "Попробуй другое название или имя артиста.",
                        icon: searchTerm.isEmpty ? "music.note" : "magnifyingglass"
                    )
                }
                if source == .likes, model.hasMoreLikes {
                    Button { Task { await model.loadMoreLikes() } } label: {
                        Label("Загрузить ещё", systemImage: "arrow.down")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }.buttonStyle(.plain).disabled(model.libraryLoading)
                }
            }.pagePadding().padding(.top, 13).padding(.bottom, 28)
        }
        .task(id: source) { await load() }
        .searchable(text: $query, prompt: "Найти в коллекции")
        .task(id: query) { await completeSearch() }
        .refreshable { await load(refresh: true) }
        .navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
    }

    private var collectionHeader: some View {
        VStack(alignment: .leading, spacing: 13) {
            EditorialCatalogArtwork(url: collectionCover, seed: artworkSeed, glyph: artworkGlyph, maxDecodePixels: 1200)
                .frame(maxWidth: 268)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)
            EditorialCatalogHeading(title: title, eyebrow: kind, isMasthead: true)
            if let album, !albumCredits(album).isEmpty {
                creditLinks(albumCredits(album))
            } else if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(EditorialCatalogInk.secondary)
            }
            Text(metadataLine).font(.footnote.weight(.medium)).monospacedDigit()
                .foregroundStyle(EditorialCatalogInk.secondary)
        }
    }

    private var metadataLine: String {
        let count = source == .likes ? model.likedIDs.count : baseTracks.count
        return [album?.releaseDateLabel, "Треков: \(count.formatted())"].compactMap { $0 }.joined(separator: " · ")
    }

    private func albumCredits(_ album: Album) -> [Artist] {
        var seen = Set<MusicID>()
        return (album.artists ?? []).filter { seen.insert($0.id).inserted }
    }

    @ViewBuilder private func creditLinks(_ artists: [Artist]) -> some View {
        if let artist = artists.first, artists.count == 1 {
            NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                Label(artist.name, systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(preferences.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("collection-artist-\(artist.id.value)")
        } else if !artists.isEmpty {
            NavigationLink {
                CollectionCreditDestination(artists: artists)
            } label: {
                Label(artists.map(\.name).joined(separator: ", "), systemImage: "person.2")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(preferences.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("collection-artist-credits")
        }
    }

    private func playActions(_ visible: [Track]) -> some View {
        HStack(spacing: 10) {
            Button { model.play(visible) } label: {
                Label("Слушать", systemImage: "play.fill").font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.horizontal, 12)
                    .foregroundStyle(.black)
                    .background(EditorialCatalogInk.paper, in: RoundedRectangle(cornerRadius: 15))
            }.disabled(visible.isEmpty).opacity(visible.isEmpty ? 0.45 : 1)
            Button { model.play(visible.shuffled()) } label: {
                Image(systemName: "shuffle").font(.headline.weight(.semibold))
                    .frame(width: 50, height: 50)
                    .background(EditorialCatalogInk.surface, in: RoundedRectangle(cornerRadius: 15))
                    .contentShape(Rectangle())
            }.disabled(visible.isEmpty).opacity(visible.isEmpty ? 0.45 : 1)
                .accessibilityLabel("Перемешать")
        }.buttonStyle(.plain)
    }

    private func trackControls(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            EditorialCatalogRule()
            ViewThatFits(in: .horizontal) {
                HStack { trackLabel(count); Spacer(minLength: 10); sortMenu }
                VStack(alignment: .leading, spacing: 1) { trackLabel(count); sortMenu }
            }
        }
    }

    private func trackLabel(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Треки").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            if !searchTerm.isEmpty {
                Text("Найдено: \(count.formatted())").font(.caption).foregroundStyle(EditorialCatalogInk.secondary)
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Сортировка", selection: $sort) {
                ForEach(CollectionSort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } label: {
            Label(sort.label, systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.medium)).foregroundStyle(EditorialCatalogInk.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: 44)
        }.accessibilityLabel("Сортировка: \(sort.label)")
    }

    private func trackList(_ visible: [Track]) -> some View {
        let volumes = album?.volumes ?? []
        let showDiscs = volumes.filter { !$0.isEmpty }.count > 1 && searchTerm.isEmpty && sort == .original
        return LazyVStack(alignment: .leading, spacing: 0) {
            if showDiscs {
                ForEach(Array(volumes.enumerated()), id: \.offset) { disc, songs in
                    if !songs.isEmpty {
                        EditorialCatalogOverline(title: "Диск \(disc + 1)").padding(.vertical, 11)
                        let start = volumes.prefix(disc).reduce(0) { $0 + $1.count }
                        ForEach(Array(songs.enumerated()), id: \.offset) { offset, song in
                            collectionTrack(song, index: start + offset, list: visible)
                        }
                    }
                }
            } else {
                ForEach(Array(visible.enumerated()), id: \.offset) { index, song in
                    collectionTrack(song, index: index, list: visible)
                }
            }
        }
    }

    private func collectionTrack(_ track: Track, index: Int, list: [Track]) -> some View {
        VStack(spacing: 0) {
            TrackRow(track: track) { model.play(list, at: index) }
            EditorialCatalogRule()
        }.onAppear {
            if source == .likes, index >= list.count - 5, searchTerm.isEmpty {
                Task { await model.loadMoreLikes() }
            }
        }
    }

    private func completeSearch() async {
        guard source == .likes, !searchTerm.isEmpty else { return }
        do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
        while !Task.isCancelled, model.hasMoreLikes {
            let progress = model.likeReferenceProgress
            await model.loadMoreLikes()
            if model.likeReferenceProgress == progress || model.libraryError != nil { break }
        }
    }

    private func load(refresh: Bool = false) async {
        let expected = UUID()
        loadGeneration = expected
        loading = true; error = nil
        defer { if loadGeneration == expected { loading = false } }
        do {
            switch source {
            case .likes:
                title = "Мне нравится"
                if refresh || model.likedTracks.isEmpty { await model.loadLibrary() }
            case .album(let id):
                let loaded: Album
                if model.isDemo, let demo = ArtistDemoCatalog.album(id) { loaded = demo }
                else { loaded = try await model.api.album(id) }
                try Task.checkCancellation()
                guard loadGeneration == expected else { return }
                album = loaded
                title = loaded.title; cover = loaded.artworkURL
                tracks = loaded.volumes?.flatMap { $0 } ?? []
            case .playlist(let user, let kind):
                let playlist = try await model.api.playlist(user: user, kind: kind)
                let entries = playlist.tracks ?? []
                let missing = entries.filter { $0.track == nil }.compactMap(\.playbackID)
                let fetched = try await model.api.tracks(missing)
                let byID = Dictionary(fetched.map { ($0.id.value, $0) }, uniquingKeysWith: { first, _ in first })
                let songs = entries.compactMap { entry in entry.track ?? entry.id.flatMap { byID[$0.value] } }
                try Task.checkCancellation()
                guard loadGeneration == expected else { return }
                title = playlist.title; subtitle = playlist.owner.name ?? ""; cover = playlist.artworkURL; tracks = songs
            }
        } catch is CancellationError {} catch {
            if loadGeneration == expected { self.error = error.localizedDescription }
        }
    }
}



/// The same selector also lives in the player sheet. Only a pushed collection
/// route registers itself with the main stack's dock visibility.
private struct CollectionCreditDestination: View {
    @EnvironmentObject private var dock: BottomDockState
    @State private var routeID = UUID()
    let artists: [Artist]

    var body: some View {
        ArtistSelectionList(artists: artists)
            .toolbar(.visible, for: .navigationBar)
            .onAppear { dock.appear(routeID, detail: true) }
            .onDisappear { dock.disappear(routeID) }
    }
}
