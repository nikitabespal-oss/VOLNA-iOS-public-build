import SwiftUI

/// The warm paper accent is neutral in the factory theme; all explicit colors win.
enum VolnaBrowseInk {
    static let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
    static let amber = Color(red: 0.86, green: 0.70, blue: 0.47)
    static let line = Color.white.opacity(0.13)
    static let plate = Color(red: 0.079, green: 0.076, blue: 0.073)
    @MainActor static func accent(_ prefs: AppPreferences) -> Color {
        prefs.settings.customAccentHex == nil && prefs.settings.accent == .white ? amber : prefs.accent
    }
}

struct VolnaBrowseKicker: View {
    let title: String
    var color: Color = .secondary

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold).monospaced())
            .tracking(1.7)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct VolnaBrowseHeading: View {
    let index: String
    let title: String
    let subtitle: String
    @EnvironmentObject private var preferences: AppPreferences
    @ScaledMetric(relativeTo: .largeTitle) private var size = 47.0

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VolnaBrowseKicker(title: index, color: VolnaBrowseInk.accent(preferences))
            Text(title)
                .font(.system(size: min(size, 98), weight: .semibold))
                .tracking(-min(2.4, size * 0.04))
                .foregroundStyle(VolnaBrowseInk.paper)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VolnaBrowseSectionTitle: View {
    let title: String
    var mark: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(VolnaBrowseInk.line).frame(height: 1).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .tracking(-0.45)
                    .foregroundStyle(VolnaBrowseInk.paper)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if !mark.isEmpty { VolnaBrowseKicker(title: mark).accessibilityHidden(true) }
            }
        }
    }
}

struct VolnaBrowseIndexRow: View {
    let index: String
    let symbol: String
    let title: String
    let detail: String
    @EnvironmentObject private var preferences: AppPreferences

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 31)
                    .foregroundStyle(VolnaBrowseInk.accent(preferences))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(VolnaBrowseInk.paper)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 3)
                if !index.isEmpty {
                    Text(index).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Image(systemName: "arrow.up.right").font(.caption.weight(.medium))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .frame(minHeight: 52)
            Rectangle().fill(VolnaBrowseInk.line).frame(height: 1).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct VolnaBrowseEmpty: View {
    let title: String
    let detail: String
    let icon: String
    @EnvironmentObject private var preferences: AppPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(VolnaBrowseInk.accent(preferences))
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(VolnaBrowseInk.paper)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A low-frequency poster texture. Static, so VoiceOver, Reduce Motion and idle power are unaffected.
struct VolnaWavePoster: View {
    let accent: Color

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            var grid = Path()
            stride(from: CGFloat(32), to: size.width, by: 32).forEach { x in
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: CGFloat(24), to: size.height, by: 24).forEach { y in
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.065)), lineWidth: 0.5)
            let center = CGPoint(x: size.width * 0.73, y: size.height * 0.44)
            for i in [CGFloat(1), 0.82, 0.66] {
                let r = size.height * i * 0.61
                let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r * 0.64, width: r * 2, height: r * 1.28))
                context.stroke(ring, with: .color(accent.opacity(0.12)), lineWidth: 0.7)
            }
        }
        .background {
            LinearGradient(colors: [VolnaBrowseInk.plate, Color(red: 0.047, green: 0.045, blue: 0.043)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct VolnaBrowseSignal: View {
    var active: Bool
    var burst: Int
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moving = active && !reduceMotion && preferences.settings.animateWave && !preferences.settings.reduceAnimations
        let frequency = preferences.settings.waveSpeed
        let revision = reduceMotion || preferences.settings.reduceAnimations ? 0 : Double(burst % 7) * 0.39
        let accent = VolnaBrowseInk.accent(preferences)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !moving)) { sample in
            Canvas { context, size in
                let phase = moving ? sample.date.timeIntervalSinceReferenceDate * frequency * 1.7 + revision : revision
                let width = Double(size.width), height = Double(size.height)
                let columns = max(24, min(56, Int(width / 5)))
                let spacing = width / Double(columns + 1)
                for col in 1...columns {
                    let p = Double(col) / Double(columns)
                    let envelope = 0.23 + 0.77 * sin(Double.pi * p)
                    let center = height * (0.50 + 0.091 * sin(p * 6.3 + phase * 0.33))
                    let pulse = 0.58 + 0.34 * sin(p * 13.0 + phase) + 0.08 * cos(p * 38 - phase)
                    let reach = max(2, Int(height * 0.045 * envelope * pulse))
                    for row in (-reach)...reach {
                        let alpha = max(0.18, 0.91 - Double(abs(row)) / Double(max(1, reach)) * 0.53)
                        let x = Double(col) * spacing
                        let y = center + Double(row) * 5.3
                        let diameter = row == 0 ? 2.45 : 1.65
                        let dot = CGRect(x: x, y: y, width: diameter, height: diameter)
                        context.fill(Path(ellipseIn: dot), with: .color(accent.opacity(alpha)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct VolnaListenHistory: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TrackingScrollView(isDetail: true) {
            VStack(alignment: .leading, spacing: 15) {
                VolnaBrowseHeading(index: "КОЛЛЕКЦИЯ / ИСТОРИЯ", title: "Недавнее", subtitle: "Треки, к которым можно вернуться.")
                if model.recent.isEmpty {
                    VolnaBrowseEmpty(title: "Здесь пока пусто", detail: "Запусти музыку, и здесь появятся прослушанные треки.", icon: "clock")
                } else {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(model.recent.enumerated()), id: \.offset) { index, track in
                            TrackRow(track: track) { model.play(model.recent, at: index) }
                        }
                    }
                }
            }
            .pagePadding().padding(.vertical, 20)
        }
        .navigationTitle("История")
        .navigationBarTitleDisplayMode(.inline)
    }
}
