import SwiftUI

struct ArtistSelectionList: View {
    @EnvironmentObject private var preferences: AppPreferences
    let artists: [Artist]
    var body: some View {
        List(artists) { artist in
            NavigationLink(value: MusicRoute.artist(artist.id.value)) {
                HStack(spacing: 14) {
                    ArtworkView(url: artist.artworkURL, seed: artist.id.value, radius: 24).frame(width: 48, height: 48)
                    Text(artist.name).font(.headline)
                }.padding(.vertical, 6)
            }.accessibilityIdentifier("choose-artist-" + artist.id.value)
        }.scrollContentBackground(.hidden).background(preferences.background).navigationTitle("Исполнители")
    }
}
