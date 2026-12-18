import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                VStack(spacing: 7) {
                    if let song = playback.track { miniPlayer(song).transition(motion.dockTransition) }
                    if navigationVisible { navigationConsole.transition(motion.dockTransition) }
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 5)
            }
        }
        // Animate actual dock visibility, not every view in the navigation stack.
        .animation(motion.dock, value: playback.track != nil)
        .animation(motion.dock, value: navigationVisible)
    }

    private var navigationConsole: some View {
        HStack(spacing: 3) {
            consoleButton("Главная", "house", active: tab == 0) { tab = 0 }
            consoleDivider
            consoleButton("Медиатека", "folder", active: tab == 2) { tab = 2 }
            consoleDivider
            consoleButton("Поиск", "magnifyingglass", active: tab == 1) { tab = 1 }
            consoleDivider
            consoleButton("Настройки", "slider.horizontal.3", active: false) { settingsPresented = true }
                .accessibilityIdentifier("open-settings")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .volnaDeck(radius: 19)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bottom-navigation")
        .animation(motion.selection, value: tab)
    }

    private var consoleDivider: some View {
        Rectangle().fill(VolnaType.hairline).frame(width: 0.75, height: 22).accessibilityHidden(true)
    }

    private func consoleButton(_ title: String, _ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        let showsLabel = !preferences.settings.compactNavigation && !dynamicTypeSize.isAccessibilitySize
        return Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: active ? .semibold : .regular))
                if showsLabel {
                    Text(title).font(.system(.caption2, design: .default, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
            }
            .foregroundStyle(active ? preferences.accent : VolnaType.metadata)
            .frame(maxWidth: .infinity, minHeight: showsLabel ? 48 : 44)
            .padding(.horizontal, 1)
            .background {
                if active { RoundedRectangle(cornerRadius: 13).fill(VolnaType.raisedFill) }
            }
            .overlay(alignment: .top) {
                if active {
                    let marker = Capsule().fill(preferences.accent).frame(width: 21, height: 2)
                    if motion.reduce { marker }
                    else { marker.matchedGeometryEffect(id: "console-selection", in: transition) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    private var navigationVisible: Bool { !dock.detailPresented && (!preferences.settings.hideNavigationOnScroll || dock.showsNavigation) }
    private func miniPlayer(_ song: Track) -> some View {
        let liked = model.likedIDs.contains(song.id.value)
        return HStack(spacing: 3) {
            Button { model.playerPresented = true } label: {
                HStack(spacing: 10) {
                    artworkSource(song)
                        .frame(width: 44, height: 44)
                        .overlay {
                            RoundedRectangle(cornerRadius: preferences.settings.miniShape.radius)
                                .strokeBorder(VolnaType.hairline, lineWidth: 0.75)
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.subheadline.weight(.semibold))
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        Text(playback.loadingPlaybackLabel ?? (playback.preview ? "Фрагмент · \(song.artistName)" : song.artistName))
                            .font(.caption)
                            .foregroundStyle(VolnaType.metadata)
                            .lineLimit(1)
                    }
                    .contentTransition(motion.textTransition)
                    .animation(motion.text, value: song.id)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Открыть плеер: \(song.title)")
            .accessibilityIdentifier("mini-player-open")

            Button { Task { await model.toggleLike(song) } } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(liked ? preferences.accent : VolnaType.metadata)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(liked ? "Убрать из любимых" : "Мне нравится")

            Button(action: playback.toggle) {
                Group {
                    if playback.busy {
                        ProgressView().tint(preferences.accent).scaleEffect(0.82)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .semibold))
                    }
                }
                .foregroundStyle(preferences.accent)
                .frame(width: 44, height: 44)
                .background(preferences.accent.opacity(0.12), in: Circle())
                .overlay { Circle().strokeBorder(preferences.accent.opacity(0.26), lineWidth: 0.75) }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
            .accessibilityValue(playback.loadingPlaybackLabel ?? "")
            .accessibilityIdentifier("mini-player-play")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
            .background {
                if preferences.settings.miniProgress {
                    MiniPlayerProgress()
                }
            }
            .volnaDeck(radius: 19)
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
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(preferences.accent.opacity(0.055))
                    .frame(width: geometry.size.width * progress)
                Rectangle().fill(preferences.accent.opacity(0.72))
                    .frame(width: geometry.size.width * progress, height: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .animation(reduceMotion || preferences.settings.reduceAnimations ? nil : .linear(duration: 0.12), value: progress)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
