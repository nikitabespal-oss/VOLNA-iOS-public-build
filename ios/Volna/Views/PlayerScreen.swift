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
    @State private var sheet: PlayerSheet?
    @State private var swipeLeft = true
    @State private var momentDraft: MomentDraft?
    @State private var momentName = "Дроп"
    @State private var saveMomentPresented = false
    @GestureState private var dragX: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                MusicBackdrop(song: playback.track)
                if let song = playback.track {
                    let cover = min(geometry.size.width - 36, max(180, geometry.size.height - 348))
                    let largeGap = max(10, (geometry.size.height - cover - 332) / 2)
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            header.frame(height: 44)
                            Color.clear.frame(height: largeGap)
                            coverCarousel(song, size: cover)
                            Color.clear.frame(height: largeGap)
                            metadata(song).frame(height: 64)
                            Color.clear.frame(height: 12)
                            PlayerScrubber().frame(height: 44)
                            Color.clear.frame(height: 12)
                            transport.frame(height: 80)
                            Color.clear.frame(height: 12)
                            lowerActions(song).frame(height: 46)
                            if let loading = playback.loadingPlaybackLabel {
                                Text(loading).font(.caption).foregroundStyle(.secondary)
                                    .padding(.top, 14).accessibilityIdentifier("player-loading-status")
                            }
                            if let error = playback.errorMessage, !playback.busy {
                                HStack(alignment: .top, spacing: 12) {
                                    Text(error).font(.caption).foregroundStyle(.secondary)
                                    Button("Повторить") { playback.retryCurrent() }.font(.caption.bold())
                                }.padding(.top, 14)
                            }
                        }
                        .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 10)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                    }.scrollBounceBehavior(.basedOnSize)
                } else { Button("Закрыть") { dismiss() } }
            }
        }
        .task(id: playback.track?.id) { await model.loadLyrics(for: playback.track) }
        .sheet(isPresented: $model.lyricsPresented) {
            LyricsScreen().presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(34)
        }
        .sheet(item: $sheet) { item in
            NavigationStack {
                Group {
                    switch item {
                    case .queue: QueueScreen()
                    case .moments: MomentsScreen { sheet = nil }
                    case .artist(let id): ArtistScreen(id: id)
                    case .artists(let artists): ArtistSelectionList(artists: artists)
                    case .settings: PlayerSettingsScreen()
                    }
                }.musicDestinations()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { sheet = nil } } }
            }.presentationDragIndicator(.visible)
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
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44) }
                .accessibilityLabel("Свернуть плеер")
            Spacer()
            Button { sheet = .queue } label: {
                HStack(spacing: 8) {
                    Image(systemName: playback.isWave ? "waveform" : "music.note.list").font(.system(size: 16))
                    Text(playback.isWave ? "Моя волна" : "Плейлист").font(.system(size: 15, weight: .semibold))
                    Text("\(playback.queue.tracks.count)").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black).frame(width: 19, height: 19).background(.white, in: Circle())
                }.padding(.horizontal, 15).frame(height: 44).glassSurface(radius: 24)
            }.buttonStyle(.plain).accessibilityLabel("Открыть очередь")
            Spacer()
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
            } label: { Image(systemName: "ellipsis").rotationEffect(.degrees(90)).font(.system(size: 20)).frame(width: 44, height: 44) }
            .accessibilityLabel("Действия с треком")
        }.buttonStyle(.plain)
    }

    private func coverCarousel(_ song: Track, size: CGFloat) -> some View {
        ZStack {
            ArtworkView(url: song.artworkURL, seed: song.id.value)
                .id(song.id)
                .transition(.asymmetric(insertion: .move(edge: swipeLeft ? .trailing : .leading).combined(with: .opacity), removal: .move(edge: swipeLeft ? .leading : .trailing).combined(with: .opacity)))
                .offset(x: dragX * 0.28)
        }
        .frame(width: size, height: size).clipped()
        .clipShape(RoundedRectangle(cornerRadius: preferences.settings.coverRadius, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 12)
        .animation(reduceMotion || preferences.settings.reduceAnimations ? nil : .spring(response: 0.36, dampingFraction: 0.88), value: song.id)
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
        VStack(alignment: preferences.settings.centerPlayerTitle ? .center : .leading, spacing: 6) {
            Text(song.title).font(.system(size: 25, weight: .bold)).lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityIdentifier("player-title")
            Button {
                openArtists(song)
            } label: {
                HStack(spacing: 6) {
                    ArtworkView(url: song.artists?.first?.artworkURL, seed: song.artists?.first?.id.value ?? "artist", radius: 10).frame(width: 19, height: 19)
                    Text(playback.preview ? "\(song.artistName) · Фрагмент" : song.artistName).font(.system(size: 16)).foregroundStyle(.secondary).lineLimit(1)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("player-artists")
                .accessibilityHint(song.creditedArtists.count > 1 ? "Выбрать исполнителя" : "Открыть исполнителя")
        }.frame(maxWidth: .infinity, alignment: preferences.settings.centerPlayerTitle ? .center : .leading)
    }
    private func openArtists(_ song: Track) {
        let artists = song.creditedArtists
        if artists.count > 1 { sheet = .artists(artists) }
        else if let artist = artists.first { sheet = .artist(artist.id.value) }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button(action: playback.cycleRepeat) {
                Image(systemName: playback.queue.repeatMode == .one ? "repeat.1" : "repeat").font(.system(size: 21))
                    .opacity(playback.queue.repeatMode == .off ? 0.4 : 1).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityLabel("Повтор").disabled(playback.isWave)
            Button { playback.previous() } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 25)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityLabel("Предыдущий трек")
            Button(action: playback.toggle) {
                Group {
                    if playback.busy { ProgressView().scaleEffect(1.3) }
                    else { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 34, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                }.foregroundStyle(preferences.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести").accessibilityIdentifier("player-play")
            Button { playback.next() } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 25)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityLabel("Следующий трек")
            Button(action: playback.toggleShuffle) {
                Image(systemName: "shuffle").font(.system(size: 21)).opacity(playback.queue.shuffled ? 1 : 0.4).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityLabel("Перемешивание").disabled(playback.isWave)
        }.buttonStyle(.plain).padding(.horizontal, 14).glassSurface(radius: 42)
    }

    private func lowerActions(_ song: Track) -> some View {
        HStack {
            HStack(spacing: 0) {
                Button { Task { await model.toggleLike(song) } } label: {
                    Image(systemName: model.likedIDs.contains(song.id.value) ? "checkmark" : "plus").font(.system(size: 20)).frame(width: 42, height: 46)
                }.accessibilityLabel("Мне нравится")
                AirPlayButton().frame(width: 42, height: 46)
                Button { sheet = .queue } label: { Image(systemName: "list.bullet").font(.system(size: 18)).frame(width: 42, height: 46) }.accessibilityLabel("Очередь")
            }.padding(.horizontal, 5).glassSurface(radius: 25)
            Spacer()
            HStack(spacing: 0) {
                Button { model.lyricsPresented = true } label: { Text("T").font(.system(size: 22, weight: .medium)).frame(width: 42, height: 46) }
                    .accessibilityLabel("Текст и караоке").accessibilityIdentifier("open-lyrics")
                Button { sheet = .settings } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 19)).frame(width: 42, height: 46) }.accessibilityLabel("Настройки воспроизведения")
            }.padding(.horizontal, 5).glassSurface(radius: 25)
        }.buttonStyle(.plain)
    }
}

private struct PlayerScrubber: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var playback: PlaybackService
    @State private var scrubbing = false
    @State private var proposed = 0.0
    @EnvironmentObject private var clock: PlaybackClock
    var displayed: Double { scrubbing ? proposed : clock.position }
    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.09)).frame(height: 4)
                    Capsule().fill(preferences.accent).frame(width: geometry.size.width * min(1, max(0, displayed / max(1, playback.duration))), height: scrubbing ? 6 : 4)
                }.frame(height: 22).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        scrubbing = true
                        proposed = min(1, max(0, value.location.x / max(1, geometry.size.width))) * playback.duration
                    }.onEnded { _ in playback.seek(to: proposed); scrubbing = false })
            }.frame(height: 22)
            HStack { Text(timeLabel(displayed)); Spacer(); Text(timeLabel(playback.duration)) }
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue("\(timeLabel(displayed)) из \(timeLabel(playback.duration))")
        .accessibilityAdjustableAction { direction in
            if direction == .increment { playback.seek(to: playback.position + 5) }
            else if direction == .decrement { playback.seek(to: playback.position - 5) }
        }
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
