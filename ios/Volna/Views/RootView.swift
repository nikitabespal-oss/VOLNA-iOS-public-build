import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var transition
    @StateObject private var dock = BottomDockState()
    @State private var tab = 0
    @State private var keyboardVisible = false
    @State private var settingsPresented = false
    @State private var loginAfterSettingsDismiss = false
    private var motion: VolnaMotion { VolnaMotion(system: reduceMotion, app: preferences.settings.reduceAnimations) }

    var body: some View {
        ZStack {
            preferences.background.ignoresSafeArea()
            VStack(spacing: 0) {
                NavigationStack {
                    Group {
                        switch tab {
                        case 1: SearchScreen()
                        case 2: LibraryScreen()
                        default: HomeScreen()
                        }
                    }
                    .background(Color.clear)
                    .toolbarBackground(.hidden, for: .navigationBar)
                    .toolbar(dock.detailPresented ? .visible : .hidden, for: .navigationBar)
                    .musicDestinations()
                }
                .id(tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
        }
        .tint(preferences.accent).fontDesign(preferences.settings.font.design)
        .environmentObject(dock)
        .onChange(of: tab) { _, _ in dock.resetScroll() }
        .sheet(isPresented: $model.loginPresented, onDismiss: model.cancelLogin) { LoginScreen().presentationDetents([.large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $settingsPresented, onDismiss: finishSettingsDismissal) {
            SettingsScreen(onRequiresLogin: {
                loginAfterSettingsDismiss = true
                settingsPresented = false
            }).presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $model.playerPresented) {
            PlayerScreen().environmentObject(dock).interactiveDismissDisabled()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "--screen"), args.indices.contains(index + 1) {
                switch args[index + 1] {
                case "settings": settingsPresented = true
                case "search": tab = 1
                case "library": tab = 2
                default: break
                }
            }
        }
        .alert("VOLNA", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("Понятно", role: .cancel) { model.message = nil }
        } message: { Text(model.message ?? "") }
    }
    private func finishSettingsDismissal() {
        guard loginAfterSettingsDismiss else { return }
        loginAfterSettingsDismiss = false
        if model.account == nil { model.loginPresented = true }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if !keyboardVisible {
                VStack(spacing: 10) {
                    if let song = playback.track { miniPlayer(song).transition(motion.dockTransition) }
                    if navigationVisible {
                        HStack(spacing: 4) {
                            tabButton(0, "Главная", "house")
                            tabButton(2, "Медиатека", "folder")
                            tabButton(1, "Поиск", "magnifyingglass")
                            Button { settingsPresented = true } label: {
                                Image(systemName: "gearshape").font(.system(size: 23))
                                    .foregroundStyle(.white.opacity(0.65))
                                    .frame(maxWidth: .infinity).frame(height: preferences.settings.compactNavigation ? 36 : 44)
                            }.buttonStyle(.plain).accessibilityLabel("Настройки").accessibilityIdentifier("open-settings")
                        }
                        .padding(7).glassSurface(radius: 32)
                        .accessibilityElement(children: .contain).accessibilityIdentifier("bottom-navigation")
                        .transition(motion.dockTransition)
                        .animation(motion.selection, value: tab)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 6)
            }
        }
        // Animate actual dock visibility, not every view in the navigation stack.
        .animation(motion.dock, value: playback.track != nil)
        .animation(motion.dock, value: navigationVisible)
    }

    private func tabButton(_ index: Int, _ title: String, _ symbol: String) -> some View {
        Button { tab = index } label: {
            Image(systemName: tab == index && symbol != "magnifyingglass" ? symbol + ".fill" : symbol)
            .font(.system(size: 23, weight: tab == index ? .semibold : .regular))
            .foregroundStyle(tab == index ? preferences.accent : .white.opacity(0.5))
            .frame(maxWidth: .infinity).frame(height: preferences.settings.compactNavigation ? 36 : 44)
            .background {
                if tab == index {
                    if motion.reduce { Capsule().fill(.white.opacity(0.10)) }
                    else { Capsule().fill(.white.opacity(0.10)).matchedGeometryEffect(id: "selected-tab", in: transition) }
                }
            }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(tab == index ? [.isSelected] : [])
    }
    private var navigationVisible: Bool { !dock.detailPresented && (!preferences.settings.hideNavigationOnScroll || dock.showsNavigation) }
    private func miniPlayer(_ song: Track) -> some View {
        HStack(spacing: 11) {
            Button { model.playerPresented = true } label: {
                HStack(spacing: 11) {
                    artworkSource(song).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(playback.preview ? "Фрагмент · \(song.artistName)" : song.artistName).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .contentTransition(motion.textTransition)
                    .animation(motion.text, value: song.id)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Открыть плеер: \(song.title)").accessibilityIdentifier("mini-player-open")
            Button { Task { await model.toggleLike(song) } } label: {
                Image(systemName: model.likedIDs.contains(song.id.value) ? "heart.fill" : "plus").font(.system(size: 20)).frame(width: 40, height: 44)
            }.buttonStyle(.plain).accessibilityLabel("Мне нравится")
            Button(action: playback.toggle) {
                Group { if playback.busy { ProgressView() } else { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 21)) } }
                    .frame(width: 42, height: 44)
            }.buttonStyle(.plain)
                .accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
                .accessibilityValue(playback.loadingPlaybackLabel ?? "")
                .accessibilityIdentifier("mini-player-play")
        }.padding(10)
            .background {
                if preferences.settings.miniProgress {
                    MiniPlayerProgress()
                }
            }
            .glassSurface(radius: 34)
            .highPriorityGesture(DragGesture(minimumDistance: 18).onEnded { value in
                switch TrackSwipe.intent(horizontal: Double(value.translation.width), vertical: Double(value.translation.height)) {
                case .next: playback.swipe(.next)
                case .previous: playback.swipe(.previous)
                case nil: break
                }
            })
    }
    private func artworkSource(_ song: Track) -> some View {
        ArtworkView(url: song.artworkURL, seed: song.id.value, radius: preferences.settings.miniShape.radius)
    }
}

private struct MiniPlayerProgress: View {
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var clock: PlaybackClock
    @EnvironmentObject private var playback: PlaybackService
    private var progress: Double { min(1, max(0, clock.position / max(1, playback.duration))) }
    var body: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(LinearGradient(colors: [preferences.accent.opacity(0.24), preferences.accent.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
                .frame(width: geometry.size.width * progress, height: geometry.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .animation(reduceMotion || preferences.settings.reduceAnimations ? nil : .linear(duration: 0.12), value: progress)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
