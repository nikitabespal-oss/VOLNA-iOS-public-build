import XCTest

final class SettingsStudioUITests: XCTestCase {
    func testDemoStyleStudioPreviewUpdatesAndReturnsToSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--reset-settings", "--screen", "settings"]
        app.launch()

        let entry = app.buttons["style-studio-entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        let preview = app.descendants(matching: .any)["style-live-preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.value as? String, "Белый")

        let mint = app.buttons["Мята"]
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<4 where !mint.isHittable { scroll.swipeUp() }
        XCTAssertTrue(mint.isHittable)
        mint.tap()
        scroll.swipeDown()
        XCTAssertEqual(XCTWaiter.wait(for: [
            XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Мята"), object: preview)
        ], timeout: 5), .completed)

        app.navigationBars["Оформление"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }
}
