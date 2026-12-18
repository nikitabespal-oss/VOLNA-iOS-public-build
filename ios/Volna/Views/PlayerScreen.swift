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

/// Keep the artwork dominant without squeezing out the transport on short phone screens.
/// Large accessibility sizes may scroll; no text is forced into a fixed-height slot.
private struct EditorialPlayerLayout {
    let canvas: CGSize
    let accessibilitySizing: Bool

    var inset: CGFloat { canvas.width < 375 ? 16 : 22 }
    var compact: Bool { canvas.height < 670 }
    var maxColumnWidth: CGFloat { min(max(0, canvas.width - 2 * inset), 470) }
    var artSize: CGFloat {
        let minimum = accessibilitySizing ? CGFloat(170) : CGFloat(190)
        let chrome = accessibilitySizing ? CGFloat(410) : compact ? CGFloat(331) : CGFloat(358)
        return min(maxColumnWidth, max(minimum, canvas.height - chrome))
    }
    var centerpiece: CGFloat { compact ? 62 : 70 }
}

struct PlayerScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var sheet: PlayerSheet?
    @State private var swipeLeft = true
    @State private var momentDraft: MomentDraft?
    @State private var momentName = "Дроп"
    @State private var saveMomentPresented = false
    @GestureState private var dragX: CGFloat = 0

    private var motion: VolnaMotion { VolnaMotion(system: reduceMotion, app: preferences.settings.reduceAnimations) }

    var body: some View {
        GeometryReader { geometry in
            let layout = EditorialPlayerLayout(canvas: geometry.size, accessibilitySizing: dynamicType.isAccessibilitySize)
            ZStack {
                MusicBackdrop(song: playback.track, intensity: 0.32)
                Color.black.opacity(preferences.settings.skin == .oled ? 0.28 : 0.16)
                    .ignoresSafeArea().allowsHitTesting(false)
                if let song = playback.track {
                    ScrollView(showsIndicators: false) {
                        playerContent(song, layout: layout)
                            .frame(maxWidth: layout.maxColumnWidth)
                            .padding(.horizontal, layout.inset)
                            .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    Button("Закрыть") { dismiss() }
                        .buttonStyle(.plain)
                        .padding(16)
                }
            }
        }
        .foregroundStyle(.white)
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

    private func playerContent(_ song: Track, layout: EditorialPlayerLayout) -> some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, layout.compact ? 8 : 13)
            coverCarousel(song, size: layout.artSize)
                .padding(.bottom, layout.compact ? 15 : 21)
            metadata(song)
                .padding(.bottom, layout.compact ? 8 : 11)
            PlayerScrubber()
            PlaybackStatusNotice()
            transport(centerpiece: layout.centerpiece)
                .padding(.top, layout.compact ? 12 : 16)
                .padding(.bottom, layout.compact ? 12 : 16)
            Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
                .accessibilityHidden(true)
            lowerActions(song)
                .padding(.top, 5)
        }
        .padding(.top, layout.compact ? 3 : 7)
        .padding(.bottom, 8)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Свернуть плеер")
            Button { sheet = .queue } label: {
                VStack(spacing: 2) {
                    Text("Сейчас играет")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.56))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Image(systemName: playback.isWave ? "waveform" : "music.note.list")
                            .font(.system(size: 12, weight: .medium))
                            .accessibilityHidden(true)
                        Text(playback.isWave ? "Моя волна" : "Очередь")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("\(playback.queue.tracks.count)")
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundStyle(.white.opacity(0.59))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Открыть очередь")
            .accessibilityHint(playback.isWave ? "Моя волна" : "Текущий плейлист")
            .accessibilityValue(Text(verbatim: String(playback.queue.tracks.count)))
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
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Действия с треком")
        }.buttonStyle(.plain)
    }

    private func coverCarousel(_ song: Track, size: CGFloat) -> some View {
        let radius = preferences.settings.coverRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let exposure: AnyTransition = motion.reduce ? .identity : .asymmetric(
            insertion: .move(edge: swipeLeft ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: swipeLeft ? .leading : .trailing).combined(with: .opacity)
        )
        return ZStack {
            ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 0)
                .id(song.id)
                .transition(exposure)
                .offset(x: motion.reduce ? 0 : dragX * 0.21)
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.white.opacity(0.10), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.32), radius: 20, y: 9)
        .animation(motion.dock, value: song.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Обложка: \(song.title)")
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
        return VStack(alignment: centered ? .center : .leading, spacing: 2) {
            Text(song.title)
                .font(.system(.title, design: preferences.settings.font.design, weight: .bold))
                .tracking(-0.75)
                .lineLimit(dynamicType.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(centered ? .center : .leading)
                .accessibilityIdentifier("player-title")
            if song.creditedArtists.isEmpty {
                artistCredit(song, canOpen: false)
            } else {
                Button { openArtists(song) } label: { artistCredit(song, canOpen: true) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player-artists")
                    .accessibilityHint(song.creditedArtists.count > 1 ? "Выбрать исполнителя" : "Открыть исполнителя")
            }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    private func artistCredit(_ song: Track, canOpen: Bool) -> some View {
        HStack(spacing: 6) {
            Text(playback.preview ? "\(song.artistName) · Фрагмент" : song.artistName)
                .font(.subheadline.weight(.medium))
                .lineLimit(dynamicType.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if canOpen {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.white.opacity(0.66))
        .frame(minHeight: 32, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func openArtists(_ song: Track) {
        let artists = song.creditedArtists
        if artists.count > 1 { sheet = .artists(artists) }
        else if let artist = artists.first { sheet = .artist(artist.id.value) }
    }

    private func transport(centerpiece: CGFloat) -> some View {
        HStack(spacing: 1) {
            Button(action: playback.cycleRepeat) {
                modeIcon(playback.queue.repeatMode == .one ? "repeat.1" : "repeat",
                         active: playback.queue.repeatMode != .off)
            }
            .accessibilityLabel("Повтор")
            .accessibilityValue(Text(verbatim: repeatValue))
            .disabled(playback.isWave)
            Button { playback.previous() } label: {
                transportIcon("backward.end.fill", size: 23)
            }.accessibilityLabel("Предыдущий трек")
            playButton(size: centerpiece)
                .padding(.horizontal, 4)
            Button { playback.next() } label: {
                transportIcon("forward.end.fill", size: 23)
            }.accessibilityLabel("Следующий трек")
            Button(action: playback.toggleShuffle) {
                modeIcon("shuffle", active: playback.queue.shuffled)
            }
            .accessibilityLabel("Перемешивание")
            .accessibilityValue(playback.queue.shuffled ? "Включено" : "Выключено")
            .disabled(playback.isWave)
        }
        .buttonStyle(.plain)
    }

    private var repeatValue: String {
        switch playback.queue.repeatMode {
        case .off: return "Выключен"
        case .one: return "Один трек"
        case .all: return "Вся очередь"
        }
    }

    private func playButton(size: CGFloat) -> some View {
        Button(action: playback.toggle) {
            Group {
                if playback.busy {
                    ProgressView().tint(.black.opacity(0.84))
                } else {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: size * 0.40, weight: .semibold))
                        .offset(x: playback.isPlaying ? 0 : 1.5)
                        .contentTransition(motion.reduce ? .identity : .symbolEffect(.replace))
                }
            }
            .foregroundStyle(.black.opacity(0.88))
            .frame(width: size, height: size)
            .background(preferences.accent, in: Circle())
            .contentShape(Circle())
        }
        .accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
        .accessibilityIdentifier("player-play")
    }

    private func modeIcon(_ icon: String, active: Bool) -> some View {
        let emphasized = active && !playback.isWave
        return ZStack(alignment: .bottom) {
            transportIcon(icon, size: 18)
                .foregroundStyle(emphasized ? preferences.accent : .white.opacity(playback.isWave ? 0.25 : 0.54))
            if emphasized {
                Circle().fill(preferences.accent).frame(width: 3, height: 3)
                    .padding(.bottom, 2)
                    .accessibilityHidden(true)
            }
        }
    }

    private func transportIcon(_ icon: String, size: CGFloat) -> some View {
        Image(systemName: icon)
            .font(.system(size: size, weight: .medium))
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
    }

    private func lowerActions(_ song: Track) -> some View {
        let liked = model.likedIDs.contains(song.id.value)
        return HStack(spacing: 4) {
            Button { Task { await model.toggleLike(song) } } label: {
                footerIcon(liked ? "heart.fill" : "heart")
                    .foregroundStyle(liked ? preferences.accent : .white.opacity(0.76))
            }
            .accessibilityLabel("Мне нравится")
            .accessibilityValue(liked ? "Добавлен в любимое" : "Не добавлен в любимое")
            AirPlayButton().frame(width: 44, height: 44)
            Spacer(minLength: 4)
            Button { model.lyricsPresented = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 16, weight: .medium))
                    Text("Текст").font(.footnote.weight(.semibold)).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.82))
                .padding(.horizontal, 9)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Текст и караоке")
            .accessibilityIdentifier("open-lyrics")
            Button { sheet = .settings } label: {
                footerIcon("slider.horizontal.3")
            }
            .accessibilityLabel("Настройки воспроизведения")
        }
        .buttonStyle(.plain)
    }

    private func footerIcon(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 19, weight: .medium))
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

private struct PlayerScrubber: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var clock: PlaybackClock
    @State private var scrubbing = false
    @State private var proposed = 0.0

    private var duration: Double { playback.duration.isFinite ? max(0, playback.duration) : 0 }
    private var displayed: Double { scrubbing ? proposed : clock.position }
    private var fraction: Double {
        guard duration > 0, displayed.isFinite else { return 0 }
        return max(0, min(1, displayed / duration))
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let thumb = scrubbing ? CGFloat(11) : CGFloat(7)
                let offset = max(0, min(width - thumb, width * CGFloat(fraction) - thumb / 2))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14)).frame(height: 3)
                    Capsule().fill(preferences.accent)
                        .frame(width: width * CGFloat(fraction), height: scrubbing ? 5 : 3)
                    if duration > 0 {
                        Circle().fill(preferences.accent).frame(width: thumb, height: thumb).offset(x: offset)
                    }
                }
                .frame(height: 29)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    guard duration > 0 else { return }
                    scrubbing = true
                    proposed = Double(min(1, max(0, value.location.x / max(1, width)))) * duration
                }.onEnded { _ in
                    guard scrubbing else { return }
                    playback.seek(to: proposed)
                    scrubbing = false
                })
            }
            .frame(height: 29)
            HStack {
                Text(timeLabel(displayed))
                Spacer()
                Text(timeLabel(duration))
            }
            .font(.caption2.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.63))
        }
        .onChange(of: playback.track?.id) { _, _ in scrubbing = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue("\(timeLabel(displayed)) из \(timeLabel(duration))")
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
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
