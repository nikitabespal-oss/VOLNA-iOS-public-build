import SwiftUI

/// The catalogue keeps artwork in colour while the surrounding typography stays neutral.
enum EditorialCatalogInk {
    static let paper = Color(white: 0.96)
    static let secondary = Color(white: 0.72)
    static let rule = Color.white.opacity(0.13)
    static let surface = Color(white: 0.085)
}

struct EditorialCatalogOverline: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(.caption2, design: .monospaced, weight: .semibold))
            .tracking(1.7)
            .foregroundStyle(EditorialCatalogInk.secondary)
    }
}

struct EditorialCatalogHeading: View {
    @EnvironmentObject private var preferences: AppPreferences
    @ScaledMetric(relativeTo: .largeTitle) private var mastheadSize: CGFloat = 48
    let title: String
    var eyebrow: String? = nil
    var isMasthead = false
    var titleIdentifier: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: isMasthead ? 8 : 4) {
            if let eyebrow {
                EditorialCatalogOverline(title: eyebrow)
            }
            if let titleIdentifier { titleView.accessibilityIdentifier(titleIdentifier) }
            else { titleView }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleView: some View {
        Text(title)
            .font(isMasthead
                  ? .system(size: mastheadSize, weight: .bold, design: preferences.settings.font.design)
                  : .title2.weight(.bold))
            .tracking(isMasthead ? -min(2, mastheadSize * 0.033) : -0.5)
            .foregroundStyle(EditorialCatalogInk.paper)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct EditorialCatalogRule: View {
    var body: some View {
        Rectangle().fill(EditorialCatalogInk.rule).frame(height: 1).accessibilityHidden(true)
    }
}

struct EditorialCatalogArtwork: View {
    @EnvironmentObject private var preferences: AppPreferences
    let url: URL?
    let seed: String
    var glyph = "record.circle"
    var maxDecodePixels: CGFloat = 1120
    var radius: CGFloat? = nil

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                EditorialCatalogInk.surface
                if let url { CachedCoverImage(url: url, maxDecodePixels: maxDecodePixels) }
                else if seed.hasPrefix("demo-") {
                    Image("DemoCover").resizable().scaledToFit()
                } else {
                    Image(systemName: glyph)
                        .font(.system(size: min(52, max(16, geometry.size.width * 0.22)), weight: .ultraLight))
                        .foregroundStyle(EditorialCatalogInk.secondary)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: radius ?? CGFloat(preferences.settings.coverRadius), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius ?? CGFloat(preferences.settings.coverRadius), style: .continuous)
                    .strokeBorder(EditorialCatalogInk.rule, lineWidth: 0.6)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct EditorialCatalogQuietState: View {
    let title: String
    let detail: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            EditorialCatalogRule()
            Label(title, systemImage: icon)
                .font(.headline.weight(.semibold))
                .padding(.top, 5)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(EditorialCatalogInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
