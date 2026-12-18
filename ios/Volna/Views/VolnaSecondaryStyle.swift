import SwiftUI

enum VolnaSecondaryInk {
    static let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
    static let ink = Color(red: 0.07, green: 0.067, blue: 0.063)
    static let line = Color.white.opacity(0.13)
    static let quiet = Color.white.opacity(0.62)
    static let inset: CGFloat = 22

    static func label(_ value: String) -> some View {
        Text(value)
            .font(.caption2.weight(.semibold).monospaced())
            .tracking(1.45)
            .foregroundStyle(quiet)
    }
}

struct VolnaSecondaryHeading: View {
    private let index: String
    private let title: String
    private let subtitle: String?
    @EnvironmentObject private var preferences: AppPreferences
    @ScaledMetric(relativeTo: .largeTitle) private var size = 43.0

    init(index: String, title: String, subtitle: String? = nil) {
        self.index = index; self.title = title; self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Rectangle().fill(preferences.accent).frame(width: 14, height: 1.5).accessibilityHidden(true)
                VolnaSecondaryInk.label(index)
            }
            Text(title)
                .font(.system(size: min(96, size), weight: .semibold))
                .tracking(-min(2, size * 0.04))
                .foregroundStyle(VolnaSecondaryInk.paper)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(VolnaSecondaryInk.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func volnaSecondaryPlate(radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(.white.opacity(0.058), in: shape)
            .overlay { shape.strokeBorder(VolnaSecondaryInk.line, lineWidth: 0.75).allowsHitTesting(false) }
    }
}
