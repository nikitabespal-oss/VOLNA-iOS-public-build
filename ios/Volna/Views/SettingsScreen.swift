import SwiftUI
import UniformTypeIdentifiers

struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false
    @State private var confirmReset = false
    @State private var waveSettings = false
    let onRequiresLogin: () -> Void

    init(onRequiresLogin: @escaping () -> Void) { self.onRequiresLogin = onRequiresLogin }

    var body: some View {
        NavigationStack {
            SettingsPage(title: "Настройки", largeTitle: true) {
                accountSection
                Section("Оформление") {
                    NavigationLink { AppearanceSettingsScreen() } label: { Label("Тема, цвет и шрифт", systemImage: "paintpalette") }
                    NavigationLink { HomeLayoutScreen() } label: { Label("Конструктор главной", systemImage: "square.grid.2x2") }
                    NavigationLink { PlayerAppearanceScreen() } label: { Label("Экран плеера", systemImage: "play.rectangle") }
                    NavigationLink { MiniPlayerSettingsScreen() } label: { Label("Мини-плеер и навигация", systemImage: "rectangle.bottomthird.inset.filled") }
                    NavigationLink { PresetsScreen() } label: { Label("Мои стили", systemImage: "square.stack.3d.up") }
                }
                Section("Музыка") {
                    NavigationLink { AudioSettingsScreen() } label: { Label("Воспроизведение и таймер", systemImage: "waveform") }
                    NavigationLink { LyricsSettingsScreen() } label: { Label("Тексты и караоке", systemImage: "text.quote") }
                    Button { waveSettings = true } label: { Label("Настроить Мою волну", systemImage: "slider.horizontal.3") }
                    NavigationLink { WaveRecipesScreen(showsDone: false, onRequiresLogin: onRequiresLogin) } label: { Label("Мои волны", systemImage: "square.stack") }
                }
                Section("Данные") {
                    NavigationLink { StorageSettingsScreen() } label: { Label("Кэш и история", systemImage: "internaldrive") }
                    Button("Сбросить оформление", role: .destructive) { confirmReset = true }
                }
                Section("VOLNA \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.4.0")") {
                    Link("Yandex Music API", destination: URL(string: "https://github.com/MarshalX/yandex-music-api")!)
                    if model.account == nil, !model.isDemo { Button("Открыть демо") { model.enterDemo(); dismiss() } }
                    if model.account != nil || model.isDemo { Button(model.isDemo ? "Выйти из демо" : "Выйти из аккаунта", role: .destructive) { confirmLogout = true } }
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
            .confirmationDialog("Сбросить оформление?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Сбросить", role: .destructive) { preferences.reset() }
            }
            .confirmationDialog("Выйти? Воспроизведение остановится.", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { model.signOut(); dismiss() }
            }
            .sheet(isPresented: $waveSettings) {
                WaveSettingsScreen(onRequiresLogin: onRequiresLogin).presentationDragIndicator(.visible)
            }
        }
    }
    @ViewBuilder private var accountSection: some View {
        Section("Аккаунт") {
            if let account = model.account?.account {
                Label(account.displayName ?? account.login ?? "Яндекс", systemImage: "person.crop.circle")
                Text("UID: \(account.uid.value)").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(model.isDemo ? "Демонстрационный режим" : "Вход не выполнен").foregroundStyle(.secondary)
                Button("Войти через Яндекс", action: onRequiresLogin)
            }
        }
    }
}

private struct SettingsPage<Content: View>: View {
    @EnvironmentObject private var preferences: AppPreferences
    let title: String
    var largeTitle = false
    let content: Content
    init(title: String, largeTitle: Bool = false, @ViewBuilder content: () -> Content) { self.title = title; self.largeTitle = largeTitle; self.content = content() }
    var body: some View {
        Form { content }.scrollContentBackground(.hidden).background(preferences.background)
            .navigationTitle(title).navigationBarTitleDisplayMode(largeTitle ? .large : .inline)
    }
}

private struct AppearanceSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @State private var hexDraft = ""
    @FocusState private var hexFocused: Bool
    var body: some View {
        SettingsPage(title: "Оформление") {
            Section {
                StyleLivePreview(accent: preferences.accentColor(hex: AccentRGB.canonical(hexDraft) ?? preferences.settings.customAccentHex))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section("Тема") {
                Picker("Фон", selection: $preferences.settings.skin) { ForEach(AppSkin.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Готовый акцент", selection: builtInAccent) {
                    ForEach(AppAccent.allCases, id: \.self) { color in Label(color.title, systemImage: "circle.fill").foregroundStyle(color.color).tag(color) }
                }.accessibilityIdentifier("accent-picker")
                Picker("Шрифт", selection: $preferences.settings.font) { ForEach(AppFont.allCases, id: \.self) { Text($0.title).tag($0) } }
            }
            Section {
                HStack(spacing: 10) {
                    TextField("#B491FF", text: $hexDraft)
                        .font(.body.monospaced()).textInputAutocapitalization(.characters)
                        .autocorrectionDisabled().focused($hexFocused).submitLabel(.done)
                        .accessibilityLabel("Цвет HEX").accessibilityIdentifier("custom-accent-hex")
                        .onSubmit(applyHex)
                    Button("Применить", action: applyHex).buttonStyle(.borderless)
                        .disabled(AccentRGB.canonical(hexDraft) == nil)
                }
                if preferences.settings.customAccentHex != nil {
                    Button("Вернуть готовый акцент") { preferences.settings.customAccentHex = nil; hexDraft = "" }
                }
            } header: {
                Label("Свой цвет", systemImage: "eyedropper.halffull")
            } footer: {
                Text("Шесть символов HEX. Предпросмотр обновляется сразу, а очень тёмный цвет осветляется для читаемости.")
            }
            Section("Поверхности и обложки") {
                WholeRowSwitch(title: "Liquid Glass", isOn: $preferences.settings.glass).accessibilityIdentifier("glass-toggle")
                SettingsSlider(title: "Непрозрачность без стекла", value: $preferences.settings.surfaceOpacity, range: 0.04...0.35, multiplier: 100, suffix: "%").disabled(preferences.settings.glass)
                SettingsSlider(title: "Скругление обложек", value: $preferences.settings.coverRadius, range: 0...28, suffix: " пт")
                Toggle("Компактные строки треков", isOn: $preferences.settings.compactRows)
            }
            Section("Движение") {
                Toggle("Уменьшить анимации", isOn: $preferences.settings.reduceAnimations)
                Toggle("Анимация волны", isOn: $preferences.settings.animateWave)
                SettingsSlider(title: "Скорость волны", value: $preferences.settings.waveSpeed, range: 0.4...2, multiplier: 100, suffix: "%").disabled(!preferences.settings.animateWave || preferences.settings.reduceAnimations)
                Toggle("Тактильный отклик", isOn: $preferences.settings.haptics)
            }
            Section {
                NavigationLink { PresetsScreen() } label: { Label("Сохранить или поделиться стилем", systemImage: "square.stack.3d.up") }
            }
        }
        .onAppear { hexDraft = preferences.settings.customAccentHex ?? "" }
    }

    private var builtInAccent: Binding<AppAccent> {
        Binding(get: { preferences.settings.accent }, set: { value in
            var settings = preferences.settings
            settings.accent = value
            settings.customAccentHex = nil
            preferences.settings = settings
            hexDraft = ""
        })
    }

    private func applyHex() {
        guard let valid = AccentRGB.canonical(hexDraft) else { return }
        preferences.settings.customAccentHex = valid
        hexDraft = valid
        hexFocused = false
    }
}

private struct StyleLivePreview: View {
    @EnvironmentObject private var preferences: AppPreferences
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: "paintpalette").foregroundStyle(accent)
                Text("Студия стиля").font(.title3.bold())
                Spacer()
            }
            Text("Так будет выглядеть плеер").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: CGFloat(preferences.settings.coverRadius))
                    .fill(LinearGradient(colors: [accent.opacity(0.65), Color.black], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Image(systemName: "waveform").font(.title3).foregroundStyle(.white) }
                    .frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ночная волна").font(.subheadline.bold()).lineLimit(1)
                    Text("VOLNA").font(.caption).foregroundStyle(.secondary)
                    Capsule().fill(accent.opacity(0.20))
                        .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 44) }.frame(maxWidth: 105).frame(height: 3)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill").foregroundStyle(accent).font(.title3)
            }.padding(9).background(.white.opacity(preferences.settings.surfaceOpacity), in: RoundedRectangle(cornerRadius: 16))
        }.padding(16).fontDesign(preferences.settings.font.design)
            .background(preferences.background, in: RoundedRectangle(cornerRadius: 23))
            .overlay { RoundedRectangle(cornerRadius: 23).strokeBorder(accent.opacity(0.35), lineWidth: 1) }
            .accessibilityElement(children: .combine)
    }
}

private struct PlayerAppearanceScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    var body: some View {
        SettingsPage(title: "Экран плеера") {
            Section("Фон") {
                Picker("Оформление", selection: $preferences.settings.playerBackground) { ForEach(PlayerBackground.allCases, id: \.self) { Text($0.title).tag($0) } }
                SettingsSlider(title: "Яркость фона", value: $preferences.settings.backgroundIntensity, range: 0.1...0.9, multiplier: 100, suffix: "%").disabled(preferences.settings.playerBackground == .plain)
            }
            Section("Подписи") { Toggle("Название по центру", isOn: $preferences.settings.centerPlayerTitle) }
            Section { Text("Цвет кнопок и прогресса меняется вместе с акцентом в оформлении.").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

private struct MiniPlayerSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    var body: some View {
        SettingsPage(title: "Мини-плеер и навигация") {
            Section("Мини-плеер") {
                Picker("Обложка", selection: $preferences.settings.miniShape) { ForEach(CoverShape.allCases, id: \.self) { Text($0.title).tag($0) } }
                Toggle("Прогресс на фоне", isOn: $preferences.settings.miniProgress)
            }
            Section("Навигация") {
                Toggle("Скрывать при прокрутке", isOn: $preferences.settings.hideNavigationOnScroll)
                Toggle("Компактная панель", isOn: $preferences.settings.compactNavigation)
            }
            Section { Text("Свайп влево переключает на следующий трек, вправо — на предыдущий.").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

struct LyricsSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @AppStorage("lyricsAdjustment") private var adjustment = 0.0
    var body: some View {
        SettingsPage(title: "Тексты и караоке") {
            Section("Загрузка") {
                Toggle("Подгружать тексты заранее", isOn: $preferences.settings.preloadLyrics)
                Toggle("Хранить тексты в кэше", isOn: $preferences.settings.storeLyrics)
            }
            Section("Оформление") {
                SettingsSlider(title: "Размер текста", value: $preferences.settings.lyricsSize, range: 20...44, suffix: " пт")
                Toggle("Выравнивание по центру", isOn: $preferences.settings.centerLyrics)
                Toggle("Размытие неактивных строк", isOn: $preferences.settings.blurInactiveLyrics)
                Toggle("Подсветка по словам", isOn: $preferences.settings.wordKaraoke)
                Text("Точные метки слов используются, если они есть в тексте. Для построчных меток время слов рассчитывается приблизительно.").font(.caption).foregroundStyle(.secondary)
                Toggle("Следовать за текстом", isOn: $preferences.settings.lyricsFollow)
            }
            Section("Синхронизация") {
                HStack { Text("Сдвиг"); Spacer(); Text("\(adjustment, specifier: "%+.1f") с").foregroundStyle(.secondary) }
                Slider(value: $adjustment, in: -5...5, step: 0.1)
                Button("Сбросить сдвиг") { adjustment = 0 }
            }
        }
    }
}

private struct AudioSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var playback: PlaybackService
    var body: some View {
        SettingsPage(title: "Воспроизведение") {
            Section("Музыка") {
                Picker("Качество", selection: $preferences.settings.audioQuality) { ForEach(AudioQuality.allCases, id: \.self) { Text($0.title).tag($0) } }
                Toggle("Следующий трек автоматически", isOn: $preferences.settings.autoAdvance)
                Text("Качество применяется со следующего трека.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Таймер сна") {
                if let deadline = playback.sleepDeadline {
                    HStack { Text("Остановится в"); Spacer(); Text(deadline, style: .time).foregroundStyle(.secondary) }
                    Button("Выключить таймер") { playback.setSleepTimer(minutes: nil) }
                }
                ForEach([15, 30, 45, 60], id: \.self) { minutes in Button("\(minutes) минут") { playback.setSleepTimer(minutes: minutes) } }
            }
        }
    }
}

private struct StorageSettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var size = ""
    var body: some View {
        SettingsPage(title: "Кэш и история") {
            Section("Тексты и обложки") {
                HStack { Text("Занято"); Spacer(); Text(size).foregroundStyle(.secondary) }
                Button("Очистить кэш") { model.lyricsStore.clear(); URLCache.shared.removeAllCachedResponses(); updateSize() }
            }
            Section("Поиск") {
                Text("Запросов в истории: \(model.searchHistory.count)").foregroundStyle(.secondary)
                Button("Очистить историю") { model.searchHistory = []; UserDefaults.standard.removeObject(forKey: "searchHistory") }
            }
        }.onAppear { updateSize() }
    }
    private func updateSize() {
        let bytes = model.lyricsStore.diskBytes + Int64(URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage)
        size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct PresetsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @State private var naming = false
    @State private var editing: AppearancePreset?
    @State private var name = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var document = StyleDocument(data: Data())
    @State private var message: String?
    var body: some View {
        SettingsPage(title: "Мои стили") {
            Section("Готовые стили") {
                Button("Чистый OLED") { preferences.reset() }
                Button("Ночная аврора") {
                    var value = AppearanceSettings(); value.skin = .midnight; value.accent = .blue; value.playerBackground = .aurora; preferences.settings = value
                }
                Button("Лаванда") {
                    var value = AppearanceSettings(); value.skin = .graphite; value.accent = .violet; value.font = .rounded; value.centerLyrics = true; preferences.settings = value
                }
            }
            Section("Моя коллекция") {
                ForEach(preferences.presets) { preset in
                    Button(preset.name) { preferences.settings = preset.settings.normalized() }
                        .contextMenu {
                            Button("Переименовать") { editing = preset; name = preset.name; naming = true }
                            Button("Удалить", role: .destructive) { preferences.removePreset(preset.id) }
                        }
                }
                Button("Сохранить текущий стиль") { editing = nil; name = ""; naming = true }
            }
            Section("Перенос") {
                Button("Экспортировать стиль") {
                    do { document = StyleDocument(data: try preferences.exportPreset()); exporting = true } catch { message = "Не удалось сохранить стиль." }
                }
                Button("Импортировать стиль") { importing = true }
            }
        }
        .alert(editing == nil ? "Название стиля" : "Переименовать стиль", isPresented: $naming) {
            TextField("Мой стиль", text: $name)
            Button("Сохранить") {
                let success = if let preset = editing { preferences.renamePreset(preset.id, name) }
                              else { preferences.addPreset(name) }
                if !success { message = "Нужно уникальное название от 1 до 60 символов и место в коллекции." }
            }
            Button("Отмена", role: .cancel) {}
        }
        .alert("Стиль", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("Понятно") { message = nil } } message: { Text(message ?? "") }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "VOLNA-style") { result in
            if case .failure = result { message = "Не удалось экспортировать стиль." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 128_000 else { throw MusicError.invalidResponse }
                try preferences.importPreset(Data(contentsOf: url))
            } catch { message = "Нужен JSON-файл стиля VOLNA." }
        }
    }
}

private struct SettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var multiplier = 1.0
    let suffix: String
    var body: some View {
        VStack(spacing: 10) {
            HStack { Text(title); Spacer(); Text("\(Int(value * multiplier))\(suffix)").foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: $value, in: range).accessibilityLabel(title)
        }.padding(.vertical, 4)
    }
}

private struct StyleDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// The whole labelled row is an activation target, including the native switch indicator.
private struct WholeRowSwitch: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "1" : "0")
    }
}
