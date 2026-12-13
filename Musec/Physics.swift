import SwiftUI
import CoreMotion

struct UIFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func reportFrame(_ id: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: UIFrameKey.self, value: [id: g.frame(in: .named("ui"))])
        })
    }
    func freeFall(_ id: String) -> some View { modifier(FreeFall(id: id)) }
}

/// "No Gravity": flick the phone to unanchor every UI object; flick again and they spring back.
final class FreeSim: ObservableObject {
    @Published var active = false
    @Published var enabled = false {
        didSet { enabled ? startMotion() : stopMotion() }
    }
    var frames: [String: CGRect] = [:]
    var screen = CGSize(width: 390, height: 780)
    var gravity = CGVector(dx: 0, dy: 1)

    private struct B { var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, a = 0.0, w = 0.0, gm = 1.0 }
    private var bodies: [String: B] = [:]
    private var last: TimeInterval = 0
    private var restoring = false
    private var lastToggle: TimeInterval = 0
    private let motion = CMMotionManager()

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            self.gravity = CGVector(dx: m.gravity.x, dy: -m.gravity.y)
            let a = m.userAcceleration
            let now = Date().timeIntervalSinceReferenceDate
            if sqrt(a.x * a.x + a.y * a.y + a.z * a.z) > 2.2, now - self.lastToggle > 1.2, !self.restoring {
                self.lastToggle = now
                if self.active { self.restoring = true } else { self.trigger(CGVector(dx: a.x, dy: -a.y)) }
            }
        }
    }
    private func stopMotion() {
        motion.stopDeviceMotionUpdates()
        active = false; restoring = false; bodies = [:]
    }

    private func trigger(_ k: CGVector) {
        guard enabled, !active, !frames.isEmpty else { return }
        bodies = [:]
        for id in frames.keys where id != "tabbar" && id != "topbar" {
            var b = B()
            b.vx = k.dx * 500 + .random(in: -300...300)
            b.vy = k.dy * 500 + .random(in: -300...300) - 150
            b.w = .random(in: -1.5...1.5)
            b.gm = .random(in: 0.8...1.2)
            bodies[id] = b
        }
        last = 0; restoring = false; active = true
    }

    func state(_ id: String, now: TimeInterval) -> (x: Double, y: Double, a: Double) {
        guard active else { return (0, 0, 0) }
        if now != last { step(now) }
        let b = bodies[id] ?? B()
        return (b.x, b.y, b.a)
    }

    private func step(_ now: TimeInterval) {
        let dt = last == 0 ? 0 : min(0.04, now - last)
        last = now
        let g = 2200.0
        for (id, var b) in bodies {
            guard let f = frames[id] else { continue }
            if restoring {
                // damped spring back to the original spot, with a little rebound
                let k = 140.0, c = 12.0
                b.vx += (-k * b.x - c * b.vx) * dt
                b.vy += (-k * b.y - c * b.vy) * dt
                b.w += (-k * b.a - c * b.w) * dt
                b.x += b.vx * dt; b.y += b.vy * dt; b.a += b.w * dt
            } else {
                b.vx += gravity.dx * g * b.gm * dt
                b.vy += gravity.dy * g * b.gm * dt
                b.vx *= 1 - 0.3 * dt; b.vy *= 1 - 0.3 * dt
                b.x += b.vx * dt; b.y += b.vy * dt
                b.a += b.w * dt; b.w *= 1 - 1.5 * dt
                let minX = Double(-f.minX), maxX = Double(screen.width - f.maxX)
                let minY = Double(-f.minY), maxY = Double(screen.height - f.maxY)
                if b.x < minX { b.x = minX; b.vx = abs(b.vx) * 0.55; b.w += b.vy * 0.0004 }
                else if b.x > maxX { b.x = maxX; b.vx = -abs(b.vx) * 0.55; b.w -= b.vy * 0.0004 }
                if b.y < minY { b.y = minY; b.vy = abs(b.vy) * 0.55; b.w += b.vx * 0.0004 }
                else if b.y > maxY { b.y = maxY; b.vy = -abs(b.vy) * 0.55; b.vx *= 0.96; b.w -= b.vx * 0.0004 }
            }
            bodies[id] = b
        }
        if restoring, bodies.values.allSatisfy({ abs($0.x) < 0.6 && abs($0.y) < 0.6 && abs($0.vx) < 8 && abs($0.vy) < 8 && abs($0.a) < 0.01 }) {
            DispatchQueue.main.async { self.active = false; self.restoring = false; self.bodies = [:] }
        }
    }
}

struct FreeFall: ViewModifier {
    let id: String
    @EnvironmentObject var free: FreeSim
    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !free.active)) { ctx in
            let s = free.state(id, now: ctx.date.timeIntervalSinceReferenceDate)
            content.offset(x: s.x, y: s.y).rotationEffect(.radians(s.a))
        }
    }
}
