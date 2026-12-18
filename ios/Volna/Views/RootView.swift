import SwiftUI

private enum VolnaRootTab: String {
    case home, search, library
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackService
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var transition
    @StateObject private var dock = BottomDockState()
    @State private var tab: VolnaRootTab = .home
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
                        case .home: HomeScreen()
                        case .search: SearchScreen()
                        case .library: LibraryScreen()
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
        .sheet(isPresented: $model.loginPresented, onDismiss: model.cancelLogin) {
            LoginScreen().presentationDetents([.large]).presentationDragIndicator(.visible)
        }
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
                let route = args[index + 1]
                if route == "settings" { settingsPresented = true }
                else if let destination = VolnaRootTab(rawValue: route) { tab = destination }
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
            if !keyboardVisible, playback.track != nil || navigationVisible {
                VStack(spacing: 5) {
                    if let song = playback.track {
                        miniPlayer(song).transition(motion.dockTransition)
                    }
                    if navigationVisible {
                        navStrip.transition(motion.dockTransition)
                            .animation(motion.selection, value: tab)
                    }
                }
                .padding(.horizontal, 12).padding(.top, 5).padding(.bottom, 3)
                .background(alignment: .top) {
                    Rectangle().fill(preferences.background)
                        .ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .top) {
                            Rectangle().fill(VolnaBrowseInk.line).frame(height: 1)
                        }
                }
            }
        }
        // Keep navigation motion local so changing a tab doesn't animate the entire stack.
        .animation(motion.dock, value: playback.track != nil)
        .animation(motion.dock, value: navigationVisible)
    }

    private var navStrip: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        tabButton(.home, "Главная", "house")
                        tabButton(.search, "Поиск", "magnifyingglass")
                    }
                    HStack(spacing: 0) {
                        tabButton(.library, "Медиатека", "rectangle.stack")
                        settingsButton
                    }
                }
            } else {
                HStack(spacing: 0) {
                    tabButton(.home, "Главная", "house")
                    tabButton(.search, "Поиск", "magnifyingglass")
                    tabButton(.library, "Медиатека", "rectangle.stack")
                    settingsButton
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bottom-navigation")
    }

    private var settingsButton: some View {
        Button { settingsPresented = true } label: {
            tabLabel("Настройки", icon: "slider.horizontal.3", selected: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Настройки")
        .accessibilityIdentifier("open-settings")
    }


    private func tabButton(_ index: VolnaRootTab, _ title: String, _ symbol: String) -> some View {
        Button {
            if tab != index { tab = index }
            else { dock.showNavigation() }
        } label: {
            tabLabel(title, icon: symbol, selected: tab == index)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == index ? [.isSelected] : [])
    }

    private func tabLabel(_ title: String, icon: String, selected: Bool) -> some View {
        VStack(spacing: 3) {
            ZStack {
                if selected {
                    if motion.reduce {
                        Capsule().fill(VolnaBrowseInk.accent(preferences).opacity(0.13)).frame(width: 40, height: 23)
                    } else {
                        Capsule().fill(VolnaBrowseInk.accent(preferences).opacity(0.13)).frame(width: 40, height: 23)
                            .matchedGeometryEffect(id: "selected-editorial-tab", in: transition)
                    }
                }
                Image(systemName: icon)
                    .font(.system(size: 17, weight: selected ? .semibold : .regular))
            }
            .frame(height: 22)
            if !preferences.settings.compactNavigation || typeSize.isAccessibilitySize {
                Text(title)
                    .font(.caption2.weight(selected ? .semibold : .regular))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.72 : 0.83)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(selected ? VolnaBrowseInk.accent(preferences) : .white.opacity(0.67))
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }


    private var navigationVisible: Bool { !dock.detailPresented && (!preferences.settings.hideNavigationOnScroll || dock.showsNavigation) }
    private func miniPlayer(_ song: Track) -> some View {
        HStack(spacing: 6) {
            Button { model.playerPresented = true } label: {
                HStack(spacing: 9) {
                    artworkSource(song).frame(width: 41, height: 41).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            .foregroundStyle(VolnaBrowseInk.paper)
                        Text(playback.preview ? "Фрагмент · \(song.artistName)" : song.artistName)
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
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
                Image(systemName: model.likedIDs.contains(song.id.value) ? "heart.fill" : "heart")
                    .font(.body.weight(.medium))
                    .foregroundStyle(model.likedIDs.contains(song.id.value) ? VolnaBrowseInk.accent(preferences) : .white.opacity(0.70))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Мне нравится")
            .accessibilityAddTraits(model.likedIDs.contains(song.id.value) ? [.isSelected] : [])
            Button(action: playback.toggle) {
                Group {
                    if playback.busy { ProgressView().tint(VolnaBrowseInk.paper) }
                    else { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.body.weight(.semibold)) }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaybackRequested ? "Пауза" : "Воспроизвести")
            .accessibilityValue(playback.loadingPlaybackLabel ?? "")
            .accessibilityIdentifier("mini-player-play")
        }
        .padding(.leading, 7).padding(.trailing, 3).padding(.vertical, 4)
        .background {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 13).fill(VolnaBrowseInk.plate)
                if preferences.settings.glass {
                    RoundedRectangle(cornerRadius: 13).fill(.ultraThinMaterial).opacity(0.48)
                }
                if preferences.settings.miniProgress { MiniPlayerProgress().frame(height: 1.5).padding(.horizontal, 10).padding(.bottom, 1) }
                RoundedRectangle(cornerRadius: 13).strokeBorder(VolnaBrowseInk.line, lineWidth: 1)
            }
            .allowsHitTesting(false)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 19).onEnded { value in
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
        .clipShape(Capsule())
        .animation(reduceMotion || preferences.settings.reduceAnimations ? nil : .linear(duration: 0.12), value: progress)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
