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
                let album: Album
                if model.isDemo, let demo = ArtistDemoCatalog.album(id) { album = demo }
                else { album = try await model.api.album(id) }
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
