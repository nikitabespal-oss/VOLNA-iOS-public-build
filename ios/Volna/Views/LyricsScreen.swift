import SwiftUI
import UniformTypeIdentifiers

struct LyricsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lyricsAdjustment") private var adjustment = 0.0
    @State private var follow = true
    @State private var showTiming = false
    @State private var importing = false
    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let song = playback.track {
                    ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 0).blur(radius: 85).opacity(0.45).ignoresSafeArea()
                }
                VStack(spacing: 0) {
                    if let lyrics = model.lyrics, !lyrics.isEmpty {
                        let active = lyrics.activeIndex(at: playback.position, adjustment: adjustment)
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 24) {
                                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                                        Button {
                                            if let start = line.start { playback.seek(to: max(0, start - adjustment)); follow = true }
                                        } label: {
                                            Group {
                                                if !line.words.isEmpty, active == index {
                                                    WordFlow(spacing: 0, lineSpacing: 4) {
                                                        ForEach(Array(line.words.enumerated()), id: \.offset) { wordIndex, word in
                                                            let progress = lyrics.wordProgress(line: index, word: wordIndex, at: playback.position, adjustment: adjustment, duration: playback.duration)
                                                            Text(word.text).foregroundStyle(.white.opacity(0.28))
                                                                .overlay(alignment: .leading) {
                                                                    GeometryReader { geometry in
                                                                        Text(word.text).foregroundStyle(.white)
                                                                            .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * progress) }
                                                                    }
                                                                }.fixedSize()
                                                        }
                                                    }
                                                } else {
                                                    Text(line.text.isEmpty ? "•••" : line.text)
                                                        .foregroundStyle(.white.opacity(active == index || !lyrics.synchronized ? 1 : 0.3))
                                                        .frame(maxWidth: .infinity, alignment: .leading)
                                                        .blur(radius: active == index || !lyrics.synchronized || reduceMotion ? 0 : 0.35)
                                                }
                                            }
                                            .font(.system(size: 30, weight: .bold, design: .rounded))
                                            .multilineTextAlignment(.leading)
                                            .scaleEffect(active == index && !reduceMotion ? 1.015 : 1, anchor: .leading)
                                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: active == index)
                                            .contentShape(Rectangle())
                                        }.buttonStyle(.plain).disabled(line.start == nil)
                                            .accessibilityLabel(line.text)
                                            .accessibilityHint(line.start == nil ? "" : "Перейти к этой строке")
                                            .id(line.id)
                                    }
                                }.padding(.horizontal, 28).padding(.top, 80).padding(.bottom, 180)
                            }
                            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in follow = false })
                            .onChange(of: active, initial: true) { _, value in
                                guard follow, let value else { return }
                                withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.88)) { proxy.scrollTo(lyrics.lines[value].id, anchor: .center) }
                            }
                            .onChange(of: follow) { _, enabled in
                                if enabled, let active { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { proxy.scrollTo(lyrics.lines[active].id, anchor: .center) } }
                            }
                        }
                        if !follow, lyrics.synchronized {
                            Button("К текущей строке", systemImage: "arrow.up.arrow.down") { follow = true }
                                .font(.subheadline.bold()).padding(14).glassSurface(radius: 25).padding(.bottom, 12)
                        }
                        Text(lyrics.wordSynchronized ? "Караоке · по словам" : lyrics.synchronized ? "Караоке · по строкам" : "Текст без временных меток")
                            .font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
                    } else if model.lyricsLoading {
                        Spacer(); ProgressView("Загружаем текст…"); Spacer()
                    } else {
                        Spacer()
                        StatusCard(title: "Пока без текста", icon: "text.quote", detail: model.lyricsError ?? "Выбери трек, чтобы открыть караоке")
                        Button("Повторить") { Task { await model.loadLyrics(for: playback.track) } }.padding(12)
                        Button("Открыть свой LRC или TXT") { importing = true }.font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(playback.track?.title ?? "VOLNA").font(.subheadline.bold()).lineLimit(1)
                            Text(playback.track?.artistName ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button(action: playback.toggle) { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44) }.accessibilityLabel(playback.isPlaying ? "Пауза" : "Воспроизвести")
                        Button { playback.next() } label: { Image(systemName: "forward.end.fill").frame(width: 44, height: 44) }.accessibilityLabel("Следующий трек")
                    }.padding(.horizontal, 18).padding(.vertical, 8).glassSurface(radius: 30).padding(.horizontal, 20).padding(.bottom, 16)
                }
            }
            .navigationTitle("Текст и караоке").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Закрыть текст") }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Настроить синхронизацию", systemImage: "slider.horizontal.3") { showTiming = true }
                        Button("Открыть свой LRC или TXT", systemImage: "doc") { importing = true }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Настройки текста")
                }
            }
            .onChange(of: playback.track?.id) { _, _ in follow = true }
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
}

private struct WordFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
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
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += height + lineSpacing; height = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; height = max(height, size.height)
        }
        return (CGSize(width: width, height: y + height), points)
    }
}
