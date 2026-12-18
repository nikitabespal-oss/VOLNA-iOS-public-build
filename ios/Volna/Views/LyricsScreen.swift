import SwiftUI
import UniformTypeIdentifiers

struct LyricsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var clock: PlaybackClock
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lyricsAdjustment") private var adjustment = 0.0
    @ScaledMetric(relativeTo: .title2) private var scaledBase = 30.0
    @State private var follow = true
    @State private var showTiming = false
    @State private var importing = false
    @State private var appearance = false

    private var motion: VolnaMotion { VolnaMotion(system: reduceMotion, app: preferences.settings.reduceAnimations) }

    var body: some View {
        NavigationStack {
            ZStack {
                MusicBackdrop(song: playback.track, intensity: 0.45)
                Color.black.opacity(0.18).ignoresSafeArea().allowsHitTesting(false)
                VStack(spacing: 0) {
                    if let lyrics = model.lyrics, !lyrics.isEmpty {
                        transcript(lyrics)
                    } else if model.lyricsLoading {
                        loading
                    } else {
                        empty
                    }
                    transport
                }
            }
            .navigationTitle("Текст и караоке").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Закрыть текст")
                }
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
                timingEditor.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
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

    private func transcript(_ lyrics: LyricsDocument) -> some View {
        let active = lyrics.activeIndex(at: clock.position, adjustment: adjustment)
        return VStack(spacing: 0) {
            transcriptHeader(lyrics, at: active)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 19) {
                        ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                            transcriptLine(lyrics, line: line, index: index, selected: active == index)
                                .id(line.id)
                        }
                    }
                    .padding(.horizontal, VolnaSecondaryInk.inset)
                    .padding(.top, 30)
                    .padding(.bottom, 145)
                }
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.045),
                        .init(color: .black, location: 0.92), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                    if lyrics.synchronized && follow { follow = false }
                })
                .onChange(of: active, initial: true) { _, value in
                    guard follow, let value, lyrics.lines.indices.contains(value) else { return }
                    withAnimation(motion.reduce ? nil : .smooth(duration: 0.38)) {
                        proxy.scrollTo(lyrics.lines[value].id, anchor: .center)
                    }
                }
                .onChange(of: follow) { _, enabled in
                    guard enabled, let active, lyrics.lines.indices.contains(active) else { return }
                    withAnimation(motion.reduce ? nil : .smooth(duration: 0.3)) {
                        proxy.scrollTo(lyrics.lines[active].id, anchor: .center)
                    }
                }
            }
            if !follow && lyrics.synchronized {
                Button("К текущей строке", systemImage: "scope") { follow = true }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(preferences.accent)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .volnaSecondaryPlate(radius: 12)
                    .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func transcriptHeader(_ lyrics: LyricsDocument, at index: Int?) -> some View {
        let wordKaraoke = lyrics.synchronized && preferences.settings.wordKaraoke
        let label = wordKaraoke
            ? (lyrics.estimatedWordTiming ? "Караоке · по словам · приблизительно" : "Караоке · по словам")
            : lyrics.synchronized ? "Караоке · по строкам" : "Текст без временных меток"
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 7) {
                VStack(alignment: .leading, spacing: 5) {
                    VolnaSecondaryInk.label("VOLNA / ТЕКСТ")
                    Text(label).font(.footnote.weight(.medium)).foregroundStyle(VolnaSecondaryInk.quiet)
                        .accessibilityHint(wordKaraoke && lyrics.estimatedWordTiming ? "Время слов рассчитано по строкам и может отличаться от вокала" : "")
                }
                Spacer(minLength: 4)
                if lyrics.synchronized, let index {
                    VolnaSecondaryInk.label(String(format: "%02d / %02d", index + 1, lyrics.lines.count))
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            Rectangle().fill(VolnaSecondaryInk.line).frame(height: 1)
                .overlay(alignment: .leading) {
                    Rectangle().fill(preferences.accent.opacity(0.7)).frame(width: 23, height: 1)
                }
                .accessibilityHidden(true)
        }
        .padding(.horizontal, VolnaSecondaryInk.inset)
        .padding(.top, 9)
    }

    @ViewBuilder private func transcriptLine(_ document: LyricsDocument, line: LyricLine, index: Int, selected: Bool) -> some View {
        let text = line.text.isEmpty ? "•••" : line.text
        if let start = line.start {
            Button {
                playback.seek(to: max(0, start - adjustment))
                follow = true
            } label: {
                lineContent(document, text: text, index: index, selected: selected, hasTiming: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(line.text)
            .accessibilityHint("Перейти к этой строке")
        } else {
            lineContent(document, text: text, index: index, selected: false, hasTiming: false)
        }
    }

    private func lineContent(_ document: LyricsDocument, text: String, index: Int, selected: Bool, hasTiming: Bool) -> some View {
        let centered = preferences.settings.centerLyrics
        return HStack(alignment: .top, spacing: 11) {
            if document.synchronized && !centered {
                Rectangle().fill(selected ? preferences.accent : VolnaSecondaryInk.line)
                    .frame(width: 2, height: selected ? 19 : 6)
                    .padding(.top, 7)
                    .accessibilityHidden(true)
            }
            Group {
                if preferences.settings.wordKaraoke && hasTiming {
                    KaraokeLine(segments: document.wordSegments(line: index, duration: playback.duration),
                                active: selected, adjustment: adjustment, position: selected ? clock.position : 0)
                        .accessibilityIdentifier("karaoke-line-\(index)")
                } else {
                    Text(text)
                        .foregroundStyle(selected || !document.synchronized ? VolnaSecondaryInk.paper : VolnaSecondaryInk.quiet)
                        .blur(radius: selected || !document.synchronized || motion.reduce || !preferences.settings.blurInactiveLyrics ? 0 : 0.38)
                        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                }
            }
            .font(.system(size: min(94, preferences.settings.lyricsSize * scaledBase / 30),
                          weight: .semibold, design: preferences.settings.font.design))
            .multilineTextAlignment(centered ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        }
        .frame(maxWidth: .infinity, minHeight: hasTiming ? 44 : 0, alignment: .leading)
    }

    private var loading: some View {
        VStack(spacing: 13) {
            ProgressView().tint(preferences.accent)
            Text("Загружаем текст…").font(.subheadline).foregroundStyle(VolnaSecondaryInk.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VolnaSecondaryHeading(index: "VOLNA / ТЕКСТ", title: "Пока без текста",
                                      subtitle: model.lyricsError ?? "Можно повторить поиск или открыть тексты из своего файла.")
                Rectangle().fill(VolnaSecondaryInk.line).frame(height: 1).accessibilityHidden(true)
                Button("Повторить", systemImage: "arrow.clockwise") {
                    Task { await model.loadLyrics(for: playback.track) }
                }
                .buttonStyle(.plain).font(.subheadline.weight(.semibold))
                .foregroundStyle(preferences.accent).frame(minHeight: 44)
                .disabled(playback.track == nil)
                Button("Открыть свой LRC или TXT", systemImage: "doc") { importing = true }
                    .buttonStyle(.plain).font(.subheadline).foregroundStyle(VolnaSecondaryInk.paper)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, VolnaSecondaryInk.inset)
            .padding(.top, 42).padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transport: some View {
        HStack(spacing: 8) {
            if let song = playback.track {
                ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 7, maxDecodePixels: 192)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(playback.track?.title ?? "VOLNA").font(.subheadline.weight(.semibold)).lineLimit(2)
                if let artist = playback.loadingPlaybackLabel ?? playback.track?.artistName {
                    Text(artist).font(.caption).foregroundStyle(VolnaSecondaryInk.quiet).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: playback.toggle) {
                Group {
                    if playback.busy { ProgressView().controlSize(.small).tint(preferences.accent) }
                    else { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.body.weight(.semibold)) }
                }
                .frame(width: 44, height: 44)
                .foregroundStyle(preferences.accent)
                .background(preferences.accent.opacity(0.13), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
            .accessibilityValue(playback.loadingPlaybackLabel ?? "")
            Button { playback.next() } label: {
                Image(systemName: "forward.end.fill").font(.body.weight(.medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Следующий трек")
        }
        .foregroundStyle(VolnaSecondaryInk.paper)
        .padding(8)
        .glassSurface(radius: 17)
        .overlay {
            RoundedRectangle(cornerRadius: 17).strokeBorder(VolnaSecondaryInk.line, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, VolnaSecondaryInk.inset)
        .padding(.vertical, 8)
    }

    private var timingEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VolnaSecondaryHeading(index: "VOLNA / ТЕКСТ", title: "Синхронизация")
                Text("\(adjustment, specifier: "%+.1f") с")
                    .font(.title.monospacedDigit().weight(.medium))
                    .foregroundStyle(preferences.accent)
                Slider(value: $adjustment, in: -5...5, step: 0.1)
                    .accessibilityLabel("Сдвиг текста в секундах")
                HStack { VolnaSecondaryInk.label("−5 с"); Spacer(); VolnaSecondaryInk.label("+5 с") }
                    .accessibilityHidden(true)
                Text("Плюс — подсветка раньше, минус — позже. Полезно для Bluetooth-наушников.")
                    .font(.footnote).foregroundStyle(VolnaSecondaryInk.quiet)
                Button("Сбросить", systemImage: "arrow.counterclockwise") { adjustment = 0 }
                    .buttonStyle(.plain).font(.subheadline.weight(.semibold))
                    .foregroundStyle(preferences.accent).frame(minHeight: 44)
            }
            .padding(.horizontal, VolnaSecondaryInk.inset)
            .padding(.top, 24).padding(.bottom, 12)
        }
        .background(preferences.background)
    }
}


private struct KaraokeLine: View {
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let segments: [KaraokeSegment]
    let active: Bool
    let adjustment: Double
    let position: Double

    var body: some View {
        if segments.isEmpty {
            Text("•••").foregroundStyle(VolnaSecondaryInk.quiet)
        } else if active && !reduceMotion && !preferences.settings.reduceAnimations {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playback.isPlaying)) { _ in
                words(at: playback.presentationPosition() + adjustment, stepped: false)
            }
        } else {
            words(at: active ? position + adjustment : -.infinity, stepped: true)
        }
    }

    private func words(at time: Double, stepped: Bool) -> some View {
        WordFlow(spacing: 0, lineSpacing: 4, centered: preferences.settings.centerLyrics) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                let progress = segment.progress(at: time)
                if stepped {
                    Text(segment.text)
                        .foregroundStyle(progress > 0 ? preferences.accent : VolnaSecondaryInk.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                        .blur(radius: active || reduceMotion || preferences.settings.reduceAnimations || !preferences.settings.blurInactiveLyrics ? 0 : 0.38)
                } else {
                    Text(segment.text)
                        .foregroundStyle(VolnaSecondaryInk.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                        .overlay(alignment: .leading) {
                            GeometryReader { geometry in
                                Text(segment.text)
                                    .foregroundStyle(preferences.accent)
                                    .frame(width: geometry.size.width, alignment: .leading)
                                    .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * progress) }
                            }
                        }
                }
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
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  proposal: result.proposals[index])
        }
    }
    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, positions: [CGPoint], proposals: [ProposedViewSize]) {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        var points: [CGPoint] = []
        var rowStarts = [0]
        var rowWidths: [CGFloat] = [], proposals: [ProposedViewSize] = []
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            // A long word must fit a compact screen at accessibility text sizes.
            let proposal = ideal.width > width ? ProposedViewSize(width: width, height: nil) : .unspecified
            let size = view.sizeThatFits(proposal)
            proposals.append(proposal)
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
        return (CGSize(width: width, height: y + height), points, proposals)
    }
}
