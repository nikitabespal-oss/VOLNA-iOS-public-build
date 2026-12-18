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
                VStack(alignment: .leading, spacing: VolnaType.sectionGap) {
                    VolnaEditorialHeader(kicker: "VOLNA / КАБИНЕТ", title: "Настройки",
                                         subtitle: "Управляй тем, как звучит и выглядит VOLNA.")
                    NavigationLink { AppearanceSettingsScreen() } label: { studioEntrance }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Тема, цвет и шрифт")
                        .accessibilityHint("Открывает Студию стиля")
                        .accessibilityIdentifier("style-studio-entry")
                    customization
                    audio
                    accountSection
                    data
                    footer
                }
                .pagePadding()
                .padding(.top, 21)
                .padding(.bottom, 32)
            }
            .background(preferences.background)
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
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

    private var studioEntrance: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top) {
                VolnaType.label("ВИЗУАЛЬНЫЙ ПУЛЬТ")
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.callout.weight(.medium))
                    .foregroundStyle(preferences.accent)
                    .padding(9)
                    .background(VolnaType.raisedFill, in: Circle())
            }
            StudioSignal(color: preferences.accent, mode: .line).frame(height: 37)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Студия стиля").font(.title2.weight(.bold)).tracking(-0.5)
                Text("Тема, цвет и шрифт").font(.subheadline).foregroundStyle(VolnaType.metadata)
            }
        }
        .padding(17)
        .volnaPanel(emphasis: true)
        .contentShape(RoundedRectangle(cornerRadius: 24))
    }

    private var customization: some View {
        SettingsHubSection(index: "01", title: "Интерфейс") {
            NavigationLink { HomeLayoutScreen() } label: {
                SettingsHubRow("Конструктор главной", detail: "Разделы и их порядок", icon: "square.grid.2x2")
            }
            NavigationLink { PlayerAppearanceScreen() } label: {
                SettingsHubRow("Экран плеера", detail: "Обложка, фон и подписи", icon: "play.rectangle")
            }
            NavigationLink { MiniPlayerSettingsScreen() } label: {
                SettingsHubRow("Мини-плеер и навигация", icon: "rectangle.bottomthird.inset.filled")
            }
            NavigationLink { PresetsScreen() } label: {
                SettingsHubRow("Мои стили", detail: "Сохранение, импорт и экспорт", icon: "square.stack.3d.up")
            }
            .accessibilityLabel("Мои стили")
        }
    }

    private var audio: some View {
        SettingsHubSection(index: "02", title: "Звук") {
            NavigationLink { AudioSettingsScreen() } label: {
                SettingsHubRow("Воспроизведение и таймер", detail: "Качество звука и таймер сна", icon: "waveform")
            }
            NavigationLink { LyricsSettingsScreen() } label: {
                SettingsHubRow("Тексты и караоке", icon: "text.quote")
            }
            Button { waveSettings = true } label: {
                SettingsHubRow("Настроить Мою волну", icon: "slider.horizontal.3")
            }
            NavigationLink { WaveRecipesScreen(showsDone: false, onRequiresLogin: onRequiresLogin) } label: {
                SettingsHubRow("Мои волны", icon: "square.stack")
            }
            .accessibilityLabel("Мои волны")
        }
    }

    private var accountSection: some View {
        SettingsHubSection(index: "03", title: "Аккаунт") {
            if let account = model.account?.account {
                SettingsHubRow(account.displayName ?? account.login ?? "Яндекс", detail: "Яндекс · UID \(account.uid.value)",
                               icon: "person.crop.circle", arrow: false)
            } else {
                Button(action: onRequiresLogin) {
                    SettingsHubRow("Войти через Яндекс", detail: model.isDemo ? "Демонстрационный режим" : "Вход не выполнен",
                                   icon: "person.crop.circle")
                }
                .accessibilityLabel("Войти через Яндекс")
            }

            if model.account != nil || model.isDemo {
                Button(role: .destructive) { confirmLogout = true } label: {
                    SettingsHubRow(model.isDemo ? "Выйти из демо" : "Выйти из аккаунта", icon: "rectangle.portrait.and.arrow.right", arrow: false)
                }
                .accessibilityLabel(model.isDemo ? "Выйти из демо" : "Выйти из аккаунта")
            } else {
                Button { model.enterDemo(); dismiss() } label: {
                    SettingsHubRow("Открыть демо", icon: "headphones.circle")
                }
            }
        }
    }

    private var data: some View {
        SettingsHubSection(index: "04", title: "Данные") {
            NavigationLink { StorageSettingsScreen() } label: {
                SettingsHubRow("Кэш и история", icon: "internaldrive")
            }
            Button(role: .destructive) { confirmReset = true } label: {
                SettingsHubRow("Сбросить оформление", icon: "arrow.counterclockwise", arrow: false)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                VolnaType.label("VOLNA / \(version)")
            }
            if let source = URL(string: "https://github.com/MarshalX/yandex-music-api") {
                Link(destination: source) {
                    Label("Yandex Music API", systemImage: "arrow.up.right")
                        .font(.footnote.weight(.medium)).frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }
}

private struct SettingsHubSection<Content: View>: View {
    let index: String
    let title: String
    let content: Content
    init(index: String, title: String, @ViewBuilder content: () -> Content) {
        self.index = index; self.title = title; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VolnaType.label(index)
                Text(title).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
                .buttonStyle(.plain)
                .volnaPanel(radius: 18)
        }
    }
}

private struct SettingsHubRow: View {
    let title: String
    let detail: String?
    let icon: String
    let arrow: Bool
    init(_ title: String, detail: String? = nil, icon: String, arrow: Bool = true) {
        self.title = title; self.detail = detail; self.icon = icon; self.arrow = arrow
    }

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(VolnaType.metadata)
                .frame(width: 33, height: 33)
                .background(VolnaType.raisedFill, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(VolnaType.metadata)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 3)
            if arrow {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    .foregroundStyle(VolnaType.metadata).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .frame(minHeight: 50)
        .overlay(alignment: .bottom) {
            Rectangle().fill(VolnaType.hairline).frame(height: 0.6)
                .padding(.leading, 56).padding(.trailing, 12).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
    }
}

private struct SettingsPage<Content: View>: View {
    @EnvironmentObject private var preferences: AppPreferences
    let title: String
    let content: Content
    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.content = content()
    }

    var body: some View {
        Form {
            Section {
                VolnaEditorialHeader(kicker: "VOLNA / НАСТРОЙКИ", title: title, subtitle: subtitle)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 15, leading: 0, bottom: 11, trailing: 0))
            }
            content
        }
        .scrollContentBackground(.hidden)
        .background(preferences.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(preferences.accent)
    }

    private var subtitle: String? {
        switch title {
        case "Экран плеера": return "Фон, яркость и подписи полноэкранного плеера."
        case "Мини-плеер и навигация": return "Как выглядит нижняя панель и когда её видно."
        case "Воспроизведение": return "Выбери качество звука и настрой таймер сна."
        case "Тексты и караоке": return "Настрой чтение, подсветку и синхронизацию строк."
        case "Кэш и история": return "Проверь, что сохранено на этом устройстве."
        case "Мои стили": return "Сохраняй оформление и переноси его между устройствами."
        default: return nil
        }
    }
}

private struct AppearanceSettingsScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var hexDraft = ""
    @FocusState private var hexFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VolnaType.sectionGap) {
                VolnaEditorialHeader(kicker: "VOLNA / ВИЗУАЛЬНЫЙ ПУЛЬТ", title: "Студия стиля",
                                     subtitle: "Собери свой интерфейс и посмотри, как он будет выглядеть в плеере.")
                StyleLivePreview(
                    accent: preferences.accentColor(hex: AccentRGB.canonical(hexDraft) ?? preferences.settings.customAccentHex),
                    colorName: AccentRGB.canonical(hexDraft) ?? preferences.settings.customAccentHex ?? preferences.settings.accent.title
                )
                WholeRowSwitch(title: "Liquid Glass", isOn: $preferences.settings.glass)
                    .padding(.horizontal, 12).frame(minHeight: 50)
                    .volnaPanel(radius: 14)
                    .accessibilityIdentifier("glass-toggle")
                palette
                surfaces
                motion
                NavigationLink { PresetsScreen() } label: {
                    SettingsHubRow("Сохранить или поделиться стилем", detail: "Своя коллекция и перенос через JSON", icon: "square.stack.3d.up")
                        .volnaPanel(radius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Сохранить или поделиться стилем")
            }
            .pagePadding().padding(.top, 21).padding(.bottom, 32)
        }
        .background(preferences.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Оформление")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { hexDraft = preferences.settings.customAccentHex ?? "" }
    }

    private var palette: some View {
        StudioSection(index: "01", title: "Подпись интерфейса") {
            VStack(alignment: .leading, spacing: 9) {
                Text("Акцент").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 108 : 82), spacing: 7)], spacing: 7) {
                    ForEach(AppAccent.allCases, id: \.self) { accentSwatch($0) }
                }
                .accessibilityIdentifier("accent-picker")
            }
            Rectangle().fill(VolnaType.hairline).frame(height: 1).accessibilityHidden(true)
            Text("Свой цвет").font(.subheadline.weight(.semibold))
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { hexField; applyButton }
            } else {
                HStack(spacing: 8) { hexField; applyButton }
            }
            Text("Шесть символов HEX. Очень тёмные оттенки осветляются для читаемости.")
                .font(.footnote).foregroundStyle(VolnaType.metadata)
            if preferences.settings.customAccentHex != nil {
                Button("Вернуть готовый акцент") { preferences.settings.customAccentHex = nil; hexDraft = "" }
                    .buttonStyle(.plain).foregroundStyle(preferences.accent)
                    .frame(minHeight: 44, alignment: .leading)
            }
            Rectangle().fill(VolnaType.hairline).frame(height: 1).accessibilityHidden(true)
            studioMenu("Фон", value: preferences.settings.skin.title, icon: "circle.lefthalf.filled") {
                ForEach(AppSkin.allCases, id: \.self) { option in
                    Button { preferences.settings.skin = option } label: {
                        optionLabel(option.title, selected: preferences.settings.skin == option)
                    }
                }
            }
            studioMenu("Шрифт", value: preferences.settings.font.title, icon: "textformat") {
                ForEach(AppFont.allCases, id: \.self) { option in
                    Button { preferences.settings.font = option } label: {
                        optionLabel(option.title, selected: preferences.settings.font == option)
                    }
                }
            }
        }
    }

    private var surfaces: some View {
        StudioSection(index: "02", title: "Поверхности и обложки") {
            SettingsSlider(title: "Непрозрачность без стекла", value: $preferences.settings.surfaceOpacity, range: 0.04...0.35, multiplier: 100, suffix: "%")
                .disabled(preferences.settings.glass)
            SettingsSlider(title: "Скругление обложек", value: $preferences.settings.coverRadius, range: 0...28, suffix: " пт")
            Toggle("Компактные строки треков", isOn: $preferences.settings.compactRows)
                .frame(minHeight: 44)
        }
    }

    private var motion: some View {
        StudioSection(index: "03", title: "Движение") {
            Toggle("Уменьшить анимации", isOn: $preferences.settings.reduceAnimations).frame(minHeight: 44)
            Toggle("Анимация волны", isOn: $preferences.settings.animateWave).frame(minHeight: 44)
            SettingsSlider(title: "Скорость волны", value: $preferences.settings.waveSpeed, range: 0.4...2, multiplier: 100, suffix: "%")
                .disabled(!preferences.settings.animateWave || preferences.settings.reduceAnimations)
            Toggle("Тактильный отклик", isOn: $preferences.settings.haptics).frame(minHeight: 44)
        }
    }

    private var hexField: some View {
        TextField("#B491FF", text: $hexDraft)
            .font(.system(.body, design: .monospaced))
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .focused($hexFocused).submitLabel(.done).onSubmit(applyHex)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .volnaPanel(radius: 11)
            .accessibilityLabel("Цвет HEX")
            .accessibilityIdentifier("custom-accent-hex")
    }

    private var applyButton: some View {
        Button("Применить", action: applyHex)
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .disabled(AccentRGB.canonical(hexDraft) == nil)
    }

    private func accentSwatch(_ option: AppAccent) -> some View {
        let selected = preferences.settings.accent == option && preferences.settings.customAccentHex == nil
        return Button {
            var settings = preferences.settings
            settings.accent = option
            settings.customAccentHex = nil
            preferences.settings = settings
            hexDraft = ""
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Circle().fill(option.color).frame(width: 19, height: 19)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(preferences.accent) }
                }
                Text(option.title).font(.caption.weight(selected ? .semibold : .regular))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .frame(maxWidth: .infinity, minHeight: 51, alignment: .leading)
            .volnaPanel(radius: 11, emphasis: selected)
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 11).strokeBorder(preferences.accent.opacity(0.55), lineWidth: 1).allowsHitTesting(false) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func studioMenu<Options: View>(_ title: String, value: String, icon: String, @ViewBuilder options: () -> Options) -> some View {
        Menu(content: options) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(VolnaType.metadata).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 7)
                Text(value).font(.footnote).foregroundStyle(VolnaType.metadata)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold)).foregroundStyle(VolnaType.metadata).accessibilityHidden(true)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 44)
            .volnaPanel(radius: 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private func optionLabel(_ value: String, selected: Bool) -> some View {
        Label(value, systemImage: selected ? "checkmark" : "circle")
    }

    private func applyHex() {
        guard let valid = AccentRGB.canonical(hexDraft) else { return }
        preferences.settings.customAccentHex = valid
        hexDraft = valid
        hexFocused = false
    }
}

private struct StudioSection<Content: View>: View {
    let index: String
    let title: String
    let content: Content
    init(index: String, title: String, @ViewBuilder content: () -> Content) {
        self.index = index; self.title = title; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VolnaType.label(index)
                Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 11) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)
                .volnaPanel(radius: 18)
        }
    }
}

private struct StyleLivePreview: View {
    @EnvironmentObject private var preferences: AppPreferences
    let accent: Color
    let colorName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Circle().fill(accent).frame(width: 6, height: 6)
                VolnaType.label("ПРЕДПРОСМОТР")
                Spacer(minLength: 4)
                Text(preferences.settings.skin.title).font(.caption).foregroundStyle(VolnaType.metadata)
                    .multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 9) {
                StudioSignal(color: accent, mode: .bars).frame(height: 62)
                Rectangle().fill(VolnaType.hairline).frame(height: 1)
                HStack {
                    VolnaType.label("00:42")
                    Spacer()
                    VolnaType.label("03:18")
                }
            }
            .padding(13)
            .background(preferences.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(VolnaType.hairline, lineWidth: 0.75) }
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: CGFloat(preferences.settings.coverRadius))
                    .fill(VolnaType.raisedFill)
                    .overlay { StudioSignal(color: accent, mode: .line).padding(5) }
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ночная волна").font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text("VOLNA · демо").font(.caption).foregroundStyle(VolnaType.metadata)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill").font(.callout.weight(.semibold)).foregroundStyle(accent)
                    .frame(width: 38, height: 38)
                    .background(accent.opacity(0.13), in: Circle())
            }
            .padding(8)
            .volnaDeck(radius: 16)
        }
        .padding(13)
        .volnaPanel(emphasis: true)
        .fontDesign(preferences.settings.font.design)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Предпросмотр плеера: Ночная волна, фон \(preferences.settings.skin.title), шрифт \(preferences.settings.font.title)")
        .accessibilityValue(colorName)
        .accessibilityIdentifier("style-live-preview")
    }
}

private struct StudioSignal: View {
    enum Mode: Equatable { case bars, line }
    let color: Color
    let mode: Mode

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let mid = size.height / 2
            let count = mode == .bars ? 43 : 48
            let step = size.width / CGFloat(count)
            var silhouette = Path()
            for index in 0..<count {
                let t = Double(index) / Double(count - 1)
                let envelope = 0.25 + 0.75 * sin(.pi * t)
                let rhythm = sin(t * 34) * 0.56 + cos(t * 73 + 0.4) * 0.22
                let x = (CGFloat(index) + 0.5) * step
                if mode == .bars {
                    let h = max(3, size.height * CGFloat(envelope * (0.32 + abs(rhythm) * 0.62)))
                    let bar = CGRect(x: x - step * 0.27, y: mid - h / 2, width: max(1, step * 0.54), height: h)
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(color.opacity(t < 0.32 ? 0.9 : 0.27)))
                } else {
                    let point = CGPoint(x: x, y: mid + size.height * CGFloat(rhythm * envelope * 0.58))
                    if index == 0 { silhouette.move(to: point) } else { silhouette.addLine(to: point) }
                }
            }
            if mode == .line {
                context.stroke(silhouette, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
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
                HStack { Text("Кэш системы и текстов"); Spacer(); Text(size).foregroundStyle(.secondary) }
                Text("Обложки хранятся во временной памяти. Этот кэш не входит в размер на диске.")
                    .font(.footnote).foregroundStyle(VolnaType.metadata)
                Button("Очистить кэш") {
                    model.lyricsStore.clear()
                    ArtworkRepository.shared.clear()
                    URLCache.shared.removeAllCachedResponses()
                    updateSize()
                }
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
                presetButton("Чистый OLED", value: AppearanceSettings()) { preferences.reset() }
                presetButton("Ночная аврора", value: auroraPreset) { preferences.settings = auroraPreset }
                presetButton("Лаванда", value: violetPreset) { preferences.settings = violetPreset }
            }
            Section("Моя коллекция") {
                ForEach(preferences.presets) { preset in
                    presetButton(preset.name, value: preset.settings) { preferences.settings = preset.settings.normalized() }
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

    private var auroraPreset: AppearanceSettings {
        var value = AppearanceSettings()
        value.skin = .midnight; value.accent = .blue; value.playerBackground = .aurora
        return value
    }

    private var violetPreset: AppearanceSettings {
        var value = AppearanceSettings()
        value.skin = .graphite; value.accent = .violet; value.font = .rounded; value.centerLyrics = true
        return value
    }

    private func presetButton(_ title: String, value: AppearanceSettings, apply: @escaping () -> Void) -> some View {
        let active = preferences.settings == value.normalized()
        return Button(action: apply) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9).fill(value.skin.color)
                    .overlay { Circle().fill(presetAccent(value)).frame(width: 14, height: 14) }
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(VolnaType.hairline, lineWidth: 0.75) }
                    .frame(width: 37, height: 37).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("\(value.skin.title) · \(value.font.title)").font(.caption).foregroundStyle(VolnaType.metadata)
                }
                Spacer(minLength: 4)
                if active {
                    Image(systemName: "checkmark").font(.footnote.weight(.semibold))
                        .foregroundStyle(preferences.accent).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    private func presetAccent(_ value: AppearanceSettings) -> Color {
        guard let hex = value.customAccentHex, let rgb = AccentRGB(hex: hex) else { return value.accent.color }
        let visible = rgb.legible(on: value.skin.rgb)
        return Color(red: visible.red, green: visible.green, blue: visible.blue)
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
            ViewThatFits(in: .horizontal) {
                HStack { Text(title).fixedSize(); Spacer(minLength: 8); valueText }
                VStack(alignment: .leading, spacing: 3) { Text(title); valueText }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(formattedValue)
        }.padding(.vertical, 4)
    }

    private var formattedValue: String { "\(Int(value * multiplier))\(suffix)" }
    private var valueText: some View {
        Text(formattedValue).foregroundStyle(VolnaType.metadata).monospacedDigit().fixedSize()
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
