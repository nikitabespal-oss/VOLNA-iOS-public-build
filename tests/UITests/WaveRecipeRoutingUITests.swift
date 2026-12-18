import XCTest

final class WaveRecipeRoutingUITests: XCTestCase {
    func testSignedOutRecipeFromSettingsDismissesBeforeShowingLogin() {
        let app = XCUIApplication()
        let recipe = "UI Wave " + String(UUID().uuidString.prefix(8))
        app.launchArguments = ["--demo", "--reset-settings"]
        app.launch()

        let settings = app.buttons["open-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let recipes = app.buttons["Мои волны"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 5))
        recipes.tap()
        let saveCurrent = app.buttons["Сохранить текущие фильтры"]
        XCTAssertTrue(saveCurrent.waitForExistence(timeout: 5))
        saveCurrent.tap()
        let naming = app.alerts["Название волны"]
        let name = naming.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(recipe)
        naming.buttons["Сохранить"].tap()
        let start = app.buttons["Запустить \(recipe)"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        let library = app.navigationBars["Мои волны"]
        library.buttons.element(boundBy: 0).tap()
        let exitDemo = app.buttons["Выйти из демо"]
        if !exitDemo.isHittable { app.swipeUp() }
        XCTAssertTrue(exitDemo.waitForExistence(timeout: 5))
        exitDemo.tap()
        app.buttons["Выйти"].firstMatch.tap()

        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        recipes.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        // Opening the login screen is the whole test: we do not initiate an external sign-in.
        XCTAssertTrue(app.navigationBars["Вход"].waitForExistence(timeout: 8))
        XCTAssertFalse(library.exists)
        XCTAssertTrue(app.buttons["Войти через Яндекс"].exists)
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }
}
