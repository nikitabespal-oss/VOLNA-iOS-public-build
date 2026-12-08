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
    func resetScroll() { policy.reset(); scrollingHidden = false }
}

private struct VerticalOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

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
        ScrollView {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    Color.clear.preference(key: VerticalOffsetKey.self, value: geometry.frame(in: .named(identity)).minY)
                }.frame(height: 0)
                content
            }
        }
        .coordinateSpace(name: identity)
        .accessibilityIdentifier("music-scroll")
        .onPreferenceChange(VerticalOffsetKey.self) { value in
            Task { @MainActor in offset = max(0, -value) }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            dock.drag(value.translation.height, offset: offset)
        }.onEnded { _ in dock.endDrag() })
        .onAppear { dock.appear(identity, detail: isDetail) }
        .onDisappear { dock.disappear(identity) }
    }
}
