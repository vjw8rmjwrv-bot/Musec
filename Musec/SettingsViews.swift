import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct MovieFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in SentTransferredFile(m.url) } importing: { received in
            let dest = Paths.bgVideo
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return MovieFile(url: dest)
        }
    }
}

struct ImportView: View {
    @EnvironmentObject var library: Library
    @State private var pickAudio = false
    @State private var pickVideo = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { pickAudio = true } label: {
                        Label { Text("Import MP3") } icon: { SettingsIcon(name: "music.note", color: .blue) }
                    }
                    .fileImporter(isPresented: $pickAudio, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in
                        if case .success(let urls) = r { Task { await library.importFiles(urls) } }
                    }
                    Button { pickVideo = true } label: {
                        Label { Text("Import MP4") } icon: { SettingsIcon(name: "film.fill", color: .orange) }
                    }
                    .fileImporter(isPresented: $pickVideo, allowedContentTypes: [.movie, .mpeg4Movie], allowsMultipleSelection: true) { r in
                        if case .success(let urls) = r { Task { await library.importFiles(urls) } }
                    }
                } footer: { Text("Videos are added like songs. A frame from the video is used as the cover, and the video plays in the player.") }
            }
            .navigationTitle("Import")
        }
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let unit: String
    init(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, unit: String = "") {
        self.title = title; self._value = value; self.range = range; self.unit = unit
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title); Spacer(); Text("\(String(format: "%.1f", value))\(unit)").foregroundStyle(.secondary) }
            Slider(value: $value, in: range)
        }
    }
}

struct BackgroundSettingsView: View {
    @EnvironmentObject var theme: Theme
    @State private var photo: PhotosPickerItem?
    @State private var video: PhotosPickerItem?
    var body: some View {
        Form {
            Section {
                ColorPicker("Color", selection: $theme.background, supportsOpacity: false)
                    .onChange(of: theme.background) { _, _ in theme.setBG("color") }
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose Photo", systemImage: "photo") }
                PhotosPicker(selection: $video, matching: .videos) { Label("Choose Video", systemImage: "video") }
            }
            Section {
                Button("Reset to Black") { theme.background = .black; theme.setBG("color") }
            }
        }
        .navigationTitle("Background")
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d),
                   let jpg = img.resized(maxSide: 1800).jpegData(compressionQuality: 0.85) {
                    try? jpg.write(to: Paths.bgPhoto)
                    theme.setBG("photo")
                }
            }
        }
        .onChange(of: video) { _, item in
            guard let item else { return }
            Task { if (try? await item.loadTransferable(type: MovieFile.self)) != nil { theme.setBG("video") } }
        }
    }
}

struct ParticlesSettingsView: View {
    @EnvironmentObject var ps: ParticleSettings
    @State private var pic: PhotosPickerItem?
    private let kinds = [("off", "Off"), ("snow", "Snow"), ("rain", "Rain"), ("leaves", "Leaves"), ("custom", "Custom Picture")]
    var body: some View {
        Form {
            Section {
                ForEach(kinds, id: \.0) { k in
                    Button { ps.state.kind = k.0 } label: {
                        HStack {
                            Text(k.1).foregroundStyle(.primary)
                            Spacer()
                            if ps.state.kind == k.0 { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
            }
            if ps.state.kind != "off" {
                Section("Settings") {
                    if ps.state.kind == "custom" {
                        PhotosPicker(selection: $pic, matching: .images) { Label("Choose Picture", systemImage: "photo") }
                    }
                    SliderRow("Wind / Angle", ps.binding(\.degree), -45...45, unit: "°")
                    SliderRow("Intensity", ps.binding(\.intensity), 0...1)
                    SliderRow("Size", ps.binding(\.size), 0.4...3)
                    SliderRow("Amount", ps.binding(\.amount), 10...400)
                    SliderRow("Speed", ps.binding(\.speed), 0.2...3)
                    SliderRow("Opacity", ps.binding(\.opacity), 0.1...1)
                    ColorPicker("Color", selection: ps.colorBinding, supportsOpacity: false)
                }
            }
        }
        .navigationTitle("Particles")
        .onChange(of: pic) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d)?.resized(maxSide: 128),
                   let png = img.pngData() {
                    try? png.write(to: Paths.particlePic)
                    ps.image = img
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var theme: Theme
    @AppStorage("userName") private var userName = ""
    @AppStorage("topbar.text") private var barText = ""
    @AppStorage("ui.zoom") private var zoom = 1.0
    @AppStorage("btn.size") private var btnSize = 1.0
    @AppStorage("btn.look") private var btnLook = 1.0
    @State private var zoomDraft = 1.0
    @State private var confirmReset = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Display") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Display Zoom")
                            Spacer()
                            Text("\(Int(zoomDraft * 100))%").foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            Text("A").font(.system(size: 13))
                            Slider(value: $zoomDraft, in: 0.85...1.3, step: 0.05) { editing in
                                if !editing { zoom = zoomDraft }
                            }
                            Text("A").font(.system(size: 24))
                        }
                    }
                }
                Section("Style") {
                    ColorPicker(selection: $theme.accent, supportsOpacity: false) {
                        Label { Text("Accent Color") } icon: { SettingsIcon(name: "paintpalette.fill", color: .blue) }
                    }
                    NavigationLink { BackgroundSettingsView() } label: {
                        Label { Text("Background") } icon: { SettingsIcon(name: "photo.fill", color: .indigo) }
                    }
                    NavigationLink { ParticlesSettingsView() } label: {
                        Label { Text("Particles") } icon: { SettingsIcon(name: "snowflake", color: .cyan) }
                    }
                    NavigationLink { ExtrasView() } label: {
                        Label { Text("Extras") } icon: { SettingsIcon(name: "sparkles", color: .purple) }
                    }
                }
                Section("Top Bar") {
                    ColorPicker(selection: $theme.topBar, supportsOpacity: false) {
                        Label { Text("Top Bar Color") } icon: { SettingsIcon(name: "rectangle.topthird.inset.filled", color: .gray) }
                    }
                    HStack {
                        Label { Text("Top Bar Text") } icon: { SettingsIcon(name: "textformat", color: .orange) }
                        TextField("None", text: $barText).multilineTextAlignment(.trailing)
                    }
                }
                Section("Buttons") {
                    ZStack {
                        LinearGradient(colors: [.purple, .orange, .teal], startPoint: .leading, endPoint: .trailing)
                        HStack(spacing: 10) {
                            ForEach(["magnifyingglass", "play.fill", "shuffle"], id: \.self) { n in
                                Image(systemName: n)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(ButtonBackground(look: btnLook, radius: 12))
                            }
                        }
                        .padding(12)
                    }
                    .frame(height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Button Size")
                            Spacer()
                            Text("\(Int(btnSize * 100))%").foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            Image(systemName: "square.fill").font(.system(size: 10))
                            Slider(value: $btnSize, in: 0.6...1.5, step: 0.05)
                            Image(systemName: "square.fill").font(.system(size: 22))
                        }
                    }
                    ColorPicker(selection: $theme.btnColor, supportsOpacity: false) {
                        Label { Text("Buttons Color") } icon: { SettingsIcon(name: "paintbrush.fill", color: .pink) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Appearance")
                        HStack(spacing: 12) {
                            Image(systemName: "circle.dotted")
                            Slider(value: $btnLook, in: 0...1)
                            Image(systemName: "circle.fill")
                        }
                        Text("Left: translucent and tinted. Right: flat colour.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button(role: .destructive) { confirmReset = true } label: {
                        Label { Text("Reset Name") } icon: { SettingsIcon(name: "person.crop.circle.badge.xmark", color: .red) }
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear { zoomDraft = zoom }
            .confirmationDialog("Reset your name?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Name", role: .destructive) { userName = "" }
            }
        }
    }
}
