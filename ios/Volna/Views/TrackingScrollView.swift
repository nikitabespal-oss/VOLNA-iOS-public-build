import SwiftUI

@MainActor final class BottomDockState: ObservableObject {
    private var policy = DockScrollPolicy()
    @Published private var scrollingHidden = false
    @Published private var details: Set<UUID> = []
    var showsNavigation: Bool { !scrollingHidden && details.isEmpty }
    var detailPresented: Bool { !details.isEmpty }
    func appear(_ id: UUID, detail: Bool) { policy.endDrag(); if detail { details.insert(id) } }
    func disappear(_ id: UUID) { if details.remove(id) != nil { resetScroll() } else { policy.endDrag() } }
    func drag(_ translation: CGFloat, offset: CGFloat) {
        policy.drag(translation: Double(translation), contentOffset: Double(offset))
        if scrollingHidden != policy.hidden { scrollingHidden = policy.hidden }
    }
    func endDrag() { policy.endDrag() }
    func rebase(to offset: CGFloat) { policy.rebase(translation: -Double(offset)) }
    func showNavigation() { policy.show(); scrollingHidden = false }
    func scroll(to offset: CGFloat) {
        if offset <= 2 { policy.reset() }
        else { policy.drag(translation: -Double(offset), contentOffset: Double(offset)) }
        if scrollingHidden != policy.hidden { scrollingHidden = policy.hidden }
    }
    func resetScroll() { policy.reset(); scrollingHidden = false }
}

private struct VerticalOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct DockScrollMetrics: Equatable { let offset: CGFloat; let height: CGFloat }

struct TrackingScrollView<Content: View>: View {
    @EnvironmentObject private var preferences: AppPreferences
    @EnvironmentObject private var dock: BottomDockState
    @State private var identity = UUID()
    @State private var offset: CGFloat = 0
    @State private var userScrolling = false
    @State private var fingerTranslation: CGFloat = 0
    let isDetail: Bool
    let content: Content
    init(isDetail: Bool = false, @ViewBuilder content: () -> Content) {
        self.isDetail = isDetail; self.content = content()
    }
    var body: some View {
        trackedScroll
        .accessibilityIdentifier("music-scroll")
        .onAppear { dock.appear(identity, detail: isDetail) }
        .onDisappear { dock.disappear(identity) }
    }
    @ViewBuilder private var trackedScroll: some View {
        if #available(iOS 18.0, *) {
            scrollContent.onScrollGeometryChange(for: DockScrollMetrics.self) { geometry in
                DockScrollMetrics(offset: max(0, geometry.contentOffset.y + geometry.contentInsets.top), height: geometry.containerSize.height)
            } action: { old, value in
                offset = value.offset
                if userScrolling, abs(old.height - value.height) < 1 { dock.scroll(to: value.offset) }
                else { dock.rebase(to: value.offset) }
            }
            .onScrollPhaseChange { _, phase in
                userScrolling = phase.isScrolling
                if userScrolling { dock.rebase(to: offset) } else { dock.endDrag() }
            }
        } else {
            scrollContent.onPreferenceChange(VerticalOffsetKey.self) { value in
                Task { @MainActor in
                    offset = max(0, -value)
                    if fingerTranslation != 0 { dock.drag(fingerTranslation, offset: offset) }
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                fingerTranslation = value.translation.height
                dock.drag(fingerTranslation, offset: offset)
            }.onEnded { _ in fingerTranslation = 0; dock.endDrag() })
        }
    }
    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    Color.clear.preference(key: VerticalOffsetKey.self, value: geometry.frame(in: .named(identity)).minY)
                }.frame(height: 0)
                content
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .coordinateSpace(name: identity)
        .background(preferences.background)
    }
}
