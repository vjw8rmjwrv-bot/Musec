import SwiftUI

enum Tab: CaseIterable {
    case lists, library, importer, settings
    var title: String { ["Lists", "Library", "Import", "Settings"][Tab.allCases.firstIndex(of: self)!] }
    var icon: String { ["music.note.list", "books.vertical.fill", "square.and.arrow.down.fill", "gearshape.fill"][Tab.allCases.firstIndex(of: self)!] }
}

func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
func timeString(_ t: Double) -> String { let s = Int(max(t, 0)); return String(format: "%02d:%02d", s / 60, s % 60) }

struct MainView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @StateObject private var orient = Orientation()
    @State private var tab: Tab = .lists
    @State private var showSearch = false
    @State private var showNowPlaying = false
    @StateObject private var free = FreeSim()
    @State private var frames: [String: CGRect] = [:]
    @AppStorage("extras.nogravity") private var noGrav = false
    @AppStorage("pet.on") private var petOn = false
    private var platforms: [CGRect] {
        free.active ? [] : ["tabbar", "mini", "controls"].compactMap { frames[$0] }
    }

    var body: some View {
        ZStack {
            BackgroundLayer(angle: orient.angle)
            VStack(spacing: 0) {
                ZStack {
                    switch tab {
                    case .lists: CoverFlow(songs: library.songs, angle: orient.angle)
                    case .library: LibraryView()
                    case .importer: ImportView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .reportFrame("content").freeFall("content")

                if tab == .lists { controls.reportFrame("controls").freeFall("controls") }
                if player.current != nil {
                    MiniPlayer(showNowPlaying: $showNowPlaying).reportFrame("mini")
                        .padding(.horizontal, 12).padding(.bottom, 6).freeFall("mini")
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                TabBar(tab: $tab, angle: orient.angle).reportFrame("tabbar").freeFall("tabbar")
            }
            ParticleView(platforms: platforms)
            if petOn { PetOverlay(platforms: platforms) }
            if free.active {
                VStack {
                    Button { free.restore() } label: {
                        Label("Restore UI", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(.top, 8)
                    Spacer()
                }
            }
        }
        .coordinateSpace(name: "ui")
        .onPreferenceChange(UIFrameKey.self) { f in
            if !free.active { frames = f; free.frames = f }
        }
        .background(GeometryReader { g in
            Color.clear
                .onAppear { free.screen = g.size }
                .onChange(of: g.size) { _, s in free.screen = s }
        })
        .environmentObject(free)
        .onAppear { free.enabled = noGrav }
        .onChange(of: noGrav) { _, on in free.enabled = on }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: player.current != nil)
        .sheet(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingView()
                .presentationDetents([.fraction(0.92)])
                .presentationDragIndicator(.visible)
                .presentationBackground(.black)
        }
    }

    private var controls: some View {
        HStack {
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
            Spacer()
            Button { player.toggle(list: library.songs) } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
            Spacer()
            Button { player.shuffle(list: library.songs) } label: { Image(systemName: "shuffle") }
        }
        .font(.system(size: 22, weight: .semibold))
        .foregroundStyle(theme.accent)
        .rotationEffect(.degrees(0))
        .padding(.horizontal, 44).padding(.vertical, 12)
    }
}

struct TabBar: View {
    @Binding var tab: Tab
    let angle: Double
    @EnvironmentObject var theme: Theme
    var body: some View {
        HStack {
            ForEach(Tab.allCases, id: \.self) { t in
                Button { tab = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 22))
                        Text(t.title).font(.system(size: 10, weight: .medium))
                    }
                    .rotationEffect(.degrees(angle))
                    .animation(.easeInOut(duration: 0.35), value: angle)
                    .foregroundStyle(tab == t ? theme.accent : Color.gray)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.top, 8).padding(.bottom, 4)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
    }
}

struct CoverArt: View {
    let song: Song?
    var body: some View {
        GeometryReader { g in
            if let s = song, let img = CoverCache.image(for: s) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.3), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: g.size.width * 0.35)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}

struct CoverFlow: View {
    let songs: [Song]
    let angle: Double
    @EnvironmentObject var player: Player
    @State private var pos: Double = 0
    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { g in
            let land = abs(angle) == 90
            let w = land ? g.size.height : g.size.width
            let h = land ? g.size.width : g.size.height
            content(w: w, h: h)
                .frame(width: w, height: h)
                .rotationEffect(.degrees(angle))
                .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .animation(.easeInOut(duration: 0.35), value: angle)
        .onChange(of: songs.count) { _, n in pos = clamp(pos, 0, Double(max(0, n - 1))) }
    }

    @ViewBuilder private func content(w: CGFloat, h: CGFloat) -> some View {
        if songs.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "music.note.list").font(.system(size: 56))
                Text("No Songs").font(.title2.bold())
                Text("Add MP3s from the Import tab.").foregroundStyle(.secondary)
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(width: w, height: h)
        } else {
            let size = min(w * 0.52, h * 0.40)
            let step = Double(size) * 0.4
            let c = min(max(Int(pos.rounded()), 0), songs.count - 1)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ZStack {
                    ForEach(max(0, c - 5)...min(songs.count - 1, c + 5), id: \.self) { i in cover(i, size: size) }
                }
                .frame(width: w, height: size * 1.5)
                Spacer().frame(height: 14)
                VStack(spacing: 4) {
                    Text(songs[c].title).font(.system(size: 20, weight: .bold)).lineLimit(1)
                    Text(songs[c].artist).font(.system(size: 16)).foregroundStyle(.gray).lineLimit(1)
                }
                .padding(.horizontal, 24)
                Spacer(minLength: 0)
            }
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        if dragStart == nil { dragStart = pos }
                        pos = clamp((dragStart ?? pos) - Double(v.translation.width) / step, 0, Double(songs.count - 1))
                    }
                    .onEnded { v in
                        let start = dragStart ?? pos
                        let delta = clamp(-Double(v.predictedEndTranslation.width) / step, -6, 6)
                        let target = clamp(start + delta, 0, Double(songs.count - 1)).rounded()
                        dragStart = nil
                        withAnimation(.interpolatingSpring(stiffness: 120, damping: 16)) { pos = target }
                    }
            )
        }
    }

    private func cover(_ i: Int, size: CGFloat) -> some View {
        let d = Double(i) - pos
        let c = clamp(d, -1, 1)
        let x = c * Double(size) * 0.62 + (d - c) * Double(size) * 0.28
        return VStack(spacing: 2) {
            CoverArt(song: songs[i]).frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            CoverArt(song: songs[i]).frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .scaleEffect(y: -1)
                .opacity(0.25)
                .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
                .frame(height: size * 0.4, alignment: .top)
                .clipped()
        }
        .rotation3DEffect(.degrees(-c * 62), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .scaleEffect(1 - abs(c) * 0.08)
        .offset(x: x)
        .zIndex(-abs(d))
        .onTapGesture {
            if i == Int(pos.rounded()) { player.play(songs[i], in: songs) }
            else { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { pos = Double(i) } }
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @Binding var showNowPlaying: Bool
    var body: some View {
        HStack(spacing: 12) {
            Button { showNowPlaying = true } label: {
                CoverArt(song: player.current).frame(width: 46, height: 46).clipShape(Circle())
            }.buttonStyle(.plain)
            Text(player.current?.title ?? "")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .mask(LinearGradient(stops: [.init(color: .white, location: 0.82), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 22) {
                Button { player.previous() } label: { Image(systemName: "backward.fill") }
                Button { player.toggle(list: library.songs) } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                Button { player.next() } label: { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 22)).foregroundStyle(.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(white: 0.12).opacity(0.7), in: Capsule())
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
    }
}

struct SearchView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @State private var q = ""
    var body: some View {
        NavigationStack {
            let results = q.isEmpty ? library.songs : library.songs.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) }
            List(results) { s in
                SongRow(song: s).contentShape(Rectangle())
                    .onTapGesture { player.play(s, in: library.songs); dismiss() }
            }
            .listStyle(.plain)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always))
        }
    }
}

struct SongRow: View {
    let song: Song
    var body: some View {
        HStack(spacing: 12) {
            CoverArt(song: song).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.system(size: 17)).lineLimit(1)
                Text(song.artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}
