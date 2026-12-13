import Foundation
import Combine

// Playback ticks must not invalidate the entire app and its scrolling lists.
@MainActor final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}
