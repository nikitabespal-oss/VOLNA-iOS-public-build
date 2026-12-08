import Foundation

public enum TrackSwipe: Equatable, Sendable {
    case next, previous
    public static func intent(horizontal: Double, vertical: Double) -> TrackSwipe? {
        guard horizontal.isFinite, vertical.isFinite, abs(horizontal) >= 48, abs(horizontal) > abs(vertical) * 1.25 else { return nil }
        return horizontal < 0 ? .next : .previous
    }
}

public struct DockScrollPolicy: Sendable {
    public private(set) var hidden = false
    private var lastTranslation = 0.0
    private var direction = 0
    private var distance = 0.0
    public init() {}
    public mutating func drag(translation: Double, contentOffset: Double) {
        let delta = translation - lastTranslation
        lastTranslation = translation
        guard abs(delta) > 0.5 else { return }
        let newDirection = delta < 0 ? -1 : 1
        distance = direction == newDirection ? distance + abs(delta) : abs(delta)
        direction = newDirection
        if newDirection < 0, distance >= 14, contentOffset > 6 { hidden = true }
        if newDirection > 0, distance >= 10 { hidden = false }
        if contentOffset <= 2, translation > 0 { hidden = false }
    }
    public mutating func endDrag() { lastTranslation = 0; direction = 0; distance = 0 }
    public mutating func rebase(translation: Double) { lastTranslation = translation }
    public mutating func show() { hidden = false; direction = 0; distance = 0 }
    public mutating func reset() { hidden = false; endDrag() }
}
