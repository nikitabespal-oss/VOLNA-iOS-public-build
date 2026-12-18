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
        XCTAssertNil(budget.take(.transient, activeIntent: false))
        XCTAssertFalse(budget.hasRetried)
        XCTAssertEqual(budget.take(.network(.timedOut), activeIntent: true), .refresh)
        XCTAssertTrue(budget.hasRetried)
        XCTAssertNil(budget.take(.http(502), activeIntent: true))
    }

    func testNeverRetriesDeniedOfflineOrRateLimitedPlayback() {
        var budget = PlaybackRetryBudget()
        XCTAssertEqual(PlaybackStartupIssue.http(401), .unauthorized)
        XCTAssertEqual(PlaybackStartupIssue.http(403), .forbidden)
        XCTAssertEqual(PlaybackStartupIssue.http(429), .rateLimited)
        XCTAssertEqual(PlaybackStartupIssue.network(.notConnectedToInternet), .offline)
        for issue in [PlaybackStartupIssue.http(401), .http(403), .http(429), .network(.notConnectedToInternet), .unsupported, .device, .cancelled] {
            XCTAssertNil(budget.take(issue, activeIntent: true, alternateAvailable: true))
        }
        XCTAssertFalse(budget.hasRetried)
    }

    func testDecoderFailureUsesABoundedDistinctFormatButMetadataDoesNot() {
        var budget = PlaybackRetryBudget()
        XCTAssertNil(budget.take(.invalidDescriptor, activeIntent: true, alternateAvailable: true))
        XCTAssertNil(budget.take(.unsupported, activeIntent: true, alternateAvailable: false))
        XCTAssertEqual(budget.take(.unsupported, activeIntent: true, alternateAvailable: true), .alternativeFormat)
        XCTAssertNil(budget.take(.transient, activeIntent: true, alternateAvailable: true))
        XCTAssertNil(budget.take(.unsupported, activeIntent: true, alternateAvailable: true))
    }

    func testFormatAndSourceMustBothChangeAndAlternateNeverUsesTemporaryDecrypt() {
        let failed = PlaybackStreamIdentity(format: .aacMP4, transport: .direct, fingerprint: "source-a")
        XCTAssertEqual(failed.format.alternatives, [.mp3, .aac])
        XCTAssertFalse(PlaybackStreamIdentity(format: .aacMP4, transport: .catalog, fingerprint: "source-b").isAlternative(to: failed))
        XCTAssertFalse(PlaybackStreamIdentity(format: .mp3, transport: .catalog, fingerprint: "source-a").isAlternative(to: failed))
        XCTAssertFalse(PlaybackStreamIdentity(format: .mp3, transport: .existingTemporary, fingerprint: "source-b").isAlternative(to: failed))
        XCTAssertTrue(PlaybackStreamIdentity(format: .mp3, transport: .direct, fingerprint: "source-b").isAlternative(to: failed))
    }
}
