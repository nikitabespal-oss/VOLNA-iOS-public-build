import SwiftUI

@main struct VolnaApp: App {
    @StateObject private var model = AppModel()
    @State private var bootstrapped = false
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.playback)
                .environmentObject(model.playback.clock)
                .environmentObject(model.preferences)
                .preferredColorScheme(.dark)
                .tint(.white)
                .task {
                    guard !bootstrapped else { return }
                    bootstrapped = true
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--reset-settings") { model.preferences.reset() }
                    if args.contains("--style-preview") {
                        var style = AppearanceSettings()
                        style.accent = .violet; style.skin = .midnight; style.font = .rounded; style.playerBackground = .aurora
                        model.preferences.settings = style
                    }
                    if args.contains("--demo") {
                        model.enterDemo()
                        if let index = args.firstIndex(of: "--screen"), args.indices.contains(index + 1), ["player", "lyrics"].contains(args[index + 1]) {
                            model.play(Demo.tracks)
                            // Let the home screen complete its first frame before the demo presentation.
                            try? await Task.sleep(nanoseconds: 600_000_000)
                            guard !Task.isCancelled else { return }
                            model.playerPresented = true
                            if args[index + 1] == "lyrics" {
                                try? await Task.sleep(nanoseconds: 600_000_000)
                                model.lyricsPresented = true
                            }
                        } else if args.contains("--mini") {
                            model.play(Demo.tracks); model.playback.pause()
                            if args.contains("--preview-progress") {
                                try? await Task.sleep(nanoseconds: 300_000_000)
                                model.playback.seek(to: 8)
                            }
                        }
                    } else { await model.restore() }
                }
        }
    }
}
