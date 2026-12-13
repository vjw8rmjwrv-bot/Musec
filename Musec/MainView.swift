import SwiftUI

enum Tab: CaseIterable {
    case lists, library, importer, settings
    var title: String { ["Lists", "Library", "Import", "Settings"][Tab.allCases.firstIndex(of: self)!] }
    var icon: String { ["music.note.list", "books.vertical.fill", "square.and.arrow.down.fill", "gearshape.fill"][Tab.allCases.firstIndex(of: self)!] }
}

func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
func timeString(_ t: Double) -> String { let s = Int(max(t, 0)); return String(format: "%02d:%02d", s / 60, s % 60) }
func durationText(_ t: Double) -> String {
    let s = Int(max(t, 0))
    if s >= 3600 { return "\(s / 3600)h \((s % 3600) / 60)m" }
    if s >= 60 { return "\(s / 60)m \(s % 60)s" }
    return "\(s)s"
}

/// Scales the whole interface (Display Zoom).
struct Zoomed<Content: View>: View {
    let scale: Double
    let content: Content
    init(scale: Double, @ViewBuilder content: () -> Content) {
        self.scale = scale
        self.content = content()
    }
    var body: some View {
        GeometryReader { g in
            content
                .frame(width: g.size.width / CGFloat(scale), height: g.size.height / CGFloat(scale))
                .scaleEffect(scale, anchor: .topLeading)
        }
    }
}

struct MainView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @StateObject private var orient = Orientation()
    @StateObject private var free = FreeSim()
    @State private var tab: Tab = .lists
    @State private var showSearch = false
    @State private var showNowPlaying = false
    @State private var showReorder = false
    @State private var frames: [String: CGRect] = [:]
    @AppStorage("extras.nogravity") private var noGrav = false
    @AppStorage("pet.on") private var petOn = false
    @AppStorage("ui.zoom") private var zoom = 1.0
    @AppStorage("btn.size") private var btnSize = 1.0
    @AppStorage("btn.look") private var btnLook = 1.0

    private func scaled(_ r: CGRect) -> CGRect {
        let z = CGFloat(zoom)
        return CGRect(x: r.minX * z, y: r.minY * z, width: r.width * z, height: r.height * z)
    }
    private var platforms: [CGRect] {
        if free.active { return [] }
        return ["tabbar", "mini", "btn0", "btn1", "btn2"].compactMap { frames[$0] }.map { scaled($0) }
    }

    var body: some View {
        ZStack {
            BackgroundLayer(angle: orient.angle)
            if tab != .lists { Color.black.ignoresSafeArea() }   // other tabs keep a solid page behind the widget and tab bar
            Zoomed(scale: zoom) { foreground }
            ParticleView()
            if petOn { PetOverlay(platforms: platforms) }
        }
        .coordinateSpace(name: "ui")
        .onPreferenceChange(UIFrameKey.self) { f in
            if !free.active { frames = f; free.frames = f }
        }
        .background(GeometryReader { g in
            Color.clear
                .onAppear { free.screen = CGSize(width: g.size.width / CGFloat(zoom), height: g.size.height / CGFloat(zoom)) }
                .onChange(of: g.size) { _, s in free.screen = CGSize(width: s.width / CGFloat(zoom), height: s.height / CGFloat(zoom)) }
                .onChange(of: zoom) { _, nz in free.screen = CGSize(width: g.size.width / CGFloat(nz), height: g.size.height / CGFloat(nz)) }
        })
        .environmentObject(free)
        .onAppear { free.enabled = noGrav }
        .onChange(of: noGrav) { _, on in free.enabled = on }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: player.current != nil)
        .animation(.easeInOut(duration: 0.2), value: tab)
        .sheet(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $showReorder) { ReorderView() }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingView()
                .presentationDetents([.fraction(0.92)])
                .presentationDragIndicator(.visible)
                .presentationBackground(.black)
        }
    }

    private var foreground: some View {
        VStack(spacing: 0) {
            if tab == .lists { TopBar(showReorder: $showReorder) }
            ZStack {
                switch tab {
                case .lists: CoverFlow(songs: library.songs, angle: orient.angle)
                case .library: LibraryView()
                case .importer: ImportView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if tab == .lists { controls }
            if player.current != nil {
                MiniPlayer(showNowPlaying: $showNowPlaying).reportFrame("mini")
                    .padding(.horizontal, 12).padding(.bottom, 12).freeFall("mini")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            TabBar(tab: $tab, angle: orient.angle)
        }
    }

    private var controls: some View {
        let extra = CGFloat(max(0, 1 - btnSize)) * 160 / CGFloat(zoom)
        return HStack(spacing: 12) {
            controlBox("magnifyingglass", 0) { showSearch = true }
            controlBox(player.isPlaying ? "pause.fill" : "play.fill", 1) { player.toggle(list: library.songs) }
            controlBox("shuffle", 2) { player.shuffle(list: library.songs) }
        }
        .padding(.horizontal, 12 + extra).padding(.bottom, 12)
    }

    private func controlBox(_ icon: String, _ i: Int, _ action: @escaping () -> Void) -> some View {
        let k = CGFloat(btnSize) / CGFloat(zoom)   // cancels Display Zoom so the size setting is independent
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22 * k, weight: .semibold))
                .foregroundStyle(theme.accent)
                .rotationEffect(.degrees(orient.angle))
                .animation(.easeInOut(duration: 0.35), value: orient.angle)
                .frame(maxWidth: .infinity)
                .frame(height: 60 * k)
                .background(ButtonBackground(look: btnLook, radius: 14 * k))
        }
        .buttonStyle(.plain)
        .reportFrame("btn\(i)").freeFall("btn\(i)")
    }
}

struct TopBar: View {
    @EnvironmentObject var theme: Theme
    @AppStorage("topbar.text") private var text = ""
    @Binding var showReorder: Bool

    var body: some View {
        ZStack {
            theme.topBar
                .background(alignment: .top) { theme.topBar.frame(height: 400).offset(y: -400) }   // runs off the top of the screen
                .reportFrame("topbar")
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 70)
                    .reportFrame("toptext").freeFall("toptext")
            }
            HStack {
                Spacer()
                Menu {
                    Button { showReorder = true } label: { Label("Reorder", systemImage: "arrow.up.arrow.down") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .reportFrame("topbtn").freeFall("topbtn")
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 58)
    }
}

struct ReorderView: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(library.songs) { s in SongRow(song: s) }
                    .onMove { library.songs.move(fromOffsets: $0, toOffset: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

struct TabBar: View {
    @Binding var tab: Tab
    let angle: Double
    @EnvironmentObject var theme: Theme
    var body: some View {
        HStack {
            ForEach(Array(Tab.allCases.enumerated()), id: \.offset) { i, t in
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
                .reportFrame("tab\(i)").freeFall("tab\(i)")
            }
        }
        .padding(.top, 8).padding(.bottom, 4)
        .background { barBackground }
    }

    private var barBackground: some View {
        Rectangle().fill(.ultraThinMaterial)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
            .background(alignment: .bottom) { Rectangle().fill(.ultraThinMaterial).frame(height: 300).offset(y: 300) }
            .reportFrame("tabbar")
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
                Spacer().frame(height: 40)
                ZStack {
                    ForEach(max(0, c - 5)...min(songs.count - 1, c + 5), id: \.self) { i in cover(i, size: size) }
                }
                .frame(width: w, height: size * 1.5)
                .reportFrame("covers").freeFall("covers")
                Spacer().frame(height: 14)
                VStack(spacing: 4) {
                    Text(songs[c].title).font(.system(size: 20, weight: .bold)).lineLimit(1)
                    Text(songs[c].artist).font(.system(size: 16)).foregroundStyle(.gray).lineLimit(1)
                }
                .padding(.horizontal, 24)
                .reportFrame("label").freeFall("label")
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
                CoverArt(song: player.current).frame(width: 52, height: 52).clipShape(Circle())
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
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color(white: 0.12).opacity(0.75), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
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
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            CoverArt(song: song).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.system(size: 17)).lineLimit(1)
                Text(song.artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }
            if let trailing {
                Spacer()
                Text(trailing).font(.system(size: 14)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

/// Flat colour at look = 1, translucent blurred tint (like iOS notifications) as look -> 0.
struct ButtonBackground: View {
    @EnvironmentObject var theme: Theme
    let look: Double
    let radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial).opacity(1 - look)
            shape.fill(theme.btnColor.opacity(0.22 + 0.78 * look))
        }
        .overlay(shape.strokeBorder(.white.opacity(0.14 * (1 - look)), lineWidth: 0.5))
    }
}
