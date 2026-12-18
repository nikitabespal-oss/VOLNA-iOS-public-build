import SwiftUI

extension HomeSection {
    var title: String {
        switch self {
        case .wave: return "Моя волна"
        case .recipes: return "Мои волны"
        case .recent: return "Недавнее"
        case .recommendations: return "Рекомендации"
        case .likes: return "На повторе"
        }
    }

    var symbol: String {
        switch self {
        case .wave: return "waveform"
        case .recipes: return "square.stack"
        case .recent: return "clock"
        case .recommendations: return "sparkles"
        case .likes: return "heart"
        }
    }
}

struct HomeLayoutScreen: View {
    @EnvironmentObject private var preferences: AppPreferences
    @State private var draft = HomeLayout()
    @State private var initialized = false

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "rectangle.3.group").font(.title2).foregroundStyle(preferences.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Твоя главная").font(.title3.bold())
                        Text("Перетащи разделы за ручку или скрой ненужные. Шапка и доступ ко входу остаются на месте.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 7)
            }
            Section {
                ForEach(draft.order) { section in
                    row(section)
                }.onMove { offsets, target in
                    draft.move(from: offsets, to: target)
                }
            } header: {
                Text("Разделы")
            } footer: {
                Text("Хотя бы один раздел остаётся видимым.")
            }
            Section {
                Button("Вернуть исходный порядок") { draft = HomeLayout() }
                    .disabled(draft == HomeLayout())
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden).background(preferences.background)
        .navigationTitle("Конструктор главной").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !initialized { draft = preferences.homeLayout; initialized = true }
        }
        .onChange(of: draft) { _, value in
            if initialized, value != preferences.homeLayout { preferences.homeLayout = value }
        }
    }

    private func row(_ section: HomeSection) -> some View {
        let visible = !draft.hidden.contains(section)
        return Toggle(isOn: Binding(
            get: { !draft.hidden.contains(section) },
            set: { draft.setVisible($0, for: section) }
        )) {
            Label(section.title, systemImage: section.symbol)
                .foregroundStyle(visible ? Color.primary : Color.secondary)
        }
        .accessibilityIdentifier("home-section-\(section.rawValue)")
        .accessibilityAction(named: Text("Переместить выше")) { draft.nudge(section, by: -1) }
        .accessibilityAction(named: Text("Переместить ниже")) { draft.nudge(section, by: 1) }
    }
}

extension WaveRecipe {
    var detail: String {
        let genreCount = preferences.genres.count
        let settingCount = preferences.settings.count
        if genreCount == 0 && settingCount == 0 { return "Без дополнительных фильтров" }
        return "Жанры: \(genreCount) · Фильтры: \(settingCount)"
    }
}

struct WaveRecipesScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss
    let showsDone: Bool
    let onRequiresLogin: () -> Void
    @State private var editor = false
    @State private var name = ""
    @State private var renameTarget: WaveRecipe?
    @State private var deleteTarget: WaveRecipe?
    @State private var naming = false
    @State private var deleting = false
    @State private var notice: String?

    init(showsDone: Bool = true, onRequiresLogin: @escaping () -> Void) {
        self.showsDone = showsDone
        self.onRequiresLogin = onRequiresLogin
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Свой звук в один тап").font(.title3.bold())
                    Text("Сохрани разные наборы жанров и фильтров. «Применить» не прерывает музыку, кнопка ▶ сразу запускает новую волну.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
            }
            Section("Сохранённые волны") {
                if model.waveRecipes.isEmpty {
                    Text("Пока пусто. Собери свою первую волну из знакомых настроек.").foregroundStyle(.secondary)
                }
                ForEach(model.waveRecipes) { recipe in recipeRow(recipe) }
            }
            Section {
                Button { editor = true } label: { Label("Собрать новую волну", systemImage: "plus.circle") }
                    .disabled(model.waveRecipes.count >= WaveRecipeBook.maxCount)
                    .accessibilityIdentifier("wave-recipe-new")
                Button {
                    renameTarget = nil; name = ""; naming = true
                } label: { Label("Сохранить текущие фильтры", systemImage: "bookmark") }
                    .disabled(model.waveRecipes.count >= WaveRecipeBook.maxCount)
            }
            if let notice {
                Section { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .scrollContentBackground(.hidden).background(preferences.background)
        .navigationTitle("Мои волны").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone { ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } } }
        }
        .sheet(isPresented: $editor) {
            WaveSettingsScreen(createRecipeOnly: true).presentationDragIndicator(.visible)
        }
        .alert(renameTarget == nil ? "Название волны" : "Переименовать волну", isPresented: $naming) {
            TextField("Например, Ночной фонк", text: $name)
                .accessibilityIdentifier("wave-recipe-name")
            Button("Сохранить") {
                let success = if let recipe = renameTarget {
                    model.renameWaveRecipe(recipe.id, to: name)
                } else {
                    model.saveWaveRecipe(name, preferences: model.wavePreferences)
                }
                notice = success ? nil : "Нужно уникальное название от 1 до \(WaveRecipeBook.maxNameLength) символов."
            }
            Button("Отмена", role: .cancel) { }
        }
        .alert("Удалить сохранённую волну?", isPresented: $deleting, presenting: deleteTarget) { recipe in
            Button("Удалить", role: .destructive) { model.removeWaveRecipe(recipe.id); notice = nil }
            Button("Отмена", role: .cancel) { }
        } message: { recipe in
            Text("«\(recipe.name)» исчезнет из списка. Текущая музыка не изменится.")
        }
    }

    private func recipeRow(_ recipe: WaveRecipe) -> some View {
        let selected = model.waveCatalog.valid(recipe.preferences) == model.wavePreferences
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 7) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(recipe.name).font(.headline)
                    Text(recipe.detail).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    if model.account == nil, !model.isDemo {
                        model.useWaveRecipe(recipe)
                        onRequiresLogin()
                    } else {
                        model.useWaveRecipe(recipe, start: true)
                        if showsDone { dismiss() }
                    }
                } label: {
                    Image(systemName: "play.fill").font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(preferences.accent.opacity(0.13), in: Circle())
                }.buttonStyle(.borderless).accessibilityLabel("Запустить \(recipe.name)")
                Menu {
                    Button { renameTarget = recipe; name = recipe.name; naming = true } label: {
                        Label("Переименовать", systemImage: "pencil")
                    }
                    Button(role: .destructive) { deleteTarget = recipe; deleting = true } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 40, height: 44)
                }.accessibilityLabel("Действия для \(recipe.name)")
            }
            Button {
                model.useWaveRecipe(recipe)
                notice = "«\(recipe.name)»: фильтры сохранены для следующего запуска."
            } label: {
                Label(selected ? "Фильтры выбраны" : "Применить", systemImage: selected ? "checkmark.circle.fill" : "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 34)
            }.buttonStyle(.borderless).disabled(selected)
        }.padding(.vertical, 4)
    }
}
