import SwiftUI
import AVFoundation

enum Paths {
    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let songs = dir("Songs")
    static let covers = dir("Covers")
    static let db = docs.appendingPathComponent("library.json")
    static let bgPhoto = docs.appendingPathComponent("bg.jpg")
    static let bgVideo = docs.appendingPathComponent("bg.mp4")
    static let particlePic = docs.appendingPathComponent("particle.png")
    static let petPic = docs.appendingPathComponent("pet.png")
    static func dir(_ n: String) -> URL {
        let u = docs.appendingPathComponent(n)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

struct Song: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var artist: String
    var fileName: String
    var coverName: String?
    var isFavourite = false
    var plays = 0
    var playTime: Double? = nil
    var url: URL { Paths.songs.appendingPathComponent(fileName) }
    var isVideo: Bool { ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) }
}

enum CoverCache {
    static let cache = NSCache<NSString, UIImage>()
    static func image(for s: Song) -> UIImage? {
        guard let n = s.coverName else { return nil }
        if let i = cache.object(forKey: n as NSString) { return i }
        guard let i = UIImage(contentsOfFile: Paths.covers.appendingPathComponent(n).path) else { return nil }
        cache.setObject(i, forKey: n as NSString)
        return i
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let s = maxSide / m
        let ns = CGSize(width: size.width * s, height: size.height * s)
        return UIGraphicsImageRenderer(size: ns).image { _ in draw(in: CGRect(origin: .zero, size: ns)) }
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

final class Theme: ObservableObject {
    @Published var accent: Color { didSet { UserDefaults.standard.set(accent.hex, forKey: "accent") } }
    @Published var background: Color { didSet { UserDefaults.standard.set(background.hex, forKey: "bg") } }
    @Published var bgKind: String { didSet { UserDefaults.standard.set(bgKind, forKey: "bgKind") } }
    @Published var bgVersion = 0
    @Published var topBar: Color { didSet { UserDefaults.standard.set(topBar.hex, forKey: "topbar") } }
    @Published var btnColor: Color { didSet { UserDefaults.standard.set(btnColor.hex, forKey: "btncolor") } }
    func setBG(_ k: String) { bgKind = k; bgVersion += 1 }
    init() {
        accent = Color(hex: UserDefaults.standard.string(forKey: "accent") ?? "FFFFFF")
        background = Color(hex: UserDefaults.standard.string(forKey: "bg") ?? "000000")
        bgKind = UserDefaults.standard.string(forKey: "bgKind") ?? "color"
        topBar = Color(hex: UserDefaults.standard.string(forKey: "topbar") ?? "1C1C1E")
        btnColor = Color(hex: UserDefaults.standard.string(forKey: "btncolor") ?? "1A1A1A")
    }
}

final class Orientation: ObservableObject {
    @Published var angle: Double = 0
    init() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            switch UIDevice.current.orientation {
            case .landscapeLeft: self?.angle = 90
            case .landscapeRight: self?.angle = -90
            case .portrait: self?.angle = 0
            default: break
            }
        }
    }
}

@MainActor
final class Library: ObservableObject {
    @Published var songs: [Song] = [] { didSet { save() } }
    init() {
        if let d = try? Data(contentsOf: Paths.db), let s = try? JSONDecoder().decode([Song].self, from: d) { songs = s }
    }
    private func save() { try? JSONEncoder().encode(songs).write(to: Paths.db) }

    func toggleFavourite(_ id: UUID) {
        if let i = songs.firstIndex(where: { $0.id == id }) { songs[i].isFavourite.toggle() }
    }
    func addPlay(_ s: Song) {
        if let i = songs.firstIndex(where: { $0.id == s.id }) { songs[i].plays += 1 }
    }
    func addTime(_ id: UUID, _ secs: Double) {
        if let i = songs.firstIndex(where: { $0.id == id }) { songs[i].playTime = (songs[i].playTime ?? 0) + secs }
    }
    func remove(_ s: Song) {
        try? FileManager.default.removeItem(at: s.url)
        songs.removeAll { $0.id == s.id }
    }

    static func thumbnail(_ asset: AVURLAsset) async -> UIImage? {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 800, height: 800)
        for t in [1.0, 0.0] {
            if let r = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)) { return UIImage(cgImage: r.image) }
        }
        return nil
    }

    func importFiles(_ urls: [URL]) async {
        for src in urls {
            let access = src.startAccessingSecurityScopedResource()
            defer { if access { src.stopAccessingSecurityScopedResource() } }
            let id = UUID()
            let name = "\(id.uuidString)-\(src.lastPathComponent)"
            let dest = Paths.songs.appendingPathComponent(name)
            do { try FileManager.default.copyItem(at: src, to: dest) } catch { continue }
            var title = src.deletingPathExtension().lastPathComponent
            var artist = "Unknown Artist"
            var art: Data?
            let asset = AVURLAsset(url: dest)
            if let items = try? await asset.load(.commonMetadata) {
                for item in items {
                    if item.commonKey == AVMetadataKey.commonKeyTitle, let v = try? await item.load(.stringValue) { title = v }
                    if item.commonKey == AVMetadataKey.commonKeyArtist, let v = try? await item.load(.stringValue) { artist = v }
                    if item.commonKey == AVMetadataKey.commonKeyArtwork, let d = try? await item.load(.dataValue) { art = d }
                }
            }
            var coverName: String?
            var image: UIImage? = art.flatMap { UIImage(data: $0) }
            if image == nil, ["mp4", "mov", "m4v"].contains(dest.pathExtension.lowercased()) { image = await Self.thumbnail(asset) }
            if let img = image, let jpg = img.resized(maxSide: 600).jpegData(compressionQuality: 0.8) {
                let n = "\(id.uuidString).jpg"
                try? jpg.write(to: Paths.covers.appendingPathComponent(n))
                coverName = n
            }
            songs.append(Song(id: id, title: title, artist: artist, fileName: name, coverName: coverName))
        }
    }
}

