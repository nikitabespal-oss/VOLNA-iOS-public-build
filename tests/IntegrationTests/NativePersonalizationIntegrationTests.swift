import XCTest
@testable import Volna

@MainActor final class NativePersonalizationIntegrationTests: XCTestCase {
    func testStyleJSONFromBeforeHEXAndHomeChangesIsStillAccepted() throws {
        let suite = "volna-style-legacy-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        var legacy = AppearanceSettings()
        legacy.skin = .midnight; legacy.accent = .blue
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "customAccentHex")
        try preferences.importPreset(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(preferences.settings.skin, .midnight)
        XCTAssertEqual(preferences.settings.accent, .blue)
        XCTAssertNil(preferences.settings.customAccentHex)

        preferences.settings.customAccentHex = " #ab01dC "
        preferences.homeLayout.setVisible(false, for: .likes)
        XCTAssertTrue(preferences.addPreset("Свой цвет"))
        let exported = try JSONDecoder().decode(AppearanceSettings.self, from: preferences.exportPreset())
        XCTAssertEqual(exported.customAccentHex, "#AB01DC")
        let restored = AppPreferences(defaults: defaults)
        XCTAssertEqual(restored.presets.first?.settings.customAccentHex, "#AB01DC")
        XCTAssertTrue(restored.homeLayout.hidden.contains(.likes))
        restored.reset()
        XCTAssertTrue(restored.homeLayout.hidden.contains(.likes))
        XCTAssertEqual(AppSkin.allCases, [.oled, .graphite, .midnight])
    }

    func testApplyingAndDeletingRecipeDoNotRestartCurrentPlayback() throws {
        let suite = "volna-recipe-application-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(preferences: AppPreferences(defaults: defaults), waveDefaults: defaults)
        model.enterDemo()
        defer { model.signOut() }
        XCTAssertGreaterThan(Demo.tracks.count, 1)
        model.play(Demo.tracks, at: 1)
        let selected = try XCTUnwrap(model.playback.track?.id)
        let filtered = WavePreferences(genres: ["genre:phonk"], settings: [:])
        XCTAssertTrue(model.saveWaveRecipe("Фонк", preferences: filtered))
        let recipe = try XCTUnwrap(model.waveRecipes.first)
        model.useWaveRecipe(recipe)
        XCTAssertEqual(model.playback.track?.id, selected)
        XCTAssertEqual(model.wavePreferences, filtered)
        model.removeWaveRecipe(recipe.id)
        XCTAssertEqual(model.playback.track?.id, selected)
        XCTAssertEqual(WavePreferences.load(defaults: defaults), filtered)
        XCTAssertTrue(WaveRecipeBook.load(defaults: defaults).recipes.isEmpty)
    }
}
