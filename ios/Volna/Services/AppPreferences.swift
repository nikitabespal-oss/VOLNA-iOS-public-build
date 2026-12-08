import SwiftUI

enum AppAccent: String, Codable, CaseIterable {
    case white, mint, blue, violet, rose, orange
    var title: String { switch self { case .white: return "Белый"; case .mint: return "Мята"; case .blue: return "Синий"; case .violet: return "Фиолетовый"; case .rose: return "Розовый"; case .orange: return "Оранжевый" } }
    var color: Color { switch self { case .white: return .white; case .mint: return Color(red: 0.4, green: 0.94, blue: 0.76); case .blue: return Color(red: 0.35, green: 0.65, blue: 1); case .violet: return Color(red: 0.7, green: 0.55, blue: 1); case .rose: return Color(red: 1, green: 0.48, blue: 0.65); case .orange: return Color(red: 1, green: 0.65, blue: 0.3) } }
}
enum AppSkin: String, Codable, CaseIterable {
    case oled, graphite, midnight
    var title: String { switch self { case .oled: return "OLED"; case .graphite: return "Графит"; case .midnight: return "Ночная" } }
    var color: Color { switch self { case .oled: return .black; case .graphite: return Color(white: 0.065); case .midnight: return Color(red: 0.025, green: 0.035, blue: 0.08) } }
}
enum PlayerBackground: String, Codable, CaseIterable {
    case cover, aurora, plain
    var title: String { switch self { case .cover: return "Обложка"; case .aurora: return "Аврора"; case .plain: return "Однотонный" } }
}
enum CoverShape: String, Codable, CaseIterable {
    case square, rounded, circle
    var title: String { switch self { case .square: return "Квадрат"; case .rounded: return "Скруглённая"; case .circle: return "Круглая" } }
    var radius: CGFloat { switch self { case .square: return 5; case .rounded: return 13; case .circle: return 30 } }
}
enum AppFont: String, Codable, CaseIterable {
    case system, rounded, mono
    var title: String { switch self { case .system: return "Системный"; case .rounded: return "Скруглённый"; case .mono: return "Моноширинный" } }
    var design: Font.Design { switch self { case .system: return .default; case .rounded: return .rounded; case .mono: return .monospaced } }
}
enum AudioQuality: String, Codable, CaseIterable {
    case standard, high
    var title: String { self == .standard ? "Стандартное" : "Лучшее доступное" }
    var apiValue: String { self == .standard ? "nq" : "hq" }
}
struct AppearanceSettings: Codable, Equatable {
    var accent = AppAccent.white
    var skin = AppSkin.oled
    var font = AppFont.system
    var glass = true
    var surfaceOpacity = 0.12
    var coverRadius = 8.0
    var compactRows = false
    var compactNavigation = false
    var hideNavigationOnScroll = true
    var miniShape = CoverShape.square
    var miniProgress = true
    var playerBackground = PlayerBackground.cover
    var backgroundIntensity = 0.65
    var centerPlayerTitle = true
    var animateWave = true
    var waveSpeed = 1.0
    var reduceAnimations = false
    var haptics = true
    var lyricsSize = 30.0
    var centerLyrics = false
    var blurInactiveLyrics = true
    var wordKaraoke = true
    var lyricsFollow = true
    var preloadLyrics = true
    var storeLyrics = true
    var audioQuality = AudioQuality.standard
    var autoAdvance = true
    func normalized() -> Self {
        var result = self
        result.surfaceOpacity = surfaceOpacity.isFinite ? min(0.35, max(0.04, surfaceOpacity)) : 0.12
        result.coverRadius = coverRadius.isFinite ? min(28, max(0, coverRadius)) : 8
        result.backgroundIntensity = backgroundIntensity.isFinite ? min(0.9, max(0.1, backgroundIntensity)) : 0.65
        result.waveSpeed = waveSpeed.isFinite ? min(2, max(0.4, waveSpeed)) : 1
        result.lyricsSize = lyricsSize.isFinite ? min(44, max(20, lyricsSize)) : 30
        return result
    }
}
struct AppearancePreset: Codable, Identifiable {
    var id = UUID()
    let name: String
    let settings: AppearanceSettings
}
@MainActor final class AppPreferences: ObservableObject {
    @Published var settings: AppearanceSettings { didSet { save() } }
    @Published private(set) var presets: [AppearancePreset]
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: "appearanceSettings").flatMap { try? JSONDecoder().decode(AppearanceSettings.self, from: $0) }?.normalized() ?? AppearanceSettings()
        presets = defaults.data(forKey: "appearancePresets").flatMap { try? JSONDecoder().decode([AppearancePreset].self, from: $0) } ?? []
    }
    var accent: Color { settings.accent.color }
    var background: Color { settings.skin.color }
    func reset() { settings = AppearanceSettings() }
    func addPreset(_ name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty else { return }
        presets.append(AppearancePreset(name: trimmed, settings: settings.normalized()))
        persistPresets()
    }
    func removePreset(_ id: UUID) { presets.removeAll { $0.id == id }; persistPresets() }
    func importPreset(_ data: Data) throws {
        guard data.count < 128_000 else { throw MusicError.invalidResponse }
        settings = try JSONDecoder().decode(AppearanceSettings.self, from: data).normalized()
    }
    func exportPreset() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(settings.normalized())
    }
    private func save() { if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: "appearanceSettings") } }
    private func persistPresets() { if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: "appearancePresets") } }
}
