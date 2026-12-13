import SwiftUI
import AVFoundation

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var fill = true
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return v
    }
    func updateUIView(_ v: PlayerUIView, context: Context) {}
}

private struct WidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct Marquee: View {
    let text: String
    let font: Font
    var color: Color = .white
    let height: CGFloat
    @State private var tw: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let overflow = max(0, tw - geo.size.width)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: overflow == 0)) { ctx in
                Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
                    .background(GeometryReader { g in Color.clear.preference(key: WidthKey.self, value: g.size.width) })
                    .offset(x: offset(overflow, ctx.date.timeIntervalSinceReferenceDate))
                    .frame(width: geo.size.width, alignment: .leading)
            }
        }
        .onPreferenceChange(WidthKey.self) { tw = $0 }
        .frame(height: height)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.03),
                                     .init(color: .white, location: 0.94), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }

    private func offset(_ overflow: CGFloat, _ t: Double) -> CGFloat {
        guard overflow > 0 else { return 0 }
        let travel = Double(overflow) + 16
        let move = travel / 35
        let cycle = 2 * (move + 1)
        let x = t.truncatingRemainder(dividingBy: cycle)
        if x < 1 { return 0 }
        if x < 1 + move { return -CGFloat(travel * (x - 1) / move) }
        if x < 2 + move { return -CGFloat(travel) }
        return -CGFloat(travel * (1 - (x - 2 - move) / move))
    }
}

struct CapsuleSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var knob: CGFloat = 26
    var onEnd: (() -> Void)? = nil
    var body: some View {
        GeometryReader { g in
            let span = range.upperBound - range.lowerBound
            let frac = span > 0 ? (value - range.lowerBound) / span : 0
            let w = max(1, g.size.width - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 6)
                Circle().fill(.white).frame(width: knob, height: knob).offset(x: w * CGFloat(min(max(frac, 0), 1)))
            }
            .frame(height: g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let f = min(max(Double((v.location.x - knob / 2) / w), 0), 1)
                    value = range.lowerBound + f * span
                }
                .onEnded { _ in onEnd?() })
        }
        .frame(height: knob)
    }
}

struct EQPanel: View {
    @EnvironmentObject var player: Player
    private let labels = ["60", "230", "910", "3.6k", "14k"]
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Equalizer").font(.headline)
                Spacer()
                Button("Bass Boost") { player.bassBoost() }.font(.subheadline)
                Button("Reset") { player.resetEQ() }.font(.subheadline).padding(.leading, 8)
            }
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { i in
                    VStack(spacing: 6) {
                        Text("\(Int(player.bands[i])) dB").font(.system(size: 11)).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(player.bands[i]) }, set: { player.bands[i] = Float($0) }), in: -12...12)
                            .frame(width: 180)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 40, height: 180)
                        Text(labels[i]).font(.system(size: 12))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
    }
}

struct NowPlayingView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    enum Panel { case art, eq, queue }
    @State private var panel: Panel = .art
    @State private var scrubbing = false
    @State private var scrubValue = 0.0

    var body: some View {
        let song = player.current
        let fav = library.songs.first { $0.id == song?.id }?.isFavourite ?? false
        ZStack {
            CoverArt(song: song).scaleEffect(1.6).blur(radius: 70)
                .overlay(Color.black.opacity(0.5)).ignoresSafeArea()
            VStack(spacing: 18) {
                area(song)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.horizontal, 24).padding(.top, 36)
                titleRow(song, fav)
                progress
                transport
                CapsuleSlider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), range: 0...1, knob: 22)
                    .padding(.horizontal, 32)
                bottomBar
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private func area(_ song: Song?) -> some View {
        switch panel {
        case .art:
            if song?.isVideo == true {
                ZStack { Color.black; PlayerLayerView(player: player.video, fill: false) }
            } else {
                CoverArt(song: song)
            }
        case .eq:
            EQPanel().background(.ultraThinMaterial)
        case .queue:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(library.songs) { s in
                        SongRow(song: s)
                            .foregroundStyle(s.id == song?.id ? theme.accent : .white)
                            .contentShape(Rectangle())
                            .onTapGesture { player.play(s, in: library.songs) }
                    }
                }.padding(14)
            }
            .background(.ultraThinMaterial)
        }
    }

    private func circleIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18, weight: .bold))
            .frame(width: 44, height: 44).background(.white.opacity(0.16), in: Circle())
    }

    private func titleRow(_ song: Song?, _ fav: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Marquee(text: song?.title ?? "", font: .system(size: 22, weight: .bold), height: 28)
                Marquee(text: song?.artist ?? "", font: .system(size: 19, weight: .medium), color: .white.opacity(0.7), height: 26)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { if let id = song?.id { library.toggleFavourite(id) } } label: {
                circleIcon(fav ? "heart.fill" : "heart").foregroundStyle(fav ? .pink : .white)
            }
            Menu {
                Button(role: .destructive) {
                    if let s = song { dismiss(); library.remove(s) }
                } label: { Label("Remove from Library", systemImage: "trash") }
            } label: { circleIcon("ellipsis") }
        }
        .padding(.horizontal, 24)
    }

    private var progress: some View {
        VStack(spacing: 6) {
            CapsuleSlider(
                value: Binding(get: { scrubbing ? scrubValue : player.currentTime }, set: { scrubbing = true; scrubValue = $0 }),
                range: 0...max(player.duration, 1), knob: 24
            ) { player.seek(scrubValue); scrubbing = false }
            HStack {
                Text(timeString(player.currentTime))
                Spacer()
                Text(player.infoText)
                Spacer()
                Text("-" + timeString(player.duration - player.currentTime))
            }
            .font(.system(size: 14)).foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 28)
    }

    private var transport: some View {
        HStack {
            Button { player.repeatOne.toggle() } label: {
                Image(systemName: player.repeatOne ? "repeat.1" : "repeat").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(player.repeatOne ? theme.accent : .white.opacity(0.5))
            }
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 36)) }
            Spacer()
            Button { player.toggle(list: library.songs) } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 50))
            }
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 36)) }
            Spacer()
            Button { player.shuffleOn.toggle() } label: {
                Image(systemName: "shuffle").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(player.shuffleOn ? theme.accent : .white.opacity(0.5))
            }
        }
        .padding(.horizontal, 28)
    }

    private var bottomBar: some View {
        HStack {
            Button { player.volume = player.volume > 0 ? 0 : 1 } label: {
                Image(systemName: player.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }
            Spacer()
            Button { panel = panel == .eq ? .art : .eq } label: {
                Image(systemName: "slider.vertical.3").foregroundStyle(panel == .eq ? theme.accent : .white.opacity(0.6))
            }
            Spacer()
            Button { panel = panel == .queue ? .art : .queue } label: {
                Image(systemName: "list.bullet").foregroundStyle(panel == .queue ? theme.accent : .white.opacity(0.6))
            }
            Spacer()
            Button { dismiss() } label: { Image(systemName: "chevron.down.circle.fill").foregroundStyle(.white) }
        }
        .font(.system(size: 26))
        .foregroundStyle(.white.opacity(0.6))
        .padding(.horizontal, 32)
    }
}
