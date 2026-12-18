import Foundation
import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class PlaybackStartupPolicyTests: XCTestCase {
    func testOneRecoveryForActiveTransientFailure() {
        var budget = PlaybackRetryBudget()
        XCTAssertFalse(budget.take(.transient, activeIntent: false))
        XCTAssertFalse(budget.hasRetried)
        XCTAssertTrue(budget.take(.network(.timedOut), activeIntent: true))
        XCTAssertTrue(budget.hasRetried)
        XCTAssertFalse(budget.take(.http(502), activeIntent: true))
    }

    func testNeverRetriesDeniedOfflineOrRateLimitedPlayback() {
        var budget = PlaybackRetryBudget()
        XCTAssertEqual(PlaybackStartupIssue.http(401), .unauthorized)
        XCTAssertEqual(PlaybackStartupIssue.http(403), .forbidden)
        XCTAssertEqual(PlaybackStartupIssue.http(429), .rateLimited)
        XCTAssertEqual(PlaybackStartupIssue.network(.notConnectedToInternet), .offline)
        for issue in [PlaybackStartupIssue.http(401), .http(403), .http(429), .network(.notConnectedToInternet), .unsupported, .device, .cancelled] {
            XCTAssertFalse(budget.take(issue, activeIntent: true))
        }
        XCTAssertFalse(budget.hasRetried)
    }
}
