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
    private var editable: Bool { playback.canUseLocalFeatures && !playback.isWave }
    private var entries: [QueueEntry] { playback.queue.entries }
    private var upcoming: [QueueEntry] { Array(entries.dropFirst(playback.queue.index + 1)) }

    var body: some View {
        List {
            if playback.isWave { waveQueue }
            else if entries.isEmpty {
                StatusCard(title: "Очередь пока пуста", icon: "list.bullet", detail: "В меню трека нажми «Играть следующим» или запусти альбом.")
                    .listRowBackground(Color.clear)
            } else {
                if entries.indices.contains(playback.queue.index) {
                    Section("В плеере") { queueRow(entries[playback.queue.index], current: true) }
                }
                Section {
                    if upcoming.isEmpty { Text("Больше треков нет").foregroundStyle(.secondary) }
                    ForEach(upcoming) { entry in
                        queueRow(entry, current: false).moveDisabled(!editable).deleteDisabled(!editable)
                    }
                    .onMove { from, to in playback.moveUpcoming(from, to: to) }
                    .onDelete { playback.removeUpcoming($0) }
                } header: { Text("Дальше") } footer: {
                    if editable { Text("Добавляй треки через ···. Порядок и позиция сохраняются на этом iPhone, без автозапуска.") }
                }
                if playback.queue.index > 0 {
                    Section("Ранее") {
                        ForEach(entries.prefix(playback.queue.index)) { entry in queueRow(entry, current: false) }
                    }
                }
            }
        }
        .navigationTitle("Очередь")
        .scrollContentBackground(.hidden)
        .background(.black)
        .toolbar {
            if editable && !upcoming.isEmpty {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
        }
    }

    private var waveQueue: some View {
        Section {
            ForEach(entries) { entry in
                queueRow(entry, current: playback.queue.current != nil && entries.indices.contains(playback.queue.index) && entries[playback.queue.index].id == entry.id)
            }
            if playback.hasSavedManualQueue {
                Button("Вернуться к своей очереди", systemImage: "arrow.uturn.backward") { playback.restoreManualQueue() }
            }
        } header: { Text("Моя волна") } footer: { Text("Подбор Волны не редактируется. Своя очередь хранится отдельно.") }
    }

    private func queueRow(_ entry: QueueEntry, current: Bool) -> some View {
        Button {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { playback.select(index) }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(url: entry.track.artworkURL, seed: entry.track.id.value, radius: 10).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.track.title).font(.headline).lineLimit(1)
                    Text(entry.track.artistName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 3)
                if current { Image(systemName: "waveform").foregroundStyle(.white).accessibilityHidden(true) }
            }.padding(.vertical, 3)
        }.buttonStyle(.plain).accessibilityAddTraits(current ? [.isSelected] : [])
    }
}
