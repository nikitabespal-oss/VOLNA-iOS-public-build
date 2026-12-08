import Foundation

public struct ShakeDetector {
    private var armed = true
    private var firstPeak: Double?
    private var lastShake = -Double.infinity
    public init() {}
    public mutating func sample(magnitude: Double, time: Double) -> Bool {
        guard magnitude.isFinite, time.isFinite else { return false }
        if magnitude < 1.6 { armed = true; return false }
        guard magnitude > 2.4, armed, time - lastShake >= 3 else { return false }
        armed = false
        if let previous = firstPeak, time - previous < 0.8, time > previous {
            firstPeak = nil; lastShake = time; return true
        }
        firstPeak = time
        return false
    }
}
