import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class InteractionPolicyTests: XCTestCase {
    func testSwipesSwitchOnlyWithClearHorizontalIntent() {
        XCTAssertEqual(TrackSwipe.intent(horizontal: -90, vertical: 8), .next)
        XCTAssertEqual(TrackSwipe.intent(horizontal: 90, vertical: 8), .previous)
        XCTAssertNil(TrackSwipe.intent(horizontal: 5, vertical: -150))
        XCTAssertNil(TrackSwipe.intent(horizontal: 30, vertical: 0))
        XCTAssertNil(TrackSwipe.intent(horizontal: 60, vertical: 70))
    }
    func testDockHidesOnDownwardContentScrollAndReturnsOnReverse() {
        var policy = DockScrollPolicy()
        policy.drag(translation: -8, contentOffset: 8)
        XCTAssertFalse(policy.hidden)
        policy.drag(translation: -28, contentOffset: 28)
        XCTAssertTrue(policy.hidden)
        policy.drag(translation: -10, contentOffset: 10)
        XCTAssertFalse(policy.hidden)
    }
    func testBouncesAndShortDragsDoNotHideDock() {
        var policy = DockScrollPolicy()
        policy.drag(translation: 30, contentOffset: 0)
        XCTAssertFalse(policy.hidden)
        policy.endDrag()
        policy.drag(translation: -5, contentOffset: 4)
        XCTAssertFalse(policy.hidden)
        policy.reset()
        XCTAssertFalse(policy.hidden)
    }
    func testViewportResizeAndShowingDockPreserveScrollDirection() {
        var policy = DockScrollPolicy()
        policy.drag(translation: -80, contentOffset: 80)
        XCTAssertTrue(policy.hidden)
        policy.rebase(translation: -40) // Viewport enlarged after the dock collapsed.
        XCTAssertTrue(policy.hidden)
        policy.show()
        policy.drag(translation: -30, contentOffset: 30)
        XCTAssertFalse(policy.hidden, "Reverse scrolling must not be interpreted as a fresh upward finger drag")
    }
    func testShakeRequiresTwoPeaksAndIgnoresCooldownAndOrdinaryMovement() {
        var detector = ShakeDetector()
        XCTAssertFalse(detector.sample(magnitude: 1.1, time: 0))
        XCTAssertFalse(detector.sample(magnitude: 2.8, time: 0.1))
        XCTAssertFalse(detector.sample(magnitude: 3.1, time: 0.2), "One sustained peak is not a shake")
        XCTAssertFalse(detector.sample(magnitude: 1.0, time: 0.3))
        XCTAssertTrue(detector.sample(magnitude: 2.7, time: 0.5))
        XCTAssertFalse(detector.sample(magnitude: 1.0, time: 0.6))
        XCTAssertFalse(detector.sample(magnitude: 3.0, time: 0.8), "Do not refresh repeatedly during the same movement")
        XCTAssertFalse(detector.sample(magnitude: 1.0, time: 4.0))
        XCTAssertFalse(detector.sample(magnitude: 3.0, time: 4.1))
        XCTAssertFalse(detector.sample(magnitude: 1.0, time: 4.2))
        XCTAssertTrue(detector.sample(magnitude: 3.0, time: 4.4))
    }
    func testPreviewAndTruncatedAudioAreNotCompletedSongs() {
        XCTAssertEqual(PlaybackCompletionPolicy.result(expected: 180, actual: 30, preview: true), .preview)
        XCTAssertEqual(PlaybackCompletionPolicy.result(expected: 180, actual: 30, preview: false), .truncated)
        XCTAssertEqual(PlaybackCompletionPolicy.result(expected: 180, actual: 179, preview: false), .complete)
        XCTAssertEqual(PlaybackCompletionPolicy.result(expected: 180, actual: .nan, preview: false), .truncated)
        XCTAssertEqual(PlaybackCompletionPolicy.result(expected: 0, actual: 90, preview: false), .complete)
    }

}
