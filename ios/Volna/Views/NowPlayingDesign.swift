import SwiftUI
import UIKit

@MainActor enum NowPlayingAccent {
    static func cover(_ track: Track?) async -> Color? {
        guard let track else { return nil }
        if let url = track.artworkURL {
            let request = ArtworkRequest(url: url, displayPixels: 96)
            guard let bitmap = try? await ArtworkRepository.shared.bitmap(for: request), !Task.isCancelled else { return nil }
            return color(from: bitmap.image)
        }
        if track.id.value.hasPrefix("demo-"), let image = UIImage(named: "DemoCover")?.cgImage {
            return color(from: image)
        }
        return nil
    }

    private static func color(from image: CGImage) -> Color? {
        let side = 12
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let drew = rgba.withUnsafeMutableBytes { bytes in
            guard let canvas = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                         bytesPerRow: side * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            canvas.interpolationQuality = .low
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
            return true
        }
        guard drew else { return nil }

        // Pick the strongest midtone family. Do not copy the brightest pixel or
        // wash out light/missing covers. Saturation is intentionally limited.
        var weight = [Double](repeating: 0, count: 12)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            guard rgba[i + 3] > 230 else { continue }
            let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
            let high = max(r, max(g, b)), low = min(r, min(g, b)), spread = high - low
            guard high > 0.22, high < 0.96, spread > 0.13 else { continue }
            let phase: Double
            if high == r { phase = (g - b) / spread }
            else if high == g { phase = 2 + (b - r) / spread }
            else { phase = 4 + (r - g) / spread }
            let hue = (phase + 6).truncatingRemainder(dividingBy: 6) / 6
            let bucket = min(11, Int(hue * 12))
            weight[bucket] += spread * (1 - abs(high - 0.56))
        }
        guard let peak = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[peak] > 0.5 else { return nil }
        return Color(hue: (Double(peak) + 0.5) / 12, saturation: 0.33, brightness: 0.94)
    }
}

struct NowPlayingAtmosphere: View {
    @EnvironmentObject private var preferences: AppPreferences
    let track: Track?
    let accent: Color

    var body: some View {
        ZStack {
            MusicBackdrop(song: track, intensity: 0.32).saturation(0.32)
            if preferences.settings.playerBackground != .plain {
                RadialGradient(colors: [accent.opacity(0.11), .clear], center: .topTrailing, startRadius: 4, endRadius: 390)
                LinearGradient(colors: [.clear, .black.opacity(0.28), preferences.background], startPoint: .top, endPoint: .bottom)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

@MainActor struct NowPlayingPressStyle: ButtonStyle {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let motion = !reduceMotion && !preferences.settings.reduceAnimations
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && motion ? 0.96 : 1)
            .animation(motion ? .easeOut(duration: 0.15) : nil, value: configuration.isPressed)
    }
}

struct NowPlayingActionLabel: View {
    let title: String
    let icon: String
    var emphasized = false
    var accent = Color.white

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
            Text(title).font(.caption2.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.72)
        }
        .foregroundStyle(emphasized ? accent : Color.white.opacity(0.73))
        .frame(maxWidth: .infinity, minHeight: 47)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct NowPlayingTimeRail: View {
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var clock: PlaybackClock
    @State private var seeking = false
    @State private var proposed = 0.0
    let accent: Color

    private var duration: Double { playback.duration.isFinite ? max(0, playback.duration) : 0 }
    private var elapsed: Double {
        let position = seeking ? proposed : clock.position
        return position.isFinite ? max(0, min(position, duration)) : 0
    }
    private var displayedProgress: CGFloat { duration > 0 ? CGFloat(elapsed / duration) : 0 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let railWidth = max(0, geometry.size.width)
                let thumbX = displayedProgress * max(0, railWidth - 10) + 5
                ZStack(alignment: .leading) {
                    Canvas { context, size in
                        let markers = max(14, Int(size.width / 7))
                        for index in 0...markers {
                            let relative = CGFloat(index) / CGFloat(markers)
                            let x = 5 + relative * max(0, size.width - 10)
                            let tick: CGFloat = index.isMultiple(of: 5) ? 13 : 7
                            let rect = CGRect(x: x, y: size.height / 2 - tick / 2, width: 1.15, height: tick)
                            context.fill(Path(roundedRect: rect, cornerRadius: 0.55),
                                         with: .color(relative <= displayedProgress && elapsed > 0 ? accent.opacity(0.78) : .white.opacity(0.21)))
                        }
                    }
                    Capsule().fill(accent).frame(width: seeking ? 3 : 2, height: seeking ? 23 : 19)
                        .position(x: thumbX, y: geometry.size.height / 2)
                }.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        guard duration > 0 else { return }
                        seeking = true
                        let raw = Double((value.location.x - 5) / max(1, railWidth - 10))
                        proposed = min(1, max(0, raw)) * duration
                    }.onEnded { _ in
                        if seeking { playback.seek(to: proposed) }
                        seeking = false
                    })
            }.frame(height: 37)
            HStack {
                Text(timeLabel(elapsed)).foregroundStyle(accent)
                Spacer()
                Text(timeLabel(duration)).foregroundStyle(.secondary)
            }.font(.caption2.monospacedDigit().weight(.medium))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue("\(timeLabel(elapsed)) из \(timeLabel(duration))")
        .accessibilityIdentifier("now-playing-time-rail")
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
            if direction == .increment { playback.seek(to: elapsed + 5) }
            else if direction == .decrement { playback.seek(to: elapsed - 5) }
        }
        .onChange(of: playback.track?.id) { _, _ in seeking = false }
    }
}

struct NowPlayingLyricExcerpt: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var clock: PlaybackClock
    @AppStorage("lyricsAdjustment") private var adjustment = 0.0
    let accent: Color
    let onOpen: () -> Void

    private var currentLine: String? {
        guard let lyrics = model.lyrics, !lyrics.isEmpty else { return nil }
        let current = lyrics.activeIndex(at: clock.position, adjustment: adjustment)
        if let current, lyrics.lines.indices.contains(current), !lyrics.lines[current].text.isEmpty {
            return lyrics.lines[current].text
        }
        return lyrics.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
    }

    var body: some View {
        if let currentLine {
            Button(action: onOpen) {
                HStack(alignment: .center, spacing: 13) {
                    Rectangle().fill(accent.opacity(0.65)).frame(width: 2)
                        .frame(maxHeight: 42).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ТЕКСТ").font(.caption2.weight(.semibold)).tracking(2.4).foregroundStyle(.secondary)
                        Text(currentLine).font(.callout.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }.padding(.vertical, 7).frame(minHeight: 48).contentShape(Rectangle())
            }.buttonStyle(NowPlayingPressStyle())
                .accessibilityIdentifier("now-playing-lyric-excerpt")
                .accessibilityHint("Открыть текст и караоке")
        }
    }
}
