import SwiftUI
import AVFoundation

@MainActor
final class Player: ObservableObject {
    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var infoText = ""
    @Published var repeatOne = false
    @Published var shuffleOn = false
    @Published var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = volume } }
    @Published var bands: [Float] {
        didSet { applyBands(); UserDefaults.standard.set(bands.map { Double($0) }, forKey: "eq") }
    }
    var onPlay: ((Song) -> Void)?
    var onTime: ((UUID, Double) -> Void)?
    let video = AVPlayer()

    static let freqs: [Float] = [60, 230, 910, 3600, 14000]
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 5)
    private var file: AVAudioFile?
    private var list: [Song] = []
    private var startOffset = 0.0
    private var gen = 0
    private var timer: Timer?
    private var pending = 0.0
    private var lastTick = Date()

    init() {
        let saved = (UserDefaults.standard.array(forKey: "eq") as? [Double])?.map { Float($0) }
        bands = (saved?.count == 5) ? saved! : [0, 0, 0, 0, 0]
        video.isMuted = true
        engine.attach(node)
        engine.attach(eq)
        for (i, f) in Player.freqs.enumerated() {
            let b = eq.bands[i]
            b.filterType = i == 0 ? .lowShelf : (i == 4 ? .highShelf : .parametric)
            b.frequency = f
            b.bandwidth = 1
            b.bypass = false
        }
        applyBands()
    }

    private func applyBands() { for i in 0..<5 { eq.bands[i].gain = bands[i] } }
    func resetEQ() { bands = [0, 0, 0, 0, 0] }
    func bassBoost() { bands = [8, 4, 0, 0, 0] }

    func play(_ song: Song, in list: [Song]) {
        self.list = list
        start(song)
    }

    private func flushTime() {
        if pending > 0, let id = current?.id { onTime?(id, pending) }
        pending = 0
    }

    private func start(_ song: Song) {
        flushTime()
        guard let f = try? AVAudioFile(forReading: song.url) else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback)
        try? s.setActive(true)
        node.stop()
        engine.stop()
        file = f
        let fmt = f.processingFormat
        engine.connect(node, to: eq, format: fmt)
        engine.connect(eq, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = volume
        engine.prepare()
        do { try engine.start() } catch { return }
        current = song
        duration = Double(f.length) / fmt.sampleRate
        currentTime = 0
        isPlaying = true
        schedule(at: 0)
        setupVideo(song)
        onPlay?(song)
        startTimer()
        loadInfo(song, rate: fmt.sampleRate)
    }

    private func schedule(at t: Double) {
        guard let f = file else { return }
        gen += 1
        let g = gen
        node.stop()
        let sr = f.processingFormat.sampleRate
        let start = AVAudioFramePosition(t * sr)
        let frames = AVAudioFrameCount(max(0, f.length - start))
        guard frames > 0 else { return }
        startOffset = t
        node.scheduleSegment(f, startingFrame: start, frameCount: frames, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.gen == g else { return }
                self.finished()
            }
        }
        if isPlaying { node.play() }
    }

    private func setupVideo(_ song: Song) {
        if song.isVideo {
            video.replaceCurrentItem(with: AVPlayerItem(url: song.url))
            video.seek(to: .zero)
            video.play()
        } else {
            video.pause()
            video.replaceCurrentItem(with: nil)
        }
    }

    private func loadInfo(_ song: Song, rate: Double) {
        let ext = song.url.pathExtension.uppercased()
        infoText = "\(ext) · \(Int(rate))"
        Task {
            let asset = AVURLAsset(url: song.url)
            if let tracks = try? await asset.loadTracks(withMediaType: .audio), let t = tracks.first,
               let r = try? await t.load(.estimatedDataRate), r > 0, current?.id == song.id {
                infoText = "\(ext) · \(Int(r / 1000)) kbps · \(Int(rate))"
            }
        }
    }

    func toggle(list: [Song]) {
        guard file != nil else {
            if let f = list.first { play(f, in: list) }
            return
        }
        if isPlaying {
            flushTime(); node.pause(); video.pause(); isPlaying = false; stopTimer()
        } else {
            if !engine.isRunning { try? engine.start() }
            node.play()
            if current?.isVideo == true { video.play() }
            isPlaying = true
            startTimer()
        }
    }

    private func finished() {
        if repeatOne, let c = current { start(c) } else { advance(1) }
    }
    func next() { advance(1) }
    func previous() {
        if currentTime > 3 { seek(0) } else { advance(-1) }
    }
    private func advance(_ dir: Int) {
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == current?.id } ?? -1
        if shuffleOn, list.count > 1 {
            var j = i
            while j == i { j = Int.random(in: 0..<list.count) }
            start(list[j])
            return
        }
        start(list[((i + dir) % list.count + list.count) % list.count])
    }
    func shuffle(list: [Song]) {
        guard let s = list.randomElement() else { return }
        play(s, in: list)
    }

    func seek(_ t: Double) {
        let t = min(max(t, 0), max(duration - 0.05, 0))
        schedule(at: t)
        currentTime = t
        if current?.isVideo == true {
            video.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func startTimer() {
        stopTimer()
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }

    private func tick() {
        guard isPlaying else { return }
        let n = Date()
        pending += min(1, n.timeIntervalSince(lastTick))
        lastTick = n
        if pending >= 5 { flushTime() }
        if let nt = node.lastRenderTime, let pt = node.playerTime(forNodeTime: nt), pt.sampleRate > 0 {
            currentTime = min(duration, max(0, startOffset + Double(pt.sampleTime) / pt.sampleRate))
        }
        if current?.isVideo == true, video.currentItem != nil {
            let v = video.currentTime().seconds
            if v.isFinite, abs(v - currentTime) > 0.35 {
                video.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
    }
}
