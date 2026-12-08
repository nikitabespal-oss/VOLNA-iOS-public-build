import XCTest

final class VolnaUITests: XCTestCase {
    func testDemoNavigatesToPlayerAndKaraoke() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let track = app.buttons["track-row-demo-1"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts.firstMatch.exists, "Demo must not access the account Keychain or show a login error")
        track.tap()
        let mini = app.buttons["mini-player-open"]
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        mini.tap()
        XCTAssertTrue(app.staticTexts["player-title"].waitForExistence(timeout: 15))
        let artwork = app.descendants(matching: .any)["player-artwork"].firstMatch
        XCTAssertTrue(artwork.waitForExistence(timeout: 5))
        artwork.swipeLeft()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "После дождя"), object: app.staticTexts["player-title"])], timeout: 5), .completed)
        artwork.swipeRight()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Лунный свет"), object: app.staticTexts["player-title"])], timeout: 5), .completed)
        let lyricsButton = app.buttons["open-lyrics"]
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 5))
        lyricsButton.tap()
        XCTAssertTrue(app.navigationBars["Текст и караоке"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Караоке · по словам"].waitForExistence(timeout: 5))
    }
    func testSearchAcceptsRussianQueryInDemo() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--screen", "search"]
        app.launch()
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Лунный")
        XCTAssertTrue(app.staticTexts["Лунный свет"].waitForExistence(timeout: 10))
    }
    func testBottomNavigationHidesOnScrollAndMiniPlayerRemains() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--mini"]
        app.launch()
        let navigation = app.descendants(matching: .any)["bottom-navigation"].firstMatch
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        let scroll = app.scrollViews["music-scroll"].firstMatch
        let mini = app.buttons["mini-player-open"]
        XCTAssertLessThanOrEqual(scroll.frame.maxY, mini.frame.minY, "Music viewport must end above the mini-player")
        XCTAssertLessThanOrEqual(mini.frame.maxY, navigation.frame.minY, "The mini-player must not cover the navigation")
        scroll.swipeUp()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: navigation)], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["mini-player-open"].exists)
        scroll.swipeDown()
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(scroll.frame.maxY, mini.frame.minY)
    }
    func testMiniPlayerSwipesDoNotOpenPlayerAndKeepPauseState() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--mini"]
        app.launch()
        let mini = app.buttons["mini-player-open"]
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        mini.swipeLeft()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "После дождя"), object: mini)], timeout: 5), .completed)
        XCTAssertFalse(app.staticTexts["player-title"].exists)
        XCTAssertEqual(app.buttons["mini-player-play"].label, "Воспроизвести")
        mini.swipeRight()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Лунный свет"), object: mini)], timeout: 5), .completed)
    }
}
