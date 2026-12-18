import SwiftUI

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
            VStack(alignment: .leading, spacing: 30) {
                header
                if model.account == nil, !model.isDemo, !preferences.homeLayout.visible.contains(.wave) { loginCard }
                ForEach(preferences.homeLayout.visible) { section in
                    sectionContent(section)
                }
                if !hasHomeContent {
                    StatusCard(title: "Главная пока пустая", icon: "rectangle.3.group", detail: "Когда появятся данные, они отобразятся здесь. Разделы можно вернуть в конструкторе.")
                }
                if model.isDemo {
                    Text("Демонстрационные композиции и короткий синтезированный звук. Для своей музыки войди в Яндекс.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.pagePadding().padding(.bottom, 25)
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                VolnaMark().frame(width: 30, height: 32).accessibilityHidden(true)
                VolnaBrowseKicker(title: "VOLNA")
                Spacer(minLength: 4)
                Button { homeLayoutPresented = true } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.06), in: Circle())
                        .overlay { Circle().strokeBorder(VolnaBrowseInk.line, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Конструктор главной").accessibilityIdentifier("open-home-layout")
            }
            VolnaBrowseHeading(index: model.isDemo ? "01 / ЭФИР · ДЕМО" : "01 / ЭФИР",
                              title: "Твой эфир",
                              subtitle: model.isDemo ? "Демонстрационная коллекция" : "Волна и музыка, к которой хочется вернуться")
        }
        .padding(.top, 9)
    }

    @ViewBuilder private func sectionContent(_ section: HomeSection) -> some View {
        switch section {
        case .wave:
            waveHero
            if model.account == nil, !model.isDemo { loginCard }
        case .recipes:
            recipes
        case .recent:
            if !model.recent.isEmpty { recent }
        case .recommendations:
            recommendations
        case .likes:
            likes
        }
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VolnaBrowseSectionTitle(title: "Твой звук")
            Text("Поиск открыт без входа. Для Волны, любимых треков и коллекции войди в Яндекс.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { loginActions }
                VStack(alignment: .leading, spacing: 5) { loginActions }
            }
        }
    }

    @ViewBuilder private var loginActions: some View {
        Button("Войти через Яндекс") { model.loginPresented = true }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderedProminent).tint(VolnaBrowseInk.paper).foregroundStyle(.black)
            .frame(minHeight: 44)
        Button("Посмотреть интерфейс") { model.enterDemo() }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            .frame(minHeight: 44)
    }

    private var recipes: some View {
        VStack(alignment: .leading, spacing: 13) {
            Rectangle().fill(VolnaBrowseInk.line).frame(height: 1).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Мои волны").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { waveRecipesPresented = true } label: {
                    Label(model.waveRecipes.isEmpty ? "Настроить" : "Все", systemImage: "chevron.right")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(preferences.accent)
                        .frame(minHeight: 44)
                }.buttonStyle(.plain)
                    .accessibilityLabel("Открыть Мои волны").accessibilityIdentifier("open-wave-recipes")
            }
            if model.waveRecipes.isEmpty {
                Button { waveRecipesPresented = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "square.stack").font(.title3).foregroundStyle(preferences.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Сохрани фильтры Волны").font(.headline)
                            Text("Жанры и фильтры, которые можно включить одним тапом.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).glassSurface(radius: 23)
                }.buttonStyle(.plain)
            } else {
                ForEach(Array(model.waveRecipes.prefix(3))) { recipe in
                    quickRecipe(recipe)
                }
            }
        }
    }

    private func quickRecipe(_ recipe: WaveRecipe) -> some View {
        let selected = model.waveCatalog.valid(recipe.preferences) == model.wavePreferences
        return HStack(spacing: 6) {
            Button {
                model.useWaveRecipe(recipe)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "waveform")
                        .foregroundStyle(preferences.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(recipe.name).font(.headline)
                        Text(selected ? "Фильтры выбраны" : recipe.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.frame(minHeight: 56).padding(.leading, 14).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("Применить \(recipe.name)")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            Button {
                model.useWaveRecipe(recipe, start: true)
            } label: {
                Image(systemName: "play.fill").font(.subheadline.weight(.semibold)).foregroundStyle(preferences.accent)
                    .frame(width: 46, height: 50).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Запустить \(recipe.name)").padding(.trailing, 5)
        }.glassSurface(radius: 21)
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VolnaBrowseSectionTitle(title: "Недавнее", mark: "ИСТОРИЯ")
            ForEach(Array(model.recent.prefix(4).enumerated()), id: \.offset) { index, track in
                TrackRow(track: track) { model.play(model.recent, at: index) }
            }
            NavigationLink {
                VolnaListenHistory()
            } label: {
                Label("Вся история", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(VolnaBrowseInk.accent(preferences))
                    .frame(minHeight: 44)
            }.buttonStyle(.plain)
            .accessibilityIdentifier("home-listening-history")
        }
    }

    private var recommendations: some View {
        VStack(alignment: .leading, spacing: 30) {
            ForEach(model.recommendations) { section in RecommendationShelf(section: section) }
            if model.recommendationsLoading { ProgressView("Загружаем рекомендации…").frame(maxWidth: .infinity) }
            if let error = model.recommendationsError {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Рекомендации пока не загрузились").font(.headline)
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Повторить") { Task { await model.loadRecommendations() } }
                }
            }
        }
    }

    private var likes: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !model.likedTracks.isEmpty {
                VolnaBrowseSectionTitle(title: "На повторе", mark: "ЛЮБИМОЕ")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 15) {
                        ForEach(Array(model.likedTracks.prefix(8).enumerated()), id: \.offset) { index, track in
                            Button { model.play(model.likedTracks, at: index) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ArtworkView(url: track.artworkURL, seed: track.id.value).frame(width: 155, height: 155)
                                    Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(track.artistName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(width: 155, alignment: .leading)
                            }.buttonStyle(.plain)
                        }
                    }
                }.fullWidthCarousel()
                NavigationLink(value: MusicRoute.likes) {
                    Label("Все понравившиеся треки", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        .foregroundStyle(VolnaBrowseInk.accent(preferences))
                }.buttonStyle(.plain)
            }
            if model.libraryLoading { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.libraryError {
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                Button("Повторить загрузку") { Task { await model.loadLibrary() } }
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


    private var waveHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            VolnaBrowseSectionTitle(title: "Моя волна", mark: "ПОДБОР")
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    VolnaWavePoster(accent: VolnaBrowseInk.accent(preferences))
                    VolnaBrowseSignal(active: playback.isWave && playback.isPlaying, burst: waveBurst)
                        .padding(.horizontal, 16)
                        .padding(.trailing, 33)
                    wavePlayButton.padding(12)
                }
                .frame(height: 188)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(VolnaBrowseInk.line) }

                waveControls
            }
            if shakeEnabled {
                Text("Встряхни iPhone, чтобы обновить Волну.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error = playback.errorMessage, playback.isWave || playback.track == nil {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var wavePlayButton: some View {
        Button {
            model.activateWave()
        } label: {
            Group {
                if (playback.waveLoading && playback.track == nil) || (waveControlActive && playback.busy) {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: waveControlActive && playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .semibold))
                }
            }
            .foregroundStyle(.black)
            .frame(width: 61, height: 61)
            .background(VolnaBrowseInk.paper, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Моя волна")
        .accessibilityValue(waveControlActive && playback.isPlaying ? "Воспроизводится" : "Остановлена")
        .accessibilityIdentifier("start-my-wave")
        .disabled(playback.waveLoading && playback.track == nil)
    }

    private var waveControls: some View {
        HStack(spacing: 18) {
            Button { waveSettingsPresented = true } label: {
                Label("Настроить", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
            }.accessibilityIdentifier("wave-settings")
            Button { remixWave() } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.body.weight(.medium)).frame(width: 44, height: 44)
            }.accessibilityLabel("Встряхнуть волну").accessibilityIdentifier("remix-wave")
            Spacer(minLength: 0)
        }
        .foregroundStyle(VolnaBrowseInk.accent(preferences))
        .buttonStyle(.plain)
    }


    private func remixWave() {
        guard !playback.waveLoading else { return }
        if preferences.settings.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        waveBurst += 1; model.startWave()
    }
    private var waveControlActive: Bool { playback.isWave || (model.isDemo && playback.track != nil) }
    private func updateMotion() {
        if shakeEnabled, scenePhase == .active, preferences.homeLayout.visible.contains(.wave), !waveSettingsPresented, !waveRecipesPresented, !homeLayoutPresented, !model.playerPresented, !model.loginPresented { shake.start() }
        else { shake.stop() }
    }
}

private struct RecommendationShelf: View {
    @EnvironmentObject private var model: AppModel
    let section: RecommendationSection
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VolnaBrowseSectionTitle(title: section.title, mark: "ПОДБОРКА")
            if !section.tracks.isEmpty {
                ForEach(Array(section.tracks.prefix(5).enumerated()), id: \.offset) { index, song in
                    TrackRow(track: song) { model.play(section.tracks, at: index) }
                }
            }
            if !section.albums.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 15) {
                        ForEach(section.albums) { album in AlbumTile(album: album).frame(width: 155) }
                    }
                }.fullWidthCarousel()
            }
            if !section.playlists.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 15) {
                        ForEach(section.playlists) { playlist in
                            NavigationLink(value: MusicRoute.playlist(user: playlist.owner.uid.value, kind: playlist.kind.value)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    ArtworkView(url: playlist.artworkURL, seed: playlist.id).frame(width: 155, height: 155)
                                    Text(playlist.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                }.frame(width: 155, alignment: .leading)
                            }.buttonStyle(.plain)
                        }
                    }
                }.fullWidthCarousel()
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
    @EnvironmentObject private var preferences: AppPreferences
    @State private var query = ""
    @State private var filter = SearchFilter.all
    @State private var result = SearchPage()
    @State private var loading = false
    @State private var error: String?
    @State private var page = 0
    @State private var requestID = UUID()
    @State private var retry = 0
    @State private var linkRoute: MusicRoute?
    @FocusState private var focused: Bool
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VolnaBrowseHeading(index: model.isDemo ? "02 / КАТАЛОГ · ДЕМО" : "02 / КАТАЛОГ",
                                  title: "Поиск",
                                  subtitle: model.isDemo ? "Треки и артисты демоколлекции" : "Ищи по названию или вставь ссылку Яндекс Музыки.")
                    .padding(.top, 12)
                searchField
                filters
                if term.isEmpty { startingPoints }
                else if loading, page == 0, !hasResults {
                    ProgressView("Ищем музыку…").frame(maxWidth: .infinity).padding(.vertical, 30)
                } else {
                    if hasResults { resultContent }
                    if let error {
                        VolnaBrowseEmpty(title: "Не получилось загрузить", detail: error, icon: "wifi.exclamationmark")
                        Button("Повторить") {
                            if hasResults { Task { await search(more: true) } }
                            else { retry += 1 }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(VolnaBrowseInk.accent(preferences))
                        .frame(minHeight: 44)
                    } else if !hasResults, linkRoute == nil {
                        VolnaBrowseEmpty(title: "Ничего не найдено", detail: "Попробуй другое название или категорию.", icon: "magnifyingglass")
                    }
                }
            }.pagePadding().padding(.bottom, 25)
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: term + "|" + filter.rawValue + "|" + String(retry)) { await search() }
        .navigationDestination(item: $linkRoute) { route in
            switch route {
            case .artist(let id): ArtistScreen(id: id)
            case .album(let id): CollectionScreen(source: .album(id))
            case .playlist(let user, let kind): CollectionScreen(source: .playlist(user: user, kind: kind))
            case .likes: CollectionScreen(source: .likes)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var searchField: some View {
        HStack(spacing: 13) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(VolnaBrowseInk.accent(preferences)).accessibilityHidden(true)
            TextField("Поиск", text: $query).focused($focused)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                .onSubmit { focused = false; rememberBrowseSearch() }
                .accessibilityIdentifier("search-field")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 3)
        .frame(minHeight: 54)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(focused ? VolnaBrowseInk.accent(preferences).opacity(0.60) : VolnaBrowseInk.line)
                .allowsHitTesting(false)
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(SearchFilter.allCases, id: \.self) { item in
                    Button { filter = item } label: {
                        Text(item.title).font(.subheadline.weight(.medium))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .foregroundStyle(item == filter ? VolnaBrowseInk.accent(preferences) : .secondary)
                            .background(item == filter ? .white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(VolnaBrowseInk.line) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == filter ? [.isSelected] : [])
                }
            }
        }.fullWidthCarousel()
    }

    private var startingPoints: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.searchHistory.isEmpty {
                VisuallySafeSearchHistory(history: model.searchHistory, use: { value in
                    query = value; focused = false
                }, clear: {
                    model.searchHistory = []
                    UserDefaults.standard.removeObject(forKey: "searchHistory")
                })
            } else {
                VolnaBrowseSectionTitle(title: "С чего начать")
                Button {
                    filter = .track
                    if model.isDemo, let song = Demo.tracks.first { query = song.title; focused = false }
                    else { focused = true }
                } label: {
                    VolnaBrowseIndexRow(index: "01", symbol: "music.note", title: "Найти трек", detail: model.isDemo ? "Открыть пример из демоколлекции" : "Введи название композиции")
                }.buttonStyle(.plain)
                Button {
                    filter = .artist
                    if model.isDemo, let artist = ArtistDemoCatalog.artists.first { query = artist.name; focused = false }
                    else { focused = true }
                } label: {
                    VolnaBrowseIndexRow(index: "02", symbol: "person", title: "Найти артиста", detail: model.isDemo ? "Открыть пример артиста" : "Поиск по имени исполнителя")
                }.buttonStyle(.plain)
            }
        }
    }

    private var hasResults: Bool {
        !result.tracks.isEmpty || !result.artists.isEmpty || !result.albums.isEmpty || !result.playlists.isEmpty
    }

    private var resultContent: some View {
        VStack(alignment: .leading, spacing: 17) {
            if !result.artists.isEmpty {
                VolnaBrowseSectionTitle(title: "Артисты")
                if filter == .artist {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 14)], spacing: 14) {
                        ForEach(result.artists) { artist in ArtistCard(artist: artist) }
                    }
                } else { ArtistCardShelf(artists: result.artists) }
            }
            if !result.tracks.isEmpty {
                VolnaBrowseSectionTitle(title: "Треки")
                LazyVStack(spacing: 6) {
                    ForEach(Array(result.tracks.enumerated()), id: \.offset) { index, song in
                        TrackRow(track: song) { focused = false; rememberBrowseSearch(); model.play(result.tracks, at: index) }
                    }
                }
                if result.hasMore, error == nil {
                    Button { Task { await search(more: true) } } label: {
                        HStack(spacing: 8) { if loading { ProgressView() }; Text("Показать ещё") }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.plain).disabled(loading).foregroundStyle(VolnaBrowseInk.accent(preferences))
                }
            }
            if !result.albums.isEmpty {
                VolnaBrowseSectionTitle(title: "Альбомы")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 14)], spacing: 18) {
                    ForEach(result.albums) { album in AlbumTile(album: album) }
                }
            }
            if !result.playlists.isEmpty {
                VolnaBrowseSectionTitle(title: "Плейлисты")
                ForEach(result.playlists) { playlist in PlaylistLink(playlist: playlist) }
            }
        }
    }

    private func rememberBrowseSearch() {
        // Link query strings may contain sharing identifiers; don't store full URLs in recents.
        guard URLComponents(string: term)?.scheme == nil else { return }
        model.rememberSearch(term)
    }

    private func search(more: Bool = false) async {
        if more, loading { return }
        let text = term
        let scope = filter
        let expected = UUID()
        requestID = expected
        if !more { result = SearchPage(); page = 0 }
        error = nil
        guard !text.isEmpty else { loading = false; return }
        loading = true
        defer { if expected == requestID { loading = false } }
        do {
            if !more { try await Task.sleep(nanoseconds: 350_000_000) }
            try Task.checkCancellation()
            guard expected == requestID, text == term, scope == filter else { return }
            if model.isDemo {
                var demo = SearchPage()
                if scope == .all || scope == .track {
                    demo.tracks = Demo.tracks.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.artistName.localizedCaseInsensitiveContains(text) }
                }
                if scope == .all || scope == .artist {
                    demo.artists = ArtistDemoCatalog.artists.filter { $0.name.localizedCaseInsensitiveContains(text) }
                }
                result = demo
                return
            }
            if !more, let url = URL(string: text), let link = MusicLink(url: url) {
                switch link {
                case .track(let id):
                    let tracks = try await model.api.tracks([id])
                    guard !Task.isCancelled, expected == requestID, text == term, scope == filter else { return }
                    result.tracks = tracks
                case .artist(let id): focused = false; linkRoute = .artist(id)
                case .album(let id): focused = false; linkRoute = .album(id)
                case .playlist(let user, let kind): focused = false; linkRoute = .playlist(user: user, kind: kind)
                }
                return
            }
            let nextPage = more ? page + 1 : 0
            let response = try await model.api.search(text, type: scope.rawValue, page: nextPage)
            try Task.checkCancellation()
            guard expected == requestID, text == term, scope == filter else { return }
            if more {
                var known = Set(result.tracks.map(\.playbackID))
                result.tracks += response.tracks.filter { known.insert($0.playbackID).inserted }
                result.hasMore = response.hasMore
            } else { result = response }
            page = nextPage
        } catch is CancellationError {} catch {
            if !Task.isCancelled, expected == requestID, text == term, scope == filter { self.error = error.localizedDescription }
        }
    }
}


private struct VisuallySafeSearchHistory: View {
    let history: [String]
    let use: (String) -> Void
    let clear: () -> Void
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VolnaBrowseSectionTitle(title: "Недавние запросы")
            ForEach(history, id: \.self) { value in
                Button { use(value) } label: {
                    VolnaBrowseIndexRow(index: "", symbol: "clock", title: value, detail: "Повторить поиск")
                }.buttonStyle(.plain)
            }
            Button("Очистить историю") { confirming = true }
                .buttonStyle(.plain).font(.footnote.weight(.medium))
                .foregroundStyle(.secondary).frame(minHeight: 44)
        }
        .confirmationDialog("Очистить недавние запросы?", isPresented: $confirming) {
            Button("Очистить", role: .destructive, action: clear)
            Button("Отмена", role: .cancel) {}
        }
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences

    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 23) {
                VolnaBrowseHeading(index: model.isDemo ? "03 / КОЛЛЕКЦИЯ · ДЕМО" : "03 / КОЛЛЕКЦИЯ",
                                  title: "Медиатека",
                                  subtitle: "Любимое, недавнее и твои сохранённые моменты.")
                    .padding(.top, 12)

                if model.account == nil, !model.isDemo { guest }
                else {
                    contents
                    playlistSection
                    if model.isDemo { demoShelf }
                }
            }.pagePadding().padding(.bottom, 25)
        }.refreshable { await model.loadLibrary() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var guest: some View {
        VStack(alignment: .leading, spacing: 9) {
            VolnaBrowseSectionTitle(title: "Собери своё")
            VolnaBrowseEmpty(title: "Коллекция после входа", detail: "Войди через Яндекс, чтобы увидеть свои треки и плейлисты.", icon: "heart")
            Button("Войти через Яндекс") { model.loginPresented = true }
                .buttonStyle(.borderedProminent).tint(VolnaBrowseInk.paper).foregroundStyle(.black)
                .frame(minHeight: 44)
        }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            VolnaBrowseSectionTitle(title: "Твоё")
            NavigationLink(value: MusicRoute.likes) {
                VolnaBrowseIndexRow(index: "01", symbol: "heart", title: "Мне нравится", detail: "Сохранённые треки")
            }.buttonStyle(.plain)
            NavigationLink { MomentsScreen() } label: {
                VolnaBrowseIndexRow(index: "02", symbol: "bookmark", title: "Моменты", detail: "Метки любимых фрагментов")
            }.buttonStyle(.plain).accessibilityIdentifier("library-moments")
            NavigationLink { VolnaListenHistory() } label: {
                VolnaBrowseIndexRow(index: "03", symbol: "clock", title: "История", detail: "Вернуться к недавнему")
            }.buttonStyle(.plain).accessibilityIdentifier("library-listening-history")
        }
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            VolnaBrowseSectionTitle(title: "Мои плейлисты")
            if model.libraryLoading { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.libraryError {
                VolnaBrowseEmpty(title: "Не получилось загрузить", detail: error, icon: "wifi.exclamationmark")
                Button("Повторить загрузку") { Task { await model.loadLibrary() } }
                    .buttonStyle(.plain).foregroundStyle(VolnaBrowseInk.accent(preferences)).frame(minHeight: 44)
            }
            ForEach(model.playlists) { playlist in PlaylistLink(playlist: playlist) }
            if model.playlists.isEmpty, !model.libraryLoading, model.libraryError == nil {
                VolnaBrowseEmpty(title: model.isDemo ? "Нет списков в демо" : "Пока нет плейлистов",
                                detail: model.isDemo ? "Твои плейлисты появятся после входа." : "Когда они появятся в Яндекс Музыке, откроются и здесь.",
                                icon: "music.note.list")
            }
        }
    }

    private var demoShelf: some View {
        VStack(alignment: .leading, spacing: 15) {
            VolnaBrowseSectionTitle(title: "Послушать в демо")
            ForEach(Array(Demo.tracks.enumerated()), id: \.offset) { index, song in
                TrackRow(track: song) { model.play(Demo.tracks, at: index) }
            }
        }
    }
}


struct AlbumTile: View {
    let album: Album
    var body: some View {
        NavigationLink(value: MusicRoute.album(album.id.value)) {
            VStack(alignment: .leading, spacing: 8) {
                ArtworkView(url: album.artworkURL, seed: album.id.value).aspectRatio(1, contentMode: .fit)
                Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(album.year.map(String.init) ?? album.artists?.first?.name ?? "Альбом").font(.caption).foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain)
    }
}

struct PlaylistLink: View {
    let playlist: Playlist
    var body: some View {
        NavigationLink(value: MusicRoute.playlist(user: playlist.owner.uid.value, kind: playlist.kind.value)) {
            HStack(spacing: 15) {
                ArtworkView(url: playlist.artworkURL, seed: playlist.id).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text(playlist.title).font(.headline).lineLimit(2)
                    Text("\(playlist.trackCount ?? 0) треков").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain)
    }
}
