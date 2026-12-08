import SwiftUI
import AVKit

extension View {
    func glassSurface(radius: CGFloat = 30) -> some View { modifier(GlassSurface(radius: radius)) }
    func pagePadding() -> some View { padding(.horizontal, 22) }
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
    let radius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
    }
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
    }
}

enum MusicRoute: Hashable { case artist(String), album(String), playlist(user: String, kind: String), likes }

struct ArtworkView: View {
    let url: URL?
    var seed = "volna"
    var radius: CGFloat = 18
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                fallback
                if let url {
                    AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
                } else if seed.hasPrefix("demo-") {
                    Image("DemoCover").resizable().scaledToFill()
                        .hueRotation(.degrees(seed == "demo-2" ? 55 : seed == "demo-3" ? 160 : 0))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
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
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    let track: Track
    let action: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: action) {
                HStack(spacing: 12) {
                    ArtworkView(url: track.artworkURL, seed: track.id.value, radius: 11).frame(width: 52, height: 52)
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
                Button(model.likedIDs.contains(track.id.value) ? "Убрать из любимых" : "Мне нравится", systemImage: "heart") { Task { await model.toggleLike(track) } }
                if let artist = track.artists?.first {
                    NavigationLink(value: MusicRoute.artist(artist.id.value)) { Label("Исполнитель", systemImage: "person") }
                }
                if let album = track.albums?.first {
                    NavigationLink(value: MusicRoute.album(album.id.value)) { Label("Альбом", systemImage: "square.stack") }
                }
                if let url = URL(string: "https://music.yandex.ru/track/\(track.id.value)"), !model.isDemo { ShareLink(item: url) { Label("Поделиться", systemImage: "square.and.arrow.up") } }
            } label: { Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Действия с треком \(track.title)")
        }
        .padding(.vertical, 5)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.3
                for row in 0..<35 {
                    for column in 0..<49 {
                        let u = Double(column) / 48 * 2 - 1, v = Double(row) / 34 * 2 - 1
                        let a = pow((u + 0.43 + sin(phase) * 0.035) / 0.47, 2) + pow((v - 0.1) / 0.52, 2)
                        let b = pow((u - 0.42) / 0.40, 2) + pow((v + 0.48 + cos(phase) * 0.025) / 0.49, 2)
                        let c = pow((u - 0.18) / 0.47, 2) + pow((v - 0.48) / 0.50, 2)
                        let field = exp(-a * 1.6) + exp(-b * 1.6) + exp(-c * 1.6)
                        let intensity = min(1, max(0, (field - 0.18) * 1.3))
                        guard intensity > 0.01 else { continue }
                        let diameter = 1.0 + intensity * 2.8
                        let rect = CGRect(x: Double(column) / 48 * size.width, y: Double(row) / 34 * size.height, width: diameter, height: diameter)
                        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(intensity)))
                    }
                }
            }
        }.accessibilityHidden(true)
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
