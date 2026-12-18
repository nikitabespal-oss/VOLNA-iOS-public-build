import SwiftUI
import UIKit

struct HomeScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("waveShakeEnabled") private var shakeEnabled = false
    @StateObject private var shake = ShakeMonitor()
    @State private var waveSettingsPresented = false
    @State private var waveRecipesPresented = false
    @State private var homeLayoutPresented = false
    @State private var loginAfterWaveSheet = false
    @State private var waveBurst = 0

    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 29) {
                masthead
                if model.account == nil, !model.isDemo, !preferences.homeLayout.visible.contains(.wave) { loginCard }
                ForEach(preferences.homeLayout.visible) { section in sectionContent(section) }
                if !hasHomeContent {
                    BrowseStageNote(title: "Главная пока пустая", detail: "Когда появятся данные, они отобразятся здесь. Разделы можно вернуть в конструкторе.",
                                    icon: "rectangle.3.group", actionTitle: "Открыть конструктор", action: { homeLayoutPresented = true })
                }
                if model.isDemo {
                    Text("Демонстрационные композиции и короткий синтезированный звук. Для своей музыки войди в Яндекс.")
                        .font(.caption).foregroundStyle(BrowseInk.muted)
                }
            }.pagePadding().padding(.top, 13).padding(.bottom, 28)
        }.refreshable {
            async let library: Void = model.loadLibrary()
            async let home: Void = loadVisibleRecommendations()
            _ = await (library, home)
        }
        .task(id: recommendationTaskID) { await loadVisibleRecommendations() }
        .sheet(isPresented: $waveSettingsPresented, onDismiss: finishWaveSheet) {
            WaveSettingsScreen(onRequiresLogin: {
                loginAfterWaveSheet = true
                waveSettingsPresented = false
            }).presentationDragIndicator(.visible).presentationCornerRadius(30)
        }
        .sheet(isPresented: $waveRecipesPresented, onDismiss: finishWaveSheet) {
            NavigationStack {
                WaveRecipesScreen(onRequiresLogin: {
                    loginAfterWaveSheet = true
                    waveRecipesPresented = false
                })
            }.presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $homeLayoutPresented) {
            NavigationStack {
                HomeLayoutScreen().toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Готово") { homeLayoutPresented = false } }
                }
            }.presentationDragIndicator(.visible)
        }
        .onAppear { updateMotion() }
        .onDisappear { shake.stop() }
        .onChange(of: scenePhase) { _, _ in updateMotion() }
        .onChange(of: shakeEnabled) { _, _ in updateMotion() }
        .onChange(of: waveSettingsPresented) { _, _ in updateMotion() }
        .onChange(of: waveRecipesPresented) { _, _ in updateMotion() }
        .onChange(of: homeLayoutPresented) { _, _ in updateMotion() }
        .onChange(of: preferences.homeLayout) { _, _ in updateMotion() }
        .onChange(of: model.playerPresented) { _, _ in updateMotion() }
        .onChange(of: model.loginPresented) { _, _ in updateMotion() }
        .onReceive(shake.events) { _ in remixWave() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var masthead: some View {
        HStack(spacing: 10) {
            VolnaMark().frame(width: 26, height: 28).accessibilityHidden(true)
            Text("VOLNA").font(.title2.weight(.black)).tracking(2.5)
            if model.isDemo { BrowseKicker(title: "Демо").padding(.leading, 7) }
            Spacer(minLength: 0)
            Button { homeLayoutPresented = true } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44)
                    .overlay { Circle().strokeBorder(BrowseInk.stroke, lineWidth: 0.75) }
                    .contentShape(Circle())
            }.buttonStyle(.plain)
                .accessibilityLabel("Конструктор главной").accessibilityIdentifier("open-home-layout")
        }
    }

    @ViewBuilder private func sectionContent(_ section: HomeSection) -> some View {
        switch section {
        case .wave:
            waveSection
            if model.account == nil, !model.isDemo { loginCard }
        case .recipes: recipes
        case .recent:
            if !model.recent.isEmpty { recent }
        case .recommendations:
            if !model.recommendations.isEmpty || model.recommendationsLoading || model.recommendationsError != nil { recommendations }
        case .likes:
            if !model.likedTracks.isEmpty || model.libraryLoading || model.libraryError != nil { likes }
        }
    }

    private var waveSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            BrowseWaveHero(playing: waveControlActive && playback.isPlaying,
                           preparing: (playback.waveLoading && playback.track == nil) || (waveControlActive && playback.busy),
                           active: waveControlActive,
                           failed: waveControlActive && playback.state == .failed,
                           resetDisabled: playback.waveLoading, burst: waveBurst,
                           onPlay: { model.activateWave() }, onConfigure: { waveSettingsPresented = true }, onRemix: remixWave)
            if shakeEnabled { Text("Встряхни iPhone, чтобы обновить волну").font(.caption).foregroundStyle(BrowseInk.muted) }
            if let error = playback.errorMessage, playback.isWave || playback.track == nil {
                Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(BrowseInk.muted)
                    .accessibilityIdentifier("wave-playback-notice")
            }
        }
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            BrowseSectionHeading(title: "Твоя музыка здесь")
            Text("Войди через Яндекс, чтобы слушать свою волну и открыть любимые треки. Поиск доступен без входа.")
                .font(.subheadline).foregroundStyle(BrowseInk.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { signIn; demoButton }
                VStack(alignment: .leading, spacing: 0) { signIn; demoButton }
            }
        }.padding(.top, 4)
    }

    private var signIn: some View {
        Button("Войти через Яндекс") { model.loginPresented = true }
            .buttonStyle(.borderedProminent).tint(BrowseInk.paper).foregroundStyle(.black).controlSize(.large)
    }

    private var demoButton: some View {
        Button("Посмотреть интерфейс") { model.enterDemo() }.buttonStyle(.plain)
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
    }

    private var recipes: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 12) {
                BrowseSectionHeading(title: "Мои волны")
                Button { waveRecipesPresented = true } label: {
                    Label(model.waveRecipes.isEmpty ? "Настроить" : "Все", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }.buttonStyle(.plain)
                    .accessibilityLabel("Открыть Мои волны").accessibilityIdentifier("open-wave-recipes")
            }
            if model.waveRecipes.isEmpty {
                Button { waveRecipesPresented = true } label: {
                    HStack(alignment: .center, spacing: 13) {
                        Image(systemName: "square.stack").font(.title3.weight(.light)).frame(width: 35)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Сохрани свою волну").font(.headline)
                            Text("Жанры и фильтры, которые можно включить одним тапом.")
                                .font(.subheadline).foregroundStyle(BrowseInk.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus").foregroundStyle(BrowseInk.muted)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(BrowseInk.base, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                VStack(spacing: 0) {
                    Rectangle().fill(BrowseInk.stroke).frame(height: 1)
                    ForEach(Array(model.waveRecipes.prefix(3).enumerated()), id: \.element.id) { index, recipe in
                        quickRecipe(recipe, order: index + 1)
                        Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func quickRecipe(_ recipe: WaveRecipe, order: Int) -> some View {
        let selected = model.waveCatalog.valid(recipe.preferences) == model.wavePreferences
        return HStack(spacing: 8) {
            Button { model.useWaveRecipe(recipe) } label: {
                HStack(spacing: 13) {
                    Text(String(format: "%02d", order)).font(.caption.monospaced()).foregroundStyle(BrowseInk.muted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(recipe.name).font(.headline)
                        Text(selected ? "Фильтры выбраны" : recipe.detail).font(.caption).foregroundStyle(BrowseInk.muted)
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(preferences.accent) }
                }.frame(minHeight: 57).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("Применить \(recipe.name)")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            Button { model.useWaveRecipe(recipe, start: true) } label: {
                Image(systemName: "play.fill").font(.subheadline.weight(.semibold))
                    .frame(width: 50, height: 51).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Запустить \(recipe.name)")
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            BrowseSectionHeading(title: "Недавнее", eyebrow: "Продолжай слушать")
            VStack(spacing: 0) {
                ForEach(Array(model.recent.prefix(4).enumerated()), id: \.offset) { index, song in
                    TrackRow(track: song) { model.play(model.recent, at: index) }
                    Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
                }
            }
        }
    }

    private var recommendations: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(model.recommendations) { section in RecommendationShelf(section: section) }
            if model.recommendationsLoading { ProgressView("Загружаем рекомендации…").frame(maxWidth: .infinity) }
            if let error = model.recommendationsError {
                BrowseStageNote(title: "Рекомендации пока не загрузились", detail: error, icon: "wifi.exclamationmark",
                                actionTitle: "Повторить", action: { Task { await model.loadRecommendations() } })
            }
        }
    }

    private var likes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.likedTracks.isEmpty {
                HStack {
                    BrowseSectionHeading(title: "На повторе", eyebrow: "Из любимого")
                    NavigationLink(value: MusicRoute.likes) {
                        Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold)).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Все понравившиеся треки")
                }
                TrackRail(tracks: model.likedTracks, shows: 8) { index in model.play(model.likedTracks, at: index) }
            }
            if model.libraryLoading { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.libraryError {
                BrowseStageNote(title: "Медиатека не загрузилась", detail: error, icon: "wifi.exclamationmark",
                                actionTitle: "Повторить", action: { Task { await model.loadLibrary() } })
            }
        }
    }

    private var hasHomeContent: Bool {
        if model.account == nil, !model.isDemo { return true }
        return preferences.homeLayout.visible.contains { section in
            switch section {
            case .wave, .recipes: return true
            case .recent: return !model.recent.isEmpty
            case .recommendations: return !model.recommendations.isEmpty || model.recommendationsLoading || model.recommendationsError != nil
            case .likes: return !model.likedTracks.isEmpty || model.libraryLoading || model.libraryError != nil
            }
        }
    }

    private var recommendationTaskID: String {
        guard preferences.homeLayout.visible.contains(.recommendations) else { return "hidden" }
        return model.isDemo ? "demo" : model.account?.account.uid.value ?? "anonymous"
    }

    private func loadVisibleRecommendations() async {
        if preferences.homeLayout.visible.contains(.recommendations) { await model.loadRecommendations() }
    }

    private func finishWaveSheet() {
        guard loginAfterWaveSheet else { return }
        loginAfterWaveSheet = false
        if model.account == nil, !model.isDemo { model.loginPresented = true }
    }

    private func remixWave() {
        guard !playback.waveLoading else { return }
        if preferences.settings.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        waveBurst += 1
        model.startWave()
    }

    private var waveControlActive: Bool { playback.isWave || (model.isDemo && playback.track != nil) }
    private func updateMotion() {
        if shakeEnabled, scenePhase == .active, preferences.homeLayout.visible.contains(.wave), !waveSettingsPresented, !waveRecipesPresented, !homeLayoutPresented, !model.playerPresented, !model.loginPresented { shake.start() }
        else { shake.stop() }
    }
}

private struct TrackRail: View {
    let tracks: [Track]
    let shows: Int
    let play: (Int) -> Void
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 157

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(tracks.prefix(shows).enumerated()), id: \.offset) { index, song in
                    Button { play(index) } label: {
                        BrowseCoverTile(artwork: song.artworkURL, seed: song.id.value, title: song.title, subtitle: song.artistName)
                            .frame(width: min(cardWidth, 236), alignment: .leading)
                    }.buttonStyle(.plain).accessibilityLabel("\(song.title), \(song.artistName)")
                }
            }.scrollTargetLayout()
        }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).fullWidthCarousel()
    }
}

private struct RecommendationShelf: View {
    @EnvironmentObject private var model: AppModel
    let section: RecommendationSection
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 158
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            BrowseSectionHeading(title: section.title)
            if !section.albums.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(section.albums) { album in AlbumTile(album: album).frame(width: min(cardWidth, 236)) }
                    }.scrollTargetLayout()
                }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).fullWidthCarousel()
            }
            if !section.playlists.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(section.playlists) { playlist in BrowsePlaylistTile(playlist: playlist).frame(width: min(cardWidth, 236)) }
                    }.scrollTargetLayout()
                }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).fullWidthCarousel()
            }
            if !section.tracks.isEmpty {
                TrackRail(tracks: section.tracks, shows: 6) { index in model.play(section.tracks, at: index) }
            }
        }
    }
}

private enum SearchFilter: String, CaseIterable {
    case all, track, album, artist, playlist
    var title: String {
        switch self { case .all: return "Всё"; case .track: return "Треки"; case .album: return "Альбомы"; case .artist: return "Артисты"; case .playlist: return "Плейлисты" }
    }
}

struct SearchScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var filter = SearchFilter.all
    @State private var result = SearchPage()
    @State private var loading = false
    @State private var error: String?
    @State private var page = 0
    @State private var requestID = UUID()
    @State private var linkRoute: MusicRoute?
    @State private var resolvedLink: (query: String, route: MusicRoute)?
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    private var normalizedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasResults: Bool {
        !result.tracks.isEmpty || !result.artists.isEmpty || !result.albums.isEmpty || !result.playlists.isEmpty
    }

    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VolnaEditorialHeader(kicker: "Каталог", title: "Поиск")
                queryField
                filters
                if normalizedQuery.isEmpty { discovery }
                else if loading, !hasResults { pendingResults }
                else if let error, !hasResults {
                    BrowseStageNote(title: "Не получилось загрузить", detail: error, icon: "wifi.exclamationmark",
                                    actionTitle: "Повторить", action: { Task { await search() } })
                } else if hasResults { resultContent }
                else if let resolvedLink, resolvedLink.query == normalizedQuery {
                    NavigationLink(value: resolvedLink.route) {
                        Label("Открыть по ссылке", systemImage: "link").font(.headline).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                } else {
                    BrowseStageNote(title: "Ничего не найдено", detail: "Попробуй другое название, исполнителя или выбери «Всё».", icon: "magnifyingglass")
                }
            }.pagePadding().padding(.top, 14).padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: query + "|" + filter.rawValue) { await search() }
        .navigationDestination(item: $linkRoute) { route in
            switch route {
            case .artist(let id): ArtistScreen(id: id)
            case .album(let id): CollectionScreen(source: .album(id))
            case .playlist(let user, let kind): CollectionScreen(source: .playlist(user: user, kind: kind))
            case .likes: CollectionScreen(source: .likes)
            }
        }
    }

    private var queryField: some View {
        HStack(spacing: 13) {
            Image(systemName: "magnifyingglass").font(.title3.weight(.medium)).foregroundStyle(BrowseInk.muted)
                .accessibilityHidden(true)
            TextField("Трек, артист или ссылка", text: $query).focused($focused)
                .font(.body.weight(.medium)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                .onSubmit { focused = false; model.rememberSearch(query) }
                .accessibilityLabel("Поиск").accessibilityIdentifier("search-field")
            if !query.isEmpty {
                Button { query = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(BrowseInk.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Очистить поиск")
            }
        }.padding(.leading, 15).padding(.trailing, 5).frame(minHeight: 56)
            .background(BrowseInk.base, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(
                    focused ? Color.white.opacity(0.55) : BrowseInk.stroke, lineWidth: focused ? 1.15 : 0.75
                ).allowsHitTesting(false)
            }
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 20) {
                ForEach(SearchFilter.allCases, id: \.self) { item in
                    Button { filter = item } label: {
                        Text(item.title).font(.subheadline.weight(item == filter ? .bold : .medium))
                            .foregroundStyle(item == filter ? BrowseInk.paper : BrowseInk.muted)
                            .frame(minWidth: 43, minHeight: 44)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(item == filter ? BrowseInk.paper : .clear).frame(height: 2)
                            }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(item == filter ? .isSelected : [])
                }
            }
        }.scrollIndicators(.hidden).fullWidthCarousel()
            .overlay(alignment: .bottom) { Rectangle().fill(BrowseInk.stroke).frame(height: 1).allowsHitTesting(false) }
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !model.searchHistory.isEmpty {
                HStack {
                    BrowseSectionHeading(title: "Недавние запросы")
                    Button("Очистить") {
                        model.searchHistory = []
                        UserDefaults.standard.removeObject(forKey: "searchHistory")
                    }.buttonStyle(.plain).font(.subheadline).foregroundStyle(BrowseInk.muted).frame(minHeight: 44)
                }
                VStack(spacing: 0) {
                    ForEach(model.searchHistory, id: \.self) { text in
                        Button { query = text; focused = false } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock").foregroundStyle(BrowseInk.muted).frame(width: 22)
                                Text(text).font(.body.weight(.medium))
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.left").font(.caption.weight(.semibold)).foregroundStyle(BrowseInk.muted)
                            }.frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityHint("Повторяет поиск")
                        Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 11) {
                    BrowseKicker(title: "Поиск по Яндекс Музыке")
                    Image(systemName: "magnifyingglass").font(.system(size: 61, weight: .ultraLight))
                        .foregroundStyle(Color(white: 0.40)).padding(.vertical, 12).accessibilityHidden(true)
                    Text("Найди то, что хочется слушать").font(.title2.weight(.bold)).tracking(-0.45)
                    Text("Введи название трека, имя артиста или вставь ссылку на музыку.")
                        .font(.subheadline).foregroundStyle(BrowseInk.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    .background(BrowseInk.base, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    private var pendingResults: some View {
        VStack(alignment: .leading, spacing: 9) {
            ProgressView("Ищем музыку…").font(.subheadline)
            ForEach(0..<3) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.09)).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().fill(.white.opacity(0.10)).frame(width: 126, height: 8)
                        Capsule().fill(.white.opacity(0.065)).frame(width: 83, height: 7)
                    }
                }.padding(.vertical, 4).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var resultContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !result.artists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    BrowseSectionHeading(title: "Артисты")
                    if filter == .artist {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 175 : 137), spacing: 14)], spacing: 16) {
                            ForEach(result.artists) { artist in ArtistCard(artist: artist) }
                        }
                    } else { ArtistCardShelf(artists: result.artists) }
                }
            }
            if !result.tracks.isEmpty { trackResults }
            if !result.albums.isEmpty { albumResults }
            if !result.playlists.isEmpty { playlistResults }
        }
    }

    private var trackResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            BrowseSectionHeading(title: "Треки")
            LazyVStack(spacing: 0) {
                ForEach(Array(result.tracks.enumerated()), id: \.offset) { index, song in
                    TrackRow(track: song) { focused = false; model.rememberSearch(query); model.play(result.tracks, at: index) }
                    Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
                }
            }
            if result.hasMore {
                Button { Task { await search(more: true) } } label: {
                    HStack { if loading { ProgressView() }; Text("Показать ещё"); Image(systemName: "arrow.down") }
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 49)
                }.disabled(loading).buttonStyle(.plain)
            }
            if let error, hasResults {
                Text(error).font(.footnote).foregroundStyle(BrowseInk.muted)
            }
        }
    }

    private var grid: [GridItem] { [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 190 : 136), spacing: 14, alignment: .top)] }
    private var albumResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            BrowseSectionHeading(title: "Альбомы")
            LazyVGrid(columns: grid, alignment: .leading, spacing: 18) {
                ForEach(result.albums) { album in AlbumTile(album: album) }
            }
        }
    }
    private var playlistResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            BrowseSectionHeading(title: "Плейлисты")
            LazyVGrid(columns: grid, alignment: .leading, spacing: 18) {
                ForEach(result.playlists) { playlist in BrowsePlaylistTile(playlist: playlist) }
            }
        }
    }

    private func openLink(_ route: MusicRoute, query: String) {
        if resolvedLink?.query != query {
            focused = false
            linkRoute = route
        }
        resolvedLink = (query, route)
    }

    private func search(more: Bool = false) async {
        let text = normalizedQuery
        let expected = UUID()
        requestID = expected
        if !more {
            result = SearchPage(); page = 0
            if resolvedLink?.query != text { resolvedLink = nil }
        }
        error = nil
        guard !text.isEmpty else { loading = false; return }
        loading = true
        defer { if expected == requestID { loading = false } }
        do {
            if !more { try await Task.sleep(nanoseconds: 350_000_000) }
            try Task.checkCancellation()
            guard expected == requestID else { return }
            if model.isDemo {
                var demo = SearchPage()
                if filter == .all || filter == .track {
                    demo.tracks = Demo.tracks.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.artistName.localizedCaseInsensitiveContains(text) }
                }
                if filter == .all || filter == .artist {
                    demo.artists = ArtistDemoCatalog.artists.filter { $0.name.localizedCaseInsensitiveContains(text) }
                }
                if filter == .all || filter == .album {
                    let fixtures = ArtistDemoCatalog.artists.flatMap { ArtistDemoCatalog.page($0.id.value).albums ?? [] }
                    demo.albums = fixtures.filter { album in
                        album.title.localizedCaseInsensitiveContains(text) || (album.artists ?? []).contains { $0.name.localizedCaseInsensitiveContains(text) }
                    }
                }
                result = demo
                return
            }
            if let url = URL(string: text), let link = MusicLink(url: url) {
                switch link {
                case .track(let id):
                    let tracks = try await model.api.tracks([id])
                    try Task.checkCancellation()
                    guard expected == requestID else { return }
                    result.tracks = tracks
                case .artist(let id): openLink(.artist(id), query: text)
                case .album(let id): openLink(.album(id), query: text)
                case .playlist(let user, let kind): openLink(.playlist(user: user, kind: kind), query: text)
                }
                return
            }
            let nextPage = more ? page + 1 : 0
            let response = try await model.api.search(text, type: filter.rawValue, page: nextPage)
            try Task.checkCancellation()
            guard expected == requestID else { return }
            if more { result.tracks += response.tracks; result.hasMore = response.hasMore }
            else { result = response }
            page = nextPage
        } catch is CancellationError {} catch {
            if expected == requestID { self.error = error.localizedDescription }
        }
    }
}


struct LibraryScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 21) {
                VolnaEditorialHeader(kicker: "Моя коллекция", title: "Медиатека")
                if model.account == nil, !model.isDemo { signedOut }
                else {
                    LikedCollectionCover(tracks: model.likedTracks, count: model.likedIDs.count)
                    libraryActions
                    if model.libraryLoading { ProgressView("Обновляем медиатеку…").font(.subheadline) }
                    if let error = model.libraryError {
                        BrowseStageNote(title: "Медиатека не загрузилась", detail: error, icon: "wifi.exclamationmark",
                                        actionTitle: "Повторить", action: { Task { await model.loadLibrary() } })
                    }
                    playlists
                    if model.isDemo { demoRail }
                }
            }.pagePadding().padding(.top, 14).padding(.bottom, 28)
        }.refreshable { await model.loadLibrary() }
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "heart").font(.system(size: 47, weight: .ultraLight)).foregroundStyle(BrowseInk.muted)
                .accessibilityHidden(true)
            Text("Коллекция начинается здесь").font(.title2.weight(.bold)).tracking(-0.4)
            Text("Войди через Яндекс, чтобы открыть любимые треки и сохранённые плейлисты.")
                .font(.subheadline).foregroundStyle(BrowseInk.muted)
            Button("Войти через Яндекс") { model.loginPresented = true }
                .buttonStyle(.borderedProminent).tint(BrowseInk.paper).foregroundStyle(.black).controlSize(.large)
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(BrowseInk.base, in: RoundedRectangle(cornerRadius: 19))
    }

    private var libraryActions: some View {
        VStack(spacing: 0) {
            NavigationLink { MomentsScreen().modifier(BrowseDockDetail()) } label: {
                LibraryActionRow(symbol: "bookmark", title: "Моменты",
                                 caption: playback.moments.isEmpty ? "Метки любимых фрагментов" : "Сохранено: \(playback.moments.count)")
            }.buttonStyle(.plain).accessibilityIdentifier("library-moments")
            Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
            NavigationLink { QueueScreen().modifier(BrowseDockDetail()) } label: {
                LibraryActionRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Очередь",
                                 caption: playback.queue.tracks.isEmpty ? "Пока ничего не играет" : "Порядок текущего воспроизведения")
            }.buttonStyle(.plain).accessibilityIdentifier("library-queue")
            Rectangle().fill(BrowseInk.stroke).frame(height: 1).accessibilityHidden(true)
        }
    }

    private var playlists: some View {
        VStack(alignment: .leading, spacing: 13) {
            BrowseSectionHeading(title: "Мои плейлисты")
            if model.playlists.isEmpty, !model.libraryLoading, model.libraryError == nil {
                BrowseStageNote(title: "Нет сохранённых плейлистов",
                                detail: model.isDemo ? "Твои плейлисты появятся после входа." : "Когда сохранишь плейлист в Яндекс Музыке, он появится здесь.",
                                icon: "music.note.list")
            } else if !model.playlists.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 190 : 136), spacing: 14, alignment: .top)],
                          alignment: .leading, spacing: 18) {
                    ForEach(model.playlists) { playlist in BrowsePlaylistTile(playlist: playlist) }
                }
            }
        }
    }

    private var demoRail: some View {
        VStack(alignment: .leading, spacing: 12) {
            BrowseSectionHeading(title: "Демо-треки")
            TrackRail(tracks: Demo.tracks, shows: Demo.tracks.count) { index in model.play(Demo.tracks, at: index) }
        }
    }
}

private struct LikedCollectionCover: View {
    let tracks: [Track]
    let count: Int

    private var art: [Track] {
        var seen = Set<URL>()
        return Array(tracks.filter { song in
            if let url = song.artworkURL { return seen.insert(url).inserted }
            return song.id.value.hasPrefix("demo-")
        }.prefix(4))
    }

    var body: some View {
        NavigationLink(value: MusicRoute.likes) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    BrowseKicker(title: "Избранное")
                    Spacer()
                    Image(systemName: "heart.fill").font(.subheadline.weight(.semibold))
                        .frame(width: 41, height: 41)
                        .background(.black.opacity(0.35), in: Circle())
                        .overlay { Circle().strokeBorder(BrowseInk.stroke, lineWidth: 0.75) }
                        .accessibilityHidden(true)
                }
                Color.clear.frame(height: 41).accessibilityHidden(true)
                Text("Мне нравится").font(.largeTitle.weight(.heavy)).tracking(-1.1)
                    .foregroundStyle(BrowseInk.paper).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 9) {
                    Text("Треков: \(count.formatted())").font(.subheadline).foregroundStyle(BrowseInk.paper)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                }
            }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
                .background { artBackdrop }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 22).strokeBorder(BrowseInk.stroke, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Мне нравится")
        .accessibilityValue("Треков: \(count.formatted())")
        .accessibilityIdentifier("library-likes")
    }

    private var artBackdrop: some View {
        GeometryReader { proxy in
            ZStack(alignment: .trailing) {
                Color(white: 0.095)
                if art.isEmpty {
                    Image(systemName: "heart").font(.system(size: 133, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.16)).padding(.trailing, 22)
                        .rotationEffect(.degrees(-9))
                } else {
                    let side = min(proxy.size.width * 0.28, 118)
                    HStack(spacing: 2) {
                        ForEach(Array(art.prefix(3).enumerated()), id: \.offset) { index, song in
                            BrowseArtwork(url: song.artworkURL, seed: song.id.value, glyph: "heart", radius: 5)
                                .frame(width: side, height: side)
                                .offset(y: index.isMultiple(of: 2) ? -17 : 18)
                        }
                    }.rotationEffect(.degrees(-12)).padding(.trailing, -13)
                }
                LinearGradient(stops: [
                    .init(color: Color(white: 0.075), location: 0.05),
                    .init(color: Color(white: 0.075).opacity(0.83), location: 0.38),
                    .init(color: .black.opacity(0.27), location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black.opacity(0.56)], startPoint: .center, endPoint: .bottom)
            }.clipped()
        }.accessibilityHidden(true)
    }
}

private struct BrowseDockDetail: ViewModifier {
    @EnvironmentObject private var dock: BottomDockState
    @State private var key = UUID()
    func body(content: Content) -> some View {
        content
            .toolbar(.visible, for: .navigationBar)
            .onAppear { dock.appear(key, detail: true) }
            .onDisappear { dock.disappear(key) }
    }
}

private struct LibraryActionRow: View {
    let symbol: String
    let title: String
    let caption: String
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.title3.weight(.light)).frame(width: 29)
                .foregroundStyle(BrowseInk.paper).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline.weight(.semibold))
                Text(caption).font(.caption).foregroundStyle(BrowseInk.muted)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(BrowseInk.muted)
                .accessibilityHidden(true)
        }.padding(.vertical, 12).frame(minHeight: 55).contentShape(Rectangle())
    }
}

struct AlbumTile: View {
    let album: Album
    var body: some View {
        NavigationLink(value: MusicRoute.album(album.id.value)) {
            BrowseCoverTile(artwork: album.artworkURL, seed: album.id.value, title: album.title,
                            subtitle: albumSubtitle)
        }.buttonStyle(.plain).accessibilityIdentifier("browse-album-" + album.id.value)
    }

    private var albumSubtitle: String {
        let year = (album.catalogDate?.year).map { String($0) }
        let fields = [album.artists?.first?.name, year].compactMap { $0 }
        return fields.isEmpty ? "Альбом" : fields.joined(separator: " · ")
    }
}

private struct BrowsePlaylistTile: View {
    let playlist: Playlist
    var body: some View {
        NavigationLink(value: MusicRoute.playlist(user: playlist.owner.uid.value, kind: playlist.kind.value)) {
            BrowseCoverTile(artwork: playlist.artworkURL, seed: playlist.id, title: playlist.title,
                            subtitle: playlist.trackCount.map { "Треков: \($0.formatted())" } ?? playlist.owner.name, glyph: "music.note.list")
        }.buttonStyle(.plain).accessibilityIdentifier("browse-playlist-" + playlist.id)
    }
}
