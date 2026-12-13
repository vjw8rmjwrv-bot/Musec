import SwiftUI
import AVFoundation

// MARK: Background

struct LoopingVideoView: UIViewRepresentable {
    let url: URL
    final class Coordinator { var player: AVQueuePlayer?; var looper: AVPlayerLooper? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        let p = AVQueuePlayer()
        p.isMuted = true
        context.coordinator.looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: url))
        context.coordinator.player = p
        v.playerLayer.player = p
        v.playerLayer.videoGravity = .resizeAspectFill
        p.play()
        return v
    }
    func updateUIView(_ v: PlayerUIView, context: Context) {}
}

struct BackgroundLayer: View {
    @EnvironmentObject var theme: Theme
    let angle: Double
    var body: some View {
        GeometryReader { g in
            let land = abs(angle) == 90
            let w = land ? g.size.height : g.size.width
            let h = land ? g.size.width : g.size.height
            ZStack {
                theme.background
                if theme.bgKind == "photo", let img = UIImage(contentsOfFile: Paths.bgPhoto.path) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: w, height: h).clipped()
                } else if theme.bgKind == "video", FileManager.default.fileExists(atPath: Paths.bgVideo.path) {
                    LoopingVideoView(url: Paths.bgVideo).frame(width: w, height: h)
                }
            }
            .frame(width: w, height: h)
            .rotationEffect(.degrees(angle))
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: angle)
        .id(theme.bgVersion)
    }
}

// MARK: Particles

struct PParams: Codable, Equatable {
    var degree = 0.0
    var intensity = 0.5
    var size = 1.0
    var amount = 120.0
    var speed = 1.0
    var opacity = 0.9
    var color = "FFFFFF"
}

struct PState: Codable, Equatable {
    var kind = "off"
    var params: [String: PParams] = [
        "snow": PParams(),
        "rain": PParams(degree: 8, amount: 220, opacity: 0.6, color: "9CC9FF"),
        "leaves": PParams(size: 1.6, amount: 40, color: "E8892B"),
        "custom": PParams(amount: 30)
    ]
}

final class ParticleSettings: ObservableObject {
    @Published var state: PState {
        didSet { if let d = try? JSONEncoder().encode(state) { UserDefaults.standard.set(d, forKey: "particles") } }
    }
    @Published var image: UIImage?
    init() {
        if let d = UserDefaults.standard.data(forKey: "particles"), let s = try? JSONDecoder().decode(PState.self, from: d) { state = s }
        else { state = PState() }
        image = UIImage(contentsOfFile: Paths.particlePic.path)
    }
    func binding(_ kp: WritableKeyPath<PParams, Double>) -> Binding<Double> {
        Binding(get: { self.state.params[self.state.kind]?[keyPath: kp] ?? 0 },
                set: { self.state.params[self.state.kind]?[keyPath: kp] = $0 })
    }
    var colorBinding: Binding<Color> {
        Binding(get: { Color(hex: self.state.params[self.state.kind]?.color ?? "FFFFFF") },
                set: { self.state.params[self.state.kind]?.color = $0.hex })
    }
}

final class ParticleSim {
    struct P { var x: Double; var y: Double; var phase: Double; var rot: Double; var k: Double }
    var items: [P] = []
    var last: TimeInterval = 0
    var depth = 0.0

    private func spawn(_ size: CGSize, anywhere: Bool) -> P {
        P(x: .random(in: 0...max(1, size.width)), y: anywhere ? .random(in: 0...max(1, size.height)) : -20,
          phase: .random(in: 0...6.28), rot: .random(in: 0...6.28), k: .random(in: 0.6...1.4))
    }

    func update(now: TimeInterval, size: CGSize, kind: String, p: PParams) {
        let dt = last == 0 ? 0 : min(0.05, now - last)
        last = now
        if kind == "snow" { depth = min(10 * sqrt(p.size), depth + dt * 0.35 * (p.amount / 120) * p.opacity) }
        else { depth = max(0, depth - dt * 3) }
        let n = Int(p.amount)
        while items.count < n { items.append(spawn(size, anywhere: true)) }
        if items.count > n { items.removeLast(items.count - n) }
        let base: Double = kind == "rain" ? 700 : (kind == "leaves" ? 70 : 55)
        let vy0 = base * p.speed
        let slant = tan(p.degree * .pi / 180)
        for i in items.indices {
            var q = items[i]
            let vy = vy0 * q.k
            let falling = kind != "rain"
            q.phase += falling ? dt * 1.5 * q.k : 0
            let sway = falling ? sin(q.phase) * 25 * p.intensity : 0
            q.x += (vy * slant + sway) * dt
            q.y += vy * dt
            q.rot += dt * 2 * q.k
            if q.y > size.height + 20 { q.y = -20; q.x = .random(in: 0...max(1, size.width)) }
            if q.x > size.width + 20 { q.x = -20 } else if q.x < -20 { q.x = size.width + 20 }
            items[i] = q
        }
    }

    func drawCaps(_ gc: inout GraphicsContext, _ rects: [CGRect], color: Color, opacity: Double) {
        guard depth > 0.3 else { return }
        var path = Path()
        for r in rects {
            let inset = min(r.height / 2, 22.0)
            let x0 = r.minX + inset, x1 = r.maxX - inset
            guard x1 > x0 else { continue }
            path.move(to: CGPoint(x: x0, y: r.minY + 1))
            var x = x0
            while x <= x1 {
                let n = 0.65 + 0.35 * sin(x * 0.09 + 1.3) * cos(x * 0.043)
                path.addLine(to: CGPoint(x: x, y: r.minY - depth * n))
                x += 5
            }
            path.addLine(to: CGPoint(x: x1, y: r.minY + 1))
            path.closeSubpath()
        }
        gc.fill(path, with: .color(color.opacity(min(1, opacity + 0.1))))
    }

    func draw(_ gc: inout GraphicsContext, kind: String, p: PParams, color: Color, symbol: GraphicsContext.ResolvedSymbol?) {
        let col = color.opacity(p.opacity)
        switch kind {
        case "snow":
            var path = Path()
            for q in items {
                let r = 2.5 * p.size * q.k
                path.addEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
            }
            gc.fill(path, with: .color(col))
        case "rain":
            var path = Path()
            let slant = tan(p.degree * .pi / 180)
            let len = (10 + 30 * p.intensity) * p.size
            for q in items {
                path.move(to: CGPoint(x: q.x, y: q.y))
                path.addLine(to: CGPoint(x: q.x - len * slant * q.k, y: q.y - len * q.k))
            }
            gc.stroke(path, with: .color(col), style: StrokeStyle(lineWidth: 1.2 * p.size, lineCap: .round))
        case "leaves":
            var path = Path()
            for q in items {
                let w = 14 * p.size * (0.35 + 0.65 * abs(cos(q.phase)))
                let h = 7 * p.size
                let t = CGAffineTransform(translationX: q.x, y: q.y).rotated(by: q.rot)
                path.addPath(Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)).applying(t))
            }
            gc.fill(path, with: .color(col))
        default:
            guard let s = symbol else { return }
            for q in items {
                var c = gc
                c.opacity = p.opacity
                c.translateBy(x: q.x, y: q.y)
                c.rotate(by: .radians(sin(q.phase) * 0.5))
                let sc = p.size * q.k * 0.5
                c.scaleBy(x: sc, y: sc)
                c.draw(s, at: .zero)
            }
        }
    }
}

struct ParticleView: View {
    @EnvironmentObject var ps: ParticleSettings
    let platforms: [CGRect]
    @State private var sim = ParticleSim()
    init(platforms: [CGRect] = []) { self.platforms = platforms }
    var body: some View {
        if ps.state.kind != "off", let p = ps.state.params[ps.state.kind] {
            let kind = ps.state.kind
            let color = Color(hex: p.color)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                Canvas { gc, size in
                    sim.update(now: tl.date.timeIntervalSinceReferenceDate, size: size, kind: kind, p: p)
                    if kind == "snow" { sim.drawCaps(&gc, platforms, color: color, opacity: p.opacity) }
                    let sym = gc.resolveSymbol(id: 0)
                    sim.draw(&gc, kind: kind, p: p, color: color, symbol: sym)
                } symbols: {
                    Image(uiImage: ps.image ?? UIImage(systemName: "snowflake")!)
                        .resizable().scaledToFit().frame(width: 64, height: 64).tag(0)
                }
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
        }
    }
}
