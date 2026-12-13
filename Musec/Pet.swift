import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

final class PetSim {
    var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0
    var size = 70.0
    var held = false, grounded = false
    var climbing = 0
    var facing = 1.0
    var gx = 0.0, gy = 0.0
    var bubbleText = "", bubbleUntil = 0.0
    private var inited = false
    private var last = 0.0, nextAI = 0.0, walkVx = 0.0, climbUntil = 0.0, nextBubble = 0.0

    func grab() { held = true; climbing = 0; vx = 0; vy = 0 }
    func release(vx: Double, vy: Double) {
        held = false
        self.vx = max(-2600, min(2600, vx))
        self.vy = max(-2600, min(2600, vy))
        walkVx = 0
        nextAI = last + 1
    }

    private func land(_ ny: Double) {
        y = ny
        if vy > 350 { vy = -vy * 0.4 } else { vy = 0; grounded = true }
    }

    func step(now: Double, screen: CGSize, platforms: [CGRect], gravity: CGVector?, size: Double, interval: Double, text: String) {
        self.size = size
        if !inited { inited = true; x = screen.width / 2; y = screen.height * 0.35 }
        let dt = last == 0 ? 0 : min(0.04, now - last)
        last = now
        if nextBubble == 0 { nextBubble = now + interval }
        if now >= nextBubble {
            bubbleText = text.isEmpty ? ["grrr", "mhh"].randomElement()! : text
            bubbleUntil = now + 2.2
            nextBubble = now + max(1, interval)
        }
        guard !held, dt > 0 else { return }
        let r = size / 2

        if let g = gravity {   // No Gravity mode: pure physics, bounces off all four edges
            vx += g.dx * 1800 * dt; vy += g.dy * 1800 * dt
            x += vx * dt; y += vy * dt
            if x < r { x = r; vx = abs(vx) * 0.7 } else if x > screen.width - r { x = screen.width - r; vx = -abs(vx) * 0.7 }
            if y < r { y = r; vy = abs(vy) * 0.7 } else if y > screen.height - r { y = screen.height - r; vy = -abs(vy) * 0.5; vx *= 0.97 }
            climbing = 0; grounded = false
            return
        }

        if climbing != 0 {
            x = climbing < 0 ? r : screen.width - r
            y -= 70 * dt
            vx = 0; vy = 0; grounded = false
            if now > climbUntil || y < r + 100 {
                let dir = -Double(climbing)
                climbing = 0; vx = dir * 240; vy = -450
            }
            return
        }

        let prevFeet = y + r
        vy += 1800 * dt
        x += vx * dt
        y += vy * dt
        grounded = false
        if vy >= 0 {
            var top: Double?
            for p in platforms {
                let t0 = Double(p.minY)
                if x > Double(p.minX) && x < Double(p.maxX) && prevFeet <= t0 + 3 && y + r >= t0 {
                    top = min(top ?? t0, t0)
                }
            }
            if let t = top { land(t - r) }
        }
        if y + r >= screen.height { land(screen.height - r) }
        if y < r { y = r; vy = abs(vy) * 0.5 }

        if x < r || x > screen.width - r {
            let left = x < r
            x = left ? r : screen.width - r
            if abs(vx) > 450 {
                vx = -vx * 0.8                      // thrown: bounce off the wall
            } else if Double.random(in: 0..<1) < 0.5 {
                climbing = left ? -1 : 1            // start climbing
                climbUntil = now + .random(in: 1.2...3)
                vx = 0; vy = 0
            } else {
                vx = -vx; walkVx = -walkVx
            }
        }

        if grounded {
            vx += (walkVx - vx) * min(1, 8 * dt)
            if now >= nextAI {
                let r = Double.random(in: 0..<1)
                if r < 0.35 { walkVx = 0; nextAI = now + .random(in: 0.8...2) }
                else if r < 0.7 { walkVx = [-70.0, 70.0].randomElement()!; nextAI = now + .random(in: 1...2.5) }
                else { vy = -.random(in: 520...760); vx = .random(in: -160...160); nextAI = now + .random(in: 1.5...3) }
            }
        }
        if abs(vx) > 20 { facing = vx > 0 ? 1 : -1 }
    }
}

struct DefaultPet: View {
    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.06).fill(Color.orange)
                    .frame(width: s * 0.22, height: s * 0.32).rotationEffect(.degrees(-18)).offset(x: -s * 0.27, y: -s * 0.36)
                RoundedRectangle(cornerRadius: s * 0.06).fill(Color.orange)
                    .frame(width: s * 0.22, height: s * 0.32).rotationEffect(.degrees(18)).offset(x: s * 0.27, y: -s * 0.36)
                Circle().fill(LinearGradient(colors: [.orange, Color(red: 0.9, green: 0.45, blue: 0.1)], startPoint: .top, endPoint: .bottom))
                HStack(spacing: s * 0.16) {
                    ForEach(0..<2, id: \.self) { _ in
                        Circle().fill(.white).frame(width: s * 0.2).overlay(Circle().fill(.black).frame(width: s * 0.09))
                    }
                }.offset(y: -s * 0.05)
                Capsule().fill(Color.black.opacity(0.65)).frame(width: s * 0.18, height: s * 0.04).offset(y: s * 0.2)
            }
        }
    }
}

struct PetOverlay: View {
    @EnvironmentObject var free: FreeSim
    let platforms: [CGRect]
    @AppStorage("pet.size") private var size = 70.0
    @AppStorage("pet.interval") private var interval = 5.0
    @AppStorage("pet.text") private var text = ""
    @AppStorage("pet.ver") private var ver = 0
    @State private var sim = PetSim()
    @State private var image: UIImage?

    init(platforms: [CGRect]) { self.platforms = platforms }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { ctx in
                let now = ctx.date.timeIntervalSinceReferenceDate
                let _ = sim.step(now: now, screen: geo.size, platforms: free.active ? [] : platforms,
                                 gravity: free.active ? free.gravity : nil, size: size, interval: interval, text: text)
                pet(now)
                    .gesture(drag)
                    .position(x: sim.x, y: sim.y)
            }
        }
        .onAppear { image = UIImage(contentsOfFile: Paths.petPic.path) }
        .onChange(of: ver) { _, _ in image = UIImage(contentsOfFile: Paths.petPic.path) }
    }

    @ViewBuilder private var art: some View {
        if let image { Image(uiImage: image).resizable().scaledToFit() } else { DefaultPet() }
    }

    @ViewBuilder private func pet(_ now: Double) -> some View {
        let bob = sim.grounded && abs(sim.vx) > 15 ? sin(now * 16) * 3 : 0
        art.frame(width: size, height: size)
            .scaleEffect(x: sim.facing, y: 1)
            .rotationEffect(.degrees(Double(sim.climbing) * -12))
            .scaleEffect(sim.held ? 1.12 : 1)
            .offset(y: bob)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .overlay { bubble(now).offset(y: -(size / 2 + 26)).allowsHitTesting(false) }
    }

    @ViewBuilder private func bubble(_ now: Double) -> some View {
        if now < sim.bubbleUntil {
            VStack(spacing: 0) {
                Text(sim.bubbleText).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9)).foregroundStyle(.white).offset(y: -1)
            }
            .fixedSize()
            .opacity(min(1, (sim.bubbleUntil - now) * 4))
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("ui"))
            .onChanged { v in
                if !sim.held {
                    sim.grab()
                    sim.gx = sim.x - v.startLocation.x
                    sim.gy = sim.y - v.startLocation.y
                }
                sim.x = v.location.x + sim.gx
                sim.y = v.location.y + sim.gy
            }
            .onEnded { v in sim.release(vx: v.velocity.width, vy: v.velocity.height) }
    }
}

struct ExtrasView: View {
    @AppStorage("pet.on") private var petOn = false
    @AppStorage("extras.nogravity") private var noGrav = false
    @AppStorage("pet.size") private var size = 70.0
    @AppStorage("pet.interval") private var interval = 5.0
    @AppStorage("pet.text") private var text = ""
    @AppStorage("pet.ver") private var ver = 0
    @State private var photo: PhotosPickerItem?
    @State private var pickFile = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $petOn) { Label { Text("Pet") } icon: { SettingsIcon(name: "pawprint.fill", color: .brown) } }
                Toggle(isOn: $noGrav) { Label { Text("No Gravity") } icon: { SettingsIcon(name: "wind", color: .teal) } }
            } footer: {
                Text("No Gravity: shake or flick your iPhone and the interface falls and slides with the device’s tilt. Tap Restore UI to put it back.")
            }
            if petOn {
                Section("Pet") {
                    SliderRow("Size", $size, 40...160, unit: " pt")
                    PhotosPicker(selection: $photo, matching: .images) { Label("Choose from Photos", systemImage: "photo") }
                    Button { pickFile = true } label: { Label("Choose from Files", systemImage: "folder") }
                    Button("Reset Image", role: .destructive) { try? FileManager.default.removeItem(at: Paths.petPic); ver += 1 }
                }
                Section {
                    SliderRow("Bubble Every", $interval, 2...30, unit: " s")
                    TextField("Bubble text", text: $text)
                } header: { Text("Chat Bubble") } footer: {
                    Text("Leave the text empty to randomly say “grrr” or “mhh”.")
                }
            }
        }
        .navigationTitle("Extras")
        .fileImporter(isPresented: $pickFile, allowedContentTypes: [.image]) { r in
            if case .success(let url) = r {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url), let img = UIImage(data: d) { save(img) }
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { save(img) } }
        }
    }

    private func save(_ img: UIImage) {
        if let png = img.resized(maxSide: 300).pngData() { try? png.write(to: Paths.petPic); ver += 1 }
    }
}
