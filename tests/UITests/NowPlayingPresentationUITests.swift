import XCTest

final class NowPlayingPresentationUITests: XCTestCase {
    func testDemoPlayerKeepsTransportQueueAndLyricsInReach() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--screen", "player", "--reset-settings"]
        app.launch()

        let title = app.staticTexts["player-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let cover = app.descendants(matching: .any)["player-artwork"].firstMatch
        XCTAssertTrue(cover.exists)
        let progress = app.descendants(matching: .any)["now-playing-time-rail"].firstMatch
        XCTAssertTrue(progress.exists)
        XCTAssertTrue((progress.value as? String ?? "").contains(" из "))
        XCTAssertTrue(app.buttons["player-play"].exists)

        let queue = app.buttons["now-playing-queue"]
        if !queue.isHittable { app.swipeUp() }
        XCTAssertTrue(queue.isHittable)
        queue.tap()
        let queueBar = app.navigationBars["Очередь"]
        XCTAssertTrue(queueBar.waitForExistence(timeout: 6))
        queueBar.buttons["Готово"].tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: queueBar)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
        XCTAssertTrue(title.waitForExistence(timeout: 5))

        let lyrics = app.buttons["open-lyrics"]
        if !lyrics.isHittable { app.swipeUp() }
        XCTAssertTrue(lyrics.isHittable)
        lyrics.tap()
        XCTAssertTrue(app.navigationBars["Текст и караоке"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["ТЕКСТ ТРЕКА"].exists)
        XCTAssertTrue(app.staticTexts["Караоке · по словам"].waitForExistence(timeout: 5))
    }
}
