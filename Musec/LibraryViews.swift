import SwiftUI
import UniformTypeIdentifiers

struct SettingsIcon: View {
    let name: String
    let color: Color
    var body: some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct SongListView: View {
    let title: String
    let filter: (Song) -> Bool
    var sort: ((Song, Song) -> Bool)? = nil
    var showTime = false
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    var body: some View {
        let base = library.songs.filter(filter)
        let items = sort.map { base.sorted(by: $0) } ?? base
        List {
            ForEach(items) { s in
                SongRow(song: s, trailing: showTime ? durationText(s.playTime ?? 0) : nil).contentShape(Rectangle())
                    .onTapGesture { player.play(s, in: items) }
                    .swipeActions {
                        Button(role: .destructive) { library.remove(s) } label: { Label("Delete", systemImage: "trash") }
                        Button { library.toggleFavourite(s.id) } label: { Label("Favourite", systemImage: "heart") }.tint(.pink)
                    }
            }
        }
        .navigationTitle(title)
        .overlay { if items.isEmpty { Text("No Songs").foregroundStyle(.secondary) } }
    }
}

struct LibraryView: View {
    @EnvironmentObject var library: Library
    var body: some View {
        NavigationStack {
            List {
                NavigationLink { SongListView(title: "Favourites", filter: { $0.isFavourite }) } label: {
                    Label { Text("Favourites") } icon: { SettingsIcon(name: "heart.fill", color: .pink) }
                }
                NavigationLink { SongListView(title: "Most Played", filter: { $0.plays > 0 || ($0.playTime ?? 0) > 0 }, sort: { ($0.playTime ?? 0) > ($1.playTime ?? 0) }, showTime: true) } label: {
                    Label { Text("Most Played") } icon: { SettingsIcon(name: "chart.bar.fill", color: .orange) }
                }
                NavigationLink { ArtistsView() } label: {
                    Label { Text("Artists") } icon: { SettingsIcon(name: "music.mic", color: .purple) }
                }
                NavigationLink { SongListView(title: "All Songs", filter: { _ in true }) } label: {
                    Label { Text("All Songs") } icon: { SettingsIcon(name: "music.note", color: .blue) }
                }
            }
            .navigationTitle("Library")
        }
    }
}

struct ArtistsView: View {
    @EnvironmentObject var library: Library
    var body: some View {
        let artists = Array(Set(library.songs.map { $0.artist })).sorted()
        List(artists, id: \.self) { a in
            NavigationLink(a) { SongListView(title: a, filter: { $0.artist == a }) }
        }
        .navigationTitle("Artists")
    }
}

