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
}
