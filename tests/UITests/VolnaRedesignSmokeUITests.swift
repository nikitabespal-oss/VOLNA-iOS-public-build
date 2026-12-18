import XCTest

final class VolnaRedesignSmokeUITests: XCTestCase {
    // One offline launch; navigation alone must neither replace nor start the queue.
    func testLibraryOpensCurrentQueueWithoutStartingThePausedDemo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--screen", "library", "--mini", "--reset-settings"]
        app.launch()

        let mini = app.buttons["mini-player-open"]
        let play = app.buttons["mini-player-play"]
        XCTAssertTrue(mini.waitForExistence(timeout: 8))
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(mini.label.contains("Лунный свет"), "Expected the first offline fixture")
        XCTAssertEqual(play.label, "Воспроизвести")
        let initialTrack = mini.label

        let queue = app.descendants(matching: .any)["library-queue"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        if !queue.isHittable { app.scrollViews["music-scroll"].firstMatch.swipeUp() }
        XCTAssertTrue(queue.isHittable)
        queue.tap()

        XCTAssertTrue(app.navigationBars["Очередь"].waitForExistence(timeout: 5))
        let current = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Лунный свет")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(mini.exists)
        XCTAssertEqual(mini.label, initialTrack)
        XCTAssertEqual(play.label, "Воспроизвести", "Opening the queue should leave playback paused")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "VOLNA-Queue-Demo-Paused"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
