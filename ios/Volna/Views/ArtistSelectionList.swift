import SwiftUI

struct ArtistSelectionList: View {
    @EnvironmentObject private var preferences: AppPreferences
    let artists: [Artist]
    var body: some View {
        List(artists) { artist in
            NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                HStack(spacing: 14) {
                    ArtistPortrait(artist: artist, radius: 11).frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(artist.name).font(.headline)
                        Text("Страница артиста").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 6)
            }.accessibilityIdentifier("choose-artist-" + artist.id.value)
        }.scrollContentBackground(.hidden).background(preferences.background).navigationTitle("Исполнители")
    }
}
