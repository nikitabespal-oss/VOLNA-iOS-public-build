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
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VolnaSecondaryHeading(index: "VOLNA / ПУЛЬТ", title: "Настройки")
                    profile
                    studio
                    VolnaSettingsGroup(number: "01", title: "Интерфейс") {
                        settingsLink("Конструктор главной", "Разделы и их порядок", "square.grid.2x2") { HomeLayoutScreen() }
                        settingsLink("Экран плеера", "Обложка, фон и подписи", "play.rectangle") { PlayerAppearanceScreen() }
                        settingsLink("Мини-плеер и навигация", "Вид нижней панели", "rectangle.bottomthird.inset.filled") { MiniPlayerSettingsScreen() }
                        settingsLink("Мои стили", "Коллекция, импорт и экспорт", "square.stack.3d.up") { PresetsScreen() }
                    }
                    VolnaSettingsGroup(number: "02", title: "Звук") {
                        settingsLink("Воспроизведение и таймер", "Качество звука и таймер сна", "waveform") { AudioSettingsScreen() }
                        settingsLink("Тексты и караоке", "Подсветка и синхронизация", "text.quote") { LyricsSettingsScreen() }
                        Button { waveSettings = true } label: {
                            VolnaSettingsRow(title: "Настроить Мою волну", icon: "slider.horizontal.3")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Настроить Мою волну")
                        settingsLink("Мои волны", "Сохранённые фильтры", "square.stack") {
                            WaveRecipesScreen(showsDone: false, onRequiresLogin: onRequiresLogin)
                        }
                    }
                    VolnaSettingsGroup(number: "03", title: "Данные") {
                        settingsLink("Кэш и история", "Локальные данные", "internaldrive") { StorageSettingsScreen() }
                        Button(role: .destructive) { confirmReset = true } label: {
                            VolnaSettingsRow(title: "Сбросить оформление", icon: "arrow.counterclockwise", arrow: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Сбросить оформление")
                    }
                    footer
                }
                .padding(.horizontal, VolnaSecondaryInk.inset)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .background(preferences.background)
            .navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline)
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

    private var profile: some View {
        VStack(spacing: 0) {
            if let account = model.account?.account {
                VolnaSettingsRow(title: account.displayName ?? account.login ?? "Яндекс",
                                 detail: "Яндекс · UID \(account.uid.value)", icon: "person.crop.circle", arrow: false)
            } else {
                Button(action: onRequiresLogin) {
                    VolnaSettingsRow(title: "Войти через Яндекс",
                                    detail: model.isDemo ? "Демонстрационный режим" : "Вход не выполнен", icon: "person.crop.circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Войти через Яндекс")
            }
            if model.account != nil || model.isDemo {
                let text = model.isDemo ? "Выйти из демо" : "Выйти из аккаунта"
                Button(text, role: .destructive) { confirmLogout = true }
                    .buttonStyle(.plain).font(.footnote.weight(.medium))
                    .foregroundStyle(VolnaSecondaryInk.quiet)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            } else {
                Button("Открыть демо") { model.enterDemo(); dismiss() }
                    .buttonStyle(.plain).font(.footnote.weight(.medium))
                    .foregroundStyle(VolnaSecondaryInk.quiet)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 12)
        .volnaSecondaryPlate()
    }

    private var studio: some View {
        NavigationLink {
            AppearanceSettingsScreen()
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VolnaSecondaryInk.label("ВИЗУАЛЬНЫЙ ПУЛЬТ")
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(preferences.accent).accessibilityHidden(true)
                }
                StudioTrace(accent: preferences.accent).frame(height: 27)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Студия стиля").font(.title2.weight(.semibold)).tracking(-0.45)
                        .foregroundStyle(VolnaSecondaryInk.paper)
                    Text("Тема, цвет и шрифт").font(.subheadline).foregroundStyle(VolnaSecondaryInk.quiet)
                }
            }
            .padding(15)
            .volnaSecondaryPlate(radius: 18)
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Тема, цвет и шрифт")
        .accessibilityIdentifier("style-studio-entry")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            VolnaSecondaryInk.label("VOLNA / \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.0")")
            if let url = URL(string: "https://github.com/MarshalX/yandex-music-api") {
                Link(destination: url) {
                    Label("Yandex Music API", systemImage: "arrow.up.right")
                        .font(.footnote.weight(.medium)).frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }

    private func settingsLink<Destination: View>(
        _ title: String, _ detail: String, _ icon: String, @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink { destination() } label: { VolnaSettingsRow(title: title, detail: detail, icon: icon) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint(detail)
    }
}

private struct VolnaSettingsGroup<Content: View>: View {
    let number: String
    let title: String
    let content: Content
    init(number: String, title: String, @ViewBuilder content: () -> Content) {
        self.number = number; self.title = title; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                VolnaSecondaryInk.label(number).accessibilityHidden(true)
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(VolnaSecondaryInk.paper)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
        }
    }
}

private struct VolnaSettingsRow: View {
    let title: String
    var detail: String? = nil
    let icon: String
    var arrow = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.body.weight(.medium)).frame(width: 31)
                    .foregroundStyle(VolnaSecondaryInk.quiet).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(VolnaSecondaryInk.paper)
                    if let detail { Text(detail).font(.caption).foregroundStyle(VolnaSecondaryInk.quiet) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 3)
                if arrow {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .foregroundStyle(VolnaSecondaryInk.quiet).accessibilityHidden(true)
                }
            }
            .padding(.vertical, 11)
            .frame(minHeight: 47)
            Rectangle().fill(VolnaSecondaryInk.line).frame(height: 0.75)
                .padding(.leading, 42).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

private struct SettingsPage<Content: View>: View {
    @EnvironmentObject private var preferences: AppPreferences
    let title: String
    private let header: Bool
    let content: Content
    init(title: String, header: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title; self.header = header; self.content = content()
    }

    var body: some View {
        Form {
            if header {
                Section {
                    VolnaSecondaryHeading(index: "VOLNA / НАСТРОЙКИ", title: title)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 9, trailing: 0))
                }
            }
            content
        }
        .scrollContentBackground(.hidden).background(preferences.background)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .tint(preferences.accent)
    }
}


private struct AppearanceSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @State private var hexDraft = ""
    @FocusState private var hexFocused: Bool
    var body: some View {
        SettingsPage(title: "Оформление", header: false) {
            Section {
                VolnaSecondaryHeading(index: "VOLNA / ОФОРМЛЕНИЕ", title: "Студия стиля")
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 8, trailing: 0))
                StyleLivePreview(accent: preferences.accentColor(hex: AccentRGB.canonical(hexDraft) ?? preferences.settings.customAccentHex))
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                WholeRowSwitch(title: "Liquid Glass", isOn: $preferences.settings.glass)
                    .accessibilityIdentifier("glass-toggle")
            }
            Section("Палитра") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 79), spacing: 5)], spacing: 5) {
                    ForEach(AppAccent.allCases, id: \.self) { color in swatch(color) }
                }
                .padding(.vertical, 7)
                .accessibilityIdentifier("accent-picker")
            }
            Section("Тема и шрифт") {
                Picker("Фон", selection: $preferences.settings.skin) { ForEach(AppSkin.allCases, id: \.self) { Text($0.title).tag($0) } }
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

    private func swatch(_ value: AppAccent) -> some View {
        let active = preferences.settings.accent == value && preferences.settings.customAccentHex == nil
        return Button {
            var settings = preferences.settings
            settings.accent = value
            settings.customAccentHex = nil
            preferences.settings = settings
            hexDraft = ""
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Circle().fill(value.color).frame(width: 17, height: 17).accessibilityHidden(true)
                    Spacer(minLength: 0)
                    if active { Image(systemName: "checkmark").font(.caption2.weight(.bold)).accessibilityHidden(true) }
                }
                Text(value.title).font(.caption.weight(active ? .semibold : .regular))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(7)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .volnaSecondaryPlate(radius: 9)
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: 9).strokeBorder(value.color.opacity(0.65), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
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
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Circle().fill(accent).frame(width: 6, height: 6).accessibilityHidden(true)
                VolnaSecondaryInk.label("ПРЕДПРОСМОТР")
                Spacer(minLength: 4)
                Text(preferences.settings.skin.title).font(.caption).foregroundStyle(VolnaSecondaryInk.quiet)
            }
            StudioTrace(accent: accent).frame(height: 37)
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: CGFloat(preferences.settings.coverRadius))
                    .fill(.white.opacity(0.1))
                    .overlay { Image(systemName: "waveform").font(.callout).foregroundStyle(accent) }
                    .frame(width: 42, height: 42).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ночная волна").font(.subheadline.weight(.semibold))
                    Text("VOLNA · демо").font(.caption).foregroundStyle(VolnaSecondaryInk.quiet)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill").foregroundStyle(accent).font(.caption.weight(.semibold))
                    .frame(width: 33, height: 33)
                    .background(accent.opacity(0.13), in: Circle())
            }
            .padding(7)
            .glassSurface(radius: 13)
        }
        .padding(12)
        .fontDesign(preferences.settings.font.design)
        .background(preferences.background, in: RoundedRectangle(cornerRadius: 18))
        .volnaSecondaryPlate(radius: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Предпросмотр плеера: Ночная волна")
        .accessibilityValue(preferences.settings.skin.title)
        .accessibilityIdentifier("style-live-preview")
    }
}

/// A static display mark for the preview; never behaves like a playback control.
private struct StudioTrace: View {
    let accent: Color

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let count = 54
            let step = size.width / CGFloat(count)
            for index in 0..<count {
                let t = Double(index) / Double(count - 1)
                let carrier = sin(t * 41) * 0.6 + sin(t * 99 + 0.6) * 0.28
                let h = size.height * CGFloat(0.11 + abs(carrier) * (0.25 + 0.75 * sin(.pi * t)))
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - h) / 2,
                                  width: max(1, step * 0.5), height: max(1, h))
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(accent.opacity(t < 0.35 ? 0.85 : 0.28)))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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
