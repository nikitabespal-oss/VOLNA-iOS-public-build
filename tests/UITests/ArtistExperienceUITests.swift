import XCTest

final class ArtistExperienceUITests: XCTestCase {
    func testDemoArtistCardsOpenArtistAndFilterTheFullDiscography() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--screen", "search", "--reset-settings"]
        app.launch()

        let search = app.textFields["search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Орбита")
        search.typeText("\n")
        let artist = app.descendants(matching: .any)["artist-card-demo-orbit"].firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 10))
        artist.tap()

        XCTAssertTrue(app.staticTexts["artist-name-demo-orbit"].waitForExistence(timeout: 8))
        let allReleases = app.descendants(matching: .any)["artist-all-releases"].firstMatch
        let latest = app.descendants(matching: .any)["artist-featured-release"].firstMatch
        if !latest.isHittable { app.swipeUp() }
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        for _ in 0..<4 where !allReleases.isHittable { app.swipeUp() }
        XCTAssertTrue(allReleases.isHittable)
        allReleases.tap()
        XCTAssertTrue(app.navigationBars["Дискография"].waitForExistence(timeout: 8))

        let sorting = app.descendants(matching: .any)["artist-release-sort"].firstMatch
        XCTAssertTrue(sorting.waitForExistence(timeout: 5))
        sorting.tap()
        let byTitle = app.buttons["По названию"].firstMatch
        XCTAssertTrue(byTitle.waitForExistence(timeout: 5))
        byTitle.tap()

        let filter = app.buttons["Синглы"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        let single = app.descendants(matching: .any)["artist-release-demo-release-medlenno"].firstMatch
        XCTAssertTrue(single.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["artist-release-demo-release-horizon"].firstMatch.exists)

        app.buttons["Все"].firstMatch.tap()
        let releaseSearch = app.textFields["artist-release-search"]
        releaseSearch.tap()
        releaseSearch.typeText("в окнах")
        releaseSearch.typeText("\n")
        let ep = app.descendants(matching: .any)["artist-release-demo-release-light"].firstMatch
        XCTAssertTrue(ep.waitForExistence(timeout: 5))
        ep.tap()
        XCTAssertTrue(app.staticTexts["Свет в окнах"].firstMatch.waitForExistence(timeout: 8))
    }
}
