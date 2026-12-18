import SwiftUI

struct MusicBackdrop: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let song: Track?
    var intensity = 1.0
    var body: some View {
        ZStack {
            preferences.background
            if preferences.settings.playerBackground == .cover, let song {
                ArtworkView(url: song.artworkURL, seed: song.id.value, radius: 0, maxDecodePixels: 192)
                    .blur(radius: 85).opacity(preferences.settings.backgroundIntensity * intensity)
            } else if preferences.settings.playerBackground == .aurora {
                aurora.opacity(preferences.settings.backgroundIntensity * intensity)
            }
            LinearGradient(colors: [.clear, preferences.background.opacity(0.55), preferences.background], startPoint: .top, endPoint: .bottom)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
    private var aurora: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || preferences.settings.reduceAnimations)) { timeline in
            GeometryReader { geometry in
                let phase: Double = reduceMotion || preferences.settings.reduceAnimations ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.18
                ZStack {
                    Circle().fill(preferences.accent).frame(width: geometry.size.width * 1.2)
                        .offset(x: sin(phase) * 70, y: cos(phase * 0.8) * 100 - 160)
                    Circle().fill(preferences.accent.opacity(0.45)).frame(width: geometry.size.width)
                        .offset(x: cos(phase) * 90, y: sin(phase * 0.7) * 90 + 100)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).blur(radius: 90)
            }
        }
    }
}
