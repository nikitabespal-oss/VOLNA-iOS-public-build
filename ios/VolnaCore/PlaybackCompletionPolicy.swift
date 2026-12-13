import Foundation

public enum PlaybackCompletionPolicy {
    public enum Result: Equatable { case complete, preview, truncated }
    public static func result(expected: Double, actual: Double, preview: Bool) -> Result {
        if preview { return .preview }
        guard actual.isFinite, actual > 0 else { return .truncated }
        guard expected.isFinite, expected > 0 else { return .complete }
        // Allow encoder padding and small differences between editions, not a 30s clip of a 3min song.
        return expected - actual > max(8, expected * 0.1) ? .truncated : .complete
    }
}
