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
    @EnvironmentObject private var dock: BottomDockState
    @State private var identity = UUID()
    @State private var offset: CGFloat = 0
    let isDetail: Bool
    let content: Content
    init(isDetail: Bool = false, @ViewBuilder content: () -> Content) {
        self.isDetail = isDetail; self.content = content()
    }
    var body: some View {
        trackedScroll
        .accessibilityIdentifier("music-scroll")
        .onAppear { dock.appear(identity, detail: isDetail); dock.rebase(to: offset) }
        .onDisappear { dock.disappear(identity) }
    }
    @ViewBuilder private var trackedScroll: some View {
        if #available(iOS 18.0, *) {
            scrollContent.onScrollGeometryChange(for: DockScrollMetrics.self) { geometry in
                DockScrollMetrics(offset: max(0, geometry.contentOffset.y + geometry.contentInsets.top), height: geometry.containerSize.height)
            } action: { old, value in
                offset = value.offset
                if abs(old.height - value.height) > 1 { dock.rebase(to: value.offset) }
                else { dock.scroll(to: value.offset) }
            }
        } else {
            scrollContent.onPreferenceChange(VerticalOffsetKey.self) { value in
                Task { @MainActor in offset = max(0, -value); dock.scroll(to: offset) }
            }
        }
    }
    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    Color.clear.preference(key: VerticalOffsetKey.self, value: geometry.frame(in: .named(identity)).minY)
                }.frame(height: 0)
                content
            }
        }
        .coordinateSpace(name: identity)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
            if value.translation.height > 12, value.translation.height > abs(value.translation.width) { dock.showNavigation() }
        })
    }
}
