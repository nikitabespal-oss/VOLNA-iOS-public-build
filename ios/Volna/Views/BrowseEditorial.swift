import SwiftUI

enum BrowseInk {
    static let base = Color(white: 0.075)
    static let stroke = Color.white.opacity(0.13)
    static let muted = Color(white: 0.70)
    static let paper = Color(white: 0.94)
}

struct BrowseKicker: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold).monospaced())
            .tracking(1.7)
            .foregroundStyle(BrowseInk.muted)
    }
}

struct BrowseSectionHeading: View {
    let title: String
    var eyebrow: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let eyebrow { BrowseKicker(title: eyebrow).accessibilityHidden(true) }
            Text(title).font(.title2.weight(.bold)).tracking(-0.45).accessibilityAddTraits(.isHeader)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A graphic identity for the station, deliberately not an audio waveform.
private struct WaveEngraving: View, Animatable, Equatable {
    let tint: Color
    let active: Bool
    var turn: Double
    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    var body: some View {
        Canvas { context, canvas in
            let length = Double(min(canvas.width, canvas.height))
            guard length > 0 else { return }
            // Off-axis grooves create a sense of rotation in a static image. Keep the
            // lower-left clear for the station name, even on a small phone.
            let centerX = Double(canvas.width) * 0.74
            let centerY = Double(canvas.height) * 0.29
            for index in 0..<38 {
                let t = Double(index) / 37
                let radius = length * (0.03 + t * 0.76)
                let angle = -0.57 + t * 0.38 + turn
                var groove = Path()
                for step in 0...96 {
                    let p = Double(step) / 96 * 2 * Double.pi
                    let radial = 1 + 0.085 * sin(p * 3 + t * 3.2)
                    let x = cos(p) * radius * radial
                    let y = sin(p) * radius * 0.52 * radial
                    let point = CGPoint(x: centerX + x * cos(angle) - y * sin(angle),
                                        y: centerY + x * sin(angle) + y * cos(angle))
                    if step == 0 { groove.move(to: point) } else { groove.addLine(to: point) }
                }
                let emphasis = index.isMultiple(of: 7)
                let ink = emphasis ? tint : Color.white
                let opacity = emphasis ? (active ? 0.47 : 0.24) : (0.055 + (1 - t) * 0.19)
                context.stroke(groove, with: .color(ink.opacity(opacity)), lineWidth: emphasis ? 1.15 : 0.58)
            }
        }
        .accessibilityHidden(true)
    }
}

struct BrowseWaveHero: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 57
    @ScaledMetric(relativeTo: .body) private var artworkSpace: CGFloat = 82
    let playing: Bool
    let preparing: Bool
    let active: Bool
    let failed: Bool
    let resetDisabled: Bool
    let burst: Int
    let onPlay: () -> Void
    let onConfigure: () -> Void
    let onRemix: () -> Void

    private var allowMotion: Bool { preferences.settings.animateWave && !reduceMotion && !preferences.settings.reduceAnimations }
    private var state: String {
        if preparing { return "Подбираем треки…" }
        if failed { return "Трек не запустился" }
        if playing { return "Сейчас играет" }
        if active { return "На паузе" }
        return "Персональная подборка"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stationFace
            HStack(spacing: 0) {
                Button(action: onConfigure) {
                    Label("Настроить волну", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
                        .padding(.leading, 17)
                        .contentShape(Rectangle())
                }.accessibilityIdentifier("wave-settings")
                Rectangle().fill(BrowseInk.stroke).frame(width: 1, height: 23).accessibilityHidden(true)
                Button(action: onRemix) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.body.weight(.medium)).frame(width: 60, height: 55).contentShape(Rectangle())
                }.disabled(resetDisabled).accessibilityLabel("Встряхнуть волну").accessibilityIdentifier("remix-wave")
            }.buttonStyle(.plain)
        }
        .background(BrowseInk.base)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(BrowseInk.stroke, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var stationFace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                BrowseKicker(title: "Личная станция")
                Spacer()
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.subheadline.weight(.medium)).foregroundStyle(BrowseInk.paper)
                    .accessibilityHidden(true)
            }
            Color.clear.frame(height: min(artworkSpace, 150)).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) { stationText; Spacer(minLength: 0); playControl }
                VStack(alignment: .leading, spacing: 17) { stationText; playControl }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Color(white: 0.055)
                WaveEngraving(tint: preferences.accent, active: playing,
                              turn: allowMotion ? sin(Double(burst) * 0.77) * 0.21 : 0)
                    .animation(allowMotion ? .smooth(duration: 0.45) : nil, value: burst)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.29),
                    .init(color: Color(white: 0.055).opacity(0.71), location: 0.62),
                    .init(color: Color(white: 0.055), location: 0.99)
                ], startPoint: .top, endPoint: .bottom)
            }.clipped().allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(BrowseInk.stroke).frame(height: 1).allowsHitTesting(false) }
    }

    private var stationText: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Моя волна").font(.system(size: titleSize, weight: .heavy, design: preferences.settings.font.design))
                .tracking(-0.038 * titleSize).foregroundStyle(BrowseInk.paper)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(state).font(.subheadline.weight(.medium)).foregroundStyle(BrowseInk.muted)
        }
    }

    private var playControl: some View {
        Button(action: onPlay) {
            Group {
                if preparing { ProgressView().tint(.black) }
                else {
                    Image(systemName: failed ? "arrow.clockwise" : (playing ? "pause.fill" : "play.fill"))
                        .font(.system(size: 24, weight: .semibold))
                }
            }
            .foregroundStyle(.black)
            .frame(width: 64, height: 64)
            .background(preferences.accent, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(preparing)
        .accessibilityLabel("Моя волна")
        .accessibilityValue(state)
        .accessibilityHint(failed ? "Повторяет запуск трека" : (playing ? "Ставит волну на паузу" : "Запускает персональную подборку"))
        .accessibilityIdentifier("start-my-wave")
    }
}

struct BrowseArtwork: View {
    @EnvironmentObject private var preferences: AppPreferences
    let url: URL?
    let seed: String
    var glyph = "record.circle"
    var radius: CGFloat? = nil

    var body: some View {
        Color(white: 0.11)
            .overlay {
                if let url { CachedCoverImage(url: url, maxDecodePixels: 750) }
                else if seed.hasPrefix("demo-") {
                    Image("DemoCover").resizable().scaledToFill()
                } else {
                    Image(systemName: glyph).font(.largeTitle.weight(.ultraLight)).foregroundStyle(.white.opacity(0.45))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: radius ?? CGFloat(preferences.settings.coverRadius), style: .continuous))
            .accessibilityHidden(true)
    }
}

struct BrowseCoverTile: View {
    let artwork: URL?
    let seed: String
    let title: String
    let subtitle: String?
    var glyph = "record.circle"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrowseArtwork(url: artwork, seed: seed, glyph: glyph)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).padding(.top, 9)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.caption).foregroundStyle(BrowseInk.muted).lineLimit(2).padding(.top, 4)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BrowseStageNote: View {
    let title: String
    let detail: String
    let icon: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon).font(.headline.weight(.semibold))
            Text(detail).font(.subheadline).foregroundStyle(BrowseInk.muted).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrowseInk.base, in: RoundedRectangle(cornerRadius: 17))
    }
}
