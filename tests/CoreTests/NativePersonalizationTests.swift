import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class NativePersonalizationTests: XCTestCase {
    func testHomeLayoutPreservesKnownOrderAndAddsNewSections() throws {
        let older = Data(#"{"order":["likes","renamed-by-future-app","wave","wave"],"hidden":["recent","other"]}"#.utf8)
        let layout = try JSONDecoder().decode(HomeLayout.self, from: older)
        XCTAssertEqual(layout.order, [.likes, .wave, .recipes, .recent, .recommendations])
        XCTAssertEqual(layout.visible, [.likes, .wave, .recipes, .recommendations])
        XCTAssertEqual(try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout)), layout)
    }

    func testHomeReorderAndLastVisibleSectionGuard() {
        var layout = HomeLayout()
        layout.move(from: IndexSet([0, 1]), to: 5)
        XCTAssertEqual(layout.order, [.recent, .recommendations, .likes, .wave, .recipes])
        layout.nudge(.recipes, by: -1)
        XCTAssertEqual(layout.order, [.recent, .recommendations, .likes, .recipes, .wave])
        for section in HomeSection.allCases { layout.setVisible(false, for: section) }
        XCTAssertEqual(layout.visible.count, 1)
        let prior = layout
        layout.setVisible(false, for: layout.visible[0])
        XCTAssertEqual(layout, prior)
        layout.move(from: IndexSet(integer: 52), to: 1)
        XCTAssertEqual(layout, prior)
        XCTAssertEqual(HomeLayout(hidden: Set(HomeSection.allCases)).visible, [.wave])
    }

    func testAccentNormalizesInputAndPreservesReadableColors() throws {
        XCTAssertEqual(AccentRGB.canonical(" #b491ff \n"), "#B491FF")
        XCTAssertEqual(AccentRGB.canonical("aabB01"), "#AABB01")
        for value in ["#ABC", "#000000FF", "##000000", "GG0000", "＋00000", "", "000 00"] {
            XCTAssertNil(AccentRGB.canonical(value))
        }
        let background = try XCTUnwrap(AccentRGB(hex: "#111111"))
        let light = try XCTUnwrap(AccentRGB(hex: "#B491FF"))
        XCTAssertEqual(light.legible(on: background), light)
        let dark = try XCTUnwrap(AccentRGB(hex: "#1C042B"))
        let legible = dark.legible(on: background)
        XCTAssertGreaterThanOrEqual(legible.contrast(with: background), 4.5)
        XCTAssertLessThan(legible.contrast(with: background), 4.501)
        XCTAssertGreaterThan(legible.blue, legible.red)
    }

    func testRecipesDoNotReplaceActiveFiltersAndPersistIndependently() throws {
        let suite = "volna-native-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let active = WavePreferences(genres: ["genre:breaks"])
        let draft = WavePreferences(genres: ["genre:phonk"], settings: ["language": "language:russian"])
        active.save(defaults: defaults)
        var home = HomeLayout()
        home.setVisible(false, for: .likes)
        home.save(defaults: defaults)
        var book = WaveRecipeBook()
        XCTAssertTrue(book.add("  Ночной фонк ", preferences: draft))
        XCTAssertFalse(book.add("ночной фонк", preferences: active))
        XCTAssertFalse(book.add("   ", preferences: active))
        XCTAssertFalse(book.add(String(repeating: "а", count: WaveRecipeBook.maxNameLength + 1), preferences: active))
        let id = try XCTUnwrap(book.recipes.first?.id)
        XCTAssertTrue(book.rename(id, to: "После полуночи"))
        book.save(defaults: defaults)
        XCTAssertEqual(WaveRecipeBook.load(defaults: defaults).recipes.first?.name, "После полуночи")
        XCTAssertEqual(WaveRecipeBook.load(defaults: defaults).recipes.first?.preferences, draft)
        XCTAssertEqual(WavePreferences.load(defaults: defaults), active)
        XCTAssertEqual(HomeLayout.load(defaults: defaults), home)
        book.remove(id)
        book.save(defaults: defaults)
        XCTAssertTrue(WaveRecipeBook.load(defaults: defaults).recipes.isEmpty)
        XCTAssertEqual(WavePreferences.load(defaults: defaults), active)
    }

    func testWaveRecipeOnlyUsesOptionsActuallyAvailableWhenCatalogLoaded() {
        let draft = WavePreferences(genres: ["genre:phonk", "genre:retired"], settings: ["language": "language:russian", "moodEnergy": "moodEnergy:removed"])
        XCTAssertEqual(draft.restricted(availableGenres: nil, availableSettings: nil), draft)
        let validated = draft.restricted(availableGenres: ["genre:phonk"], availableSettings: ["language": ["language:russian"]])
        XCTAssertEqual(validated.seeds, ["user:onyourwave", "genre:phonk", "language:russian"])
        XCTAssertEqual(draft.genres.count, 2)
        XCTAssertEqual(WavePreferences(genres: ["user:onyourwave"]).seeds, ["user:onyourwave"])
    }
}
