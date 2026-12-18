import SwiftUI

struct MomentsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @State private var renameTarget: TrackMoment?
    @State private var renameValue = ""
    @State private var renamePresented = false
    private let onPlay: (() -> Void)?

    init(onPlay: (() -> Void)? = nil) { self.onPlay = onPlay }

    var body: some View {
        List {
            if playback.moments.isEmpty {
                StatusCard(title: "Пока нет моментов", icon: "bookmark", detail: "Поймай свой дроп: в плеере открой меню ··· и нажми «Отметить момент».")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(playback.moments) { moment in
                        Button {
                            playback.playMoment(moment.id)
                            if let onPlay { onPlay() } else { model.playerPresented = true }
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                Image(systemName: "bookmark.fill").font(.body).foregroundStyle(.secondary).frame(width: 26)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(moment.name).font(.headline).foregroundStyle(.primary)
                                    Text("\(moment.track.title) · \(moment.track.artistName)").font(.subheadline)
                                        .foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Text(timeLabel(moment.position)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
                        .accessibilityLabel("\(moment.name), \(moment.track.title), \(timeLabel(moment.position))")
                        .accessibilityHint("Воспроизводит трек с сохранённой позиции")
                        .contextMenu {
                            Button("Переименовать", systemImage: "pencil") {
                                renameTarget = moment; renameValue = moment.name; renamePresented = true
                            }
                            Button(role: .destructive) { playback.deleteMoments([moment.id]) } label: { Label("Удалить метку", systemImage: "trash") }
                        }
                    }.onDelete { offsets in
                        let ids = offsets.compactMap { playback.moments.indices.contains($0) ? playback.moments[$0].id : nil }
                        playback.deleteMoments(Set(ids))
                    }
                } footer: { Text("Метки хранятся на этом iPhone. Доступность трека определяется источником.") }
            }
        }
        .navigationTitle("Моменты")
        .scrollContentBackground(.hidden)
        .background(.black)
        .alert("Переименовать момент", isPresented: $renamePresented, presenting: renameTarget) { moment in
            TextField("Название", text: $renameValue)
            Button("Сохранить") { playback.renameMoment(moment.id, to: renameValue) }
                .disabled(TrackMoment.cleanName(renameValue).isEmpty)
            Button("Отмена", role: .cancel) {}
        } message: { moment in Text(moment.track.title) }
    }
}

struct QueueScreen: View {
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    let playbackAccent: Color?

    init(playbackAccent: Color? = nil) { self.playbackAccent = playbackAccent }
    private var accent: Color { playbackAccent ?? preferences.accent }
    private var editable: Bool { playback.canUseLocalFeatures && !playback.isWave }
    private var entries: [QueueEntry] { playback.queue.entries }
    private var upcoming: [QueueEntry] { Array(entries.dropFirst(playback.queue.index + 1)) }

    var body: some View {
        List {
            QueueHeadline(kicker: playback.isWave ? "Режим Волны" : "Порядок воспроизведения",
                          title: "Очередь", detail: entries.isEmpty ? "Пока без треков" : "В списке: \(entries.count)")
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if playback.isWave { waveQueue }
            else if entries.isEmpty {
                StatusCard(title: "Очередь пока пуста", icon: "list.bullet", detail: "В меню трека нажми «Играть следующим» или запусти альбом.")
                    .listRowBackground(Color.clear)
            } else {
                if entries.indices.contains(playback.queue.index) {
                    Section {
                        queueRow(entries[playback.queue.index], current: true)
                    } header: { header("В плеере") }
                }
                Section {
                    if upcoming.isEmpty { Text("Больше треков нет").foregroundStyle(.secondary).listRowBackground(Color.clear) }
                    ForEach(upcoming) { entry in
                        queueRow(entry, current: false).moveDisabled(!editable).deleteDisabled(!editable)
                    }
                    .onMove { from, to in playback.moveUpcoming(from, to: to) }
                    .onDelete { playback.removeUpcoming($0) }
                } header: {
                    header("Дальше", count: upcoming.count)
                } footer: {
                    if editable { Text("Добавляй треки через ···. Порядок и позиция сохраняются на этом iPhone, без автозапуска.") }
                }
                if playback.queue.index > 0 {
                    Section {
                        ForEach(entries.prefix(playback.queue.index)) { entry in queueRow(entry, current: false) }
                    } header: { header("Ранее") }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Очередь").navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden).background(preferences.background)
        .tint(accent)
        .toolbar {
            if editable && !upcoming.isEmpty {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
        }
    }

    private func header(_ title: String, count: Int? = nil) -> some View {
        HStack(spacing: 10) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).tracking(2.4)
            Spacer()
            if let count { Text("\(count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 5).padding(.bottom, 2).background(preferences.background)
            .accessibilityAddTraits(.isHeader)
    }

    private var waveQueue: some View {
        Section {
            ForEach(entries) { entry in
                queueRow(entry, current: playback.queue.current != nil && entries.indices.contains(playback.queue.index) && entries[playback.queue.index].id == entry.id)
            }
            if playback.hasSavedManualQueue {
                Button("Вернуться к своей очереди", systemImage: "arrow.uturn.backward") { playback.restoreManualQueue() }
                    .listRowBackground(Color.clear)
            }
        } header: { header("Моя волна") } footer: { Text("Подбор Волны не редактируется. Своя очередь хранится отдельно.") }
    }

    private func queueRow(_ entry: QueueEntry, current: Bool) -> some View {
        Button {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { playback.select(index) }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(url: entry.track.artworkURL, seed: entry.track.id.value, radius: 5)
                    .frame(width: current ? 52 : 43, height: current ? 52 : 43)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.track.title).font((current ? Font.title3 : .headline).weight(.bold)).lineLimit(2)
                    Text(entry.track.artistName).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if current { Image(systemName: "waveform").foregroundStyle(accent).accessibilityHidden(true) }
            }.padding(.vertical, 7).frame(minHeight: 55).contentShape(Rectangle())
        }.buttonStyle(NowPlayingPressStyle()).accessibilityAddTraits(current ? [.isSelected] : [])
            .listRowBackground(current ? accent.opacity(0.06) : Color.clear)
            .listRowSeparatorTint(.white.opacity(0.10))
    }
}

private struct QueueHeadline: View {
    let kicker: String
    let title: String
    let detail: String

    var body: some View {
        VolnaEditorialHeader(kicker: kicker, title: title, subtitle: detail)
            .padding(.top, 8).padding(.bottom, 12).accessibilityIdentifier("now-playing-queue-heading")
    }
}
