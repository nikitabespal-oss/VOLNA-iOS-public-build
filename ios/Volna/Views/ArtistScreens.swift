import SwiftUI

@MainActor fileprivate final class ArtistBrowserState: ObservableObject {
    @Published private(set) var profile: ArtistPage?
    @Published private(set) var catalog = ArtistDiscography(primary: [], appearances: [])
    @Published private(set) var loadingProfile = true
    @Published private(set) var profileFailed = false
    @Published private(set) var loadingReleases = false
    @Published private(set) var pageRequestFailed = false
    private var activeID: String?
    private var generation = UUID()

    func load(id: String, api: YandexAPI, isDemo: Bool) async {
        if activeID == id, loadingReleases || loadingProfile { return }
        let next = UUID()
        let sameArtist = activeID == id
        generation = next; activeID = id
        if !sameArtist {
            loadingReleases = false
            profile = nil
            catalog = ArtistDiscography(primary: [], appearances: [])
        }
        loadingProfile = true
        profileFailed = false
        pageRequestFailed = false
        do {
            let loaded: ArtistPage
            if isDemo {
                loaded = ArtistDemoCatalog.page(id)
            } else {
                loaded = try await api.artist(id)
            }
            try Task.checkCancellation()
            guard generation == next else { return }
            profile = loaded
            catalog = ArtistDiscography(primary: loaded.albums ?? [], appearances: loaded.alsoAlbums ?? [], complete: isDemo)
            loadingProfile = false
            if !isDemo { await loadMore(api: api) }
        } catch is CancellationError {
            if generation == next { loadingProfile = false }
        } catch {
            if generation == next { loadingProfile = false; profileFailed = true }
        }
    }

    func loadMore(api: YandexAPI) async {
        guard let id = activeID, profile != nil, catalog.needsMore, !loadingReleases else { return }
        let current = generation
        loadingReleases = true
        pageRequestFailed = false
        defer { if generation == current { loadingReleases = false } }
        do {
            let next = try await api.artistDiscography(id, current: catalog)
            try Task.checkCancellation()
            guard generation == current else { return }
            catalog = next
        } catch is CancellationError { }
        catch { if generation == current { pageRequestFailed = true } }
    }

    func preloadCatalog(api: YandexAPI) async {
        // Keep initial entry quick and preserve explicit pagination for large catalogs.
        for _ in 0..<4 {
            guard !Task.isCancelled, catalog.needsMore, !loadingReleases, !pageRequestFailed, !catalog.failedFeeds else { break }
            let previous = catalog.loadedCount
            await loadMore(api: api)
            if catalog.loadedCount == previous { break }
        }
    }
}

@MainActor struct ArtistScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var browser = ArtistBrowserState()
    let id: String

    private var animated: Bool { !reduceMotion && !preferences.settings.reduceAnimations }

    var body: some View {
        TrackingScrollView(isDetail: true) {
            Group {
                if let profile = browser.profile { profileContent(profile) }
                else if browser.loadingProfile { ArtistLoadingScreen() }
                else { errorContent }
            }
            .animation(animated ? .easeInOut(duration: 0.22) : nil, value: browser.profile != nil)
        }
        .task(id: id) { await reload() }
        .refreshable { await reload() }
        .navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
    }

    private func reload() async { await browser.load(id: id, api: model.api, isDemo: model.isDemo) }

    private func profileContent(_ page: ArtistPage) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            ArtistHero(artist: page.artist, isDemo: model.isDemo)
            VStack(alignment: .leading, spacing: VolnaType.sectionGap + 3) {
                artistActions(page)
                if browser.profileFailed {
                    Label("Не удалось обновить страницу. Показаны предыдущие данные.", systemImage: "wifi.exclamationmark")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let latest = browser.catalog.latestRelease {
                    ArtistFeaturedRelease(album: latest, certain: browser.catalog.latestReleaseIsCertain)
                }
                if let tracks = page.popularTracks, !tracks.isEmpty {
                    popularTracks(tracks)
                }
                discographyPreview(page.artist)
                if let similar = page.similarArtists, !similar.isEmpty {
                    ArtistSectionTitle(kicker: "Открытия", title: "Похожие артисты")
                    ArtistCardShelf(artists: similar)
                }
                if let bio = page.artist.description?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !bio.isEmpty {
                    artistBio(bio)
                }
            }.pagePadding()
        }.padding(.bottom, 34)
    }

    private func artistActions(_ page: ArtistPage) -> some View {
        let tracks = page.popularTracks ?? []
        return HStack(spacing: 10) {
            Button { model.play(tracks) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black).frame(width: 46, height: 46).background(.white, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Слушать").font(.headline.weight(.bold)).foregroundStyle(.white)
                        Text("Популярные треки").font(.caption).foregroundStyle(VolnaType.metadata)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: 54).contentShape(Rectangle())
            }.buttonStyle(ArtistPressStyle()).disabled(tracks.isEmpty).opacity(tracks.isEmpty ? 0.45 : 1)
                .accessibilityIdentifier("artist-play-top-tracks")
            if !model.isDemo, !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }),
               let url = URL(string: "https://music.yandex.ru/artist/\(id)") {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").font(.headline).frame(width: 52, height: 52)
                        .background(VolnaType.panelFill, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(ArtistPressStyle()).accessibilityLabel("Поделиться страницей артиста")
            }
        }
    }

    private func popularTracks(_ tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            ArtistSectionTitle(kicker: "С чего начать", title: "Популярное")
            LazyVStack(spacing: 8) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                    TrackRow(track: track) { model.play(tracks, at: index) }
                }
            }
        }.accessibilityIdentifier("artist-top-tracks")
    }

    private func discographyPreview(_ artist: Artist) -> some View {
        let current = browser.catalog.albums(filter: .all, sort: .newest)
        let latestID = browser.catalog.latestRelease?.id
        let shelf = Array(current.filter { $0.id != latestID }.prefix(8))
        let guestIDs = artistGuestIDs(browser.catalog)
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 12) {
                ArtistSectionTitle(kicker: "Каталог", title: "Релизы")
                Spacer(minLength: 0)
                NavigationLink {
                    ArtistDiscographyScreen(artist: artist, browser: browser)
                } label: {
                    Label("Все релизы", systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 9).frame(minHeight: 44)
                }.buttonStyle(ArtistPressStyle()).accessibilityIdentifier("artist-all-releases")
            }
            if browser.loadingReleases, current.isEmpty {
                AlbumSkeletonRow()
            } else if current.isEmpty, !browser.catalog.needsMore, !browser.catalog.isPartial {
                ArtistInfoCard(icon: "record.circle", title: "Релизов пока нет", detail: "Здесь появятся записи, доступные в каталоге.")
            } else if shelf.isEmpty, !current.isEmpty {
                Text("Пока в каталоге один релиз. Он показан выше.").font(.subheadline).foregroundStyle(.secondary)
            } else if !shelf.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(shelf) { album in
                            ArtistReleaseCard(album: album, category: albumCategory(album, guestIDs: guestIDs))
                                .frame(width: 148)
                        }
                    }
                }.fullWidthCarousel()
            }
            if browser.pageRequestFailed || browser.catalog.failedFeeds {
                Label("Часть каталога не загрузилась. Можно повторить запрос в «Все релизы».", systemImage: "wifi.exclamationmark")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            // Preserve a direct path to guest appearances even if none happen to be in the first shelf.
            if !guestIDs.isEmpty {
                NavigationLink {
                    ArtistDiscographyScreen(artist: artist, browser: browser, openingFilter: .appearsOn)
                } label: {
                    Label("С участием", systemImage: "person.2")
                        .font(.subheadline.weight(.semibold)).padding(.vertical, 8).frame(minHeight: 44)
                }.buttonStyle(ArtistPressStyle())
            }
        }
    }

    private func artistBio(_ bio: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtistSectionTitle(kicker: "Профиль", title: "Об исполнителе")
            Text(bio).font(.body).foregroundStyle(.secondary).lineSpacing(5)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var errorContent: some View {
        VStack(spacing: 16) {
            ArtistInfoCard(icon: "person.crop.circle.badge.exclamationmark", title: "Артист не загрузился", detail: "Проверь соединение и попробуй снова.")
            Button { Task { await reload() } } label: {
                Label("Повторить", systemImage: "arrow.clockwise").font(.headline)
                    .padding(.horizontal, 22).frame(minHeight: 48).background(.white.opacity(0.09), in: Capsule())
            }.buttonStyle(ArtistPressStyle())
        }.padding(.top, 44).pagePadding().frame(maxWidth: .infinity)
    }
}

@MainActor private struct ArtistDiscographyScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ObservedObject var browser: ArtistBrowserState
    let artist: Artist
    @State private var filter: ArtistReleaseFilter
    @State private var sorting = ArtistReleaseSort.newest
    @State private var query = ""

    init(artist: Artist, browser: ArtistBrowserState, openingFilter: ArtistReleaseFilter = .all) {
        self.artist = artist; self.browser = browser
        _filter = State(initialValue: openingFilter)
    }

    private var albums: [Album] {
        let current = browser.catalog.albums(filter: filter, sort: sorting)
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return keyword.isEmpty ? current : current.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
    }
    private var visibleFilters: [ArtistReleaseFilter] {
        ArtistReleaseFilter.allCases.filter { $0 == .all || $0 == filter || !browser.catalog.albums(filter: $0, sort: .newest).isEmpty }
    }
    private var animated: Bool { !reduceMotion && !preferences.settings.reduceAnimations }
    private var columns: [GridItem] {
        dynamicType.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 144), spacing: 14)]
    }

    var body: some View {
        let visible = albums
        let guestIDs = artistGuestIDs(browser.catalog)
        TrackingScrollView(isDetail: true) {
            VStack(alignment: .leading, spacing: 19) {
                VolnaEditorialHeader(kicker: artist.name, title: "Все релизы")
                catalogControls
                filters
                catalogStatus
                if !visible.isEmpty {
                    LazyVGrid(columns: columns, alignment: .center, spacing: 16) {
                        ForEach(visible) { album in ArtistReleaseCard(album: album, category: albumCategory(album, guestIDs: guestIDs)) }
                    }.animation(animated ? .easeInOut(duration: 0.22) : nil, value: filter)
                        .animation(animated ? .easeInOut(duration: 0.22) : nil, value: sorting)
                        .accessibilityIdentifier("artist-discography-grid")
                } else if browser.loadingReleases {
                    AlbumSkeletonRow()
                } else if !browser.catalog.needsMore || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter != .all {
                    ArtistInfoCard(icon: "record.circle",
                                   title: query.isEmpty ? "Здесь нет релизов" : "Ничего не найдено",
                                   detail: browser.catalog.needsMore ? "Можно загрузить следующую часть каталога." : "Попробуй другое название или фильтр.")
                }
                if browser.catalog.needsMore { pagination }
            }.padding(.top, 16).pagePadding().padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Дискография").navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
        .task { await browser.preloadCatalog(api: model.api) }
        .refreshable { await browser.loadMore(api: model.api) }
    }

    private var catalogControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { searchField; sortMenu }
            VStack(alignment: .leading, spacing: 8) { searchField; sortMenu }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Найти релиз", text: $query).submitLabel(.search)
                .accessibilityIdentifier("artist-release-search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 34, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Очистить поиск релизов")
            }
        }.padding(.horizontal, 12).frame(minHeight: 47).volnaPanel(radius: 8)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Порядок релизов", selection: $sorting) {
                ForEach(ArtistReleaseSort.allCases, id: \.self) { sort in Text(sort.artistTitle).tag(sort) }
            }
        } label: {
            Label(sorting.artistTitle, systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.semibold)).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 11).frame(minHeight: 47).volnaPanel(radius: 8)
        }.accessibilityLabel("Сортировка: \(sorting.artistTitle)").accessibilityIdentifier("artist-release-sort")
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visibleFilters, id: \.self) { item in
                    Button { filter = item } label: {
                        Text(item.artistTitle).font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(item == filter ? Color.white : VolnaType.metadata)
                            .padding(.horizontal, 5).frame(minHeight: 44)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(item == filter ? preferences.accent : Color.clear).frame(height: 1.5)
                            }
                    }.buttonStyle(ArtistPressStyle())
                        .accessibilityAddTraits(item == filter ? [.isSelected] : [])
                }
            }
        }.fullWidthCarousel()
    }

    private var catalogStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            let total = browser.catalog.loadedCount
            Text(browser.catalog.isComplete ? "В каталоге: \(total)" : "Загружено: \(total)")
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            if browser.pageRequestFailed || browser.catalog.failedFeeds {
                Text("Не все релизы удалось загрузить. Повтори запрос ниже.").font(.footnote).foregroundStyle(.secondary)
            } else if browser.catalog.needsMore {
                Text("Поиск и порядок пока применяются к загруженным релизам.").font(.footnote).foregroundStyle(.secondary)
            } else if browser.catalog.isPartial {
                Text("Показаны данные, доступные в каталоге. Часть релизов могла не попасть в ответ.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var pagination: some View {
        Button { Task { await browser.loadMore(api: model.api) } } label: {
            HStack(spacing: 9) {
                if browser.loadingReleases { ProgressView() }
                else { Image(systemName: "arrow.down.circle") }
                Text(browser.loadingReleases ? "Загружаем…" : (browser.pageRequestFailed || browser.catalog.failedFeeds) ? "Повторить загрузку" : "Загрузить ещё")
            }.font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                .background(.white.opacity(0.08), in: Capsule())
        }.buttonStyle(ArtistPressStyle()).disabled(browser.loadingReleases)
            .accessibilityIdentifier("artist-release-load-more")
    }
}

private struct ArtistHero: View {
    let artist: Artist
    let isDemo: Bool
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .largeTitle) private var heading = 60.0

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ArtistPortrait(artist: artist).frame(height: dynamicType.isAccessibilitySize ? 401 : 355)
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.02), location: 0.42),
                .init(color: .black.opacity(0.52), location: 0.77),
                .init(color: preferences.background, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Rectangle().fill(preferences.accent).frame(width: 15, height: 1.5).accessibilityHidden(true)
                    VolnaType.label(isDemo ? "Демо · артист" : "Артист")
                }
                Text(artist.name)
                    .font(.system(size: min(heading, 86), weight: .heavy)).tracking(-2.2)
                    .lineLimit(3).minimumScaleFactor(0.5).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("artist-name-\(artist.id.value)")
            }.frame(maxWidth: .infinity, alignment: .leading).pagePadding().padding(.bottom, 17)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ArtistFeaturedRelease: View {
    let album: Album
    let certain: Bool
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        NavigationLink(value: MusicRoute.album(album.id.value)) {
            Group {
                if dynamicType.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 15) { cover; details }
                } else {
                    HStack(alignment: .center, spacing: 15) { cover; details }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .overlay(alignment: .top) { Rectangle().fill(VolnaType.hairline).frame(height: 1).allowsHitTesting(false) }
                .overlay(alignment: .bottom) { Rectangle().fill(VolnaType.hairline).frame(height: 1).allowsHitTesting(false) }
        }.buttonStyle(ArtistPressStyle()).accessibilityElement(children: .combine)
            .accessibilityIdentifier("artist-featured-release")
    }

    private var cover: some View {
        ArtworkView(url: album.artworkURL, seed: album.id.value, radius: 5).frame(width: 85, height: 85)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 7) {
            VolnaType.label(certain ? "Новый релиз" : "Свежий по доступным данным")
            HStack(alignment: .center, spacing: 8) {
                Text(album.title).font(.title3.weight(.bold)).lineLimit(3)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            if let date = album.releaseDateLabel {
                Text(date).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ArtistReleaseCard: View {
    let album: Album
    let category: String

    var body: some View {
        NavigationLink(value: MusicRoute.album(album.id.value)) {
            VStack(alignment: .leading, spacing: 8) {
                ArtworkView(url: album.artworkURL, seed: album.id.value, radius: 6)
                    .aspectRatio(1, contentMode: .fit)
                Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(album.releaseDateLabel.map { "\(category) · \($0)" } ?? category)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.bottom, 9)
                .overlay(alignment: .bottom) { Rectangle().fill(VolnaType.hairline).frame(height: 1).allowsHitTesting(false) }
        }.buttonStyle(ArtistPressStyle()).accessibilityElement(children: .combine)
            .accessibilityIdentifier("artist-release-\(album.id.value)")
    }
}

@MainActor struct ArtistPortrait: View {
    let artist: Artist
    var radius: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ArtistPortraitFallback(name: artist.name)
                if let url = artist.artworkURL {
                    CachedCoverImage(url: url).saturation(0.78)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: radius))
        }.accessibilityHidden(true)
    }
}

private struct ArtistPortraitFallback: View {
    let name: String
    var body: some View {
        GeometryReader { geometry in
            let extent = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(colors: [Color(white: 0.20), Color(white: 0.085), Color(white: 0.055)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                Canvas { context, size in
                    let pivot = CGPoint(x: size.width * 0.57, y: size.height * 0.43)
                    for index in 0..<8 {
                        let radius = max(6, extent * (0.18 + CGFloat(index) * 0.063))
                        let path = Path(ellipseIn: CGRect(x: pivot.x - radius, y: pivot.y - radius,
                                                          width: radius * 2, height: radius * 2))
                        context.stroke(path, with: .color(.white.opacity(index.isMultiple(of: 3) ? 0.14 : 0.065)), lineWidth: 1)
                    }
                }
                Text(initials).font(.system(size: max(10, extent * 0.31), weight: .heavy, design: .monospaced))
                    .tracking(-extent * 0.025).foregroundStyle(.white.opacity(0.74))
                    .offset(y: -extent * 0.035)
            }
        }
    }

    private var initials: String {
        let pieces = name.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
        let result = pieces.prefix(2).compactMap(\.first)
        return result.isEmpty ? "V" : String(result).uppercased()
    }
}

struct ArtistCard: View {
    let artist: Artist
    var body: some View {
        NavigationLink(value: MusicRoute.artist(artist.id.value)) {
            VStack(alignment: .leading, spacing: 9) {
                ArtistPortrait(artist: artist, radius: 5).aspectRatio(1, contentMode: .fit)
                HStack(spacing: 6) {
                    Text(artist.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }.frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(VolnaType.hairline).frame(height: 1).allowsHitTesting(false) }
        }.buttonStyle(ArtistPressStyle()).accessibilityElement(children: .combine)
            .accessibilityIdentifier("artist-card-\(artist.id.value)")
    }
}

struct ArtistCardShelf: View {
    let artists: [Artist]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(artists) { artist in ArtistCard(artist: artist).frame(width: 136) }
            }
        }.fullWidthCarousel()
    }
}

private struct ArtistSectionTitle: View {
    let kicker: String
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            VolnaType.label(kicker)
            Text(title).font(.title.weight(.bold)).tracking(-0.4).accessibilityAddTraits(.isHeader)
        }
    }
}

private struct ArtistInfoCard: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct ArtistLoadingScreen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.035)], startPoint: .topTrailing, endPoint: .bottomLeading)
                .frame(height: 336).overlay(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.09)).frame(width: 170, height: 38).padding(24)
                }
            RoundedRectangle(cornerRadius: 26).fill(.white.opacity(0.08)).frame(height: 50).pagePadding()
            AlbumSkeletonRow().pagePadding()
            ProgressView("Загружаем артиста…").frame(maxWidth: .infinity).padding(.top, 8)
        }.padding(.bottom, 30).accessibilityIdentifier("artist-loading")
    }
}

private struct AlbumSkeletonRow: View {
    var body: some View {
        HStack(spacing: 13) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 15).fill(.white.opacity(0.075)).aspectRatio(1, contentMode: .fit)
                    Capsule().fill(.white.opacity(0.07)).frame(width: 76, height: 7)
                }.frame(maxWidth: .infinity)
            }
        }.accessibilityHidden(true)
    }
}

@MainActor private struct ArtistPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var preferences: AppPreferences
    func makeBody(configuration: Configuration) -> some View {
        let allowsMotion = !reduceMotion && !preferences.settings.reduceAnimations
        configuration.label
            .opacity(configuration.isPressed ? 0.74 : 1)
            .scaleEffect(configuration.isPressed && allowsMotion ? 0.982 : 1)
            .animation(allowsMotion ? .easeOut(duration: 0.16) : nil, value: configuration.isPressed)
    }
}

private func artistGuestIDs(_ catalog: ArtistDiscography) -> Set<MusicID> {
    Set(catalog.albums(filter: .appearsOn, sort: .newest).map(\.id))
}

private func albumCategory(_ album: Album, guestIDs: Set<MusicID>) -> String {
    if guestIDs.contains(album.id) { return "С участием" }
    return album.releaseTypeLabel ?? "Релиз"
}

private extension ArtistReleaseFilter {
    var artistTitle: String {
        switch self {
        case .all: return "Все"
        case .album: return "Альбомы"
        case .single: return "Синглы"
        case .ep: return "EP"
        case .appearsOn: return "С участием"
        case .other: return "Другое"
        }
    }
}

private extension ArtistReleaseSort {
    var artistTitle: String {
        switch self {
        case .newest: return "Сначала новые"
        case .oldest: return "Сначала ранние"
        case .title: return "По названию"
        }
    }
}



/// Offline fixtures only. These names and release dates never enter a signed-in catalog.
enum ArtistDemoCatalog {
    static var artists: [Artist] {
        var unique = Set<MusicID>()
        return Demo.tracks.flatMap(\.creditedArtists).filter { unique.insert($0.id).inserted }
    }

    private struct Entry {
        let owner: String
        let album: Album
    }

    private static var entries: [Entry] {
        [
            make("demo-orbit", "medlenno", "Медленно", "single", "2026-10-12", songs: ["demo-3"]),
            make("demo-orbit", "horizon", "Горизонт", "album", "2025-11-03", songs: ["demo-3","demo-1"]),
            make("demo-orbit", "light", "Свет в окнах", "ep", "2024-07-26", songs: ["demo-1","demo-3"]),
            make("demo-north", "moonlight", "Лунный свет", "single", "2026-02-02", songs: ["demo-1"]),
            make("demo-north", "shadows", "Тени севера", "album", "2025-08-04", songs: ["demo-1"]),
            make("demo-ocean", "rain", "После дождя", "single", "2026-03-19", songs: ["demo-2"]),
            make("demo-ocean", "session", "Запись без даты", nil, nil, songs: ["demo-2"])
        ]
    }

    private static func make(_ owner: String, _ key: String, _ title: String, _ type: String?, _ date: String?, songs: [String]) -> Entry {
        let tracks = songs.compactMap { id in Demo.tracks.first { $0.id.value == id } }
        let album = Album(id: MusicID("demo-release-" + key), title: title,
                          artists: tracks.first?.creditedArtists, type: type, releaseDate: date, volumes: [tracks])
        return Entry(owner: owner, album: album)
    }

    static func page(_ id: String) -> ArtistPage {
        let allArtists = artists
        let artist = allArtists.first { $0.id.value == id } ?? Artist(id: id, name: "Демо-артист")
        let all = entries
        let own = all.filter { $0.owner == id }.map(\.album)
        let guest = id == "demo-orbit" ? all.filter { $0.album.id.value == "demo-release-moonlight" }.map(\.album) : []
        let tracks = Demo.tracks.filter { track in track.creditedArtists.contains(where: { $0.id.value == id }) }
        return ArtistPage(artist: artist, albums: own, alsoAlbums: guest, similarArtists: allArtists.filter { $0.id.value != id }, popularTracks: tracks)
    }

    static func album(_ id: String) -> Album? { entries.first { $0.album.id.value == id }?.album }
}
