import SwiftUI
import UniformTypeIdentifiers

struct LyricsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var clock: PlaybackClock
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .title3) private var lyricScale = 24.0
    @AppStorage("lyricsAdjustment") private var adjustment = 0.0
    @State private var follow = true
    @State private var showTiming = false
    @State private var importing = false
    @State private var appearance = false
    let playbackAccent: Color?

    init(playbackAccent: Color? = nil) { self.playbackAccent = playbackAccent }
    private var accent: Color { playbackAccent ?? preferences.accent }
    private var animates: Bool { !reduceMotion && !preferences.settings.reduceAnimations }
    private var byWords: Bool { preferences.settings.wordKaraoke && !dynamicType.isAccessibilitySize }
    private var lyricSize: Double { min(68, preferences.settings.lyricsSize * lyricScale / 24) }

    var body: some View {
        NavigationStack {
            ZStack {
                NowPlayingAtmosphere(track: playback.track, accent: accent)
                VStack(spacing: 0) {
                    lyricHeader
                    if let lyrics = model.lyrics, !lyrics.isEmpty {
                        let active = lyrics.activeIndex(at: clock.position, adjustment: adjustment)
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 19) {
                                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                                        Button {
                                            if let start = line.start { playback.seek(to: max(0, start - adjustment)); follow = true }
                                        } label: {
                                            Group {
                                                if byWords, line.start != nil {
                                                    KaraokeLine(segments: lyrics.wordSegments(line: index, duration: playback.duration), active: active == index, adjustment: adjustment, accent: accent)
                                                        .accessibilityIdentifier("karaoke-line-\(index)")
                                                } else {
                                                    Text(line.text.isEmpty ? "•••" : line.text)
                                                        .foregroundStyle(active == index ? accent : !lyrics.synchronized ? Color.white : .white.opacity(0.60))
                                                        .frame(maxWidth: .infinity, alignment: preferences.settings.centerLyrics ? .center : .leading)
                                                        .blur(radius: active == index || !lyrics.synchronized || !animates || !preferences.settings.blurInactiveLyrics ? 0 : 0.45)
                                                }
                                            }
                                            .font(.system(size: lyricSize, weight: active == index ? .heavy : .semibold, design: preferences.settings.font.design))
                                            .multilineTextAlignment(preferences.settings.centerLyrics ? .center : .leading)
                                            .padding(.vertical, 3)
                                            .padding(.leading, preferences.settings.centerLyrics ? 0 : 9)
                                            .overlay(alignment: .leading) {
                                                if active == index, !preferences.settings.centerLyrics {
                                                    Capsule().fill(accent.opacity(0.72)).frame(width: 2)
                                                        .allowsHitTesting(false).accessibilityHidden(true)
                                                }
                                            }
                                            .animation(animates ? .easeInOut(duration: 0.22) : nil, value: active == index)
                                            .contentShape(Rectangle())
                                        }.buttonStyle(.plain).disabled(line.start == nil)
                                            .accessibilityLabel(line.text)
                                            .accessibilityHint(line.start == nil ? "" : "Перейти к этой строке")
                                            .id(line.id)
                                    }
                                }.padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 90)
                            }
                            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in follow = false })
                            .onChange(of: active, initial: true) { _, value in
                                guard follow, let value else { return }
                                withAnimation(animates ? .smooth(duration: 0.26) : nil) { proxy.scrollTo(lyrics.lines[value].id, anchor: .center) }
                            }
                            .onChange(of: follow) { _, enabled in
                                if enabled, let active { withAnimation(animates ? .smooth(duration: 0.26) : nil) { proxy.scrollTo(lyrics.lines[active].id, anchor: .center) } }
                            }
                        }
                        if !follow, lyrics.synchronized {
                            Button("К текущей строке", systemImage: "arrow.up.arrow.down") { follow = true }
                                .font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(minHeight: 44)
                                .background(.white.opacity(0.08), in: Capsule()).padding(.bottom, 9)
                        }
                        Text(lyrics.synchronized && byWords ? (lyrics.estimatedWordTiming ? "Караоке · по словам · приблизительно" : "Караоке · по словам") : lyrics.synchronized ? "Караоке · по строкам" : "Текст без временных меток")
                            .font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
                            .accessibilityHint(lyrics.estimatedWordTiming ? "Время слов рассчитано по строкам и может отличаться от вокала" : "Временные метки источника")
                    } else if model.lyricsLoading {
                        Spacer(); ProgressView("Загружаем текст…"); Spacer()
                    } else {
                        Spacer()
                        StatusCard(title: "Пока без текста", icon: "text.quote", detail: model.lyricsError ?? "Выбери трек, чтобы открыть караоке")
                        Button("Повторить") { Task { await model.loadLyrics(for: playback.track) } }.padding(12)
                        Button("Открыть свой LRC или TXT") { importing = true }.font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }
                    lyricTransport
                }
            }
            .navigationTitle("Текст и караоке").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Закрыть текст") }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Оформление текста", systemImage: "textformat.size") { appearance = true }
                        Button("Настроить синхронизацию", systemImage: "slider.horizontal.3") { showTiming = true }
                        Button("Открыть свой LRC или TXT", systemImage: "doc") { importing = true }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Настройки текста")
                }
            }
            .onAppear { follow = preferences.settings.lyricsFollow }
            .onChange(of: playback.track?.id) { _, _ in follow = preferences.settings.lyricsFollow }
            .onChange(of: preferences.settings.lyricsFollow) { _, value in follow = value }
            .sheet(isPresented: $appearance) {
                NavigationStack {
                    LyricsSettingsScreen().toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { appearance = false } } }
                }.presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showTiming) {
                VStack(spacing: 22) {
                    Text("Синхронизация").font(.title2.bold())
                    Text("\(adjustment, specifier: "%+.1f") с").font(.largeTitle.monospacedDigit())
                    Slider(value: $adjustment, in: -5...5, step: 0.1).accessibilityLabel("Сдвиг текста в секундах")
                    Text("Плюс — подсветка раньше, минус — позже. Полезно для Bluetooth-наушников.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Сбросить") { adjustment = 0 }
                }.padding(28).presentationDetents([.medium]).presentationDragIndicator(.visible)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, UTType(filenameExtension: "lrc") ?? .plainText]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    guard data.count <= 2_000_000, let text = String(data: data, encoding: .utf8) else { throw MusicError.invalidResponse }
                    model.lyrics = LyricsParser.parse(text); model.lyricsError = nil; follow = true
                } catch { model.message = "Не удалось прочитать текст. Нужен файл LRC или TXT в UTF-8." }
            }
        }
    }

    private var lyricHeader: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let song = playback.track {
                    ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 5).frame(width: 43, height: 43)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("ТЕКСТ ТРЕКА").font(.caption2.weight(.semibold)).tracking(2.5).foregroundStyle(.secondary)
                    Text(playback.track?.title ?? "VOLNA").font(.headline.weight(.bold)).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 13)
            Rectangle().fill(.white.opacity(0.11)).frame(height: 1).accessibilityHidden(true)
        }.padding(.horizontal, 20)
    }

    private var lyricTransport: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let length = playback.duration
                let fraction = length.isFinite && length > 0 && clock.position.isFinite
                    ? CGFloat(min(1, max(0, clock.position / length))) : 0
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.12))
                    Rectangle().fill(accent).frame(width: geometry.size.width * fraction)
                }
            }.frame(height: 1).accessibilityHidden(true)
            HStack(spacing: 9) {
                Text(timeLabel(clock.position)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(action: playback.toggle) {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.headline)
                        .foregroundStyle(.black).frame(width: 45, height: 45).background(.white, in: Circle())
                }.accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
                Button { playback.next() } label: {
                    Image(systemName: "forward.end.fill").font(.headline).frame(width: 44, height: 44)
                }.accessibilityLabel("Следующий трек")
            }.buttonStyle(NowPlayingPressStyle()).padding(.vertical, 8)
        }.padding(.horizontal, 20).padding(.bottom, 8)
    }
}

private struct KaraokeLine: View {
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let segments: [KaraokeSegment]
    let active: Bool
    let adjustment: Double
    let accent: Color
    var body: some View {
        if segments.isEmpty { Text("•••").foregroundStyle(.secondary) }
        else if active {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playback.isPlaying || reduceMotion || preferences.settings.reduceAnimations)) { _ in
                words(at: playback.presentationPosition() + adjustment)
            }
        } else { words(at: -.infinity) }
    }
    private func words(at time: Double) -> some View {
        WordFlow(spacing: 0, lineSpacing: 4, centered: preferences.settings.centerLyrics) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                let progress = segment.progress(at: time)
                Text(segment.text).foregroundStyle(.white.opacity(active ? 0.58 : 0.53))
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            Text(segment.text).foregroundStyle(accent)
                                .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * progress) }
                        }
                    }.fixedSize()
                    .blur(radius: active || reduceMotion || !preferences.settings.blurInactiveLyrics ? 0 : 0.55)
            }
        }
    }
}

private struct WordFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var centered = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(width: proposal.width ?? 320, subviews: subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(width: bounds.width, subviews: subviews)
        for (index, point) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        var points: [CGPoint] = []
        var rowStarts = [0]
        var rowWidths: [CGFloat] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                rowWidths.append(max(0, x - spacing)); rowStarts.append(points.count)
                x = 0; y += height + lineSpacing; height = 0
            }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; height = max(height, size.height)
        }
        rowWidths.append(max(0, x - spacing))
        if centered {
            for row in rowStarts.indices {
                let end = row + 1 < rowStarts.count ? rowStarts[row + 1] : points.count
                let shift = max(0, (width - rowWidths[row]) / 2)
                for index in rowStarts[row]..<end { points[index].x += shift }
            }
        }
        return (CGSize(width: width, height: y + height), points)
    }
}
