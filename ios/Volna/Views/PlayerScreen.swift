import SwiftUI
import MediaPlayer

private enum PlayerSheet: Identifiable {
    case queue, moments, artist(String), artists([Artist]), settings
    var id: String {
        switch self { case .queue: return "queue"; case .moments: return "moments"; case .artist(let id): return "artist-" + id; case .artists: return "artists"; case .settings: return "settings" }
    }
}

private struct MomentDraft {
    let trackID: String
    let position: Double
}

struct PlayerScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 39.0
    @State private var sheet: PlayerSheet?
    @State private var swipeLeft = true
    @State private var momentDraft: MomentDraft?
    @State private var momentName = "Дроп"
    @State private var saveMomentPresented = false
    @State private var coverColor: (id: MusicID, value: Color)?
    @GestureState private var dragX: CGFloat = 0

    private var allowsMotion: Bool { !reduceMotion && !preferences.settings.reduceAnimations }
    private var accent: Color {
        if preferences.settings.accent != .white || preferences.settings.customAccentHex != nil {
            return preferences.accent
        }
        if let coverColor, playback.track?.id == coverColor.id { return coverColor.value }
        return preferences.accent
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                NowPlayingAtmosphere(track: playback.track, accent: accent)
                if let song = playback.track {
                    let available = max(1, geometry.size.width - 36)
                    let reserved: CGFloat = dynamicType.isAccessibilitySize ? 365 : 335
                    let coverHeight = min(available, max(168, geometry.size.height - reserved))
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            header.padding(.bottom, 12)
                            coverCarousel(song, height: coverHeight)
                            metadata(song).padding(.top, 17)
                            NowPlayingTimeRail(accent: accent).padding(.top, 5)
                            transport.padding(.top, 14)
                            lowerActions(song).padding(.top, 12)
                            PlaybackStatusNotice()
                            NowPlayingLyricExcerpt(accent: accent) { model.lyricsPresented = true }
                                .padding(.top, 6)
                        }
                        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 16)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                    }.scrollBounceBehavior(.basedOnSize)
                } else {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .task(id: playback.track?.id) { await model.loadLyrics(for: playback.track) }
        .task(id: playback.track?.id) {
            guard let track = playback.track else { coverColor = nil; return }
            let candidate = await NowPlayingAccent.cover(track)
            guard !Task.isCancelled, playback.track?.id == track.id else { return }
            withAnimation(allowsMotion ? .easeOut(duration: 0.21) : nil) {
                coverColor = candidate.map { (id: track.id, value: $0) }
            }
        }
        .sheet(isPresented: $model.lyricsPresented) {
            LyricsScreen(playbackAccent: accent).presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(28)
        }
        .sheet(item: $sheet) { item in
            NavigationStack {
                Group {
                    switch item {
                    case .queue: QueueScreen(playbackAccent: accent)
                    case .moments: MomentsScreen { sheet = nil }
                    case .artist(let id): ArtistScreen(id: id)
                    case .artists(let artists): ArtistSelectionList(artists: artists)
                    case .settings: PlayerSettingsScreen()
                    }
                }.musicDestinations()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { sheet = nil } } }
            }.presentationDragIndicator(.visible).presentationCornerRadius(28)
        }
        .alert("Отметить момент", isPresented: $saveMomentPresented, presenting: momentDraft) { draft in
            TextField("Название", text: $momentName)
            Button("Сохранить") { playback.saveMoment(name: momentName, trackID: draft.trackID, position: draft.position) }
                .disabled(TrackMoment.cleanName(momentName).isEmpty)
            Button("Отмена", role: .cancel) {}
        } message: { draft in
            Text("Метка на \(timeLabel(draft.position)) сохранится в медиатеке на этом iPhone.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
            }.accessibilityLabel("Свернуть плеер")
            Button { sheet = .queue } label: {
                VStack(spacing: 3) {
                    Text("В ПЛЕЕРЕ").font(.caption2.weight(.semibold)).tracking(3.0).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        Text(playback.isWave ? "Моя волна" : "Из очереди")
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }.font(.caption.weight(.semibold))
                }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel("Открыть очередь").accessibilityValue("\(playback.queue.tracks.count) треков")
            Menu {
                Button("Очередь", systemImage: "list.bullet") { sheet = .queue }
                if playback.canUseLocalFeatures, let current = playback.track {
                    Button("Отметить момент", systemImage: "bookmark") {
                        momentName = "Дроп"
                        momentDraft = MomentDraft(trackID: current.playbackID, position: playback.presentationPosition())
                        saveMomentPresented = true
                    }.disabled(playback.state == .preparing)
                    Button("Мои моменты", systemImage: "bookmark.square") { sheet = .moments }
                }
                Button("Настройки воспроизведения", systemImage: "slider.horizontal.3") { sheet = .settings }
                if let song = playback.track, !song.creditedArtists.isEmpty {
                    Button(song.creditedArtists.count > 1 ? "Исполнители" : "Исполнитель", systemImage: "person.2") { openArtists(song) }
                }
                Button("Переподключить поток", systemImage: "arrow.clockwise") { playback.retryCurrent() }.disabled(playback.busy)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
            }.accessibilityLabel("Действия с треком")
        }.buttonStyle(NowPlayingPressStyle()).foregroundStyle(.white)
    }

    private func coverCarousel(_ song: Track, height: CGFloat) -> some View {
        let corners = RoundedRectangle(cornerRadius: CGFloat(preferences.settings.coverRadius), style: .continuous)
        return ZStack {
            ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 0)
                .id(song.id)
                .transition(allowsMotion ? .asymmetric(insertion: .move(edge: swipeLeft ? .trailing : .leading).combined(with: .opacity),
                                                         removal: .move(edge: swipeLeft ? .leading : .trailing).combined(with: .opacity)) : .identity)
                .offset(x: allowsMotion ? dragX * 0.24 : 0)
        }
        .frame(maxWidth: .infinity).frame(height: height).clipped()
        .clipShape(corners)
        .overlay { corners.strokeBorder(.white.opacity(0.13), lineWidth: 1).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.35), radius: 19, y: 10)
        .animation(allowsMotion ? .spring(response: 0.34, dampingFraction: 0.91) : nil, value: song.id)
        .accessibilityElement(children: .ignore).accessibilityLabel("Обложка: \(song.title)")
        .accessibilityIdentifier("player-artwork")
        .simultaneousGesture(DragGesture(minimumDistance: 18).updating($dragX) { value, state, _ in
            if abs(value.translation.width) > abs(value.translation.height) { state = value.translation.width }
        }.onEnded { value in
            switch TrackSwipe.intent(horizontal: Double(value.translation.width), vertical: Double(value.translation.height)) {
            case .next: swipeLeft = true; playback.swipe(.next)
            case .previous: swipeLeft = false; playback.swipe(.previous)
            case nil: break
            }
        })
    }

    private func metadata(_ song: Track) -> some View {
        let centered = preferences.settings.centerPlayerTitle
        return VStack(alignment: centered ? .center : .leading, spacing: 3) {
            Text(song.title)
                .font(.system(size: min(titleSize, 64), weight: .heavy, design: preferences.settings.font.design))
                .tracking(-1.3).lineLimit(dynamicType.isAccessibilitySize ? 3 : 2).minimumScaleFactor(0.69)
                .multilineTextAlignment(centered ? .center : .leading)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("player-title")
            if !song.creditedArtists.isEmpty {
                Button { openArtists(song) } label: {
                    HStack(spacing: 6) {
                        Text(song.artistName).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                        if playback.preview {
                            Text("Фрагмент").font(.caption2.weight(.medium)).padding(.leading, 6).foregroundStyle(.secondary)
                        }
                    }.frame(minHeight: 40).contentShape(Rectangle())
                }.foregroundStyle(.white.opacity(0.71)).buttonStyle(NowPlayingPressStyle())
                    .accessibilityIdentifier("player-artists")
                    .accessibilityHint(song.creditedArtists.count > 1 ? "Выбрать исполнителя" : "Открыть исполнителя")
            } else if playback.preview {
                Text("Фрагмент").font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    private func openArtists(_ song: Track) {
        let artists = song.creditedArtists
        if artists.count > 1 { sheet = .artists(artists) }
        else if let artist = artists.first { sheet = .artist(artist.id.value) }
    }

    private var transport: some View {
        HStack(spacing: 1) {
            transportButton(playback.queue.repeatMode == .one ? "repeat.1" : "repeat",
                            label: "Повтор", active: playback.queue.repeatMode != .off, primary: false, action: playback.cycleRepeat)
                .accessibilityValue(playback.queue.repeatMode == .off ? "Выключен" : playback.queue.repeatMode == .one ? "Один трек" : "Весь плейлист")
                .disabled(playback.isWave)
            transportButton("backward.end.fill", label: "Предыдущий трек", active: false, primary: true) { playback.previous() }
            Button(action: playback.toggle) {
                ZStack {
                    Circle().fill(.white)
                    if playback.busy { ProgressView().tint(.black) }
                    else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 27, weight: .semibold)).foregroundStyle(.black)
                            .offset(x: playback.isPlaying ? 0 : 1)
                            .contentTransition(allowsMotion ? .symbolEffect(.replace) : .identity)
                    }
                }.frame(width: 66, height: 66)
            }.accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести").accessibilityIdentifier("player-play")
            transportButton("forward.end.fill", label: "Следующий трек", active: false, primary: true) { playback.next() }
            transportButton("shuffle", label: "Перемешивание", active: playback.queue.shuffled, primary: false, action: playback.toggleShuffle)
                .accessibilityValue(playback.queue.shuffled ? "Включено" : "Выключено").disabled(playback.isWave)
        }.buttonStyle(NowPlayingPressStyle())
    }

    private func transportButton(_ icon: String, label: String, active: Bool, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: primary ? 25 : 17, weight: .semibold))
                .foregroundStyle(active ? accent : .white.opacity(primary ? 0.96 : 0.62))
                .frame(maxWidth: .infinity, minHeight: 51).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    private func lowerActions(_ song: Track) -> some View {
        let liked = model.likedIDs.contains(song.id.value)
        return VStack(spacing: 2) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1).accessibilityHidden(true)
            HStack(spacing: 2) {
                Button { Task { await model.toggleLike(song) } } label: {
                    NowPlayingActionLabel(title: "Нравится", icon: liked ? "heart.fill" : "heart", emphasized: liked, accent: accent)
                }.accessibilityLabel(liked ? "Убрать из любимых" : "Мне нравится")
                .accessibilityAddTraits(liked ? [.isSelected] : [])
                ZStack(alignment: .bottom) {
                    AirPlayButton().frame(width: 44, height: 44).offset(y: -5)
                    Text("AirPlay").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.73))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }.frame(maxWidth: .infinity, minHeight: 47)
                Button { sheet = .queue } label: {
                    NowPlayingActionLabel(title: "Очередь", icon: "text.line.first.and.arrowtriangle.forward")
                }.accessibilityLabel("Очередь").accessibilityIdentifier("now-playing-queue")
                Button { model.lyricsPresented = true } label: {
                    NowPlayingActionLabel(title: "Текст", icon: "quote.bubble", emphasized: model.lyrics != nil, accent: accent)
                }.accessibilityLabel("Текст и караоке").accessibilityIdentifier("open-lyrics")
            }
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1).accessibilityHidden(true)
        }.buttonStyle(NowPlayingPressStyle())
    }
}


private struct PlayerSettingsScreen: View {
    @EnvironmentObject private var playback: PlaybackService
    var body: some View {
        Form {
            Section("Воспроизведение") {
                Button { playback.toggleShuffle() } label: { HStack { Text("Перемешивание"); Spacer(); Text(playback.queue.shuffled ? "Включено" : "Выключено").foregroundStyle(.secondary) } }
                Button { playback.cycleRepeat() } label: {
                    HStack { Text("Повтор"); Spacer(); Text(playback.queue.repeatMode == .off ? "Выключен" : playback.queue.repeatMode == .one ? "Один трек" : "Весь плейлист").foregroundStyle(.secondary) }
                }
            }
            Section("Громкость") { VolumeSlider().frame(height: 32) }
            Section { Text("Поток выбирается в лучшем доступном для аккаунта MP3/AAC качестве.").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Воспроизведение").navigationBarTitleDisplayMode(.inline)
    }
}

private struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { let view = MPVolumeView(); view.showsRouteButton = false; view.tintColor = .white; return view }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
