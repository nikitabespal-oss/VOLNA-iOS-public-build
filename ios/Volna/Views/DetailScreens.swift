import SwiftUI

enum CollectionSource: Hashable { case album(String), playlist(user: String, kind: String), likes }

enum CollectionSort: String, CaseIterable {
    case original, title, artist
    var label: String { switch self { case .original: return "По порядку"; case .title: return "По названию"; case .artist: return "По исполнителю" } }
}

struct CollectionScreen: View {
    @EnvironmentObject private var model: AppModel
    let source: CollectionSource
    @State private var title = ""
    @State private var subtitle = ""
    @State private var cover: URL?
    @State private var tracks: [Track] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var sort = CollectionSort.original
    private var baseTracks: [Track] { source == .likes ? model.likedTracks : tracks }
    private var collectionCover: URL? { source == .likes ? model.likedTracks.first?.artworkURL : cover }
    private var displayedError: String? { source == .likes ? model.libraryError : error }
    private var visibleTracks: [Track] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = text.isEmpty ? baseTracks : baseTracks.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.artistName.localizedCaseInsensitiveContains(text) }
        switch sort {
        case .original: return filtered
        case .title: return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return filtered.sorted { $0.artistName.localizedStandardCompare($1.artistName) == .orderedAscending }
        }
    }
    var body: some View {
        TrackingScrollView(isDetail: true) {
            VStack(alignment: .leading, spacing: 24) {
                ArtworkView(url: collectionCover, seed: title).frame(width: 260, height: 260).frame(maxWidth: .infinity).padding(.top, 20)
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.largeTitle.bold())
                    Text(source == .likes ? "Твоя коллекция · \(model.likedIDs.count) треков" : subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                playActions
                HStack {
                    Text("\(visibleTracks.count) треков").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Menu { Picker("Сортировка", selection: $sort) { ForEach(CollectionSort.allCases, id: \.self) { Text($0.label).tag($0) } } } label: { Label(sort.label, systemImage: "arrow.up.arrow.down").font(.subheadline) }
                }
                if loading || (source == .likes && model.libraryLoading) { ProgressView().frame(maxWidth: .infinity) }
                if let displayedError {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(displayedError).font(.footnote).foregroundStyle(.secondary)
                        Button("Повторить загрузку") { Task { await load(refresh: true) } }
                    }
                }
                LazyVStack(spacing: 7) {
                    ForEach(Array(visibleTracks.enumerated()), id: \.offset) { index, song in
                        TrackRow(track: song) { model.play(visibleTracks, at: index) }
                            .onAppear {
                                if source == .likes, index >= visibleTracks.count - 5, query.isEmpty {
                                    Task { await model.loadMoreLikes() }
                                }
                            }
                    }
                }
                if source == .likes, model.hasMoreLikes {
                    Button("Загрузить ещё") { Task { await model.loadMoreLikes() } }.disabled(model.libraryLoading)
                }
                if !loading, visibleTracks.isEmpty, displayedError == nil {
                    StatusCard(title: query.isEmpty ? "Здесь пока тихо" : "Ничего не найдено", icon: "music.note", detail: query.isEmpty ? "Добавь любимые композиции в коллекцию" : "Попробуй другое название")
                }
            }.pagePadding().padding(.bottom, 25)
        }
        .task(id: source) { await load() }
        .searchable(text: $query, prompt: "Найти в коллекции")
        .task(id: query) { await completeSearch() }
        .refreshable { await load(refresh: true) }
        .navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
    }
    private var playActions: some View {
        HStack(spacing: 12) {
            Button { model.play(visibleTracks) } label: { Label("Слушать", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(17).background(.white, in: Capsule()).foregroundStyle(.black) }.disabled(visibleTracks.isEmpty)
            RoundButton(icon: "shuffle", label: "Перемешать") { model.play(visibleTracks.shuffled()) }.disabled(visibleTracks.isEmpty)
        }
    }
    private func completeSearch() async {
        guard source == .likes, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
        while !Task.isCancelled, model.hasMoreLikes {
            let progress = model.likeReferenceProgress
            await model.loadMoreLikes()
            if model.likeReferenceProgress == progress || model.libraryError != nil { break }
        }
    }
    private func load(refresh: Bool = false) async {
        loading = true; error = nil
        defer { loading = false }
        do {
            switch source {
            case .likes:
                title = "Мне нравится"
                if refresh || model.likedTracks.isEmpty { await model.loadLibrary() }
            case .album(let id):
                let album = try await model.api.album(id)
                try Task.checkCancellation()
                title = album.title; cover = album.artworkURL
                subtitle = album.artists?.map(\.name).joined(separator: ", ") ?? "Альбом"
                tracks = album.volumes?.flatMap { $0 } ?? []
            case .playlist(let user, let kind):
                let playlist = try await model.api.playlist(user: user, kind: kind)
                var songs: [Track] = []
                let entries = playlist.tracks ?? []
                let missing = entries.filter { $0.track == nil }.compactMap(\.playbackID)
                let fetched = try await model.api.tracks(missing)
                let byID = Dictionary(fetched.map { ($0.id.value, $0) }, uniquingKeysWith: { first, _ in first })
                for entry in entries { if let song = entry.track ?? entry.id.flatMap({ byID[$0.value] }) { songs.append(song) } }
                try Task.checkCancellation()
                title = playlist.title; subtitle = playlist.owner.name ?? "Плейлист"; cover = playlist.artworkURL; tracks = songs
            }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

struct ArtistScreen: View {
    @EnvironmentObject private var model: AppModel
    let id: String
    @State private var page: ArtistPage?
    @State private var error: String?
    @State private var loading = true
    var body: some View {
        TrackingScrollView(isDetail: true) {
            VStack(alignment: .leading, spacing: 30) {
                if let page {
                    ZStack(alignment: .bottomLeading) {
                        ArtworkView(url: page.artist.artworkURL, seed: id, radius: 0).frame(height: 380)
                        LinearGradient(colors: [.clear, .black.opacity(0.25), Color(red: 0.025, green: 0.025, blue: 0.03)], startPoint: .top, endPoint: .bottom)
                        Text(page.artist.name).font(.system(size: 36, weight: .heavy)).padding(22).accessibilityIdentifier("artist-name-" + id)
                    }.padding(.horizontal, -MusicLayout.pageInset)
                    HStack(spacing: 12) {
                        Button { model.play(page.popularTracks ?? []) } label: {
                            Label("Слушать", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(17).foregroundStyle(.black).background(.white, in: Capsule())
                        }.disabled(page.popularTracks?.isEmpty != false)
                        if let url = URL(string: "https://music.yandex.ru/artist/\(id)") {
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 54, height: 54).glassSurface(radius: 27) }
                        }
                    }
                    if let songs = page.popularTracks, !songs.isEmpty {
                        Text("Популярное").font(.title2.bold())
                        LazyVStack(spacing: 7) {
                            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in TrackRow(track: song) { model.play(songs, at: index) } }
                        }
                    }
                    if let albums = page.albums, !albums.isEmpty { albumSection("Релизы", albums: albums) }
                    if let albums = page.alsoAlbums, !albums.isEmpty { albumSection("С участием", albums: albums) }
                    if let artists = page.similarArtists, !artists.isEmpty {
                        Text("Похожие").font(.title2.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 18) {
                                ForEach(artists) { artist in
                                    NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                                        VStack(spacing: 9) {
                                            ArtworkView(url: artist.artworkURL, seed: artist.id.value, radius: 72).frame(width: 142, height: 142)
                                            Text(artist.name).font(.subheadline.bold()).lineLimit(1)
                                            Text("Артист").font(.caption).foregroundStyle(.secondary)
                                        }.frame(width: 142)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.fullWidthCarousel()
                    }
                    if let description = page.artist.description?.text, !description.isEmpty {
                        Text("Об исполнителе").font(.title2.bold())
                        Text(description).font(.body).foregroundStyle(.secondary).lineSpacing(6)
                    }
                } else if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 100) }
                else if let error { StatusCard(title: "Артист не загрузился", icon: "person.crop.circle.badge.exclamationmark", detail: error); Button("Повторить") { Task { await load() } } }
            }.pagePadding().padding(.bottom, 30)
        }.task(id: id) { await load() }.navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
    }
    private func albumSection(_ title: String, albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 15) { ForEach(albums) { album in AlbumTile(album: album).frame(width: 165) } }
            }.fullWidthCarousel()
        }
    }
    private func load() async {
        loading = true; error = nil
        defer { loading = false }
        if model.isDemo, id.hasPrefix("demo-") {
            let artist = Demo.tracks.flatMap(\.creditedArtists).first { $0.id.value == id } ?? Artist(id: id, name: "Артист")
            let songs = Demo.tracks.filter { $0.creditedArtists.contains { $0.id.value == id } }
            page = ArtistPage(artist: artist, albums: [], alsoAlbums: [], similarArtists: [], popularTracks: songs)
            return
        }
        do { let value = try await model.api.artist(id); try Task.checkCancellation(); page = value }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
