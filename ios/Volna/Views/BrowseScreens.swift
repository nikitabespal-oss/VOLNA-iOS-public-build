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
        HStack(spacing: 12) {
            VolnaMark().frame(width: 32, height: 34)
            Spacer()
            if model.isDemo { Text("ДЕМО").font(.caption2.weight(.bold)).foregroundStyle(.secondary) }
            Button { homeLayoutPresented = true } label: {
                Label("Конструктор", systemImage: "square.grid.2x2")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).frame(minHeight: 44).glassSurface(radius: 21)
            }.buttonStyle(.plain)
                .accessibilityLabel("Конструктор главной").accessibilityIdentifier("open-home-layout")
        }.padding(.top, 14)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Твоя музыка. Твой ритм.").font(.title3.bold())
            Text("Войди в Яндекс, чтобы увидеть любимое. Поиск можно открыть и без входа.").font(.subheadline).foregroundStyle(.secondary)
            Button("Войти через Яндекс") { model.loginPresented = true }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
            Button("Посмотреть интерфейс") { model.enterDemo() }.font(.subheadline).foregroundStyle(.secondary)
        }.padding(22).glassSurface(radius: 25)
    }

    private var recipes: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Мои волны").font(.title2.bold())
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
                            Text("Сохрани свой вайб").font(.headline)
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
        VStack(alignment: .leading, spacing: 15) {
            Text("Недавнее").font(.title2.bold())
            ForEach(Array(model.recent.prefix(4).enumerated()), id: \.offset) { index, track in
                TrackRow(track: track) { model.play(model.recent, at: index) }
            }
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
                HStack {
                    Text("На повторе").font(.title2.bold())
                    Spacer()
                    NavigationLink(value: MusicRoute.likes) { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                        .accessibilityLabel("Все понравившиеся треки")
                }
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
                VStack(alignment: .leading, spacing: 8) {
                    DotWave(active: playback.isWave && playback.isPlaying, burst: waveBurst).frame(height: 250)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Моя волна").font(.system(size: 37, weight: .heavy, design: preferences.settings.font.design)).tracking(-1.1)
                            Text("Музыка под тебя").font(.title3).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Button {
                            model.activateWave()
                        } label: {
                            Group {
                                if (playback.waveLoading && playback.track == nil) || (waveControlActive && playback.busy) { ProgressView().tint(.black) }
                                else { Image(systemName: waveControlActive && playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 26)) }
                            }.foregroundStyle(.black).frame(width: 72, height: 72).background(.white, in: Circle())
                        }.accessibilityLabel("Моя волна").accessibilityIdentifier("start-my-wave")
                            .disabled(playback.waveLoading && playback.track == nil)
                    }
                    HStack(spacing: 10) {
                        Button { waveSettingsPresented = true } label: {
                            Label("Настроить", systemImage: "slider.horizontal.3").font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 17).padding(.vertical, 12).glassSurface(radius: 24)
                        }.accessibilityIdentifier("wave-settings")
                        Button { remixWave() } label: {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 17)).frame(width: 44, height: 44).glassSurface(radius: 24)
                        }.accessibilityLabel("Встряхнуть волну").accessibilityIdentifier("remix-wave")
                        Spacer()
                    }.buttonStyle(.plain).padding(.top, 16)
                    if shakeEnabled { Text("Встряхни iPhone — услышь новое").font(.caption).foregroundStyle(.secondary).padding(.top, 5) }
                    if let error = playback.errorMessage, playback.isWave || playback.track == nil {
                        Text(error).font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
                    }
                }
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
            Text(section.title).font(.title2.bold())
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
    @State private var query = ""
    @State private var filter = SearchFilter.all
    @State private var result = SearchPage()
    @State private var loading = false
    @State private var error: String?
    @State private var page = 0
    @State private var requestID = UUID()
    @State private var linkRoute: MusicRoute?
    @FocusState private var focused: Bool
    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Поиск", text: $query).focused($focused)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                        .onSubmit { focused = false; model.rememberSearch(query) }
                        .accessibilityIdentifier("search-field")
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Очистить поиск") }
                }.padding(.horizontal, 18).padding(.vertical, 16).glassSurface(radius: 30).padding(.top, 14)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchFilter.allCases, id: \.self) { item in
                            Button { filter = item } label: {
                                Text(item.title).font(.subheadline.weight(.medium)).padding(.horizontal, 18).padding(.vertical, 12)
                                    .foregroundStyle(item == filter ? .black : .white)
                                    .background(item == filter ? .white : .white.opacity(0.07), in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                }.fullWidthCarousel()
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack {
                        Text("Недавнее").foregroundStyle(.secondary)
                        Spacer()
                        Button("Очистить") { model.searchHistory = []; UserDefaults.standard.removeObject(forKey: "searchHistory") }.font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(model.searchHistory, id: \.self) { text in
                        Button { query = text; focused = false } label: {
                            HStack { Image(systemName: "clock"); Text(text); Spacer(); Image(systemName: "arrow.up.left") }.foregroundStyle(.secondary).padding(.vertical, 7)
                        }
                    }
                    if model.searchHistory.isEmpty { StatusCard(title: "Найди своё звучание", icon: "sparkle.magnifyingglass", detail: "Поиск по каталогу Яндекс Музыки") }
                } else if loading, page == 0 { ProgressView("Ищем музыку…").frame(maxWidth: .infinity).padding(40) }
                else if let error { StatusCard(title: "Не получилось загрузить", icon: "wifi.exclamationmark", detail: error) }
                else {
                    if !result.artists.isEmpty {
                        Text("Артисты").font(.title2.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 18) {
                                ForEach(result.artists) { artist in
                                    NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                                        VStack(spacing: 9) {
                                            ArtworkView(url: artist.artworkURL, seed: artist.id.value, radius: 65).frame(width: 120, height: 120)
                                            Text(artist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                        }.frame(width: 120)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.fullWidthCarousel()
                    }
                    if !result.tracks.isEmpty {
                        Text("Треки").font(.title2.bold())
                        LazyVStack(spacing: 6) {
                            ForEach(Array(result.tracks.enumerated()), id: \.offset) { index, song in
                                TrackRow(track: song) { focused = false; model.rememberSearch(query); model.play(result.tracks, at: index) }
                            }
                        }
                        if result.hasMore { Button { Task { await search(more: true) } } label: { HStack { if loading { ProgressView() }; Text("Показать ещё") }.frame(maxWidth: .infinity).padding() }.disabled(loading) }
                    }
                    if !result.albums.isEmpty {
                        Text("Альбомы").font(.title2.bold())
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                            ForEach(result.albums) { album in AlbumTile(album: album) }
                        }
                    }
                    if !result.playlists.isEmpty {
                        Text("Плейлисты").font(.title2.bold())
                        ForEach(result.playlists) { playlist in PlaylistLink(playlist: playlist) }
                    }
                    if result.tracks.isEmpty, result.artists.isEmpty, result.albums.isEmpty, result.playlists.isEmpty {
                        StatusCard(title: "Ничего не найдено", icon: "magnifyingglass", detail: "Попробуй другое название или исполнителя")
                    }
                }
            }.pagePadding().padding(.bottom, 25)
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
    private func search(more: Bool = false) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = UUID(); requestID = expected
        if !more { result = SearchPage(); page = 0 }
        error = nil
        guard !text.isEmpty else { loading = false; return }
        loading = true
        defer { if expected == requestID { loading = false } }
        do {
            if !more { try await Task.sleep(nanoseconds: 350_000_000) }
            try Task.checkCancellation()
            if model.isDemo {
                result.tracks = Demo.tracks.filter { text.isEmpty || $0.title.localizedCaseInsensitiveContains(text) || $0.artistName.localizedCaseInsensitiveContains(text) }
                return
            }
            if let url = URL(string: text), let link = MusicLink(url: url) {
                switch link {
                case .track(let id): result.tracks = try await model.api.tracks([id])
                case .artist(let id): linkRoute = .artist(id)
                case .album(let id): linkRoute = .album(id)
                case .playlist(let user, let kind): linkRoute = .playlist(user: user, kind: kind)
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
    var body: some View {
        TrackingScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Медиатека").font(.largeTitle.bold()).padding(.top, 12)
                if model.account == nil, !model.isDemo {
                    StatusCard(title: "Всё любимое — здесь", icon: "heart", detail: "Войди в Яндекс, чтобы открыть свою коллекцию")
                    Button("Войти через Яндекс") { model.loginPresented = true }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black).frame(maxWidth: .infinity)
                } else {
                    NavigationLink(value: MusicRoute.likes) {
                        HStack(spacing: 18) {
                            Image(systemName: "heart.fill").font(.system(size: 30, weight: .light)).frame(width: 55, height: 60)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Мне нравится").font(.title3.bold())
                                Text("\(model.likedIDs.count) треков").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(20).glassSurface(radius: 25)
                    }.buttonStyle(.plain)
                    NavigationLink {
                        MomentsScreen()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "bookmark").font(.system(size: 24)).frame(width: 42)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Моменты").font(.headline)
                                Text("Метки любимых фрагментов").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(.horizontal, 18).padding(.vertical, 15).glassSurface(radius: 22)
                    }.buttonStyle(.plain).accessibilityIdentifier("library-moments")
                    if model.libraryLoading { ProgressView().frame(maxWidth: .infinity) }
                    if let error = model.libraryError {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(error).font(.footnote).foregroundStyle(.secondary)
                            Button("Повторить загрузку") { Task { await model.loadLibrary() } }
                        }
                    }
                    Text("Мои плейлисты").font(.title2.bold())
                    ForEach(model.playlists) { playlist in PlaylistLink(playlist: playlist) }
                    if model.playlists.isEmpty, !model.libraryLoading {
                        Text(model.isDemo ? "Демо показывает оформление. Твои плейлисты появятся после входа." : "У тебя пока нет плейлистов.").foregroundStyle(.secondary).font(.subheadline)
                    }
                    if model.isDemo {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                            ForEach(Demo.tracks) { song in
                                Button { model.play(Demo.tracks, at: Demo.tracks.firstIndex(of: song) ?? 0) } label: {
                                    VStack(alignment: .leading, spacing: 9) {
                                        ArtworkView(url: nil, seed: song.id.value).aspectRatio(1, contentMode: .fit)
                                        Text(song.title).font(.subheadline.bold())
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }.pagePadding().padding(.bottom, 25)
        }.refreshable { await model.loadLibrary() }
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
