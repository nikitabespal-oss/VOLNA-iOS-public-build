import SwiftUI

struct ArtistSelectionList: View {
    @EnvironmentObject private var preferences: AppPreferences
    let artists: [Artist]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditorialCatalogHeading(title: "Исполнители", eyebrow: "Участники записи", isMasthead: true)
                    .accessibilityHidden(true)
                LazyVStack(spacing: 0) {
                    EditorialCatalogRule()
                    ForEach(artists) { artist in
                        NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                            HStack(spacing: 13) {
                                ArtistPortrait(artist: artist, radius: 9).frame(width: 55, height: 55)
                                Text(artist.name).font(.headline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold))
                                    .foregroundStyle(preferences.accent).accessibilityHidden(true)
                            }.padding(.vertical, 9).frame(minHeight: 49).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityIdentifier("choose-artist-" + artist.id.value)
                        EditorialCatalogRule()
                    }
                }
            }.pagePadding().padding(.vertical, 17)
        }
        .background(preferences.background)
        .navigationTitle("Исполнители").navigationBarTitleDisplayMode(.inline)

    }
}
