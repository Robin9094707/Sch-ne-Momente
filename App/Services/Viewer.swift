import AVFoundation
import Photos
import SwiftUI

/// Das Bild, der Film oder das Live-Foto, das man sich gerade einzeln ansieht – auch groß auf dem Fernseher.
@MainActor @Observable final class Viewer {
    private(set) var asset: PHAsset?
    private(set) var image: UIImage?
    private(set) var backdrop: UIImage?
    private(set) var player: AVPlayer?
    private(set) var isPlaying = false
    private(set) var length = 0.0
    var isMuted = false { didSet { player?.isMuted = isMuted } }
    var isOpen: Bool { asset != nil }
    /// Wird beim Öffnen und Schließen gerufen: Die Show macht so lange Pause.
    @ObservationIgnored var onOpen: ((Bool) -> Void)?
    private var task: Task<Void, Never>?
    private var token: NSObjectProtocol?

    func open(_ a: PHAsset) {
        guard a.localIdentifier != asset?.localIdentifier else { return }
        if asset == nil { onOpen?(true) }
        reset()
        withAnimation(.smooth(duration: 0.6)) { asset = a; image = nil }
        task = Task {
            let loader = ImageLoader.shared
            if let r = await loader.load(a, maxPixel: 2600), !Task.isCancelled {
                withAnimation(.smooth(duration: 0.5)) { image = r.image }
                backdrop = await PhotoAnalyzer.backdrop(r.image)
            }
            guard !Task.isCancelled else { return }
            var video: AVAsset?
            if a.mediaType == .video { video = await loader.video(a, timeout: 60) } else if a.mediaSubtypes.contains(.photoLive) { video = await loader.livePhoto(a) }
            guard let video, !Task.isCancelled else { return }
            length = (try? await video.load(.duration).seconds) ?? 0
            let item = AVPlayerItem(asset: video), p = AVPlayer(playerItem: item)
            // Das Bild steht auf unserer eigenen Fernsehbühne.
            p.allowsExternalPlayback = false; p.isMuted = isMuted
            token = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak p] _ in p?.seek(to: .zero); p?.play() }
            guard !Task.isCancelled else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
            withAnimation(.smooth(duration: 0.4)) { player = p }
            p.play(); isPlaying = true
        }
    }

    func toggle() { guard let player else { return }; if isPlaying { player.pause() } else { player.play() }; isPlaying.toggle() }
    var time: Double { get { player?.currentTime().seconds ?? 0 } set { player?.seek(to: CMTime(seconds: newValue, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) } }

    func close() { guard asset != nil else { return }; reset(); withAnimation(.smooth(duration: 0.5)) { asset = nil; image = nil; backdrop = nil }; onOpen?(false) }

    private func reset() {
        task?.cancel(); player?.pause(); player = nil; isPlaying = false; length = 0
        if let token { NotificationCenter.default.removeObserver(token) }; token = nil
    }
}

/// Fläche für einen laufenden Film. Derselbe Player darf gleichzeitig auf iPhone und Fernseher zu sehen sein.
struct FilmSurface: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> Surface { let v = Surface(); (v.layer as! AVPlayerLayer).videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: Surface, context: Context) { let l = v.layer as! AVPlayerLayer; if l.player !== player { l.player = player } }
}
