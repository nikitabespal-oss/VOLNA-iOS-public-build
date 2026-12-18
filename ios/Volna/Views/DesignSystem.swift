import SwiftUI
import AVKit
import UIKit

enum MusicLayout {
    static let pageInset: CGFloat = 20
}

/// Shared graphite surfaces, editorial rhythm and restrained audio labels.
enum VolnaType {
    static let hairline = Color.white.opacity(0.11)
    static let panelFill = Color.white.opacity(0.045)
    static let raisedFill = Color.white.opacity(0.075)
    static let metadata = Color.white.opacity(0.66)
    static let sectionGap: CGFloat = 26
    static let panelRadius: CGFloat = 22

    static func label(_ value: String) -> some View {
        Text(value.uppercased())
            .font(.system(.caption2, design: .monospaced, weight: .semibold))
            .tracking(1.7)
            .foregroundStyle(metadata)
    }
}

struct VolnaEditorialHeader: View {
    @EnvironmentObject private var preferences: AppPreferences
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 44
    let kicker: String
    let title: String
    let subtitle: String?

    init(kicker: String, title: String, subtitle: String? = nil) {
        self.kicker = kicker; self.title = title; self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Capsule().fill(preferences.accent).frame(width: 14, height: 2)
                    .accessibilityHidden(true)
                VolnaType.label(kicker)
            }
            Text(title)
                .font(.system(size: titleSize, weight: .bold))
                .tracking(-1.7)
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(VolnaType.metadata)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func glassSurface(radius: CGFloat = 30) -> some View { modifier(GlassSurface(radius: radius)) }
    func volnaPanel(radius: CGFloat = 24, emphasis: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(emphasis ? VolnaType.raisedFill : VolnaType.panelFill, in: shape)
            .overlay { shape.strokeBorder(VolnaType.hairline, lineWidth: 0.75).allowsHitTesting(false) }
    }
    func volnaDeck(radius: CGFloat = 21) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return glassSurface(radius: radius)
            .overlay { shape.strokeBorder(VolnaType.hairline, lineWidth: 0.75).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.22), radius: 11, x: 0, y: 4)
    }
    func pagePadding() -> some View { padding(.horizontal, MusicLayout.pageInset) }
    func fullWidthCarousel() -> some View {
        contentMargins(.horizontal, MusicLayout.pageInset, for: .scrollContent)
            .accessibilityIdentifier("music-carousel")
            .padding(.horizontal, -MusicLayout.pageInset)
    }
    func musicDestinations() -> some View {
        navigationDestination(for: MusicRoute.self) { route in
            switch route {
            case .artist(let id): ArtistScreen(id: id)
            case .album(let id): CollectionScreen(source: .album(id))
            case .playlist(let user, let kind): CollectionScreen(source: .playlist(user: user, kind: kind))
            case .likes: CollectionScreen(source: .likes)
            }
        }
    }
}

struct GlassSurface: ViewModifier {
    @EnvironmentObject private var preferences: AppPreferences
    let radius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        if !preferences.settings.glass {
            content.background(.white.opacity(preferences.settings.surfaceOpacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
        }
    }
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
    }
}

enum MusicRoute: Hashable { case artist(String), album(String), playlist(user: String, kind: String), likes }

@MainActor struct ArtworkView: View {
    @EnvironmentObject private var preferences: AppPreferences
    let url: URL?
    var seed = "volna"
    var radius: CGFloat? = nil
    var maxDecodePixels: CGFloat = 1024
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                fallback
                if let url {
                    CachedCoverImage(url: url, maxDecodePixels: maxDecodePixels)
                } else if seed.hasPrefix("demo-") {
                    Image("DemoCover").resizable().scaledToFill()
                        .hueRotation(.degrees(seed == "demo-2" ? 55 : seed == "demo-3" ? 160 : 0))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius ?? CGFloat(preferences.settings.coverRadius), style: .continuous))
        }
        .accessibilityHidden(true)
    }
    private var fallback: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: hue, saturation: 0.34, brightness: 0.35), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.15)).frame(width: 100).blur(radius: 25).offset(x: 25, y: -20)
            Image(systemName: "waveform").font(.system(size: 35, weight: .ultraLight)).foregroundStyle(.white.opacity(0.65))
        }
    }
    private var hue: Double { Double(seed.utf8.reduce(0) { ($0 + Int($1)) % 360 }) / 360 }
}

/// An unadorned cover layer for callers that supply their own fallback or mask.
@MainActor struct CachedCoverImage: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL
    var maxDecodePixels: CGFloat = 1024

    var body: some View {
        GeometryReader { geometry in
            let pixels = min(maxDecodePixels, max(geometry.size.width, geometry.size.height) * displayScale)
            LoadedArtwork(request: ArtworkRequest(url: url, displayPixels: pixels))
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
    }
}

@MainActor private struct LoadedArtwork: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: (request: ArtworkRequest, bitmap: ArtworkBitmap)?
    let request: ArtworkRequest

    private var bitmap: ArtworkBitmap? {
        // Never paint a previous song's cover into a reused cell. Keep a smaller
        // cached version of the same cover while its larger variant is decoded.
        ArtworkRepository.shared.cached(request)
            ?? (displayed?.request.url == request.url ? displayed?.bitmap : nil)
    }

    var body: some View {
        ZStack {
            if let bitmap {
                Image(decorative: bitmap.image, scale: 1, orientation: .up)
                    .resizable().scaledToFill().transition(.opacity)
            }
        }
        .task(id: request) {
            if let cached = ArtworkRepository.shared.cached(request) {
                displayed = (request, cached)
                return
            }
            do {
                let loaded = try await ArtworkRepository.shared.bitmap(for: request)
                guard !Task.isCancelled else { return }
                let motion = VolnaMotion(system: reduceMotion, app: preferences.settings.reduceAnimations)
                let reveal = displayed?.request.url != request.url
                withAnimation(reveal ? motion.cover : nil) { displayed = (request, loaded) }
            } catch { /* Leave the fallback in place when a cover is missing. */ }
        }
    }
}

struct RoundButton: View {
    let icon: String
    let label: String
    var size: CGFloat = 48
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium))
                .frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(.plain).glassSurface(radius: size / 2).accessibilityLabel(label)
    }
}

struct StatusCard: View {
    let title: String
    let icon: String
    var detail: String? = nil
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.headline).multilineTextAlignment(.center)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }.frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 24)
    }
}

struct TrackRow: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    let track: Track
    let action: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: action) {
                HStack(spacing: 12) {
                    ArtworkView(url: track.artworkURL, seed: track.id.value).frame(width: preferences.settings.compactRows ? 44 : 52, height: preferences.settings.compactRows ? 44 : 52)
                        .overlay {
                            if playback.track?.id == track.id, playback.isPlaying {
                                Image(systemName: "waveform").font(.title3).padding(10).background(.black.opacity(0.5), in: Circle())
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(track.title).font(.system(size: 16, weight: .medium)).lineLimit(1)
                            if track.contentWarning == "explicit" { Image(systemName: "e.square.fill").font(.caption2).foregroundStyle(.secondary) }
                        }
                        Text(track.artistName).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(timeLabel(track.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("track-row-\(track.id.value)")
            Menu {
                if playback.canUseLocalFeatures && !playback.isWave {
                    Button("Играть следующим", systemImage: "text.line.first.and.arrowtriangle.forward") {
                        playback.playNext(track)
                        if preferences.settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
                    }
                }
                Button(model.likedIDs.contains(track.id.value) ? "Убрать из любимых" : "Мне нравится", systemImage: "heart") { Task { await model.toggleLike(track) } }
                if track.creditedArtists.count > 1 {
                    Menu("Исполнители", systemImage: "person.2") {
                        ForEach(track.creditedArtists) { artist in NavigationLink(value: MusicRoute.artist(artist.id.value)) { Text(artist.name) } }
                    }
                } else if let artist = track.artists?.first {
                    NavigationLink(value: MusicRoute.artist(artist.id.value)) { Label(artist.name, systemImage: "person") }
                }
                if let album = track.albums?.first {
                    NavigationLink(value: MusicRoute.album(album.id.value)) { Label("Альбом", systemImage: "square.stack") }
                }
                if let url = URL(string: "https://music.yandex.ru/track/\(track.id.value)"), !model.isDemo { ShareLink(item: url) { Label("Поделиться", systemImage: "square.and.arrow.up") } }
            } label: { Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Действия с треком \(track.title)")
        }
        .padding(.vertical, preferences.settings.compactRows ? 3 : 5)
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView(); view.tintColor = .white; view.activeTintColor = .systemBlue
        view.prioritizesVideoDevices = false; view.accessibilityLabel = "Выбрать устройство AirPlay"
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

func timeLabel(_ time: Double) -> String {
    guard time.isFinite else { return "0:00" }
    let seconds = max(0, Int(time))
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

struct DotWave: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var active = false
    var burst = 0
    var body: some View {
        TimelineView(.animation(minimumInterval: active ? 1.0 / 60 : 1.0 / 30, paused: reduceMotion || !preferences.settings.animateWave || preferences.settings.reduceAnimations)) { timeline in
            Canvas { context, size in
                let width = Double(size.width), height = Double(size.height)
                let phase: Double = reduceMotion || !preferences.settings.animateWave || preferences.settings.reduceAnimations ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.65 * preferences.settings.waveSpeed
                let breath = 1 + sin(phase * 1.6) * (active ? 0.065 : 0.025)
                for row in 0..<43 {
                    for column in 0..<57 {
                        let x = Double(column) / 56 * 2 - 1
                        let y = Double(row) / 42 * 2 - 1
                        let u = (x + sin(y * 3.2 + phase) * 0.075) / breath
                        let v = (y + cos(x * 3.0 - phase * 0.8) * 0.065) / breath
                        let a = pow((u + 0.40 + sin(phase) * 0.12) / 0.47, 2) + pow((v - 0.08) / 0.52, 2)
                        let b = pow((u - 0.34 + cos(phase * 0.8) * 0.09) / 0.40, 2) + pow((v + 0.43 + cos(phase) * 0.10) / 0.49, 2)
                        let c = pow((u - 0.15) / 0.47, 2) + pow((v - 0.39 + sin(phase * 0.9) * 0.08) / 0.50, 2)
                        let field = exp(-a * 1.6) + exp(-b * 1.6) + exp(-c * 1.6)
                        let intensity = min(1, max(0, (field - 0.18) * 1.3))
                        guard intensity > 0.01 else { continue }
                        let depth = sin(u * 3 + v * 2 + phase) * 0.5 + 0.5
                        let diameter = 0.7 + intensity * (2.7 + depth * 1.0)
                        let pointX: Double = (x + 1) / 2 * (width - 12) + 6
                        let pointY: Double = (y + 1) / 2 * (height - 12) + 6
                        let rect = CGRect(x: pointX - diameter / 2, y: pointY - diameter / 2, width: diameter, height: diameter)
                        context.fill(Path(ellipseIn: rect), with: .color(preferences.accent.opacity(intensity)))
                    }
                }
            }
        }
        .phaseAnimator([false, true], trigger: burst) { content, expanded in
            content.scaleEffect(reduceMotion || preferences.settings.reduceAnimations ? 1 : expanded ? 1.07 : 1)
                .rotationEffect(.degrees(reduceMotion || preferences.settings.reduceAnimations ? 0 : expanded ? 4 : 0))
        } animation: { _ in .spring(response: 0.38, dampingFraction: 0.6) }
        .accessibilityHidden(true)
    }
}

struct VolnaMark: View {
    var body: some View {
        Canvas { context, size in
            for row in 0..<3 {
                let baseline = size.height * (0.25 + Double(row) * 0.24)
                var path = Path()
                path.move(to: CGPoint(x: 2, y: baseline))
                path.addCurve(to: CGPoint(x: size.width - 2, y: baseline), control1: CGPoint(x: size.width * 0.34, y: baseline - 7), control2: CGPoint(x: size.width * 0.66, y: baseline + 7))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
        }.accessibilityLabel("VOLNA")
    }
}
