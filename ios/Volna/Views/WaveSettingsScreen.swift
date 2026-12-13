import SwiftUI

struct WaveSettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("waveShakeEnabled") private var shakeEnabled = false
    @State private var draft = WavePreferences()
    @State private var initialized = false
    @State private var genreSearch = ""
    @State private var allGenres = false
    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 9)]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Toggle(isOn: $shakeEnabled) {
                        Label("Встряхнуть волну", systemImage: "iphone.radiowaves.left.and.right")
                    }.tint(.white)
                    Text("Встряхни iPhone на главной — волна подберёт новые треки с твоими настройками.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, -16)
                    optionSections
                    genreSection
                    if model.waveOptionsLoading { ProgressView("Загружаем настройки…").frame(maxWidth: .infinity) }
                    if let error = model.waveOptionsError {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Повторить загрузку") { Task { await model.loadWaveOptions() } }
                    }
                    Button("Сбросить настройки") { draft = WavePreferences() }.foregroundStyle(.secondary)
                }.padding(22).padding(.bottom, 20)
            }.scrollDismissesKeyboard(.interactively)
                .background(.black).navigationTitle("Настроить волну").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Применить") { model.applyWavePreferences(draft); dismiss() }.bold()
                    }
                }
        }
        .task {
            if !initialized { draft = model.wavePreferences; initialized = true }
            await model.loadWaveOptions()
        }
    }
    @ViewBuilder private var optionSections: some View {
                    if let restrictions = model.waveCatalog.settings?.settingRestrictions {
                        ForEach(["diversity", "moodEnergy", "language"], id: \.self) { key in
                            if let group = restrictions[key], let options = group.possibleValues, !options.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(group.name ?? "Настройка").font(.title3.bold())
                                    LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
                                        ForEach(options) { option in
                                            let selected = draft.settings[key] == option.serializedSeed || (draft.settings[key] == nil && option.unspecified == true)
                                            choice(option.name, selected: selected) {
                                                draft.settings[key] = option.unspecified == true ? nil : option.serializedSeed
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
    }
    private var genreSection: some View {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Жанры").font(.title3.bold())
                            Spacer()
                            if !draft.genres.isEmpty { Text("\(draft.genres.count) выбрано").font(.caption).foregroundStyle(.secondary) }
                        }
                        TextField("Найти жанр", text: $genreSearch).textInputAutocapitalization(.never)
                            .padding(14).glassSurface(radius: 18).accessibilityIdentifier("wave-genre-search")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
                            choice("Все жанры", selected: draft.genres.isEmpty) { draft.genres = [] }
                            ForEach(visibleGenres) { genre in
                                if let seed = genre.seed {
                                    choice(genre.name, selected: draft.genres.contains(seed)) {
                                        if !draft.genres.insert(seed).inserted { draft.genres.remove(seed) }
                                    }
                                }
                            }
                        }
                        if !allGenres, genreSearch.isEmpty, model.waveCatalog.genres.count > 15 {
                            Button("Все жанры · \(model.waveCatalog.genres.count)") { allGenres = true }
                                .font(.subheadline).padding(.top, 5)
                        }
                    }
    }
    private var visibleGenres: [WaveStation] {
        let genres = model.waveCatalog.genres
        if !genreSearch.isEmpty { return genres.filter { $0.name.localizedCaseInsensitiveContains(genreSearch) } }
        if allGenres { return genres }
        let selected = genres.filter { draft.genres.contains($0.seed ?? "") }
        let remaining = genres.filter { !draft.genres.contains($0.seed ?? "") }
        return selected + Array(remaining.prefix(max(0, 15 - selected.count)))
    }
    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 24).padding(.horizontal, 10).padding(.vertical, 11)
                .foregroundStyle(selected ? .black : .white)
                .background(selected ? .white : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
