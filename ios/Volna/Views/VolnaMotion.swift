import SwiftUI

/// Navigation, player chrome and cover loading respect both motion preferences.
struct VolnaMotion {
    let reduce: Bool

    init(system: Bool, app: Bool) { reduce = system || app }

    var dock: Animation? { reduce ? nil : .spring(response: 0.34, dampingFraction: 0.90) }
    var selection: Animation? { reduce ? nil : .smooth(duration: 0.24) }
    var text: Animation? { reduce ? nil : .easeInOut(duration: 0.16) }
    var cover: Animation? { reduce ? nil : .easeOut(duration: 0.18) }

    var dockTransition: AnyTransition { reduce ? .identity : .move(edge: .bottom).combined(with: .opacity) }
    var textTransition: ContentTransition { reduce ? .identity : .opacity }
}
